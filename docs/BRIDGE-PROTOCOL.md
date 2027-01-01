# Files exchanged between the game, the companion and the AIs

How the game, the companion and the AIs exchange information. The `ww_*` tools already do all of this; read it only if you are going to change the Weaver.

## Where each file lives

The game's engine only lets a mod write to one folder. So it depends on who owns the file:

- **Written by the game:** `Documents/Klei/DoNotStarveTogether/<account>/client_save/unsafedata/`, with the path flattened. `game/outbox.jsonl` becomes `weaver.game.outbox.jsonl.txt`.
- **Written by the companion for the game to read** (marked with * below): `state/`, in the companion's folder, and a copy next to the game's files, flattened the same way. The game only looks at the copy. When the player changes Steam accounts, the companion gives everything again in the new folder.
- **Everything else:** `state/`, in the companion's folder. The game does not see it.

The code always uses the name in the table. The translation is done by `U.fs` (`scripts/ww_util.lua`) in the game and `statePath` and `toGame` (`workspace/lib/store.mjs`) in the companion; both have the same lists. The engine's rules are in `ai/MOD-DEVELOPMENT.md`.

The game does not write in one go: one of its files can look empty or cut short for an instant. Whoever reads ignores it and tries again; never treat that as "there is nothing".

General rules: UTF-8 without BOM, LF line breaks, one JSON entry per line in the `.jsonl` files. Whole JSON files are written to a temporary file and renamed. On the Node side, anything that reads, changes and writes goes through `withLock` (`state/shared/.lock`), because several processes write together. `.jsonl` files only grow.

| File | Written by | Content |
| --- | --- | --- |
| `game/outbox.jsonl` | game | requests and events |
| `game/outbox.cursor` | companion | `{boxes: {<box>: seq}}`: how far it has read |
| `game/inbox.json` * | companion | notices for the game's screen |
| `game/seen.json` | game | last notice already shown |
| `game/daemon.json` | companion | the process looking after the game; one with newer code takes its place |
| `catalog.json`, `catalog.bak.json` | game and companion | the player's organization; a copy in case the game crashes while writing |
| `settings.json` | game | what is set on the Settings page |
| `shared/board.json` *, `BOARD.md` | companion | tasks; the `.md` is generated |
| `shared/tasks/<id>.md` | companion | notes of each task |
| `shared/events.jsonl` | companion | chained timeline |
| `shared/addenda.jsonl` | companion | notices between AIs |
| `shared/index.json` * | companion | what the game needs to list |
| `shared/mods-index.json` * | companion | what each mod changes; repeats |
| `shared/branch-view.json` * | companion | changes of the version open in the Changes window |
| `shared/workshop-search.json` * | companion | last search asked for by the Workshop page |
| `shared/workshop-action.json` * | companion | whether the last unsubscription worked |
| `shared/last-snapshot.json` | companion | last mod list seen in the game |
| `mods/<mod>/` | companion | `memory.jsonl`, `features.jsonl`, `structure.json` and the generated `.md` files |
| `agents/<id>/` | companion | each AI's memory and journal |
| `perf/latest.json`, `perf/sessions/<id>.json` | game | measurements |
| `log/crashes.jsonl`, `log/game-errors.log` | game | crashes; the Weaver's own errors |
| `dev/request.json` *, `dev/response.json` | AI; game | Lua to run in the game |
| `repos/<version>/` | companion | history of the versions and `merge/` with the conflicts |
| `trash/`, `backups/` | companion; installer | deleted versions; copies made before installing |

## From the game to the outside: `game/outbox.jsonl`

```json
{"box":"694a1b2c-3f"}
{"seq":12,"ts":1798000000,"ww":"0.2.0","ctx":"client","kind":"task.create","data":{}}
```

The engine does not append to the end of a file, so the game rewrites the whole box on every request. The 1st line gives the box's name. `seq` only grows inside it, also from one session to the next. `ctx` is `frontend` (menu) or `client` (world).

The companion applies whatever has a `seq` greater than the last one it read and answers in `inbox.json`, `"ack":{"box":"694a1b2c-3f","seq":12}`; the game takes out of the box what has been read. Without a companion, the 200 newest requests and only the last mod list are kept.

| `kind` | `data` |
| --- | --- |
| `hello` | `{game_version, menu}` |
| `event` | `{name, data}` |
| `mods.snapshot` | `{game_version, mods: [{name, title, kind, enabled, version, source}], world}` |
| `task.create` | `{title, body, kind, mod}` |
| `perf.session` | `{id, file, summary}` |
| `loadfail` | `{mods: [{name, error}]}` |
| `crash` | `{culprit, message, file, line}`; the trace is in `log/crashes.jsonl` |
| `scan` | `{}` |
| `import` | `{path}` |
| `branch.create` | `{upstream, branch, title}` |
| `branch.merge`, `branch.delete` | `{folder}` |
| `branch.commit` | `{folder, message}` saves a point |
| `branch.restore` | `{folder, id}` goes back to a point |
| `branch.view` | `{folder, req}`; the answer comes out in `shared/branch-view.json` with the same `req`: `mine`, `theirs` (lines; the 1st letter is `#` file, `@` place, `+`, `-`, space or `!` warning) and `log` |
| `workshop.search` | `{req, text, kind, sort, page}`; the answer comes out in `shared/workshop-search.json` with the same `req`: `total`, `page` and `items` (each with `mine`: subscribed or not, `null` if Steam did not say), or `error` |
| `workshop.mine` | `{req}`; same answer, in the same file, with the account's subscriptions |
| `workshop.unsubscribe` | `{req, id}`; the answer comes out in `shared/workshop-action.json` with the same `req`: `done` or `error` |
| `folder.open` | `{mod}` opens the mod's folder in Windows |

The `workshop.*` requests and `folder.open` are only good for 60 s: nobody wants a window opening by itself hours later. Between one round and the next (2 s), the companion looks at the box every 0.25 s, so the answer comes out in about 1 s.

The companion writes down the `seq` before applying: if it crashes halfway, the request is not repeated. If one of the player's requests fails, the answer explains why.

## From the outside to the game: `game/inbox.json`

```json
{"hb":1798000050,"ww":"0.5.0","seq":7,"items":[{"id":7,"ts":1798000045,"kind":"message","agent":"codex","text":"Done: …","task":"T-0003"}]}
```

`ww` is the companion's version: if it falls behind the mod's, the Settings page says so. `hb` is renewed every 15 s; above 90 s, or zero, the game shows the companion as off. `kind`: `message` (AI), `notice` (companion), `task`. With `"mods": true`, the `mods/` folder changed and the game reads it again. With `"mods": "<folder>"`, that mod changed inside: if it is in use, the game offers to reload.

## Organization: `catalog.json`

```json
{"version":1,"rev":3,"updated":1798000000,
 "mods":{"workshop-1":{"fav":true,"tags":["hud"],"groups":["g1"],"order":0,"note":"","hidden":false}},
 "groups":{"g1":{"name":"With friends","order":1}},"tags":{"hud":{"name":"hud"}},
 "profiles":{"light":{"name":"Light","mods":["workshop-1"],"by":"player","updated":1798000000}}}
```

`profiles`: sets of client mods that are on. `by` says who created it (`player` or the AI's id). `_antes` is the set in use before the last swap.

The key is the name of the mod's folder. `rev` grows on every write; read again before writing.

## Tasks: `shared/board.json`

```json
{"version":1,"seq":3,"updated":0,"tasks":{"T-0003":{"id":"T-0003","title":"…","status":"in_progress","kind":"perf",
 "source":"in-game","created_by":"player","owner":"codex","mod":"workshop-1","summary":"…","detail":"…","refs":[],"times":1}}}
```

- `status`: `planned`, `in_progress`, `blocked`, `done`, `cancelled`.
- `kind`: `bug`, `crash`, `perf`, `merge`, `feature`, `newmod`, `conflict`, `other`.
- `times` counts how many times the same error came back.

## Timeline: `shared/events.jsonl`

`hash = sha256(prev + "\n" + entry without the hash field, with the keys in order)`. `ww.mjs verify` recalculates everything and points at where someone changed or deleted a line.

## Memory: `mods/<mod>/memory.jsonl` and `features.jsonl`

```json
{"id":"M-4","agent":"codex","ts":0,"kind":"howto","text":"…","refs":["modmain.lua:120"],"supersedes":null,"addendum_for":null}
{"id":"F-2","agent":"codex","ts":0,"kind":"feature","name":"on-screen minimap","summary":"…","refs":[],"tags":["hud"],"supersedes":null}
```

`supersedes` is only valid for an entry by the same agent; `addendum_for`, for any that exists.

## Indexes the game reads

`shared/index.json`: `{updated, ww, game_version, reports[], perf_sessions[], branches[]}`. Each version:

```json
{"folder":"wwb-ws1-mine","upstream":"workshop-1","branch":"mine","title":"…","state":"ready","base_version":"1.0","new_version":"1.1",
 "upstream_changed":2,"mine_changed":1,"conflicts":[],"files":[]}
```

`state`: `clean`, `ready` (there is an update to merge), `conflict`, `missing` (the folder is gone).

`shared/mods-index.json`: `{updated, mods: {<mod>: {title, hooks: {<category>: [<target>]}}}, duplicates: [{name, mods, reason}]}`. Categories: `files`, `components`, `classes`, `prefabs`, `recipes`, `stategraphs`, `brains`, `rpc`, `keys`. The ones that almost always clash are `files`, `recipes`, `rpc` and `keys`.

## Measurements: `perf/sessions/<id>.json`

`id`, `ts`, `ctx`, `duration_s`, `frame`, `entities`, `budget`, `mods_cpu`, `categories`, `draw`, `server`, `lua_mem_kb`, `lua_mem_growth_kb_per_min`, `lua_profile`, `mods`, `world`, `findings`. What each one means is in `ai/PERFORMANCE-PLAYBOOK.md`.

## Running Lua in the game: `dev/`

`request.json` `{id, ts, agent, note, code}` → `response.json` `{id, ok, result, error, log, ts}`. It only works with `dev_channel` on in Settings. A request more than 60 s old when the player turns the channel on is ignored.
