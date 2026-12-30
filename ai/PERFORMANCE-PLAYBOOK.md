# Looking into slowness

The player measures in Weaver > Performance and you read it with `ww_perf`. Work with those numbers: the most common guess ("it's too many mods") is usually wrong.

## First: whose time is it

`budget` splits each frame in two parts:

| Field | What it is |
| --- | --- |
| `frame_ms` | average length of a frame. 16.7 ms = 60 fps |
| `lua_pct` | game rules and mods |
| `engine_pct` | engine: drawing, animation, physics, network and the wait for the graphics card |
| `phases` | inside Lua, which stage weighs |

- **High `engine_pct` and low fps**: no Lua tweak solves it. Look at `entities` and `draw`.
- **High `engine_pct` and fps at the monitor's limit**: it is just waiting. All is well.
- **`lua_pct` above 45% with low fps**: go on to `mods_cpu`. The `game` line is the game itself.
- **`server.level` 1 or 2**: the delay in responding comes from the server. Nothing on the player's PC changes that.

## The other fields

| Field | What it says |
| --- | --- |
| `findings` | what is out of the ordinary, with the limit in the text (`ok`, `warn`, `bad`) |
| `mods_cpu` | per mod: `ms_per_s` (ms of CPU per second of play), `pct`, `spikes` (slow calls), `max_ms`, `worst` (where) |
| `categories` | Lua cost by type of object: creatures, plants, structures, items, interface… |
| `draw` | drawing test: how many ms the frame gains by hiding each type of object. It is an estimate; with the fps stuck at the limit, no difference shows |
| `entities` | how many objects around, how many awake, animated, lights; `top` brings the most numerous |
| `lua_mem_growth_kb_per_min` | memory that only grows, in a long measurement, is a leak |
| `lua_profile` | only with deep sampling on: % of Lua time per mod |

Reference limits (attention and abnormal): 50 and 30 fps; 25 and 40 ms at p95; 2 and 8 ms/s per mod; 1500 and 2500 awake objects. They are empirical. The game does not report the cost of textures; do not make that number up.

## Recipes by cause

**A mod above 2 ms/s.** `worst` gives the file, `ww_mod_structure` lists the parts that run a lot. It is almost always one of these:

| Pattern | Replace with |
| --- | --- |
| `OnUpdate` redoing the math every frame | redo it only when an event says so, or every 0.2 s |
| `TheSim:FindEntities` with a large radius and no tags | smaller radius, required tags, result kept for 0.5 s |
| `for _, v in pairs(Ents)` | your own list, maintained by `AddPrefabPostInit` and `onremove` |
| `DoPeriodicTask(0, …)` | a real period; with many objects, one central task that does a bit at a time |
| creating a table, text or widget per frame | reuse it; touch the text only when the value changes |
| `ListenForEvent` every time a screen opens | register once, remove when closing |
| reading or writing a file during play | gather it and write when leaving or every minute |

**Stutters (`HITCH`, `MOD_SPIKE`).** Look for what runs rarely and does a lot: a map scan, writing, building a whole screen. Split it into parts per frame.

**Heavy drawing.** Client mods can hide or simplify what the player accepts losing: particles, shadows, decorative lights. Start with the first item in `draw`.

**Many objects.** Loose items on the ground, farms and lights weigh even when still. Picking them up is the best fix, and it is the player's decision.

**If the player hosts or is an admin**, you can suggest the console, always explaining the effect: `c_countprefabs("name")` only counts; `c_removeall("name")` deletes for good. On someone else's server, only client mods.

## Proving it got better

1. Keep the `id` of the measurement from before.
2. Change one thing only.
3. Ask for another measurement in the same place, with a similar camera.
4. `ww_perf` with `before` and `after`. It warns if the two moments were too different.
5. It got better: record it in `ww_features_append` (`fix`) and in the task. It did not: undo it.

Look at `fps_1pct_low` before the average: that is the one the player feels.
