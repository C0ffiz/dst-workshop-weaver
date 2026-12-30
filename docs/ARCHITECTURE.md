# How the Weaver works

Three parts that talk through files. Each one works without the others: without the companion and without AI, the mod still manages mods inside the game (only Workshop search goes to the browser).

```
 GAME (Lua)                      COMPANION (Node)                  AIs
 modmain.lua + scripts/ww_*      workspace/ww.mjs serve            Claude Code, Codex,
 screens, turning on/off,  ◄──►  versions in git, mod        ◄──►  Cursor, Gemini…
 Workshop, measuring       state/ analysis, log, importing   MCP
```

The companion is the same code in two possible processes: the `ww.mjs serve` window or the MCP server an AI opens. Only one at a time looks after the game's requests (`state/game/daemon.json`); if it closes, another takes over.

## Inside the game

| File | Role |
| --- | --- |
| `modmain.lua` | Only hands the folder and the functions of the mod environment to `ww_main`, inside a `pcall`. If the Weaver fails, the game opens without it. |
| `ww_main` | Connects everything to the game: menu, HUD, key, clock, updates. |
| `ww_g` | The only place that reads the game's globals, with `rawget`. Reading an undeclared global crashes the game. |
| `ww_env`, `ww_game` | Talk to `KnownModIndex`, `ShardSaveGameIndex` and `TheSim`. |
| `ww_actions` | Rules for turning on, turning off, configuring, installing and updating, with dependencies. |
| `ww_reconnect` | Leaves the server and comes back with the mods changed, or restarts the player's own world. |
| `ww_workshop` | Asks the companion for the Workshop search and reads the answer. |
| `ww_profiler`, `ww_perf`, `ww_drawtest` | Measuring by phase, by mod, by type of object and by drawing. |
| `ww_session` | Renews the Klei account session when it drops and offers a way out when the change of world hangs on a black screen. |
| `ww_crash` | Saves the crash, points at the mod and offers to turn off only that one. |
| `ww_dev` | Channel for an AI to run Lua in the game. Off; only the player turns it on. |
| `ww_bridge`, `ww_store`, `ww_settings`, `ww_mods`, `ww_util` | Files, organization, settings and rules, without depending on the engine. |
| `ww_ui`, `ww_screen`, `ww_hud`, `ww_icons`, `ww_pages/*` | Screens, made with the game's own pieces. |

Decisions that are not obvious:

- **Client only** (`client_only_mod`): it joins any server without asking anything of anyone.
- **`priority = -2000`**: it loads last, so that measuring wraps what the other mods installed.
- **Measuring only starts when the player asks.** The hooks go in at the start and come out at the end; the rest of the time, the cost is one widget on the HUD.
- **Nothing blocks the frame**: Workshop search is asynchronous, and long lists scroll with only a few real rows.
- **The engine only lets a mod write to `client_save/unsafedata`.** What the game writes lives there and what comes from outside lives in `state/`; `docs/BRIDGE-PROTOCOL.md` explains it. Version 0.1 wrote to `state/` and nothing was saved, without any error.
- **Languages:** every text on screen goes through `tr("text in Portuguese")` (`ww_lang.lua` in the game, `lib/lang.mjs` in the companion). Translations are in `scripts/ww_lang/<code>.lua`; without a translation, English is used. New text? `node workspace/ww.mjs lang` says what is missing, and `lang <code>` creates or tidies up a language. `python tests/game/run.py idioma --lang de` checks that everything fits.
- **Navigation without a mouse** comes from the position on screen (`ww_nav.lua`): a new page is navigable from the start.

## Companion

| File in `workspace/lib/` | Role |
| --- | --- |
| `store.mjs` | Everything that reads and writes `state/`, with a lock between processes and writing by swapping files. |
| `bridge.mjs` | Reads the game's requests, answers, watches for updates. |
| `branches.mjs` | Edited versions of mods. |
| `scan.mjs` | What each mod changes, conflicts and repeats. |
| `scaffold.mjs`, `zip.mjs` | Create, import and check mods. |
| `workshop.mjs`, `gamelog.mjs`, `ktex.mjs` | Workshop search, log errors, game images. |
| `tools.mjs` | The AIs' tools, used by the MCP and the CLI. |
| `adapters.mjs` | Where each AI tool looks for its files. |

### Versions of a mod

Editing a Workshop mod's folder is no use: Steam overwrites it. A version is a copy in `mods/wwb-<origin>-<name>`, which to the game is another mod. The history is in `state/repos/`, in git, with two lines: `upstream` (the original) and `ww` (the player's). There is no `.git` inside the mod's folder.

1. The companion notices that the original changed and waits for Steam to finish writing.
2. The player sees "update to merge" on the Your versions page. Nothing changes without being asked.
3. The merge is done file by file, from the common ancestor.
4. Without conflicts, the folder gets the result. With conflicts, **the folder does not change** and the mod is still playable; the files to decide on go to `state/repos/<version>/merge/` and become a task for the AI.
5. Every step is a point to go back to.

## Reconnecting

Every time the game's scripts restart, it reads the mod list and their settings from disk again. That is what happens on a change of world, and `ww_reconnect` causes it on purpose. Measured in the game on 2026-12-30:

- **Leave, wait 1.5 s, then join** with `StartNextInstance` and `RESET_ACTION.JOIN_SERVER`. Without leaving first, the server still holds the character and refuses. If it refuses anyway, it tries again, up to 5 times.
- **Always through the surface**, which sends the player to where the character is. The caves have an internal password and refuse anyone who calls them directly, even on a server without a password.
- The surface's address can only be seen from there and disappears after a reconnection. So it is kept in `reconnect_address`, by the surface's session (`shardstate:GetMasterSessionId`), which the game also reports in the caves. The password is never saved.
- **A world the player hosts with caves** is two separate programs that stay on while the game is open, so it works the same, through this computer's address.
- **A world the player hosts without caves** is the game itself: it saves and asks for a rollback of 0, which starts again from what was just saved.
- Server Optimizer (`dst-server-turbo`) uses the same file and the same mark, `DST_RECONNECT_HOOKED`, so with both on only one installs the hooks.

## Limits

- Turning mods on or off only applies when reloading: the game does not unload a mod with a world open. The Weaver applies it and offers to restart the menu, reconnect or leave the world.
- The engine does not report the cost of textures. The drawing test estimates it, hiding each type of object for an instant.
- The engine only lets a mod reach Klei's addresses and this computer, and does not open programs or folders. That is why Workshop search and the "Open the folder" button depend on the companion; without it, the page offers the browser and shows where the folder is.
- The search reads the Workshop's public page. If Valve changes the format, the page says so and offers the browser.
- Server mods can only be turned on in the worlds you host.

## The Workshop copy

`oficina/publicar.py` sends only `modinfo.lua`, `modmain.lua`, the icon, `images` and `scripts`. The companion stays out because it would not work: the game lists the files of a Steam mod when it receives it and does not see the ones that show up later in `state/`. `app.steam` (folder `workshop-…`) hides the pages and buttons that depend on it. If the copy in the `mods` folder is also on, the Steam one does nothing (`Main.other_copy`). `spec_oficina.lua` builds and tests exactly what would be sent; `oficina/fontes/imagens.py` redraws the cover and the page's screenshots.
