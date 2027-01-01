# How the Weaver works

Three parts that talk through files. Each one works without the others: without the companion and without AI, the mod still manages mods inside the game (only Workshop search goes to the browser).

The mod comes from the Workshop. The companion lives in a folder of its own, outside the game, and `install.ps1` puts it there (`install.sh` on Linux and macOS).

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
| `ww_worlds` | Goes to another world of the player's, or to a server. |
| `ww_travel` | The loading screen of those trips: the game's own, kept on from the click to the world. |
| `ww_servers` | The game's server search, and the servers already visited. |
| `ww_workshop` | Asks the companion for the Workshop search and reads the answer. |
| `ww_profiler`, `ww_perf`, `ww_drawtest` | Measuring by phase, by mod, by type of object and by drawing. |
| `ww_account` | The Klei account session: whether there is one, and signing in again. Explains when the engine accepts it. |
| `ww_session` | When the change of world hangs on a black screen, signs in again and goes back to the server; if that fails, a window offers a way out. |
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

- **Leave, wait 1.5 s, then join** (`ww_reconnect.connect`, below). Without leaving first, the server still holds the character and refuses. If it refuses anyway, it tries again, up to 5 times.
- **Always through the surface**, which sends the player to where the character is. The caves have an internal password and refuse anyone who calls them directly, even on a server without a password.
- The surface's address can only be seen from there and disappears after a reconnection. So it is kept in `reconnect_address`, by the surface's session (`shardstate:GetMasterSessionId`), which the game also reports in the caves. The password is never saved.
- **A world the player hosts with caves** is two separate programs that stay on while the game is open, so it works the same, through this computer's address.
- **A world the player hosts without caves** is the game itself: it saves and asks for a rollback of 0, which starts again from what was just saved.
- Server Optimizer (`dst-server-turbo`) uses the same file and the same mark, `DST_RECONNECT_HOOKED`, so with both on only one installs the hook that tries again. Writing down the address used in the menu is the Weaver's alone and does not depend on the mark: when it did, players who also had DST Client Turbo could be sent back to the wrong server.

## Changing worlds and servers

The game only opens worlds from the creation screen, in the menu. `ww_worlds` follows the same steps from inside a world. Measured in the game on 2026-12-31:

- Inside a world `ShardSaveGameIndex.slots` is empty, but `TheSim:GetSaveFiles()` tells which worlds exist, and `GetShardIndex` reads each one from disk.
- The creation screen puts what is saved in a table (`cluster_info`) and calls `StartDedicatedServers`. Built here from the same data, the table is the same, field by field.
- Leaving follows the game's `DoRestart`. If the world has caves, its two programs have to save and close before the next world opens. `StopDedicatedServers` freezes the game until they do, 3 to 5 s, so the part the player is in is first asked to close by itself (`c_shutdown`), which leaves about 2.
- A program that is still starting only closes after it finishes. Asking it to close in the middle froze the game for up to 31 s, so cancelling waits for it first.
- **Joining goes straight to `TheNet:StartClient`, from inside the world.** The game's own `MigrateToServer` restarts the scripts, connects, and restarts again. The main menu connects directly, and it works from a world too, once disconnected and if the world is not run by the game itself. 11 s instead of 20. If it is refused, it falls back to the game's way.
- The game's loading screen hides itself in the first frame unless the screen is faded (`LoadingWidget:KeepAlive`). Without it, players saw the old world standing still for a minute and clicked again, and each click started everything over.
- With the accelerated engine and no FPS limit, drawing takes the processor from the two programs: they started in 66 s, and in 46 with 30 frames per second during the wait. The limit goes back before entering.
- **From a world without caves to another world of the player's**, it goes through the menu by itself: it writes down which world, restarts, and opens it as soon as the menu shows up. There the game is the server: once it disconnects there is no character, and the next step of the world breaks. Doing it directly, even with no wait at all, closes the game.
- Times on the author's PC: 12 to 16 s to a server, 30 to 45 s to a world without caves (56 through the menu), 60 to 85 s to one with caves. None of this is promised on screen: it varies too much from one PC to another.
- The server search works from inside a world: 11,770 servers in 2.6 s. Reading the list takes 83 ms, so it is read once per search.
- Joining by address does not download mods. The page asks the game for the server's mods and, if one is missing, sends the player to the game's own list.

## Limits

- Turning mods on or off only applies when reloading: the game does not unload a mod with a world open. The Weaver applies it and offers to restart the menu, reconnect or leave the world.
- The engine does not report the cost of textures. The drawing test estimates it, hiding each type of object for an instant.
- The engine only lets a mod reach Klei's addresses and this computer, and does not open programs or folders. That is why Workshop search and the "Open the folder" button depend on the companion; without it, the page offers the browser and shows where the folder is.
- The search reads the Workshop's public page. If Valve changes the format, the page says so and offers the browser.
- Server mods can only be turned on in the worlds you host.

## The Workshop copy

`oficina/publicar.py` sends only `modinfo.lua`, `modmain.lua`, the icon, `images`, `scripts` and the list of mods AIs may not read. It is the whole mod: what is missing is the companion, which is a program, and a mod cannot install programs.

Until 0.4 there were two Weavers. The companion wrote its answers in `state/`, inside the mod's folder, and the game does not see files that show up later in a mod that came from Steam: it lists them once, when it receives the mod. So the full Weaver had to live in the `mods` folder, and the Workshop one hid half of its pages. Now a copy of everything the game reads goes to `client_save/unsafedata`, which the game reads like any other file (proved in the engine by `tests/motor`), and there is a single mod.

- `ww_companion` tells apart "never installed" (no `inbox.json`: the button to GitHub appears) from "closed" (it says how to open it), and warns when the companion is older than the mod.
- If a copy in the `mods` folder is also on, the Steam one does nothing (`Main.other_copy`) and says once that there are two. That is how whoever develops the Weaver works.
- `spec_oficina.lua` builds and tests exactly what would be sent; `oficina/fontes/imagens.py` redraws the cover and the page's screenshots.

## The companion's folder

`install.ps1` downloads the repository, leaves out what only the game or the tests use, and keeps `state/` and `workspace/bin/` from before. `workspace/setup.mjs` does the rest, in the player's language: finds the game (`state/game.json`, or the Steam libraries), takes the old copy out of the `mods` folder, creates the Start menu shortcut, writes the launch options and connects the AI tools. Nothing is deleted: the old copy goes to `old-copy/`.

**Opening with the game.** A mod cannot start programs, and a program waiting for the game would be one more thing always running. Steam can start one: the game's launch options become `"…\Workshop Weaver.exe" %command%`. That program (`workspace/launcher/Launcher.cs`) opens the companion without a window, starts the game exactly as Steam asked, waits for it and closes the companion by closing its input. If anything of ours fails, the game still opens. It is compiled on the player's PC, with the compiler that comes with Windows, so there is no `.exe` to download.

`lib/steam.mjs` writes that line. Steam keeps its settings in memory and writes the file when it exits, so it has to be closed first; what was already in the launch options stays, a copy goes to `state/backups/`, and the result is read again before replacing the file. When uninstalling, if the line cannot be taken out, the launcher stays behind: without it the game would not open.

**Subscriptions.** The engine has `SubscribeToMod`, but to unsubscribe only "all of them". The same program asks Steam, through the game's own `steam_api64.dll` (`--steam <dll> list` and `unsubscribe <id>`).

`fs.cpSync` is not used: on Windows, Node 22.23 writes to the wrong folder when the path has an accent, as in `C:\\Users\\João`.
