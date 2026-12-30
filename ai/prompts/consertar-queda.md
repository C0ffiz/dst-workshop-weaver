---
description: Finds and fixes the cause of a game crash or of a mod that does not load
---
A mod crashed the game or did not load. Fix the cause.

1. `ww_status` and `ww_board_list`: if there is already a task for this crash, take it (`ww_board_update` with `in_progress`) and read it with `ww_board_get`. Otherwise, `ww_game_errors` shows the crashes and the log grouped by mod.
2. On the suspect mod: `ww_memory_list` and `ww_mod_structure` before opening code. Go straight to the file and the line in the trace.
3. Find the cause, not only the line that broke. The mod in the trace may be a victim: another mod that changes the same class or file shows up in `state/shared/mods-index.json`.
4. Workshop mod: `ww_branch_create` and edit `mods/wwb-…`. Local mod: edit its own folder.
5. `ww_mod_check` on what you edited. If it is a version, `ww_branch_commit`.
6. Record the fix with `ww_features_append` (`fix`), finish the task and tell the player what to test.

If the error belongs to the game itself or to someone else's server, say so and do not make up a fix.
