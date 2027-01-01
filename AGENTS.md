# Workshop Weaver

A *Don't Starve Together* mod that manages other mods, and the bridge between the game and you. Here you create, fix and optimize the player's mods, or work on the Weaver itself. Talk to the player in their own language, without jargon.

## Start here

1. `ww_status` (MCP server `dst_mod_bridge`): what the player asked for, what failed and what other AIs already did.
   Without MCP, the same from the terminal: `node workspace/ww.mjs call ww_status` and `node workspace/ww.mjs tools`.
   `mods_folder` in the answer is where the game keeps its mods: every `mods/…` below is in there, not in this folder.
2. Before opening a mod's code: `ww_memory_list` and `ww_mod_structure`. They are cheap and avoid redoing work.
3. There is a ready script for the common tasks in `ai/prompts/`: fix a crash (`consertar-queda`), merge an update (`unir-atualizacao`), improve performance (`melhorar-desempenho`), create a mod (`criar-mod`), get to know a mod (`conhecer-mod`).

## Rules that protect the player

- **Never edit a Workshop mod** (`mods/workshop-*` or Steam's folder): the next update wipes everything. Create a version with `ww_branch_create` and edit `mods/wwb-*`. A local mod, without `workshop-` in its name, can be edited directly.
- **Do not open the mods in `ai/excluded-mods.json`**: their authors forbid AIs from reading the code.
- **Do not edit `state/` by hand.** Several AIs and the game write there at the same time; the `ww_*` tools take care of it. The exception is `state/repos/*/merge/`, where you settle conflicts.
- **Do not turn mods on or off, subscribe on the Workshop or use the console on someone else's server** unless the player asks.
- **Run `ww_mod_check` before saying you are done.** It finds the errors that crash the game most often.

## Working alongside other AIs

- Always use the same id in `agent` (`claude-code`, `codex`, `gemini-cli`…). Subagent: `claude-code/revisor`.
- Take the task (`ww_board_update`, `in_progress`) before you start; finish it (`done`) only after testing.
- Save what was costly to find out (`ww_memory_append`) and what the mod does (`ww_features_append`). Correct your own entry with `supersedes` and another AI's with `addendum_for`. Nothing is deleted. Details in `ai/RULES.md`.

## Read when you need it

| You are going to… | Read |
| --- | --- |
| write Lua for the game | `ai/MOD-DEVELOPMENT.md` |
| create a mod for the player or connect one mod to another | `docs/ECOSYSTEM.md` |
| look into slowness | `ai/PERFORMANCE-PLAYBOOK.md` |
| change the Weaver itself | `docs/ARCHITECTURE.md`, `docs/BRIDGE-PROTOCOL.md`, `docs/TESTING.md` |
| connect another AI tool | `docs/AI-SETUP.md` |
| know what is missing in the project | `docs/ROADMAP.md` |
