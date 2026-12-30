# Ecosystem: mods that help each other

The player's decision (2026-12-26): instead of an isolated mod for each thing, the mods made here form a set. Each one works on its own and gets better when the others are on. The Weaver is where they are born; in the game, they talk through the door described below.

When creating or improving a mod:

1. **See what already exists** in the services table and in `ww_features_list`. Use another mod's service before redoing what it does.
2. **Offer yours.** What the mod finds out or works out and may be useful to another becomes a service, with a line on this page.
3. **Make use of Workshop mods.** They do not know about the door. Read what they already keep (a widget, a file in `client_save`) in a mod of ours, and offer it as a service. Never edit their folder; to change the code, create a version.
4. **Nothing is required.** Without the other mod, yours keeps working.

## The door

`workspace/templates/weaver_hub.lua`, copied unchanged to `scripts/weaver_hub.lua` of each mod. The first one to load creates the door. The order of the mods does not matter and one's error does not bring down the other.

```lua
local hub = GLOBAL.require("weaver_hub")   -- in a require file: require("weaver_hub")
hub.provide("name", api)                   -- I offer it; api is a table with v = 1
hub.use("name", function(api) end)         -- I use it, now or when the other one arrives
```

- Offer it only when it can already be used. `missoes`, for example, only arrives inside a world.
- Changed what a function takes or returns? Raise `v` and keep the old one. A new function does not need it.
- The game restarts Lua when entering and leaving a world: nothing is kept at the door.
- The door connects mods **on the same machine**. Between players you need a server mod with `AddModRPCHandler`, which on the client becomes one more service.

## Services that exist

| Service | Offered by | What for |
| --- | --- | --- |
| `missoes` | `weaver_missoes` | the character's campaign, the player's goals and resources added up from several sources |

Who already uses it: `claude_bridge` adds the "base chests" source to `missoes`, with what it saw in each chest the last time it was opened.

### `missoes`, version 1

| Function | What it does |
| --- | --- |
| `add(spec)` | creates a goal and returns its number, or `nil` if it already exists. `spec`: `{ text = "…" }`, `{ recipe = "heatrock" }`, `{ item = "log", n = 40 }` or `{ kill = "spider", n = 5 }`, plus `by` (your mod). It goes into "Your goals" |
| `done(id)`, `remove(id)` | completes or removes it |
| `list()` | copy of the player's goals: `{ id, text, recipe, item, kill, n, by, done }` |
| `campaign()` | the phases of the character being played: `{ id, path, route, current, optional, steps = { { id, done, optional } } }`. `path` is `sobrevivencia`, `base` or `bosses`; `route`, in bosses, is `estacoes`, `sombras` or `lunar`. The first phase, common to all, has neither |
| `step(id)` | marks a campaign step your mod knows was done |
| `source(id, name, count)` | adds a source of resources. `count(prefab)` returns how many there are in it. Without `count`, the source goes away |
| `changed()` | says that your source's numbers changed |
| `on(event, fn)` | `added`, `done`: `fn` gets `{ objective }`. `step_done`, `step_undone`: `{ step }`, the step's id |

From outside the game (an AI, a script), quests arrive through a file: see `mods/weaver_missoes/README.md`.

## Next steps agreed on

- **Other players:** a server mod that counts what each one carries and hands it over as a source for `missoes`. Only for worlds where the host installs it.
- **Quests for the situation:** besides the general campaign, tasks chosen by the day, the character's condition and the base. Agreed with the player for later; do not start unless asked.
- **Chests without Claude Bridge:** read what Chest Finder (`workshop-3848991291`) already remembers.
- **Other mods on the player's screen** that duplicate a function or take up too much space: replace one at a time, always bringing over the old one's data.
