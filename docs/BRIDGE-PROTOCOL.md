# Arquivos trocados entre o jogo, o companheiro e as IAs

Como o jogo, o companheiro e as IAs trocam informação. As ferramentas `ww_*` já fazem tudo isto; leia só se for mudar o Weaver.

## Onde cada arquivo mora

O motor do jogo só deixa um mod gravar numa pasta. Então vale de quem é o arquivo:

- **Quem grava é o jogo:** `Documentos/Klei/DoNotStarveTogether/<conta>/client_save/unsafedata/`, com o caminho achatado. `game/outbox.jsonl` vira `weaver.game.outbox.jsonl.txt`.
- **O resto:** `state/`, na pasta do mod. O jogo lê daqui, mas não grava.

Em código usa-se sempre o nome da tabela. Quem traduz é `U.fs` (`scripts/ww_util.lua`) no jogo e `statePath` (`workspace/lib/store.mjs`) no companheiro; as duas têm a mesma lista. As regras do motor estão em `ai/MOD-DEVELOPMENT.md`.

O jogo não grava de uma vez só: um arquivo dele pode aparecer vazio ou cortado por um instante. Quem lê ignora e tenta de novo; nunca trate isso como "não há nada".

Regras gerais: UTF-8 sem BOM, quebra LF, uma entrada JSON por linha nos `.jsonl`. JSON inteiro é gravado num temporário e renomeado. Quem lê, muda e grava do lado do Node passa por `withLock` (`state/shared/.lock`), porque vários processos escrevem juntos. `.jsonl` só cresce.

| Arquivo | Quem grava | Conteúdo |
| --- | --- | --- |
| `game/outbox.jsonl` | jogo | pedidos e acontecimentos |
| `game/outbox.cursor` | companheiro | `{boxes: {<caixa>: seq}}`: até onde já leu |
| `game/inbox.json` | companheiro | avisos para a tela do jogo |
| `game/seen.json` | jogo | último aviso já mostrado |
| `game/daemon.json` | companheiro | processo que está cuidando do jogo; um com código mais novo toma o lugar |
| `catalog.json`, `catalog.bak.json` | jogo e companheiro | organização feita pelo jogador; cópia para o caso de o jogo cair gravando |
| `settings.json` | jogo | ajustes da página Ajustes |
| `shared/board.json`, `BOARD.md` | companheiro | tarefas; o `.md` é gerado |
| `shared/tasks/<id>.md` | companheiro | notas de cada tarefa |
| `shared/events.jsonl` | companheiro | linha do tempo encadeada |
| `shared/addenda.jsonl` | companheiro | avisos entre IAs |
| `shared/index.json` | companheiro | o que o jogo precisa listar |
| `shared/mods-index.json` | companheiro | o que cada mod altera; repetidos |
| `shared/branch-view.json` | companheiro | mudanças da versão aberta na janela Mudanças |
| `shared/workshop-search.json` | companheiro | última busca pedida pela página Workshop |
| `shared/last-snapshot.json` | companheiro | última lista de mods vista no jogo |
| `mods/<mod>/` | companheiro | `memory.jsonl`, `features.jsonl`, `structure.json` e os `.md` gerados |
| `agents/<id>/` | companheiro | memória e diário de cada IA |
| `perf/latest.json`, `perf/sessions/<id>.json` | jogo | medições |
| `log/crashes.jsonl`, `log/game-errors.log` | jogo | quedas; erros do próprio Weaver |
| `dev/request.json`, `dev/response.json` | IA; jogo | Lua para rodar no jogo |
| `repos/<versão>/` | companheiro | histórico das versões e `merge/` com as disputas |
| `trash/`, `backups/` | companheiro; instalador | versões apagadas; cópias antes de instalar |

## Do jogo para fora: `game/outbox.jsonl`

```json
{"box":"694a1b2c-3f"}
{"seq":12,"ts":1798000000,"ww":"0.2.0","ctx":"client","kind":"task.create","data":{}}
```

O motor não acrescenta ao fim de um arquivo, então o jogo regrava a caixa inteira a cada pedido. A 1ª linha dá o nome da caixa. `seq` só cresce dentro dela, também entre uma sessão e outra. `ctx` é `frontend` (menu) ou `client` (mundo).

O companheiro aplica o que tem `seq` maior que o último lido e responde em `inbox.json`, `"ack":{"box":"694a1b2c-3f","seq":12}`; o jogo tira da caixa o que já foi lido. Sem companheiro, ficam os 200 pedidos mais novos e só a última lista de mods.

| `kind` | `data` |
| --- | --- |
| `hello` | `{game_version, menu}` |
| `event` | `{name, data}` |
| `mods.snapshot` | `{game_version, mods: [{name, title, kind, enabled, version, source}], world}` |
| `task.create` | `{title, body, kind, mod}` |
| `perf.session` | `{id, file, summary}` |
| `loadfail` | `{mods: [{name, error}]}` |
| `crash` | `{culprit, message, file, line}`; o rastro está em `log/crashes.jsonl` |
| `scan` | `{}` |
| `import` | `{path}` |
| `branch.create` | `{upstream, branch, title}` |
| `branch.merge`, `branch.delete` | `{folder}` |
| `branch.commit` | `{folder, message}` guarda um ponto |
| `branch.restore` | `{folder, id}` volta a um ponto |
| `branch.view` | `{folder, req}`; a resposta sai em `shared/branch-view.json` com o mesmo `req`: `mine`, `theirs` (linhas; a 1ª letra é `#` arquivo, `@` lugar, `+`, `-`, espaço ou `!` aviso) e `log` |
| `workshop.search` | `{req, text, kind, sort, page}`; a resposta sai em `shared/workshop-search.json` com o mesmo `req`: `total`, `page` e `items`, ou `error` |
| `folder.open` | `{mod}` abre a pasta do mod no Windows |

`workshop.search` e `folder.open` só valem por 60 s: ninguém quer uma janela abrindo sozinha horas depois. Entre uma volta e outra (2 s), o companheiro olha a caixa a cada 0,25 s, então a resposta sai em cerca de 1 s.

O companheiro anota o `seq` antes de aplicar: se ele cair no meio, o pedido não se repete. Se um pedido do jogador falha, a resposta explica o motivo.

## De fora para o jogo: `game/inbox.json`

```json
{"hb":1798000050,"seq":7,"items":[{"id":7,"ts":1798000045,"kind":"message","agent":"codex","text":"Pronto: …","task":"T-0003"}]}
```

`hb` é renovado a cada 15 s; acima de 90 s, ou zero, o jogo mostra o companheiro como desligado. `kind`: `message` (IA), `notice` (companheiro), `task`. Com `"mods": true`, a pasta `mods/` mudou e o jogo a relê. Com `"mods": "<pasta>"`, foi aquele mod que mudou por dentro: se estiver em uso, o jogo oferece recarregar.

## Organização: `catalog.json`

```json
{"version":1,"rev":3,"updated":1798000000,
 "mods":{"workshop-1":{"fav":true,"tags":["hud"],"groups":["g1"],"order":0,"note":"","hidden":false}},
 "groups":{"g1":{"name":"Com amigos","order":1}},"tags":{"hud":{"name":"hud"}},
 "profiles":{"leve":{"name":"Leve","mods":["workshop-1"],"by":"player","updated":1798000000}}}
```

`profiles`: conjuntos de mods de cliente ligados. `by` diz quem criou (`player` ou o id da IA). `_antes` é o conjunto em uso antes da última troca.

A chave é o nome da pasta do mod. `rev` cresce a cada gravação; releia antes de gravar.

## Tarefas: `shared/board.json`

```json
{"version":1,"seq":3,"updated":0,"tasks":{"T-0003":{"id":"T-0003","title":"…","status":"in_progress","kind":"perf",
 "source":"in-game","created_by":"player","owner":"codex","mod":"workshop-1","summary":"…","detail":"…","refs":[],"times":1}}}
```

- `status`: `planned`, `in_progress`, `blocked`, `done`, `cancelled`.
- `kind`: `bug`, `crash`, `perf`, `merge`, `feature`, `newmod`, `conflict`, `other`.
- `times` conta quantas vezes o mesmo erro voltou.

## Linha do tempo: `shared/events.jsonl`

`hash = sha256(prev + "\n" + entrada sem o campo hash, com as chaves em ordem)`. `ww.mjs verify` recalcula tudo e aponta onde alguém alterou ou apagou uma linha.

## Memória: `mods/<mod>/memory.jsonl` e `features.jsonl`

```json
{"id":"M-4","agent":"codex","ts":0,"kind":"howto","text":"…","refs":["modmain.lua:120"],"supersedes":null,"addendum_for":null}
{"id":"F-2","agent":"codex","ts":0,"kind":"feature","name":"minimapa na tela","summary":"…","refs":[],"tags":["hud"],"supersedes":null}
```

`supersedes` só vale para entrada do mesmo agente; `addendum_for`, para qualquer uma que exista.

## Índices que o jogo lê

`shared/index.json`: `{updated, ww, game_version, reports[], perf_sessions[], branches[]}`. Cada versão:

```json
{"folder":"wwb-ws1-minha","upstream":"workshop-1","branch":"minha","title":"…","state":"ready","base_version":"1.0","new_version":"1.1",
 "upstream_changed":2,"mine_changed":1,"conflicts":[],"files":[]}
```

`state`: `clean`, `ready` (há atualização para unir), `conflict`, `missing` (a pasta sumiu).

`shared/mods-index.json`: `{updated, mods: {<mod>: {title, hooks: {<categoria>: [<alvo>]}}}, duplicates: [{name, mods, reason}]}`. Categorias: `files`, `components`, `classes`, `prefabs`, `recipes`, `stategraphs`, `brains`, `rpc`, `keys`. As que quase sempre dão conflito são `files`, `recipes`, `rpc` e `keys`.

## Medição: `perf/sessions/<id>.json`

`id`, `ts`, `ctx`, `duration_s`, `frame`, `entities`, `budget`, `mods_cpu`, `categories`, `draw`, `server`, `lua_mem_kb`, `lua_mem_growth_kb_per_min`, `lua_profile`, `mods`, `world`, `findings`. O significado de cada um está em `ai/PERFORMANCE-PLAYBOOK.md`.

## Rodar Lua no jogo: `dev/`

`request.json` `{id, ts, agent, note, code}` → `response.json` `{id, ok, result, error, log, ts}`. Só funciona com `dev_channel` ligado em Ajustes. Pedido com mais de 60 s quando o jogador liga o canal é ignorado.
