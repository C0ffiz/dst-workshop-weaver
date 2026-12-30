---
description: Reads the game's last measurement, finds what weighs and proposes or makes the fix
---
The game is slow or stuttering. Work with the measurement, not with a guess.

1. `ww_perf`: `findings` already says what is out of the ordinary; `budget` says whether the time goes to Lua (mods and game rules) or to the engine (drawing, animation, physics, network); `mods_cpu` lists the cost per mod.
2. Engine above 60%: no Lua mod solves it. Look at `entities` (what is around) and `draw`, the test that says which type of object weighs on screen.
3. A mod above the limit: `ww_mod_structure` lists the parts that run a lot. The recipes are in `ai/PERFORMANCE-PLAYBOOK.md`.
4. Change one thing at a time, in a version (`ww_branch_create`) or in a new mod (`ww_mod_create`).
5. Several dispensable mods weighing: `ww_profile_save` suggests a lighter set, which the player turns on and off whenever they want. Say what they lose.
6. Ask for another measurement in the same place of the world and compare with `ww_perf` (`before`, `after`). Without a measured gain, undo it.

A console command only if the player hosts or is an admin. On someone else's server, propose only client mods.
