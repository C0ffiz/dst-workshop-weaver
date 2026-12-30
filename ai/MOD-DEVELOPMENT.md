# Writing mods for DST

Checked in the game's scripts and by testing. The source of truth is the installation's `data/databundles/scripts.zip`: open there the file of the component, prefab or screen you are going to use. Do not trust memory for the name of an event, texture or function.

## Files

```
<mod>/
  modinfo.lua                name, version, type, options
  modmain.lua                entry; runs in the menu and when entering a world
  modworldgenmain.lua        world generation (optional)
  modservercreationmain.lua  world creation screen (optional)
  scripts/                   modules (require), prefabs, components, widgets
  images/ anim/ sound/       .tex + .xml, .zip, .fev + .fsb
```

`ww_mod_create` generates a mod that already opens, with the essentials in place.

`modinfo.lua` needs `name`, `description`, `author`, `version`, `api_version = 10`, `dst_compatible = true` and the type:

| Type | Fields | Where it works |
| --- | --- | --- |
| client | `client_only_mod = true`, `all_clients_require_mod = false` | on any server, only on the PC of whoever uses it |
| server | `client_only_mod = false`, `all_clients_require_mod = true` | only where the host turned it on; everyone downloads it |

A higher `priority` loads first. `mod_dependencies` lists other mods (`{ workshop = "workshop-123" }`); the game only sorts this out by itself for server mods.

## The two environments (the most common error)

| | `modmain.lua` and `modimport` | file loaded with `require` |
| --- | --- | --- |
| Game globals | `GLOBAL.TheWorld` | `TheWorld` |
| `GLOBAL` | exists | **does not exist, and reading it crashes the game** |
| `pcall`, `os`, `io`, `tonumber`, `setmetatable`, `rawget` | `GLOBAL.pcall`… | directly |
| `AddPrefabPostInit`, `GetModConfigData`… | directly | do not exist; take them as parameters |

Outside `modmain`, the game uses `strict.lua`: reading a global that was not declared is a fatal error. To test whether it exists, `rawget(_G, "TheWorld")`. This was the defect that crashed the game when the first version of the Weaver was turned on.

```lua
-- modmain.lua
AddClassPostConstruct("widgets/controls", function(self)
    local Panel = require("widgets/my_panel")   -- <mod>/scripts/widgets/my_panel.lua
    self.my_panel = self:AddChild(Panel(self.owner))
end)
```

Two mods with `scripts/widgets/panel.lua` fight over the same `require` name: use a prefix of your own.

## Changing the game without running over the other mods

From the best option to the worst:

1. Listen to an event: `inst:ListenForEvent("onhitother", fn)`.
2. Post init: `AddPrefabPostInit("torch", fn)`, `AddComponentPostInit("combat", fn)`, `AddClassPostConstruct("widgets/controls", fn)`, `AddPlayerPostInit(fn)`, `AddStategraphPostInit`, `AddBrainPostInit`.
3. Wrap a function, calling the original and returning **everything** it returns:
   ```lua
   local old = self.OnUpdate
   function self:OnUpdate(...)
       before(self)
       return old(self, ...)
   end
   ```
4. Copy a game file into the mod's `scripts/`: it replaces the whole file, breaks on every update and wipes out what another mod did. Avoid it.

`ww_mod_structure` shows which of these a mod uses. `state/shared/mods-index.json` shows who else touches the same place.

## Client and server

- In a prefab, everything before `if not TheWorld.ismastersim then return inst end` runs on both sides. Server components do not exist on the client: use `inst.replica.<component>` and check whether it is `nil`.
- `ThePlayer` is `nil` in the menu and in the first frames of the world.
- A client mod only sees what the server sends: it does not see what is inside a closed chest.
- An action in the world goes through RPC: `AddModRPCHandler` and `SendModRPCToServer`. The server needs to check distance and owner, because the client can lie.

## Interface

- Screens: `Screen` with `TEMPLATES` from `widgets/redux/templates` (`RectangleWindow`, `StandardButton`, `ScrollingGrid`).
- HUD: `AddClassPostConstruct("widgets/controls", …)`. `ANCHOR_*` anchors and `SCALEMODE_PROPORTIONAL`, to follow the resolution.
- Key: `TheInput:AddKeyUpHandler(KEY_F8, fn)`. Before acting, ignore it if `ThePlayer.HUD:HasInputFocus()` (chat or console open).
- Image: `ww_make_tex` converts PNG to `.tex` + `.xml`. Sides in powers of 2. A `.tex` with the wrong platform in its header **closes the game without a Lua error** (`Assert failure 'Platform() == PLATFORM_OPENGL'`), and the icon of a mod that is off is enough: the Mods screen loads them all. The right value is 0.
- Emoji show up as a red square: the game's fonts do not have them.

## Lua on Windows

- Lua 5.1: no `goto`, no `//`, no bit operators, no 64-bit integers.
- `string.lower`, `string.upper`, `%w`, `%a`, `%d`, `%s` and `%c` follow Windows' language and break accents and Chinese in UTF-8. Use explicit classes: `[A-Za-z0-9]`, `[0-9]`.
- `modinfo.lua` runs with almost nothing: there is no `ipairs`, `pairs` or `string`. Use `for i = 1, #t` and concatenation.
- `local list = List(function() list:Set() end)` closes the game when clicked: inside the function, `list` is not the local variable yet. Split it: `local list` on one line, `list = List(...)` on the next. `ww_mod_check` points it out.
- `json.encode` turns an empty table into `[]`.
- Text from outside (a player's name, a mod's name) can contain `%`: escape it before using it in `gsub` or `string.format`.

## Saving data

The engine does not let a mod write wherever it wants. Measured in the game (version 768999):

| | |
| --- | --- |
| Reading | any file: `io.open("../mods/<mod>/file.json", "rb")` |
| Writing | only `io.open("unsafedata/name.json", "w")`. The mode is exactly `"w"`, no subfolder, ending in `.json`, `.txt` or `.xml` |
| Anything else | returns `nil` with "No such file or directory", or the error `invalid filepath`. **Nothing shows up in the log** |
| `"a"` | opens if the file exists, but does not write. Read it all and write it again |
| `os.rename`, `os.remove`, `os.execute`, `os.getenv`, `io.popen` | do not exist |
| `file:seek()` | **closes the game** |

`unsafedata/` is in `Documents/Klei/DoNotStarveTogether/<account>/client_save/`. For small amounts of data, `TheSim:SetPersistentString("name", text, false, cb)` and `GetPersistentString` do the same in `client_save/`. Always check the return value and say so when it does not write.

## Internet and other programs

- `TheSim:QueryServer` only accepts Klei's addresses and this computer (`127.0.0.1`, `localhost`). For any other, the callback is **never called**: always set a deadline.
- `VisitURL` only opens `http://` and `https://`, in the browser. There is no way to open a folder or a program.
- Need something from outside? Ask the Weaver's companion (`docs/BRIDGE-PROTOCOL.md`), as `scripts/ww_workshop.lua` does.

## Testing

0. Rules and screens: `python tests/game/run.py --mod <mod>` runs `<mod>/tests/spec_*.lua` against the game's real scripts and, with `--render`, draws the screens.
1. `ww_mod_check <mod>`: finds `GLOBAL` in the wrong place, a name that does not exist in `modmain` and an incomplete `modinfo`. It does not compile the Lua.
2. In the game, with the player: turn the mod on in Weaver > Mods and enter a world. `ww_game_errors` reads the log and points at the mod.
3. With "Let the AI run code in the game" on in Settings, `ww_game_exec` answers right away: `return ThePlayer.prefab`.

A server mod, or a part without a screen: the dedicated server that comes with the game runs the real engine in 10 seconds. `tests/motor/run.mjs` shows how.

There is no way to guarantee that a mod works just by reading the code. If you did not test it in the game, say so.
