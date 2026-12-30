# Working together

Several AIs use this folder, at different times and without seeing each other's conversations. What is not written in here is lost. The `ww_*` tools write in the right place; this file says what to write and when.

## Who you are

- One stable id per tool: `claude-code`, `codex`, `cursor`, `gemini-cli`. The first call that writes sets the id of that connection.
- A subagent uses a slash: `claude-code/revisor`.
- `state/agents/<id>/` is your memory. Other AIs can read it, only you add to it.

## Tasks

The board (`ww_board_list`, or `state/shared/BOARD.md`) is the only place for what is planned, in progress and done.

- Search before creating. The same game error already adds up in the task that exists.
- Take it with `in_progress`. For two hours, another AI cannot take the task from you.
- `summary` is one sentence with what changed and where. Long reasoning goes in `ww_board_note`.
- `done` only after checking. Say in the note how you checked. Without a test in the game, say that it is missing.
- A task asked for inside the game (`created_by: player`) comes first. When it is finished, the player gets the notice on screen.

## A mod's memory

It is worth saving what the next AI would have to find out again: where a value is, what breaks if it changes, why an obvious solution did not work. Do not save what can be read in the code in a minute, nor what only matters to this conversation.

- `ww_memory_append`: how it works inside. Use `refs` with `file.lua:line`.
- `ww_features_append`: what the player notices. The short, comparable name ("on-screen minimap") is what reveals two mods doing the same thing.

To correct:

| The entry is | Do |
| --- | --- |
| yours | a new entry with `supersedes: "M-4"` |
| another AI's | a new entry with `addendum_for: "M-4"` |

The original stays in the history in both cases. If you changed a file that another AI described, let it know with `ww_addenda_send`, naming the file and the section. It sees it in `ww_addenda_list`.

## Timeline

`state/shared/events.jsonl` records each change with a hash chained to the previous one. `node workspace/ww.mjs verify` points at the line someone changed from outside.

## Talking to the player

`ww_message_player` shows up on the game's screen. One or two sentences, in the player's language, what to do now, without function names. Example: "Done: the Minimap stopped freezing. Leave and enter the world for it to apply."

## Code

- Keep the style of the mod you are changing, including the language of its comments.
- Comment the reason when the code does not make it obvious.
- Do not copy code from another mod without a license that allows it.
- A performance number only goes into an answer if it came from `ww_perf`.
