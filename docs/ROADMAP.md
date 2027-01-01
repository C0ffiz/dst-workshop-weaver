# Project status

Updated on 2027-01-01, version 0.6.3. Whoever continues should update this file.

## Done and tested outside the game

- Managing mods: turning on and off, configuring, dependencies, tags, groups (turned on and off as a whole), profiles that can go back to the previous one, favorites, order, search; client and server apart.
- Workshop: search, install, update, update automatically (optional), also the mods the game's own query leaves out (seen in the game on 2027-01-01, with a real new version arriving).
- Edited versions of mods with merging of updates, line-by-line changes and points to go back to, all from the screen.
- Interface in the game's 11 languages, following the game's; English for the others.
- Arrows and controller reach everything the mouse reaches.
- Performance: by phase, by mod, by type of object, drawing test, comparison.
- Crashes: record, likely culprit, turning off only that one; conflicts and repeated mods.
- AI: 38 tools over MCP or terminal, tasks, shared memory, notices on the game's screen, running Lua when the player allows it.
- Creating, importing and checking mods; PNG to `.tex`.
- An installer that undoes only what it did.
- Reconnect and apply: changing mods in the middle of a game. Proven in the game on 2026-12-30, on a test server with a password and on a real server, on the surface and in the caves.
- My worlds and Servers: changing worlds and servers without the menu's screens. Proven in the game on 2026-12-31 between worlds with and without caves, online and offline, and a test server.
- Coming back by itself when the change of world fails because the Klei session dropped. Proven in the game on 2027-01-01 with a session ended for real, in a local world with the change held halfway; not yet seen on an internet server.
- Steam Workshop: item 3866393074, with a page in 12 languages (`oficina/`). Since 0.5.0 it is the only Weaver, whole; the companion is installed apart, with one command (`install.ps1`), and the pages that need it lead there.

## Not tested yet

- The companion on Linux and macOS: finding the game and opening folders. `install.sh` was only tested with `sh` on Windows.
- `install.ps1` on a PC without Node.js, all the way: the download and its check were only tried separately.

## Still to be checked in the real game

Already seen on the client (2026-12-23): it loads with 46 other mods, the Mods screen opens, it measures inside a world and saves. Writing, reading and measuring are also proven in the engine (`tests/motor`). Still to be looked at, with the list in `docs/TESTING.md`:

- each page, by someone;
- navigation with a real controller;
- subscribing and downloading through Steam;
- the game recognizing a newly created version without reopening;
- the cost of measuring in a large world;
- the time per mod when one wraps another;
- Reconnect and apply while on a boat;
- Servers: one whose mods are all installed, and one full. The author joined a real server with a password, and a test one was joined with a wrong password first;
- My worlds: with friends in the world you leave.

## Ecosystem

The mods made with the Weaver talk to each other: `docs/ECOSYSTEM.md` has the door, the services and the next steps. The first one is `mods/weaver_missoes` (outside this repository), in place of DST Memorandum.

## Ideas for later

- Showing in the game the change notes the author writes on the Workshop.
