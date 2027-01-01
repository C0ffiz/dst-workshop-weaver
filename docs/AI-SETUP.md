# Connecting an AI tool

The companion's folder is `%LOCALAPPDATA%\Workshop Weaver`, where `install.ps1` puts it. If the tool opens it as a project, it is already connected: the rules and the `dst_mod_bridge` MCP server are in the files it looks for. The first time, most of them ask you to trust the folder or approve the server.

To use the Weaver from **any** folder, say yes when the installer offers to register it, or run `install-uninstall.bat` and choose Install. It registers the server in the tools it finds in your user account and knows how to undo it. It needs [Node.js](https://nodejs.org) 18 or newer.

## What each tool reads here

Checked against each one's documentation on 2026-12-23.

| Tool | Rules | MCP | Scripts (skills) |
| --- | --- | --- | --- |
| Claude Code | `CLAUDE.md` → `AGENTS.md` | `.mcp.json` | `.claude/skills/` |
| Codex | `AGENTS.md` | `.codex/config.toml` (after trusting the project) | `.agents/skills/` |
| Cursor | `AGENTS.md` | `.cursor/mcp.json` | `.agents/skills/` |
| GitHub Copilot (VS Code and CLI) | `AGENTS.md` | `.mcp.json` | |
| Gemini CLI | `GEMINI.md` → `AGENTS.md` | `.gemini/settings.json` | `.agents/skills/` |
| Antigravity | `AGENTS.md` | `.agents/mcp_config.json` | |
| Qwen Code | `QWEN.md` → `AGENTS.md` | `.mcp.json` | |
| OpenCode | `AGENTS.md` | `opencode.json` | `.agents/skills/` |
| Windsurf (now Devin) | `AGENTS.md` | `.devin/mcp_config.json` | `.agents/skills/` |
| Warp | `AGENTS.md` | `.warp/.mcp.json` | `.agents/skills/` |
| Zed | `AGENTS.md` | `.zed/settings.json` ¹ | |
| Kilo Code | `AGENTS.md` | `.kilo/kilo.jsonc` | |
| Roo Code | `AGENTS.md` ¹ | `.roo/mcp.json` | |
| Kiro (successor of Amazon Q CLI) | `AGENTS.md` | `.kiro/settings/mcp.json` | |
| Junie | `AGENTS.md` | `.junie/mcp/mcp.json` | |
| Factory Droid | `AGENTS.md` | `.factory/mcp.json` | |
| Continue | paste the text below | `.continue/mcpServers/` | |
| Cline | `AGENTS.md` | global only | |
| Amp | `AGENTS.md` | only in its own settings | `.agents/skills/` |
| Augment | `AGENTS.md` | global only | |
| Aider | `.aider.conf.yml` → `AGENTS.md` | none | |
| Jules, Devin in the cloud | `AGENTS.md` | none | |

¹ I found no confirmation in the current documentation; it comes from community tables.

Without MCP, all of them do the same from the terminal: `node workspace/ww.mjs tools` lists the tools and `node workspace/ww.mjs call <tool> '<json>'` calls one.

**Only Claude Code** also has the `revisor-de-mod` subagent, the `/conhecer-mods` workflow and the "Para quem joga" response style (`/config`, Output style).

There is no `.claude/settings.json`: it would give Claude permissions, and that is up to whoever uses it. To avoid approving each call, answer "don't ask again" when it asks, or create the file with `{"permissions": {"allow": ["mcp__dst_mod_bridge"], "ask": ["mcp__dst_mod_bridge__ww_game_exec"]}}`.

## Changing the instructions

Edit `AGENTS.md`, `ai/*.md` or `ai/prompts/*.md` and run `node workspace/ww.mjs agents`. The MCP files, the skills, `GEMINI.md` and `QWEN.md` come from there; the table is in `workspace/lib/adapters.mjs`. A test warns when something was left behind.

## Registering by hand

Server `dst_mod_bridge`, command `node`, argument with the full path of `workspace/mcp-server.mjs`. In the most common format:

```json
{ "mcpServers": { "dst_mod_bridge": { "command": "node", "args": ["C:/…/mods/dst-workshop-weaver/workspace/mcp-server.mjs"] } } }
```

## AIs that only chat on their website

Bolt, v0, Lovable, Replit, ChatGPT, DeepSeek and the like cannot reach your computer. They are good for writing or explaining code: paste the text below, the request and the mod's files, and bring the answer back.

> You are going to help me with a Don't Starve Together mod (Lua 5.1).
> Rules: in `modmain.lua` the game's names come through `GLOBAL`; in files loaded with `require`, `GLOBAL` does not exist and reading an undeclared variable crashes the game. When wrapping a game function, call the original and return everything it returns. Prefer `AddPrefabPostInit`, `AddComponentPostInit` and `AddClassPostConstruct` to copying game files. A client mod does not use server components, only `inst.replica`.
> Show each file in full, say what changed and what I should test in the game.
