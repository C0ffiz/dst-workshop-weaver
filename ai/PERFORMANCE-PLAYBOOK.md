# Investigar lentidão

O jogador mede em Weaver > Desempenho e você lê com `ww_perf`. Trabalhe com esses números: o palpite mais comum ("são muitos mods") costuma estar errado.

## Primeiro: de quem é o tempo

`budget` divide cada quadro em duas partes:

| Campo | O que é |
| --- | --- |
| `frame_ms` | duração média do quadro. 16,7 ms = 60 fps |
| `lua_pct` | regras do jogo e mods |
| `engine_pct` | motor: desenho, animação, física, rede e a espera pela placa de vídeo |
| `phases` | dentro do Lua, qual etapa pesa |

- **`engine_pct` alto e fps baixo**: nenhum ajuste de Lua resolve. Veja `entities` e `draw`.
- **`engine_pct` alto e fps no limite do monitor**: é só espera. Está tudo bem.
- **`lua_pct` acima de 45% com fps baixo**: siga para `mods_cpu`. A linha `game` é o próprio jogo.
- **`server.level` 1 ou 2**: a demora para responder vem do servidor. Nada no PC do jogador muda isso.

## Os outros campos

| Campo | O que diz |
| --- | --- |
| `findings` | o que está fora do normal, com o limite no texto (`ok`, `warn`, `bad`) |
| `mods_cpu` | por mod: `ms_per_s` (ms de CPU por segundo de jogo), `pct`, `spikes` (chamadas lentas), `max_ms`, `worst` (onde) |
| `categories` | custo de Lua por tipo de objeto: criaturas, plantas, estruturas, itens, interface… |
| `draw` | teste de desenho: quantos ms o quadro ganha ao esconder cada tipo de objeto. É estimativa; com o fps preso no limite, não aparece diferença |
| `entities` | quantos objetos em volta, quantos acordados, animados, luzes; `top` traz os mais numerosos |
| `lua_mem_growth_kb_per_min` | memória que só cresce, em medição longa, é vazamento |
| `lua_profile` | só com amostragem profunda ligada: % do tempo de Lua por mod |

Limites de referência (atenção e anormal): 50 e 30 fps; 25 e 40 ms no p95; 2 e 8 ms/s por mod; 1500 e 2500 objetos acordados. São empíricos. O jogo não informa custo de textura; não invente esse número.

## Receitas por causa

**Um mod acima de 2 ms/s.** `worst` dá o arquivo, `ww_mod_structure` lista os trechos que rodam muito. Quase sempre é um destes:

| Padrão | Troque por |
| --- | --- |
| `OnUpdate` refazendo a conta a cada quadro | refazer só quando o evento avisa, ou a cada 0,2 s |
| `TheSim:FindEntities` com raio grande e sem tags | raio menor, tags obrigatórias, resultado guardado por 0,5 s |
| `for _, v in pairs(Ents)` | lista própria mantida por `AddPrefabPostInit` e `onremove` |
| `DoPeriodicTask(0, …)` | período real; com muitos objetos, uma tarefa central que faz um pouco por vez |
| criar tabela, texto ou widget por quadro | reaproveitar; mexer no texto só quando o valor muda |
| `ListenForEvent` a cada abertura de tela | registrar uma vez, remover ao fechar |
| ler ou gravar arquivo durante o jogo | juntar e gravar ao sair ou a cada minuto |

**Engasgos (`HITCH`, `MOD_SPIKE`).** Procure o que roda raramente e faz muito: varredura do mapa, gravação, montagem de uma tela inteira. Divida em partes por quadro.

**Desenho pesado.** Mods de cliente podem esconder ou simplificar o que o jogador aceita perder: partículas, sombras, luzes decorativas. Comece pelo primeiro item de `draw`.

**Muitos objetos.** Itens soltos no chão, fazendas e luzes pesam mesmo parados. Recolher é a melhor correção, e é decisão do jogador.

**Se o jogador hospeda ou é administrador**, dá para sugerir console, sempre explicando o efeito: `c_countprefabs("nome")` só conta; `c_removeall("nome")` apaga de vez. Em servidor alheio, só mods de cliente.

## Provar que melhorou

1. Guarde o `id` da medição de antes.
2. Mude uma coisa só.
3. Peça outra medição no mesmo lugar, com a câmera parecida.
4. `ww_perf` com `before` e `after`. Ele avisa se os dois momentos eram diferentes demais.
5. Melhorou: registre em `ww_features_append` (`fix`) e na tarefa. Não melhorou: desfaça.

Olhe o `fps_1pct_low` antes da média: é ele que o jogador sente.
