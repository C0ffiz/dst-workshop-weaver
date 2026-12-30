# Como o Weaver funciona

Três partes que conversam por arquivos. Cada uma funciona sem as outras: sem o companheiro e sem IA, o mod continua gerenciando mods dentro do jogo (só a busca no Workshop vai para o navegador).

```
 JOGO (Lua)                      COMPANHEIRO (Node)                IAs
 modmain.lua + scripts/ww_*      workspace/ww.mjs serve            Claude Code, Codex,
 telas, ligar/desligar,    ◄──►  versões em git, análise de  ◄──►  Cursor, Gemini…
 Workshop, medição         state/ mods, log, importação       MCP
```

O companheiro é o mesmo código em dois processos possíveis: a janela `ww.mjs serve` ou o servidor MCP que uma IA abre. Só um por vez cuida dos pedidos do jogo (`state/game/daemon.json`); se ele fechar, outro assume.

## Dentro do jogo

| Arquivo | Papel |
| --- | --- |
| `modmain.lua` | Só entrega a pasta e as funções do ambiente de mods a `ww_main`, dentro de um `pcall`. Se o Weaver falhar, o jogo abre sem ele. |
| `ww_main` | Liga tudo ao jogo: menu, HUD, tecla, relógio, atualizações. |
| `ww_g` | Único lugar que lê globais do jogo, com `rawget`. Ler uma global não declarada derruba o jogo. |
| `ww_env`, `ww_game` | Conversam com `KnownModIndex`, `ShardSaveGameIndex` e `TheSim`. |
| `ww_actions` | Regras de ligar, desligar, configurar, instalar e atualizar, com as dependências. |
| `ww_workshop` | Pede a busca do Workshop ao companheiro e lê a resposta. |
| `ww_profiler`, `ww_perf`, `ww_drawtest` | Medição por fase, por mod, por tipo de objeto e por desenho. |
| `ww_session` | Renova a sessão da conta Klei quando ela cai e dá saída quando a troca de mundo trava em tela preta. |
| `ww_crash` | Guarda a queda, aponta o mod e oferece desligar só ele. |
| `ww_dev` | Canal para uma IA rodar Lua no jogo. Desligado; só o jogador liga. |
| `ww_bridge`, `ww_store`, `ww_settings`, `ww_mods`, `ww_util` | Arquivos, organização, ajustes e regras sem depender do motor. |
| `ww_ui`, `ww_screen`, `ww_hud`, `ww_icons`, `ww_pages/*` | Telas, com as peças do próprio jogo. |

Decisões que não são óbvias:

- **Só cliente** (`client_only_mod`): entra em qualquer servidor sem pedir nada a ninguém.
- **`priority = -2000`**: carrega por último, para a medição envolver o que os outros mods instalaram.
- **Medição só liga quando o jogador pede.** Os ganchos entram no começo e saem no fim; fora disso, o custo é o de um widget no HUD.
- **Nada trava o quadro**: a busca no Workshop é assíncrona, listas longas usam rolagem com poucas linhas de verdade.
- **O motor só deixa um mod gravar em `client_save/unsafedata`.** O que o jogo escreve mora lá e o que vem de fora mora em `state/`; `docs/BRIDGE-PROTOCOL.md` explica. A versão 0.1 gravava em `state/` e nada era salvo, sem erro nenhum.
- **Idiomas:** todo texto de tela passa por `tr("texto em português")` (`ww_lang.lua` no jogo, `lib/lang.mjs` no companheiro). As traduções ficam em `scripts/ww_lang/<código>.lua`; sem tradução vale o inglês. Texto novo? `node workspace/ww.mjs lang` diz o que falta, e `lang <código>` cria ou arruma um idioma. `python tests/game/run.py idioma --lang de` confere se tudo cabe.
- **Navegação sem mouse** sai da posição na tela (`ww_nav.lua`): página nova já nasce navegável.

## Companheiro

| Arquivo em `workspace/lib/` | Papel |
| --- | --- |
| `store.mjs` | Tudo que lê e grava `state/`, com trava entre processos e gravação por troca de arquivo. |
| `bridge.mjs` | Lê os pedidos do jogo, responde, vigia atualizações. |
| `branches.mjs` | Versões editadas de mods. |
| `scan.mjs` | O que cada mod altera, conflitos e repetidos. |
| `scaffold.mjs`, `zip.mjs` | Criar, importar e conferir mods. |
| `workshop.mjs`, `gamelog.mjs`, `ktex.mjs` | Busca no Workshop, erros do log, imagens do jogo. |
| `tools.mjs` | As ferramentas das IAs, usadas pelo MCP e pela CLI. |
| `adapters.mjs` | Onde cada ferramenta de IA procura seus arquivos. |

### Versões de um mod

Editar a pasta de um mod do Workshop não serve: o Steam sobrescreve. Uma versão é uma cópia em `mods/wwb-<origem>-<nome>`, que para o jogo é outro mod. O histórico fica em `state/repos/`, em git, com duas linhas: `upstream` (o original) e `ww` (a do jogador). Não há `.git` dentro da pasta do mod.

1. O companheiro percebe que o original mudou e espera o Steam terminar de gravar.
2. O jogador vê "atualização para unir" na página Versões. Nada muda sem ele pedir.
3. A união é feita arquivo por arquivo, a partir do ancestral comum.
4. Sem disputa, a pasta recebe o resultado. Com disputa, **a pasta não muda** e o mod continua jogável; os arquivos a decidir vão para `state/repos/<versão>/merge/` e vira uma tarefa para a IA.
5. Cada passo é um ponto de retorno.

## Limites

- Ligar ou desligar mods só vale ao recarregar: o jogo não descarrega um mod com o mundo aberto. O Weaver aplica e oferece reiniciar o menu, reconectar ao servidor ou sair do mundo.
- Reconectar (`ww_reconnect`): sair, esperar 1,5 s e entrar de novo com `StartNextInstance`. Sem sair antes, o servidor recusa. Entra-se sempre pela superfície, que encaminha o jogador: as cavernas têm uma senha interna e recusam quem chama direto nelas, mesmo num servidor sem senha. O endereço da superfície só se vê de lá e some depois de reconectar, então fica em `reconnect_address`, pela sessão da superfície (`shardstate:GetMasterSessionId`), que o jogo informa também nas cavernas. A senha nunca é guardada. O Otimizador do Servidor usa o mesmo arquivo e a mesma marca, `DST_RECONNECT_HOOKED`.
- O motor não informa o custo de texturas. O teste de desenho estima, escondendo cada tipo de objeto por um instante.
- O motor só deixa um mod acessar endereços da Klei e deste computador, e não abre programas nem pastas. Por isso a busca no Workshop e o botão "Abrir a pasta" dependem do companheiro; sem ele, a página oferece o navegador e mostra onde a pasta está.
- A busca lê a página pública do Workshop. Se a Valve mudar o formato, a página avisa e oferece o navegador.
- Mods de servidor só podem ser ligados nos mundos que você hospeda.

## A cópia da Oficina

`oficina/publicar.py` envia só `modinfo.lua`, `modmain.lua`, o ícone, `images` e `scripts`. O companheiro fica de fora porque não funcionaria: o jogo lista os arquivos de um mod da Steam quando o recebe e não enxerga os que surgem depois em `state/`. `app.steam` (pasta `workshop-…`) esconde as páginas e os botões que dependem dele. Se a cópia da pasta `mods` também estiver ligada, a da Steam não faz nada (`Main.other_copy`). `spec_oficina.lua` monta e testa exatamente o que seria enviado; `oficina/fontes/imagens.py` refaz a capa e as telas da página.
