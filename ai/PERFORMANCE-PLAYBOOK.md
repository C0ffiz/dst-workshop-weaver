# Playbook de desempenho — como investigar e propor melhorias

Como ler uma sessão de medição e o que fazer com cada achado. Os números vêm
sempre de `state/perf/sessions/<id>.json` (formato em `docs/BRIDGE-PROTOCOL.md`
§9) — **nunca invente ou estime** o que não está lá. O Weaver não mede custo de
GPU/textura; se o problema parecer de renderização, diga isso explicitamente.

## 1. O que cada campo significa

| Campo | Significado | Como foi medido |
| --- | --- | --- |
| `frame.fps_avg` / `fps_1pct_low` | média e média do 1% pior | frames contados por `OnUpdate` |
| `frame.ms_p95` / `ms_max` | percentil 95 e pior frame | mesma amostra |
| `frame.hitches` | frames > 33 ms **e** 2,5× a média móvel | idem |
| `entities.*` | média por censo: total, `awake` (acordadas), `animated` (acordadas com animstate), `lights`, `networked`, `near` (raio 30) | varredura de `Ents` |
| `lua_mem_growth_kb_per_min` | tendência de memória (quartos, não pontas — GC é cíclico) | `collectgarbage("count")` |
| `mods_cpu[].ms_per_s` | ms de CPU por segundo de jogo em callbacks do mod | relógio em volta das callbacks (scheduler/componentes/UI), atribuído pelo caminho do arquivo |
| `mods_cpu[].worst` | o callback mais caro daquele mod (`tipo:arquivo`) | idem |
| `lua_profile[].self_pct` | % das amostras de Lua cuja **função do topo** da pilha é daquele mod (só com amostragem ligada) | `debug.sethook` |
| `lua_profile[].incl_pct` | % das amostras em que o mod aparece entre as 3 funções mais externas | idem |
| `findings[]` | avaliação `ok`/`warn`/`bad` com os limites no texto | `ww_perf.assess` (limites em `Perf.REF`) |

Referências (empíricas, não limites do motor): fps < 50 atenção, < 30 anormal;
p95 > 25 ms atenção; awake > 1500 atenção; crescimento > 10 MB/min atenção;
callback de mod > 2 ms/s atenção, > 8 anormal.

## 2. Playbook por achado

**MOD_CPU** (callbacks de um mod custosos) — o mais acionável:
1. `worst` diz o arquivo (`tarefa:x.lua` = tarefa do scheduler; `update:y.lua`
   = componente; `UI:z.lua` = widget).
2. Procure no arquivo: `DoPeriodicTask`/`ExecutePeriodic` com período curto
   fazendo trabalho pesado; `FindEntities`/`TheSim:FindEntities` por frame;
   construção de tabelas em loop; `io` na thread principal.
3. Correções típicas: aumentar o período, trocar varredura por índice/cache
   com invalidação por evento, mover para `Sleep` quando alvo some.
4. Propor via tarefa no quadro (o mod alvo vai na tarefa: `mod`).

**MOD_LUA** (amostragem aponta arquivo quente): confirme com
`mods_cpu[].worst` e mire na função do arquivo com maior `self_pct`. Amostragem
é estatística: rode sessão de 60 s antes de acusar.

**AWAKE / ANIMATED / LIGHTS** (mundo, não código):
1. `entities.top` mostra os prefabs mais numerosos.
2. Muitas entidades acordadas perto do jogador → sugerir ao jogador reduções
   (mundo grande, farms, spawners de mods); estruturas paradas "acordam"
   demais quando algo as mantém despertas (`StartUpdating` sem fim,
   `persists`+`MakeInventoryPhysics` errado).
3. Luzes > referência: lampiões/tochas de mods por tile — sugerir consolidar
   ou reduzir alcance visual, não físico.
4. Estas melhorias são **conteúdo**: vira tarefa com proposta concreta
   (prefab/estrutura), nunca alteração automática de mundo.

**LUA_MEM** (crescimento de memória): procure acumulação — tabelas que só
crescem (históricos sem limite), `ListenForEvent` re-registrado a cada chamada
sem remoção, `DoPeriodicTask` re-criado por frame, caches de strings/imagens.
Crescimento leve e estável pode ser normal (pré-alocação); o que importa é
**tendência monotônica** em sessões longas.

**HITCH** (engasgos): correlacione com `mods_cpu[].spikes` (callbacks > 10 ms).
Causas comuns: primeira compilação de código, IO síncrono, spawns em massa,
 salvamento pesado. Se os picos coincidem com a UI de um mod, aponte o
`worst`.

**FPS baixo sem achado de mod** → provável mundo/render. Não force culpa em
mod; o relatório tem `entities.top` para o jogador decidir.

## 3. Protocolo antes/depois (A/B)

1. Leia a sessão "antes" (id em `state/perf/sessions/`).
2. Faça **uma** mudança por vez (mod desligado, código alterado, opção
   alterada).
3. Peça nova medição ao jogador (botão "medir" no jogo; 60 s preferível).
4. Compare com os mesmos campos (`Perf.diff` faz isso no lado Lua; no
   companheiro compare os JSON).
5. Registre o resultado como `ww_board_note` na tarefa + `ww_features_append`
   (`kind: "fix"`/`"change"`) se mudou código.

Uma mudança que melhora `fps_1pct_low` mas não a média costuma valer mais para
a sensação do jogador — não julgue só pela média.

## 4. O que o Weaver **não** faz

- Não altera mods do usuário sem tarefa/pedido (branch ou ajuste só via tarefa).
- Não mede GPU/textura/VSync — o motor não expõe isso por Lua.
- Não executa comandos de console sozinho; comandos (host/admin) são
  sugestão em tarefa, com o comando exato pronto para colar
  (ex.: `c_countprefabs("evergreen")`, `c_dumpworldstate()`).
