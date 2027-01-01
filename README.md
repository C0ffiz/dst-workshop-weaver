# Workshop Weaver

A mod manager for *Don't Starve Together*, inside the game itself, with an optional bridge for AI assistants to create, fix and optimize mods.

It is a client-only mod: it works on any server and nobody else needs to install it.

## Install

Two separate parts. One does not bring the other, and the mod works without the companion.

### The mod

[Subscribe on the Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3866393074) and turn it on in the game, in **Mods > Client Mods**.

### Companion

Optional. A small program that runs outside the game, for what a mod cannot do: Workshop search inside the game, opening a mod's folder, your own versions of mods, mod analysis and the AIs. On Windows, run this in PowerShell:

```powershell
iwr -useb https://raw.githubusercontent.com/C0ffiz/dst-workshop-weaver/main/install.ps1 | iex
```

It goes to `%LOCALAPPDATA%\Workshop Weaver`, with its own copy of [Node.js](https://nodejs.org) if you have none, and asks before doing anything else: opening with Windows, connecting your AI tools. Later, open it with **Workshop Weaver** in the Start menu. To update or uninstall it, run the same command again.

If you still have the Weaver in the game's `mods` folder, from before version 0.5, the command offers to take it out. Your tasks, notes and versions come along.

On Linux and macOS, with Node.js 18 or newer:

```sh
d=~/.local/share/workshop-weaver; mkdir -p $d && curl -fsSL https://github.com/C0ffiz/dst-workshop-weaver/archive/refs/heads/main.tar.gz | tar -xz --strip-components=1 -C $d && node $d/workspace/setup.mjs first
```

## Use

Open it with the button in the main menu, from the pause menu or with the `\` key.

## What it does

| Page | |
| --- | --- |
| **Mods** | Turns mods on and off and configures them, warning you when one needs another. Opens each mod's folder. Tags, groups (that turn on as a whole), favorites, order and notes. Profiles swap the whole set at once, showing what changes first. |
| **My worlds** | Takes you to another world of yours, even while you are playing. The place you are in is saved first. |
| **Servers** | Searches the game's servers by name and remembers the ones you have joined, to join without going back to the menu. |
| **Workshop** | Searches, installs and updates Steam mods without leaving the game. Search uses the companion; without it, the page offers the browser. |
| **Your versions** | Edits a Workshop mod in a copy of your own and merges the author's updates later, without losing what you changed. Shows the changes line by line and goes back to any saved point. |
| **Performance** | Measures how much of each frame goes to the engine, the game and each mod, and says what is out of the ordinary. |
| **Assistants** | Requests for the AIs, what is in progress and their answers. |
| **Diagnostics** | Which mod crashed the game, with a button to turn off only that one. Mods that clash and mods that repeat each other. |
| **Settings** | Key, notices, automatic updates, language, permissions and, if you want, hiding the game's own "Mods" button (off by default). |

The Weaver also renews the Klei account session when it expires in the middle of a game. Without that, going to the caves ends in a black screen; if it happens anyway, a window offers to go back to the menu.

Client and server mods are shown apart. Server mods are turned on per world, in the worlds you host. Changes apply when the menu or the world reloads: the game does not swap mods with a world open. **Reconnect and apply** does that without the menu:

- On someone else's server, or in a world you host with caves: you leave and come back to the same place, in 10 to 20 seconds. It works from the caves too. If there is a password, the game's own window asks for it again; the Weaver does not save it.
- In a world you host without caves: the world is saved and starts again from that point.

## AIs (optional)

With the companion installed, the AI tools you have (Claude Code, Codex, Cursor, Gemini CLI and others) can look after your mods. The installer offers to connect them; you can also do or undo it later with `install-uninstall.bat`, in the companion's folder.

Then just ask, in the game or in the tool: "the game crashed, fix it", "make a mod that shows the moon phase", "what is slowing me down?". Each AI reads what the others already found out and does not repeat work. Full list in [docs/AI-SETUP.md](docs/AI-SETUP.md). Your own versions of mods also need [git](https://git-scm.com).

Your data stays on your computer, in two places: `state/`, in the companion's folder, and `Documents/Klei/DoNotStarveTogether/<your account>/client_save/unsafedata/` (`weaver.*` files), where the game keeps your organization, profiles, settings and measurements. Uninstalling deletes neither.

## For developers

- [How it works](docs/ARCHITECTURE.md)
- [Files exchanged between the game, the companion and the AIs](docs/BRIDGE-PROTOCOL.md)
- [Tests](docs/TESTING.md), which run the mod against the game's real scripts without opening it
- [Status and next steps](docs/ROADMAP.md)

The code, its comments and the texts it translates from are in Portuguese; the documentation is in English.
