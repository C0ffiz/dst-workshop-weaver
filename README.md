# Workshop Weaver

A mod manager for *Don't Starve Together*, inside the game itself, with an optional bridge for AI assistants to create, fix and optimize mods.

It is a client-only mod: it works on any server and nobody else needs to install it.

## Install

The [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3866393074) copy has only the in-game part, without Workshop search, your own versions of mods and the AIs. To have everything, install it from here; with both copies on, only this one works.

1. Download the repository (Code > Download ZIP) and extract it.
2. Move the folder that has `modinfo.lua` inside to `Steam\steamapps\common\Don't Starve Together\mods\`.
3. In the game: **Mods > Client Mods > Workshop Weaver**, turn it on and click Apply.

Open it with the button in the main menu, from the pause menu or with the `\` key.

To remove it: run `install-uninstall.bat` and choose Remove, if you used the AI setup; then delete the folder.

## What it does

| Page | |
| --- | --- |
| **Mods** | Turns mods on and off and configures them, warning you when one needs another. Opens each mod's folder. Tags, groups (that turn on as a whole), favorites, order and notes. Profiles swap the whole set at once, showing what changes first. |
| **My worlds** | Takes you to another world of yours, even while you are playing. The place you are in is saved first. |
| **Servers** | Searches the game's servers by name and remembers the ones you have joined, to join without going back to the menu. |
| **Workshop** | Searches, installs and updates Steam mods without leaving the game. Search uses the companion; without it, it opens in the browser. |
| **Your versions** | Edits a Workshop mod in a copy of your own and merges the author's updates later, without losing what you changed. Shows the changes line by line and goes back to any saved point. |
| **Performance** | Measures how much of each frame goes to the engine, the game and each mod, and says what is out of the ordinary. |
| **Assistants** | Requests for the AIs, what is in progress and their answers. |
| **Diagnostics** | Which mod crashed the game, with a button to turn off only that one. Mods that clash and mods that repeat each other. |
| **Settings** | Key, notices, automatic updates, language, permissions and, if you want, hiding the game's own "Mods" button (off by default). |

The Weaver also renews the Klei account session when it expires in the middle of a game. Without that, going to the caves ends in a black screen; if it happens anyway, a window offers to go back to the menu.

Client and server mods are shown apart. Server mods are turned on per world, in the worlds you host. Changes apply when the menu or the world reloads: the game does not swap mods with a world open. **Reconnect and apply** does that without the menu:

- On someone else's server, or in a world you host with caves: you leave and come back to the same place, in 10 to 20 seconds. It works from the caves too. If there is a password, the game's own window asks for it again; the Weaver does not save it.
- In a world you host without caves: the world is saved and starts again from that point.

## Companion and AIs (optional)

The game does not let a mod reach Steam or open folders. Workshop search, the button that opens a mod's folder, versions, importing, mod analysis and the AIs use a small program that runs outside the game. It needs [Node.js](https://nodejs.org) 18 or newer (tested on 22) and, for versions, [git](https://git-scm.com).

Double-click `install-uninstall.bat`:

- **Open the companion now** leaves a window looking after the game's requests, and asks whether it should open together with Windows.
- **Install** registers the Weaver in the AI tools you have (Claude Code, Codex, Cursor, Gemini CLI and others).
- **Remove** undoes only what the installation did.

Then just ask, in the game or in the tool: "the game crashed, fix it", "make a mod that shows the moon phase", "what is slowing me down?". Each AI reads what the others already found out and does not repeat work. Full list in [docs/AI-SETUP.md](docs/AI-SETUP.md).

Your data stays on your computer, in two places: `state/`, in the mod's folder, and `Documents/Klei/DoNotStarveTogether/<your account>/client_save/unsafedata/` (`weaver.*` files), where the game keeps your organization, profiles, settings and measurements. Deleting the mod's folder does not delete the second one.

## For developers

- [How it works](docs/ARCHITECTURE.md)
- [Files exchanged between the game, the companion and the AIs](docs/BRIDGE-PROTOCOL.md)
- [Tests](docs/TESTING.md), which run the mod against the game's real scripts without opening it
- [Status and next steps](docs/ROADMAP.md)

The code, its comments and the texts it translates from are in Portuguese; the documentation is in English.
