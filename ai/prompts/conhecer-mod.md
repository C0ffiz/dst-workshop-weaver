---
description: Studies a mod and saves what it does and how it works
---
Study the mod {{mod}} and leave what you learned for the next AIs.

1. `ww_memory_list` and `ww_features_list`: do not redo what is already there.
2. `ww_mod_structure` gives the map. Read `modmain.lua` and only the files it points at.
3. `ww_features_append` for each function the player notices, with a short, comparable name ("on-screen minimap", "automatic light"). That is what reveals repeated mods.
4. `ww_memory_append` for what was costly to find out: where each value is, what breaks if it changes, with `file.lua:line` in `refs`.
5. End with a summary of up to ten lines for the player, in their language: what it does, what weighs, what it may clash with.
