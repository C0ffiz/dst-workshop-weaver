# Research notes: what was checked, where and when

This file records **facts checked in code or by testing**, so that AIs and people do not have to repeat the investigation. Each item says what was checked and where. Date of the check: **2026-12-22**, unless it says otherwise. Game version on the test machine: **768736 (WIN32_STEAM, build 745)**. Conventions of AI tools change fast: look at the date before trusting a path.

> The game's scripts (`data/databundles/scripts.zip`) belong to Klei. They were extracted to a temporary folder only to be read and **are not part of this repository**. Only conclusions written by us are kept here.

## 1. How the game loads mods (checked in `scripts/mods.lua`, `modindex.lua`, `main.lua`)

- `ModManager:LoadMods()` is called in `main.lua` (`ModSafeStartup`) **in the menu and when entering a world**.
- A mod's environment (`CreateEnvironment`): `GLOBAL` (the real global table), `modname`, `MODROOT = MODS_ROOT..modname.."/"` (relative, e.g. `../mods/dst-workshop-weaver/`), `modimport(file)` and `env.modinfo`. `package.path` gets `mods/<name>/scripts/?.lua`.
- Entry files mentioned in the game's Lua scripts: `modmain.lua`, `modworldgenmain.lua`, `modservercreationmain.lua`. `modclientmain.lua` and `modfrontendmain.lua` **do not appear in the scripts** (the engine handles them). Among 131 mods installed on the test machine, 1 uses `modclientmain.lua` (with `all_clients_require_mod = true`) and 0 use `modfrontendmain.lua`. The name `modfrontendmain.lua` was confirmed in public logs (see sources).
- A `client_only_mod = true` mod has its `modmain.lua` run in the menu at startup (confirmed in the machine's `client_log.txt`: "Loading mod: ..." for client-only mods). That is why Workshop Weaver does not depend on files loaded by the engine.
- That environment **does not have** `pcall`, `rawget`, `os`, `io`, `tonumber` or `setmetatable`: only through `GLOBAL`. A file loaded with `require`, on the other hand, runs in `_G` with `strict.lua`, where `GLOBAL` does not exist and reading it is a fatal error. Version 0.1 mixed up the two and crashed the game when turned on (`ww_env.lua:12: variable 'GLOBAL' is not declared`).
- A mod that fails while loading goes to `ModManager.failedmods` (list of `{name, error}`), gets `KnownModIndex:DisableBecauseBad(name)` and `modinfo.failed = true`.
- In the menu, server mods are disabled before loading (`DisableAllServerMods`); the world's ones come in through `modoverrides.lua`.
- Mods from Steam have a manifest, the list of their files (`ManifestManager:LoadModManifest`, on 2026-12-30). A file that shows up in the folder later is not seen until Steam delivers the mod again. Folders `mods/workshop-NNN` that did not come from Steam are deleted by the game.

## 2. Enabling and disabling (checked in `modindex.lua`, `shardsaveindex.lua`, `shardindex.lua`)

- Global state: `KnownModIndex.savedata.known_mods[modname]` (`enabled`, `disabled_bad`, `temp_enabled`, `temp_disabled`, `favorite`). Functions: `Enable`, `Disable`, `Save(callback)`, `IsModEnabled`, `IsModKnownBad`, `IsModNewlyBad`, `GetModInfo`, `GetModFancyName`.
- To touch the mods folder safely: `TheSim:TryLockModDir()` → `KnownModIndex:UpdateModInfo()` → `TheSim:UnlockModDir()` (the pattern of the game's own mods screen).
- Server mods **per world** (in the menu): `ShardSaveGameIndex:GetValidSlots()`, `GetSlotEnabledServerMods(slot)` (live table `{ [mod] = { enabled, configuration_options } }`), `GetShardIndex(slot, "Master")`, `ShardIndex:SetEnabledServerMods`, `MarkDirty()`, `ShardSaveGameIndex:Save()`. The server writes `modoverrides.lua` from that.
- Format of `modoverrides.lua`: `return { ["workshop-123"] = { enabled = true, configuration_options = {...} }, client_mods_disabled = false }`. The name can be the bare id: the game tries the `workshop-` prefix (`ResolveModname`).
- `workshop-<id>` mods work both in Steam's content folder (`steamapps/workshop/content/322330/<id>`) and copied to `mods/workshop-<id>/` (the test machine has 7 like that).

## 3. Engine functions used by the game's scripts (names checked by searching the scripts)

| Area | Functions |
| --- | --- |
| Workshop | `TheSim:StartWorkshopQuery()`, `TheSim:GetWorkshopVersion(modname)`, `TheSim:UpdateWorkshopMod(modname)`, `TheSim:SubscribeToMod(modname)`, `TheSim:GetClientModsDownloading()`, `TheSim:GetServerModsDownloading()`, `TheSim:CleanAllMods()`, `TheSim:IsLoggedOn()`, `TheSim:QueryWorkshopModName(id, cb)`, `TheSim:QueryTopMods(cb)`, `TheSim:QueueDownloadTempMod`, `TheSim:StartDownloadTempMods(cb)`, `CanDownloadWorkshopMods()` |
| Mod list | `TheSim:GetModDirectoryNames()`, `kleiloadlua`, `kleifileexists`, `ModManager:GetEnabledServerModNames()`, `ModManager:GetServerModsNames()`, `TheNet:GetServerModNames()`, `TheNet:GetServerModsDescription()`, `IsWorkshopMod`, `GetWorkshopIdNumber` |
| Files | `io.open` (19 uses in the scripts; paths relative to the `data/` folder), `loadfile`, `os.time/date/clock/difftime/execute`, `TheSim:GetPersistentString`, `TheSim:SetPersistentString`, `TheSim:GetPersistentStringInClusterSlot`, `SavePersistentString` |
| Time | `GetTimeReal()` (ms), `GetTimeRealSeconds()`, `GetTime()`, `GetTick()`, `GetStaticTickData()`, global clock `walltime()` (seconds) |
| Measuring | `TheSim:ProfilerPush/Pop`, `TheSim:ToggleFrameProfiler`, `TheSim:DumpMemoryStats`, `TheSim:SetMemoryTracking`, `TheSim:GetNumberOfEntities`, `profiler` module (`newProfiler("time", n)`, `debug.sethook`) |
| Network | `TheSim:QueryServer(url, cb(body, success, status), "POST", payload)`, `TheNet:SendRemoteExecute(fnstr, x, z)` (what `c_remote` uses), `TheNet:GetIsServerAdmin()`, `TheNet:GetServerIsClientHosted()`, `TheNet:GetIsServer()` |
| Opening links | `VisitURL(url)` |
| Console | `ExecuteConsoleCommand(fnstr)` runs `loadstring(fnstr)` in the global environment |

**What the Workshop query leaves out** (version 770015, 2027-01-01). `StartWorkshopQuery` lists only subscribed items whose creator app is 245850 (Klei's uploader). For items uploaded as app 322330, `GetWorkshopVersion` stays `""` forever, so the game never shows or fetches their updates; the Steam client does, whenever it notices. `UpdateWorkshopMod` works for them: it asks the server about that one item and downloads it only if it is out of date (seven items in 3 s, nothing downloaded).

- **There is a file sandbox, and it is silent.** A mod reads from anywhere, but only writes to `unsafedata/`. This note used to say the opposite, deduced from the game's scripts, which have permissions that mods do not. Measured in the engine on 2026-12-23: the table is in `ai/MOD-DEVELOPMENT.md` and the test in `tests/motor`.
- **No DLLs needed**: communication with the outside process can be through files (`io`) or local HTTP (`TheSim:QueryServer`). The `dst-mcp` project uses `QueryServer` with POST to `http://127.0.0.1:8766/exchange` on the real client on Windows.
- `TheSim:QueryServer` **refuses domains outside a fixed list** (measured in the game on 2026-12-26, version 768999): only Klei's, `127.0.0.1` and `localhost`. For the rest, it writes `tried to access a URL not permitted by the game` to the log and **never calls the callback**: whoever waits for it waits forever. `VisitURL` only opens `http://` and `https://`.

## 4. Interface (checked in `widgets/redux/templates.lua` and the game's screens)

- Screens: `Class(Screen, ...)`, `TEMPLATES.ScreenRoot`, `TEMPLATES.PlainBackground()`, `TEMPLATES.ScreenTitle(title, subtitle)`, `TEMPLATES.RectangleWindow(w, h, title, buttons, spacing, text)` (limited to 1190×620 and scaled by 0.7; `window:InsertWidget(w)`), `TEMPLATES.BackButton`, `TEMPLATES.StandardButton(onclick, text, {w, h})`, `TEMPLATES.MenuButton`, `TEMPLATES.IconButton(atlas, tex, label, side, alwaysShow, onclick)`, `TEMPLATES.ListItemBackground(w, h, onclick)`, `TEMPLATES.StandardSingleLineTextEntry`, `TEMPLATES.ScrollingGrid`, `Menu:AddCustomItem(widget, offset)`, `TheFrontEnd:PushScreen/PopScreen`.
- Controls are dispatched to the screen at the top of the stack (`FrontEnd:OnControl`), and a primary mouse click arrives as `CONTROL_ACCEPT`.
- Per-frame updates: the top screen gets `OnUpdate(dt)`; a widget with `StartUpdating()` gets `OnUpdate(dt)` (dt in seconds).
- Menu buttons: `Menu:AddCustomItem` allows inserting a button into a menu that is already built.
- Icons in `images/button_icons.xml`: `mods.tex`, `update.tex`, `updateall.tex`, `configure_mod.tex`, `info.tex`, `folder.tex`, `goto_url.tex`, among others.
- Colors: `UICOLOURS.GOLD_SELECTED`, `GOLD_CLICKABLE`, `GOLD_FOCUS`, `GOLD_UNIMPORTANT`, `WHITE`, `GREY`, `RED`, `BLUE`, `BROWN_DARK`, `IVORY`, `SLATE` (there is no green).
- Fonts: `HEADERFONT`, `BODYTEXTFONT`, `CHATFONT`, `NEWFONT`, `NEWFONT_OUTLINE`.
- The game ships a sampling Lua profiler (`scripts/profiler.lua`); each function keeps `func_info.source`, which allows time to be attributed to files and, therefore, to mods.

## 5. Steam Workshop (tested on 2026-12-22 with real requests)

- `https://api.steampowered.com/ISteamRemoteFile/GetPublishedFileDetails/v1/` → **404 "Interface not found"**.
- `IPublishedFileService/GetDetails` → requires a key (`401` without `key=`).
- Search without a key: `https://steamcommunity.com/workshop/browse/?appid=322330&searchtext=<q>&browsesort=textsearch&p=<n>&l=english` brings `<script type="application/json" id="valve-ssr-data">` with `results[]`: `publishedfileid`, `title`, `short_description`, `creator`, `preview_url`, `file_size`, `time_created`, `time_updated`, `subscriptions`, `favorited`, `views`, `tags[]` (including `client_only_mod`, `server_only_mod`, `version:x.y`). 30 results per page. The page's CSS classes are obfuscated: do not depend on them.
- Details page without a key: `sharedfiles/filedetails/?id=<id>&l=english` exposes `og:title`, `workshopItemTitle`, size and dates of publication and update.
- `steamcmd` is not installed on the test machine; `workshop_download_item` **was not tested**.

## 5a. Klei account session and change of world (checked on 2026-12-27, version 768999)

From 26 logs (`client_log`) of the test machine and the game's scripts:

- `[200] Account Communication Success (3)` is the login through Steam; `(6)` is the session check, every 30 minutes and when going back to the menu; `(13)` is joining a server.
- `Account Failed (6): "E_INVALID_TOKEN"` = the session dropped. In the menu, the game logs in again the next second. Inside a world, it does not: it goes on without a session, and `Trying to send Multi key values when there is no authentication token!` shows up.
- Without a session, changing worlds gives `HTTP_403 E_AUTH_FAILURE`, `OnDestinationInfoResponse migration info: |0` and an endless black screen: `OnPlayerDeactivated` (`gamelogic.lua`) has already removed the screens and faded the image. It was like that in the 3 changes without a session; in the 28 with a session, the address came right. Reopening the game and joining the server, it takes the character straight to the caves.
- In version 768736, 46 session checks and no failures. In 768999, 23 right and 9 failures, in 5 out of 15 times the game was opened. **Why the session drops was not found**: the new version and the Weaver arrived on the machine at the same time, so the logs do not tell the two apart. No installed mod that may be read calls `AccountManager`.
- `TheFrontEnd:GetAccountManager()` has `HasAuthToken`, `IsWaitingForResponse` and `Login("Client Login")`, which is what `screens/redux/mainscreen.lua` calls. **Calling `Login` with a world open has not been seen in the real game yet**; that is why `ww_session` counts the attempts the game did not survive and, on the second one, only warns from then on.

## 6. Where each AI tool reads its files

The table that was here came from community lists and had wrong paths (Junie, Kilo, Windsurf). It was redone from each tool's official documentation: `docs/AI-SETUP.md`.

## 7. Related projects

Pointed out by the maintainer in `Links.txt`. Read on 2026-12-22; no code from them was copied, because three do not have a license that allows it.

## 8. Environment of the test machine

Windows 10, Node 22, Python 3.15, Git 2.56, PowerShell 5.1. No `gh`, `steamcmd` or Lua installed. Dedicated server available at `bin64/dontstarve_dedicated_server_nullrenderer_x64.exe`. Klei folder: `Documents/Klei/DoNotStarveTogether` (logs in `client_log.txt` and `<id>/Cluster_N/Master/server_log.txt`).

## 9. Sources

- Agent Skills (specification): <https://agentskills.io/specification>
- ruler (table of agents and paths): <https://github.com/intellectronica/ruler>
- augent (table of platforms): <https://github.com/asyrjasalo/augent/blob/main/docs/platforms.md>
- Log with `modfrontendmain.lua` (Klei's bug tracker): <https://kleiforums.com/klei-bug-tracker/dont-starve-together/bug-please-help-me-found-and-told-me-what-i-can-do-with-it-an-error-occurred-while-starting-the-game-check-your-log-for-details-r24159>
- PorkLand (a mod with `modfrontendmain.lua`): <https://github.com/DST-Hamlet/PorkLand>
- Modding wiki (index of guides): <https://dont-starve-modding.fandom.com/wiki/Guides>
- API wiki (Modmain): <https://dst-api-docs.fandom.com/wiki/Modmain.lua>
