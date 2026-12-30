---
description: Merges the Workshop update into the edited version of a mod
---
A mod's original was updated and the player's version needs to get the news without losing what they changed.

1. `ww_branches`: choose the ones in `ready` or `conflict`.
2. `ww_branch_diff` shows what the player changed. Understand the intent of each change before merging.
3. In `ready`: `ww_branch_merge`. Without conflicts, it ends here.
4. In `conflict`: the files are in `state/repos/<version>/merge/`. Edit each one until no marker is left. Keep the player's intent on top of the author's new code; if the author already solved the same thing, take theirs and tell the player. An `.original-novo` file next to it is the author's, when it cannot be mixed (image, sound).
5. `ww_branch_resolve`, then `ww_mod_check` on the version.
6. `ww_message_player` with one sentence: what came in and what changed in what they had.

If it got worse, `ww_branch_log` and `ww_branch_restore` go back to the previous point.
