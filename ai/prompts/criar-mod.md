---
description: Creates a new mod from an idea
---
The player's idea: {{ideia}}

1. `ww_features_list` and `ww_workshop_search`: if an installed or Workshop mod already does this, say so before creating. Read `docs/ECOSYSTEM.md`: the player's mods help each other; use the services that exist and offer yours.
2. Decide the type. `client` runs only on their PC and joins any server; `server` changes the rules of the world and only the host can turn it on. When in doubt, `client`.
3. `ww_mod_create` generates a mod that already opens. Build on it, following `ai/MOD-DEVELOPMENT.md`.
4. What the game offers is in `data/databundles/scripts.zip`. Check there the name of every component, event and texture you use: do not trust memory.
5. `ww_mod_check`, fix everything, and `ww_features_append` for each of the mod's functions.
6. Tell the player how to turn it on (Weaver > Mods), which key to use and what to watch for in the test.
