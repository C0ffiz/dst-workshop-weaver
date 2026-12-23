# Protocolo de arquivos (jogo ↔ companion ↔ IA)

Todos os caminhos são relativos à pasta do mod. Quem grava o quê:

| Arquivo | Jogo (Lua) | Companion (Node) | IA |
| --- | --- | --- | --- |
| `state/catalog.json` | lê e grava | lê e grava (ferramentas MCP) | via MCP |
| `state/game/outbox.jsonl` | **só anexa** | lê; guarda cursor | lê |
| `state/game/inbox.json` | lê | **reescreve** (atômico) | via MCP |
| `state/game/seen.json` | grava | — | — |
| `state/shared/board.json` + `board.log.jsonl` | lê | lê e grava | via MCP |
| `state/shared/events.jsonl` | — | **só anexa** (cadeia de hashes) | via MCP |
| `state/shared/index.json` | lê | grava | — |
| `state/shared/mods-index.json` | lê | grava | lê |
| `state/shared/addenda.jsonl` | — | só anexa | via MCP |
| `state/agents/<id>/*` | — | só via MCP | **só o próprio dono**, via MCP |
| `state/mods/<mod>/*.jsonl` | — | só via MCP | só anexa, via MCP |
| `state/perf/sessions/*.json` | grava | lê e grava | lê |
| `state/reports/*.json` | lê | grava | lê |

Regras que valem para todos:

1. **Anexar nunca apaga.** Arquivos `.jsonl` só crescem. Corrigir é lançar uma entrada
   nova que referencia a antiga (`supersedes`) ou que faz um adendo (`addendum_for`).
2. **Ninguém escreve na memória de outra IA.** Para acrescentar algo, use um adendo em
   `state/shared/addenda.jsonl` citando arquivo e entrada.
3. **Gravação atômica.** JSON inteiro é escrito em `.tmp` e depois renomeado.
4. **Toda mudança vira evento** em `state/shared/events.jsonl` (com `agent`, `summary` e `ref`).
5. UTF-8 sem BOM, LF, uma entrada JSON por linha, chaves em ordem estável.

## 1. `state/game/outbox.jsonl` — do jogo para fora

Uma linha por mensagem, na ordem em que acontecem:

```json
{"seq":12,"ts":1797984000,"ww":"0.1.0","ctx":"client","kind":"task.create","data":{}}
```

- `seq`: contador da sessão do jogo (começa em 1 a cada execução). Para ordenar entre
  sessões use `ts` e a posição no arquivo.
- `ctx`: `frontend` (menu), `client` (em mundo) ou `server`.
- `kind` e `data`:

| kind | data | Quando |
| --- | --- | --- |
| `hello` | `{game_version, root, io}` | ao carregar o mod |
| `mods.snapshot` | `{mods:[{name,title,kind,enabled,version,source}], world}` | ao abrir o painel e ao sair do mundo |
| `task.create` | `{title, body, kind, mod}` | pedido escrito pelo jogador |
| `perf.session` | `{id, file, summary}` | fim de uma medição |
| `loadfail` | `{mods:[{name,error}]}` | mod que falhou ao carregar neste mundo |
| `catalog.changed` | `{rev}` | o jogador organizou mods no painel |
| `event` | `{name, data}` | `world.enter`, `world.leave`, `weaver.error` |

`mod.kind` é `client` ou `server`; `source` é `workshop`, `local`, `branch` ou `weaver`.

## 2. `state/game/inbox.json` — de fora para o jogo

Reescrito por inteiro pelo companion (últimos 50 itens, o mais novo no fim):

```json
{"hb":1797984050,"seq":7,"items":[
  {"id":7,"ts":1797984045,"kind":"message","agent":"claude-code","text":"Pronto: …","task":"T-0003"}
]}
```

- `hb`: hora do companion. Se estiver velha, o painel mostra "companion inativo".
- `kind`: `message` (resposta de IA), `notice` (aviso do companion), `task` (mudança de tarefa), `perf` (análise pronta).
- O jogo guarda em `state/game/seen.json` o maior `id` já mostrado:
  `{"inbox":7}`.

## 3. `state/catalog.json` — organização feita pelo jogador

```json
{
  "version": 1, "rev": 3, "updated": 1797984000,
  "mods": {
    "workshop-345692228": {"fav": true, "tags": ["interface"], "groups": ["base"], "order": 0, "note": "", "hidden": false}
  },
  "groups": {"base": {"name": "Meu mundo base", "order": 1}},
  "tags":   {"interface": {"name": "Interface"}}
}
```

- A chave de cada mod é o **nome da pasta do mod** (`workshop-<id>`, `wwb-…` ou o nome local).
- `rev` cresce a cada gravação, por qualquer lado. Antes de reescrever, reler e conferir `rev`.

## 4. Quadro compartilhado

`state/shared/board.json` é o estado atual; `board.log.jsonl` é o histórico.

```json
{"version":1,"seq":41,"updated":1797984000,"tasks":{
  "T-0003":{"id":"T-0003","title":"Reduzir custo do minimapa","status":"in_progress",
            "kind":"perf","source":"in-game","owner":"claude-code","mod":"workshop-345692228",
            "priority":1,"created":1797983900,"updated":1797984000,"created_by":"player",
            "summary":"Medindo; suspeito: atualização por frame",
            "detail":"texto do pedido","refs":["state/perf/sessions/2026-12-22_21-30-05_client.json"],"notes":2}
}}
```

- `status`: `planned` · `in_progress` · `blocked` · `done` · `cancelled`
- `source`: `in-game` (pedido do jogador), `ai`, `user` (terminal), `companion`
- `created_by`: `player` ou o id da IA.
- Notas e discussão de cada tarefa ficam em `state/shared/tasks/<id>.md`, só anexadas,
  cada bloco começando com `### [agent-id] AAAA-MM-DD HH:MM`.

`state/shared/BOARD.md` é gerado a partir do JSON (índice legível, uma linha por tarefa).

## 5. `state/shared/events.jsonl` — linha do tempo com cadeia de hashes

```json
{"seq":1,"ts":1797984000,"agent":"claude-code","kind":"task.update","summary":"T-0003 → in_progress","ref":"T-0003","prev":"GENESIS","hash":"…64 hex…"}
{"seq":2,"ts":1797984001,"agent":"codex","kind":"memory.append","summary":"memória de workshop-1: +1 fato","ref":"state/mods/workshop-1/memory.jsonl#M-4","prev":"…hash da linha 1…","hash":"…"}
```

`hash = sha256(prev + "\n" + JSON da entrada sem o campo hash, chaves em ordem alfabética)`.
`ww verify` recalcula a cadeia: linha removida quebra o elo; linha editada muda o hash.

## 6. Memória e funcionalidades

**Por mod** — `state/mods/<mod>/memory.jsonl`:

```json
{"id":"M-4","agent":"codex","ts":1797984000,"kind":"howto","text":"…","refs":["modmain.lua:120"],"supersedes":null,"addendum_for":null}
```

`kind`: `fact` · `decision` · `howto` · `warning` · `structure`.
A IA dona da entrada corrige com `supersedes`; outra IA usa `addendum_for` (a original
continua no histórico e a visão marca "adendo de <agente>").

**Por mod** — `state/mods/<mod>/features.jsonl`:

```json
{"id":"F-2","agent":"codex","ts":1797984000,"kind":"feature","name":"Minimap","summary":"…","detail":"…","refs":["scripts/minimap.lua"],"tags":["interface"],"supersedes":null}
```

`kind`: `feature` · `change` · `fix` · `bug` · `note`.

`MEMORY.md` e `MODFEATURES.md` de cada mod são **gerados** a partir desses arquivos.
`state/shared/MODFEATURES-ALL.md` e `state/shared/DUPLICATES.md` consolidam todos os mods.

**Por IA** — `state/agents/<id>/`: `agent.json` (ferramenta, primeira vez vista, último
evento visto), `memory.jsonl`, `journal.jsonl` (o que fez) e `MEMORY.md` (gerado).

## 7. Adendos entre IAs — `state/shared/addenda.jsonl`

```json
{"seq":3,"ts":1797984000,"from":"claude-code","to":"codex","ref":{"file":"state/mods/workshop-1/MEMORY.md","entry":"M-4"},"text":"Mudei X porque …; detalhes em docs/X.md#secao","ack":false}
```

O destinatário vê os adendos pendentes em `ww status` e confirma com `ww agent ack`.

## 8. `state/shared/index.json` — índice para quem não lista pastas

```json
{"updated":1797984000,"game_version":"768736","ww":"0.1.0",
 "reports":[{"id":"crash-2026-12-22_21-30","kind":"crash","ts":1797984000,"title":"…","summary":"…","file":"state/reports/crash-2026-12-22_21-30.json"}],
 "perf_sessions":[{"id":"2026-12-22_21-30-05_client","ts":1797984000,"fps_avg":58.2,"file":"state/perf/sessions/2026-12-22_21-30-05_client.json"}],
 "branches":[{"mod":"workshop-1","branch":"minha","state":"current|behind|conflicts|ahead","behind":0}]}
```

Mantido pelo companion; o jogo só lê.

## 9. Sessão de desempenho — `state/perf/sessions/<id>.json`

```json
{"id":"2026-12-22_21-30-05_client","ts":1797984000,"ctx":"client","duration_s":30.1,
 "frame":{"fps_avg":58.2,"fps_1pct_low":31.0,"ms_avg":17.2,"ms_p95":24.5,"ms_max":81.0,"stutters":4,"samples":1800},
 "entities":{"total":4310,"awake":980,"animated":1500,"lights":120,"networked":3900,"near":210,"top":[{"prefab":"evergreen","n":400}]},
 "lua_mem_kb":41200,"lua_mem_delta_kb":120,
 "mods_cpu":[{"mod":"workshop-345692228","ms_per_s":1.4,"calls":900,"spikes":0}],
 "lua_profile":[{"mod":"workshop-345692228","self_pct":3.1,"incl_pct":5.0,"top":[{"src":"../mods/workshop-345692228/scripts/x.lua","pct":2.0}]}],
 "mods":[{"name":"workshop-345692228","kind":"client","enabled":true,"version":"1.0.9"}],
 "world":{"name":"","day":12,"season":"winter","players":1},
 "findings":[{"level":"warn","code":"ENTITIES_AWAKE","text":"980 entidades acordadas (referência: < 1500)"}],
 "game_version":"768736","ww":"0.1.0"}
```

`lua_profile` só existe em medição profunda. `self_pct` = amostras com a função do topo da
pilha em arquivo daquele mod; `incl_pct` = amostras com aquele mod em qualquer uma das
três funções mais externas da pilha.

## 10. Pedidos do jogo — processamento

1. O companion lê `state/game/outbox.jsonl` a partir do cursor `state/game/outbox.cursor`.
2. Para cada linha, aplica o efeito (`task.create` → tarefa; `perf.session` → análise;
   `loadfail` → tarefa de correção + evento) e anexa um evento.
3. Escreve respostas/avisos em `inbox.json` e atualiza o cursor.

Uma IA também pode ler a caixa de saída diretamente (é só texto), mas deve deixar o
cursor para o companion.
