# Tests

```powershell
python tests/lua/run.py          # rules in Lua, on Lua 5.1 and LuaJIT
python tests/game/run.py         # the whole mod against the game's real scripts
node tests/node/companion.mjs    # the game's requests, memory, tasks, several processes
node tests/node/branches.mjs     # versions: merge, conflict, go back, delete
node tests/node/mods.mjs         # analysis, creation, importing, images, Workshop, log
node tests/node/mcp-smoke.mjs    # MCP server over stdio
node tests/node/setup.mjs        # installer, in a fake user folder
node tests/motor/run.mjs         # the mod in the real engine, without a screen
```

The Lua tests need `lupa` (`python -m pip install lupa`, or `--target <folder>` and `WW_LUPA_DIR=<folder>`). The Node ones need nothing besides Node and git. All of them use temporary folders (the engine one too): they do not touch `state/`, your mods or your AI tools.

## The bench (`tests/game`)

It loads the real scripts of your DST, read straight from `scripts.zip`, with `strict.lua` on, and simulates only the C++ engine. It is what catches the kind of error that crashed the first version: the syntax was right and the tests with fake objects passed, but the game went down when the mod was turned on.

`spec_ponta.lua` connects the real companion (Node) to the bench's game: it creates a version, merges an update, answers a request and loads the mods created by an AI. Changed the protocol or the template for new mods? Run this one first: `python tests/game/run.py ponta`.

`spec_sessao.lua` drops the Klei account session in the middle of a game and hangs the change of world on a black screen (`ENGINE.account` is the fake account, which ignores a login while connected, like the real one).

`spec_reconectar.lua` reconnects from someone else's server, from the caves and in the player's own world, with a password, a refusal and a wrong password. The network is fake there: it was proven in the game.

`spec_mundos.lua` changes worlds and servers in every direction and checks what is asked of the engine, in what order, and that no password is written anywhere.

`spec_cliques.lua` clicks on everything, on every page and window, in the menu and in a world, and checks in the compiled code that every name used exists. A new page goes in by itself; it only needs data on screen for the rows to show up.

`spec_oficina.lua` builds the copy that goes to Steam, with only the files `oficina/publicar.py` sends, and goes through it in every language. `spec_oficina_duas.lua` turns both copies on.

`python tests/game/run.py --render <folder>` draws each screen as a PNG with the game's textures, to see the layout without opening the game. It needs Pillow (`WW_PIL_DIR`).

A mod created here can also be tested on it: put `tests/spec_*.lua` in its folder and run `python tests/game/run.py --mod <folder>`. `mods/weaver_missoes/tests` is an example with a HUD, a mouse and a fake world.

What it does **not** prove: physics, network, sound, real performance, focus with a controller and how Steam behaves (subscribing, downloading).

## The engine (`tests/motor`)

The game comes with a dedicated server without graphics: the same engine, with the same rules. The test opens one, offline and with a temporary configuration, loads the Weaver, runs `probe.lua` inside it and closes it before a world is created. It takes about 10 seconds and 400 MB; it refuses to run with less than 900 MB free.

It is the only proof that something writes, reads or crashes the game. The bench imitates the rules measured here (`tests/game/bootstrap.lua`): if a new version of the game changes one, this test complains, and the two change together. To find out a new rule, write the question in `probe.lua` and run it.

It also writes a file from another program while the engine runs, as the companion does, and checks that the game sees it. To run it from outside the `mods` folder, say where the game and the mod are: `WW_GAME_BIN=<game>/bin64 WW_MOD_NAME=<folder in mods>`.

It does not cover the screen, Steam or the world.

## In the game

The bench does not replace this. After changing the screens or the hooks:

1. Menu > Mods > turn on Workshop Weaver > Apply. If it says "Crashed! Disabled", turn it on again: that is the mark of the previous crash.
2. The Workshop Weaver button shows up in the main menu. Open the nine pages. Without the companion, Workshop, Your versions, Assistants and Settings show the button to GitHub.
3. With the companion open, Workshop page: search for something and open its page on Steam. Mods page: the folder icon opens the mod's folder. Close the companion: the search says so and offers the browser.
4. Enter a world. The Weaver key opens and closes it, and does not react with the chat open.
5. Performance > Measure. It ends by itself and shows the result.
6. Turn a client mod on or off and use Reconnect and apply: on a server, from the caves, and in a world you host with and without caves.
7. My worlds: go to a world with caves, to one without, and between two without. Servers: search, join one, and find it under Visited.
8. With the companion open (it opens with the game; or Start menu > Workshop Weaver), write a request on the Assistants page and see it in `state/shared/BOARD.md`.
9. With the Weaver both from the Workshop and in the `mods` folder, the main menu says so once. `install.ps1` takes the second one out and the tasks are still there.
10. Workshop page > Subscribed only: unsubscribe from a mod, install it again. Close the game: no `node.exe` of ours stays behind.
11. If something fails: `node workspace/ww.mjs log`.
