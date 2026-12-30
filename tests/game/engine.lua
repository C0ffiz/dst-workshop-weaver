-- Motor falso do DST: só o suficiente para rodar o main.lua REAL do jogo, a
-- lista de mods real (KnownModIndex/ModManager) e as telas reais fora do jogo.
--
-- O que é de verdade: todo o Lua do jogo (lido direto do scripts.zip instalado).
-- O que é falso: os objetos em C++ (TheSim, TheNet, entidades…). Qualquer método
-- não previsto devolve nil e fica anotado em ENGINE.unknown, para dar para ver
-- quando um teste passou só porque o falso não fez nada.
--
-- HOST (injetado pelo run.py): read(path), list_mods(), exists(path),
-- text_width(font, size, texto), image_size(atlas, tex), atlas_has(atlas, tex).

ENGINE = {
    unknown = {},      -- "TheSim:Metodo" -> chamadas
    storage = {},      -- SetPersistentString/GetPersistentString
    urls = {},         -- endereços abertos com VisitURL
    http = {},         -- chamadas de QueryServer
    http_reply = nil,  -- function(url) -> corpo, ok, status
    subscribed = {},
    updated = {},
    ws_versions = {},  -- nome da pasta -> versão publicada
    resets = 0,
    quits = 0,
    clock_ms = 0,
    tick = 0,
    sounds = {},
    dirlocked = false,
    dedicated = false,
    is_client = false,
    account = { token = true, waiting = false, logins = {} },
}
local E = ENGINE
local host = HOST

-- objeto do motor: userdata com metatable.__index em tabela, como no jogo
-- (há mods que trocam métodos por ali, e o medidor do Weaver também).
local function engine_object(name, methods)
    local ud = newproxy(true)
    local mt = getmetatable(ud)
    mt.__index = setmetatable(methods, {
        __index = function(_, k)
            if type(k) ~= "string" then
                return nil
            end
            local label = name .. ":" .. k
            return function()
                E.unknown[label] = (E.unknown[label] or 0) + 1
                return nil
            end
        end,
    })
    mt.__tostring = function() return name end
    return ud
end

local function const(v)
    return function() return v end
end

------------------------------------------------------------------
-- constantes que o executável define antes do main.lua
------------------------------------------------------------------

PLATFORM = "WIN32_STEAM"
DIST_PLATFORM = "Steam"
BRANCH = "release"
CONFIGURATION = "PRODUCTION"
APP_VERSION = "768999"
APP_BUILD_DATE = "Dec 16 2026"
APP_BUILD_TIME = "19:45"
APP_ARCHITECTURE = "x64"
APP_REGION = "NONE"
SCREEN_WIDTH, SCREEN_HEIGHT = 1280, 720
MODS_ROOT = "../mods/"
CWD = ""
IS_STEAM_DECK = false
RUN_GLOBAL_INIT = false
MODS_ENABLED = true
json_settings = ""
RESET_ACTION = nil
FORCE_BUILD = nil

-- biblioteca `bit` (o executável do jogo embute a BitOp)
local function bitop(f)
    return function(a, ...)
        a = a % 4294967296
        for _, b in ipairs({ ... }) do
            b = b % 4294967296
            local r, p = 0, 1
            while a > 0 or b > 0 do
                local x, y = a % 2, b % 2
                if f(x, y) then r = r + p end
                a, b, p = (a - x) / 2, (b - y) / 2, p * 2
            end
            a = r
        end
        return a
    end
end
bit = {
    band = bitop(function(x, y) return x == 1 and y == 1 end),
    bor = bitop(function(x, y) return x == 1 or y == 1 end),
    bxor = bitop(function(x, y) return x ~= y end),
    bnot = function(a) return 4294967295 - a % 4294967296 end,
    lshift = function(a, n) return (a % 4294967296) * 2 ^ n % 4294967296 end,
    rshift = function(a, n) return math.floor((a % 4294967296) / 2 ^ n) end,
    tobit = function(a) return a end,
}

------------------------------------------------------------------
-- entidades
------------------------------------------------------------------

local next_guid = 100000
local entities = {} -- guid -> registro
E.entities = entities

local function component(rec, name, methods)
    local obj = engine_object(name, methods)
    local scr = Ents[rec.guid]
    if scr ~= nil then
        scr[name] = obj
    end
    rec[name] = obj
    return obj
end

local function reparent(rec, parent)
    if rec.parent ~= nil then
        local list = rec.parent.children
        for i = #list, 1, -1 do
            if list[i] == rec then
                table.remove(list, i)
            end
        end
    end
    rec.parent = parent
    if parent ~= nil then
        parent.children[#parent.children + 1] = rec
    end
end

local by_userdata = setmetatable({}, { __mode = "k" })

local function world_of(rec)
    local x, y, sx, sy = 0, 0, 1, 1
    local chain = {}
    local r = rec
    while r ~= nil do
        table.insert(chain, 1, r)
        r = r.parent
    end
    for _, n in ipairs(chain) do
        x = x + (n.x or 0) * sx
        y = y + (n.y or 0) * sy
        if n.hanchor ~= nil then
            x = (n.hanchor == 1 and 0) or (n.hanchor == 2 and 1280) or 640
            x = x + (n.x or 0)
        end
        if n.vanchor ~= nil then
            y = (n.vanchor == 1 and 720) or (n.vanchor == 2 and 0) or 360
            y = y + (n.y or 0)
        end
        sx, sy = sx * (n.sx or 1), sy * (n.sy or 1)
    end
    return x, y, sx, sy
end
E.world_of = world_of

local function new_entity()
    next_guid = next_guid + 1
    local rec = { guid = next_guid, children = {}, visible = true, valid = true, x = 0, y = 0, z = 0, sx = 1, sy = 1, sz = 1, rot = 0, tags = {} }
    entities[rec.guid] = rec
    local ent
    ent = engine_object("entity", {
        GetGUID = const(rec.guid),
        IsValid = function() return rec.valid end,
        IsVisible = function() return rec.visible end,
        IsAwake = const(true),
        SetName = function(_, n) rec.name = n end,
        GetName = function() return rec.name end,
        SetPrefabName = function(_, n) rec.prefab = n end,
        GetPrefabName = function() return rec.prefab end,
        AddTag = function(_, t) rec.tags[t] = true end,
        RemoveTag = function(_, t) rec.tags[t] = nil end,
        HasTag = function(_, t) return rec.tags[t] == true end,
        HasAnyTag = function(_, ...)
            for _, t in ipairs({ ... }) do
                if type(t) == "table" then
                    for _, u in ipairs(t) do if rec.tags[u] then return true end end
                elseif rec.tags[t] then return true end
            end
            return false
        end,
        HasAllTags = const(false),
        GetDebugString = const(""),
        SetClickable = function(_, v) rec.clickable = v end,
        Show = function() rec.visible = true end,
        Hide = function() rec.visible = false end,
        MoveToFront = function()
            if rec.parent then local p = rec.parent; reparent(rec, nil); reparent(rec, p) end
        end,
        MoveToBack = function()
            if rec.parent then
                local p = rec.parent
                reparent(rec, nil)
                rec.parent = p
                table.insert(p.children, 1, rec)
            end
        end,
        SetParent = function(_, p) reparent(rec, p ~= nil and by_userdata[p] or nil) end,
        GetParent = const(nil),
        Retire = function()
            rec.valid = false
            reparent(rec, nil)
            entities[rec.guid] = nil
        end,
        CallPrefabConstructionComplete = function() end,
        SetCanSleep = function() end,
        AddTransform = function()
            return component(rec, "Transform", {
                GetWorldPosition = function() return rec.x, rec.y, rec.z end,
                SetPosition = function(_, x, y, z) rec.x, rec.y, rec.z = x, y or 0, z or 0 end,
                GetRotation = const(0),
                GetScale = const(1),
            })
        end,
        AddUITransform = function()
            return component(rec, "UITransform", {
                SetPosition = function(_, x, y, z) rec.x, rec.y, rec.z = x, y, z or 0 end,
                GetLocalPosition = function() return rec.x, rec.y, rec.z end,
                GetWorldPosition = function() local x, y = world_of(rec) return x, y, 0 end,
                SetScale = function(_, x, y, z) rec.sx, rec.sy, rec.sz = x, y or x, z or x end,
                GetScale = function() return rec.sx, rec.sy, rec.sz end,
                GetWorldScale = function() local _, _, sx, sy = world_of(rec) return sx, sy, 1 end,
                SetRotation = function(_, r) rec.rot = r end,
                GetRotation = function() return rec.rot end,
                SetHAnchor = function(_, a) rec.hanchor = a end,
                SetVAnchor = function(_, a) rec.vanchor = a end,
                SetScaleMode = function(_, m) rec.scalemode = m end,
                SetScissor = function(_, x, y, w, h) rec.scissor = { x, y, w, h } end,
                SetMaxPropUpscale = function(_, v) rec.maxprop = v end,
                UpdateTransform = function() end,
                SetFacing = function() end,
            })
        end,
        AddImageWidget = function()
            rec.kind = "image"
            return component(rec, "ImageWidget", {
                SetTexture = function(_, atlas, tex, default)
                    -- o motor de verdade fecha o jogo aqui, sem erro de Lua
                    local crash = host.tex_problem(tostring(atlas))
                    if crash ~= nil then error("O JOGO FECHARIA: " .. crash, 0) end
                    rec.atlas, rec.tex = atlas, tex
                    local w, h = host.image_size(tostring(atlas), tostring(tex))
                    if w == nil and default ~= nil then
                        rec.tex = default
                        w, h = host.image_size(tostring(atlas), tostring(default))
                    end
                    if w == nil then
                        E.missing_images = E.missing_images or {}
                        E.missing_images[tostring(atlas) .. ":" .. tostring(tex)] = true
                    end
                    rec.iw, rec.ih = w or 64, h or 64
                    if not rec.sized then rec.w, rec.h = rec.iw, rec.ih end
                end,
                SetSize = function(_, w, h) rec.w, rec.h, rec.sized = w, h, true end,
                GetSize = function() return rec.w or 0, rec.h or 0 end,
                SetTint = function(_, r, g, b, a) rec.tint = { r, g, b, a } end,
                SetHAnchor = function(_, a) rec.ihanchor = a end,
                SetVAnchor = function(_, a) rec.ivanchor = a end,
                SetUVScale = function(_, x, y) rec.uvscale = { x, y } end,
            })
        end,
        AddTextWidget = function()
            rec.kind, rec.text, rec.tsize = "text", "", 20
            local function measure()
                local w, lines = 0, 0
                for line in (tostring(rec.text) .. "\n"):gmatch("([^\n]*)\n") do
                    lines = lines + 1
                    w = math.max(w, host.text_width(tostring(rec.font), rec.tsize, line))
                end
                return w, math.max(1, lines) * rec.tsize
            end
            return component(rec, "TextWidget", {
                SetFont = function(_, f) rec.font = f end,
                SetSize = function(_, s) rec.tsize = s end,
                SetString = function(_, s)
                    assert(type(s) == "string" or type(s) == "number", "TextWidget:SetString espera texto")
                    rec.text = tostring(s)
                end,
                GetString = function() return rec.text end,
                SetColour = function(_, r, g, b, a)
                    assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetColour espera números")
                    rec.colour = { r, g, b, a or 1 }
                end,
                SetRegionSize = function(_, w, h)
                    assert(type(w) == "number" and type(h) == "number", "SetRegionSize espera dois números")
                    rec.rw, rec.rh = w, h
                end,
                ResetRegionSize = function() rec.rw, rec.rh = nil, nil end,
                GetRegionSize = function()
                    if rec.rw ~= nil then return rec.rw, rec.rh end
                    return measure()
                end,
                SetHAnchor = function(_, a) rec.halign = a end,
                SetVAnchor = function(_, a) rec.valign = a end,
                EnableWordWrap = function(_, v) rec.wrap = v end,
                EnableWhitespaceWrap = function() end,
                HasOverflow = const(false),
                SetHorizontalSqueeze = function(_, v) rec.squeeze = v end,
            })
        end,
        AddTextEditWidget = function()
            return component(rec, "TextEditWidget", {
                SetString = function(_, s) rec.text = tostring(s or "") end,
                GetString = function() return rec.text or "" end,
                OnTextInput = function(_, t) rec.text = (rec.text or "") .. t return true end,
                OnKeyDown = const(false),
                OnKeyUp = const(false),
                SetEditCursorPos = function() end,
                GetEditCursorPos = const(0),
            })
        end,
        AddAnimState = function()
            rec.kind = "anim"
            return component(rec, "AnimState", {
                SetBank = function(_, b) rec.bank = b end,
                SetBuild = function(_, b) rec.build = b end,
                PlayAnimation = function(_, a) rec.anim = a end,
                GetCurrentAnimationLength = const(1),
                GetCurrentAnimationTime = const(0),
                AnimDone = const(true),
                IsCurrentAnimation = const(false),
                GetVisualBB = function() return 0, 0, 1, 1 end,
                GetSkinBuild = const(""),
            })
        end,
        AddSoundEmitter = function()
            return component(rec, "SoundEmitter", {
                PlaySound = function(_, s) E.sounds[#E.sounds + 1] = s end,
                PlayingSound = const(false),
            })
        end,
        AddLight = function() return component(rec, "Light", {}) end,
        AddNetwork = function() return component(rec, "Network", {}) end,
        AddPhysics = function() return component(rec, "Physics", {}) end,
        AddPostProcessor = function() return component(rec, "PostProcessor", {}) end,
        AddFontManager = function() return component(rec, "FontManager", {}) end,
        AddMapLayerManager = function() return component(rec, "MapLayerManager", {}) end,
        AddShadowManager = function() return component(rec, "ShadowManager", {}) end,
        AddRoadManager = function() return component(rec, "RoadManager", {}) end,
        AddEnvelopeManager = function() return component(rec, "EnvelopeManager", {}) end,
        AddVideoWidget = function() return component(rec, "VideoWidget", { GetSize = function() return 1, 1 end, IsDone = const(true) }) end,
        AddTwitchOptions = function() return component(rec, "TwitchOptions", {}) end,
        AddGraphicsOptions = function()
            return component(rec, "GraphicsOptions", {
                IsSmallTexturesMode = const(false), IsBloomEnabled = const(true), IsDistortionEnabled = const(true),
                IsFullScreen = const(false), IsDynamicTreeShadowsEnabled = const(true), IsNetbookMode = const(false),
            })
        end,
        -- a sessão da conta Klei: E.account = { token, waiting, login(), logins }
        AddAccountManager = function()
            return component(rec, "AccountManager", {
                HasAuthToken = function() return E.account.token end,
                IsWaitingForResponse = function() return E.account.waiting end,
                Login = function(_, why)
                    E.account.logins[#E.account.logins + 1] = why
                    if E.account.login ~= nil then E.account.login() end
                end,
            })
        end,
    })
    by_userdata[ent] = rec
    return ent
end
E.rec_of = function(widget)
    return by_userdata[widget.inst.entity]
end

------------------------------------------------------------------
-- TheSim
------------------------------------------------------------------

local setting = {
    ["misc.controller_popup"] = "false",
    ["misc.warn_mods_enabled"] = "true",
}

-- buffer de texto em que o dumper.lua do jogo monta os arquivos de dados
local savebuf = {}

TheSim = engine_object("TheSim", {
    InitSaveString = function() savebuf = {} end,
    AppendSaveString = function(_, s) savebuf[#savebuf + 1] = tostring(s or "") end,
    RemoveLastCommaSaveString = function()
        if savebuf[#savebuf] == "," then savebuf[#savebuf] = nil end
    end,
    GetSaveString = function() return table.concat(savebuf) end,
    CreateEntity = function() return new_entity() end,
    GetTick = function() return E.tick end,
    GetStaticTick = function() return E.tick end,
    GetTickTime = const(1 / 30),
    GetRealTime = function() E.clock_ms = E.clock_ms + 0.01 return E.clock_ms end,
    GetScreenSize = function() return 1280, 720 end,
    GetAmbientColour = function() return 120, 120, 120 end,
    GetWindowSize = function() return 1280, 720 end,
    GetViewportSize = function() return 1280, 720 end,
    GetPosition = function() return 640, 360 end,
    GetScreenPos = function() return 640, 360 end,
    ProjectScreenPos = function() return 0, 0, 0 end,
    GetTimeScale = const(1),
    GetNumLaunches = const(2),
    GetNumberOfEntities = function()
        local n = 0
        for _ in pairs(entities) do n = n + 1 end
        return n
    end,
    FindEntities = function() return {} end,
    GetEntitiesAtScreenPoint = function() return {} end,
    GetSetting = function(_, a, b) return setting[a .. "." .. tostring(b)] end,
    SetSetting = function(_, a, b, v) setting[a .. "." .. b] = v end,
    GetLocalSetting = const(nil),
    GetPersistentString = function(_, name, cb)
        local v = E.storage[name]
        cb(v ~= nil, v)
    end,
    SetPersistentString = function(_, name, data, encode, cb)
        E.storage[name] = data
        if cb then cb(true) end
        return #data, #data
    end,
    GetPersistentStringInClusterSlot = function(_, slot, shard, name, cb)
        local v = E.storage["slot" .. tostring(slot) .. "/" .. tostring(shard) .. "/" .. name]
        cb(v ~= nil, v)
    end,
    SetPersistentStringInClusterSlot = function(_, slot, shard, name, data, encode, cb)
        E.storage["slot" .. tostring(slot) .. "/" .. tostring(shard) .. "/" .. name] = data
        if cb then cb(true) end
        return #data, #data
    end,
    ErasePersistentString = function(_, name, cb) E.storage[name] = nil if cb then cb(true) end end,
    CheckPersistentStringExists = function(_, name, cb) cb(E.storage[name] ~= nil) end,
    GetFileModificationTime = const("0"),
    ProfilerPush = function() end, ProfilerPop = function() end,
    LuaPrint = function(_, s) if E.on_print ~= nil then E.on_print(s) end end,
    GetModDirectoryNames = function()
        local out = {}
        local csv = host.list_mods()
        for name in csv:gmatch("[^\n]+") do out[#out + 1] = name end
        return out
    end,
    TryLockModDir = function() if E.dirlocked then return false end E.dirlocked = true return true end,
    UnlockModDir = function() E.dirlocked = false end,
    GetWorkshopVersion = function(_, name) return E.ws_versions[name] or "" end,
    UpdateWorkshopMod = function(_, name) E.updated[#E.updated + 1] = name end,
    SubscribeToMod = function(_, name) E.subscribed[#E.subscribed + 1] = name end,
    GetClientModsDownloading = function() return E.dl_client or {} end,
    GetServerModsDownloading = function() return E.dl_server or {} end,
    CanDownloadWorkshopMods = const(true),
    IsLoggedOn = const(true),
    ShouldWarnModsLoaded = const(false),
    StartWorkshopQuery = function() E.ws_query = (E.ws_query or 0) + 1 end,
    -- o motor só aceita endereços da Klei e deste computador; no resto, avisa no log e
    -- nunca chama cb (lista tirada do executável, versão 768999)
    QueryServer = function(_, url, cb, method, body)
        local host = url:match("^https?://([^/:]+)") or ""
        if not (host == "127.0.0.1" or host == "localhost" or host:find("%.klei%.com$") or host:find("%.kleientertainment%.com$")
            or host:find("amazonaws%.com$") or host == "d21wmy1ql1e52r.cloudfront.net" or host == "exemplo.invalid") then
            E.http_refused = (E.http_refused or 0) + 1
            print("Warning: SimLuaProxy::QueryServer() tried to access a URL not permitted by the game.")
            return
        end
        E.http[#E.http + 1] = { url = url, method = method, body = body, cb = cb }
        if E.http_reply ~= nil then
            cb(E.http_reply(url, method, body))
        end
    end,
    GetMOTDQueryURL = const("https://exemplo.invalid/motd"),
    AtlasContains = function(_, atlas, tex) return host.image_size(tostring(atlas), tostring(tex)) ~= nil end,
    GetSaveFiles = function() return {} end,
    ShouldInitDebugger = const(false),
    FeedbackEnabled = const(false),
    IsNetbookMode = const(false),
    IsSteamChinaClient = const(false),
    IsBorrowed = const(false),
    HasPlayerSkeletons = const(false),
    IsKeyDown = const(false),
    GetMouseButtonState = const(false),
    GetDigitalControl = const(false),
    GetAnalogControl = const(0),
    GetLightAtPoint = const(1),
    HasEnoughFreeDiskSpace = const(true),
    CanWriteConfigurationDirectory = const(true),
    CanReadConfigurationDirectory = const(true),
    HasValidLogFile = const(true),
    GetIsSplitScreen = const(false),
    GetDataCollectionSetting = const(true),
    GetCrashReportsEnabled = const(true),
    LoadPrefabs = function(_, t) E.loaded_prefabs = t end,
    ApplyLocalWordFilter = function(_, s) return s end,
    Reset = function() E.resets = E.resets + 1 end,
    Quit = function() E.quits = E.quits + 1 end,
    GetFolderForCloudSaveSlot = const(nil),
    GetNextCloudSaveSlot = const(1),
    GetUserHasLicenseForApp = const(false),
    LoadKlumpString = const(""),
    GetBuildDate = const("Dec 16 2026"),
    GetSteamIDNumber = const("0"),
    GetGameID = const("DST"),
    GetSteamAppID = const(322330),
})

------------------------------------------------------------------
-- demais objetos globais
------------------------------------------------------------------

TheNet = engine_object("TheNet", {
    IsDedicated = function() return E.dedicated end,
    IsServerPaused = const(false),
    GetIsServer = function() return not E.is_client end,
    GetIsMasterSimulation = function() return not E.is_client end,
    GetIsClient = function() return E.is_client end,
    GetServerIsClientHosted = const(true),
    IsOnlineMode = const(true),
    GetUserID = const("KU_teste"),
    GetLocalUserName = const("Jogador"),
    GetClientTable = function() return E.clients or {} end,
    GetPartyTable = function() return {} end,
    GetServerListings = function() return {} end,
    GetServerListingReadDirty = const(false),
    IsSearchingServers = const(false),
    GetFriendsList = function() return {} end,
    GetBlacklist = function() return {} end,
    GetServerName = function() return E.server_name or "" end,
    GetServerGameMode = const("survival"),
    GetDefaultGameMode = const("survival"),
    GetDefaultMaxPlayers = const(6),
    GetServerMaxPlayers = const(6),
    GetDefaultServerName = const(""),
    GetDefaultServerDescription = const(""),
    GetDefaultServerPassword = const(""),
    GetDefaultClanID = const(""),
    GetDefaultServerLanguage = const("portuguese"),
    IsNetIDPlatformValid = const(false),
    IsNetOverlayEnabled = const(false),
    GetChildProcessStatus = const(0),
    GetChildProcessError = const(0),
    ListSnapshots = function() return {} end,
    ListSnapshotsInClusterSlot = function() return {} end,
    GetPing = const(42),
    GetIsServerAdmin = function() return E.is_admin or false end,
    TryDefaultEncodeUserPath = const(false),
    GetLanguageCode = const("pt"),
    Talker = function() end,
    GetCountryCode = const("BR"),
    Announce = function() end,
    Disconnect = function() E.disconnected = true end,
    GetDeferredServerShutdownRequested = const(false),
})

TheConfig = engine_object("TheConfig", { IsEnabled = const(false), SetOptions = function() end })
TheSystemService = engine_object("TheSystemService", {
    IsStorageEnabled = const(true), IsStorageAvailable = const(true), IsAutosaveEnabled = const(true),
    GetLastOperation = const(0), IsDisplaySafeAreaAdjusted = const(true), IsBugReportRunning = const(false),
})
TheInputProxy = engine_object("TheInputProxy", {
    GetInputDeviceCount = const(1), IsInputDeviceConnected = const(true), IsInputDeviceEnabled = const(true),
    IsAnyControllerConnected = const(false), IsAnyControllerActive = const(false), HasMappingChanged = const(false),
    GetInputDeviceType = const(0), GetLastActiveControllerIndex = const(0),
    GetLocalizedControl = function() return 0, false, 0, 0 end, GetOSCursorPos = function() return 640, 360 end,
})
TheInventory = engine_object("TheInventory", {
    GetFullInventory = function() return {} end, CheckOwnership = const(false), CheckClientOwnership = const(false),
    CheckOwnershipGetLatest = function() return false, 0 end, HasSupportForOfflineSkins = const(true),
    HasDownloadedInventory = const(true), IsDownloadingInventory = const(false), GetCurrencyAmount = const(0),
    GetVirtualIAPCurrencyAmount = const(0), GetWXP = const(0), GetWXPLevel = const(0), GetKleiPointsAmount = const(0),
    GetUnlockableItems = function() return {} end, GetOwnedItemCount = const(0), GetOwnedItemCountForCommerce = const(0), GetUnopenedItems = function() return {} end,
    GetUnopenedEntitlementItems = function() return {} end, GetAllUnlockedAchievements = function() return {} end,
    GetClientGiftCount = const(0), GetLocalSkillTree = function() return {} end, GetLocalPlantRegistry = function() return {} end,
    GetLocalGenericKV = function() return {} end, GetLocalCookBook = function() return {} end, GetLocalScrapbook = function() return {} end,
})
TheItems = engine_object("TheItems", { GetIAPDefs = function() return {} end, GetWXPForLevel = const(0), GetLevelForWXP = const(0) })
TheLeaderboards = engine_object("TheLeaderboards", {})
TheShard = engine_object("TheShard", { GetShardId = const("1"), IsSecondary = const(false), IsMaster = const(true) })
TheRawImgui = engine_object("TheRawImgui", {})
TheDebugInput = engine_object("TheDebugInput", {})
Kleinfo = nil
KleiLoadLuaCount = 0

function kleiloadlua(filename)
    KleiLoadLuaCount = KleiLoadLuaCount + 1
    local text = host.read(filename)
    if text == nil then
        return nil
    end
    local fn, err = loadstring(text, "@" .. filename)
    if fn == nil then
        return err
    end
    return fn
end

ManifestManager = engine_object("ManifestManager", {})
function VisitURL(url) E.urls[#E.urls + 1] = url end
-- existe no disco, num databundle ou na pasta de um mod
function kleifileexists(filename) return host.exists(tostring(filename)) end
function smallhash(s)
    local h = 0
    for i = 1, #tostring(s) do h = (h * 33 + tostring(s):byte(i)) % 4294967296 end
    return h
end
hash = smallhash

-- utf8 do motor (o jogo acrescenta estes métodos às strings)
local function chars(s)
    local out = {}
    for c in tostring(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = c end
    return out
end
function utf8strlen(s) return #chars(s) end
function utf8substr(s, i, j)
    local c = chars(s)
    j = j or -1
    if i < 0 then i = #c + i + 1 end
    if j < 0 then j = #c + j + 1 end
    return table.concat(c, "", math.max(1, i), math.min(#c, j))
end
function utf8strtoupper(s) return s:upper() end
function utf8strtolower(s) return s:lower() end
function utf8char(n)
    if n < 128 then return string.char(n) end
    if n < 2048 then return string.char(192 + math.floor(n / 64), 128 + n % 64) end
    if n < 65536 then
        return string.char(224 + math.floor(n / 4096), 128 + math.floor(n / 64) % 64, 128 + n % 64)
    end
    return string.char(240 + math.floor(n / 262144), 128 + math.floor(n / 4096) % 64, 128 + math.floor(n / 64) % 64, 128 + n % 64)
end

------------------------------------------------------------------
-- relógio: avança o jogo de verdade (agendador, telas, componentes)
------------------------------------------------------------------

function E.advance(seconds, dt)
    dt = dt or 1 / 30
    local steps = math.max(1, math.floor(seconds / dt + 0.5))
    for _ = 1, steps do
        E.tick = E.tick + 1
        E.clock_ms = E.clock_ms + dt * 1000
        WallUpdate(dt)
        StaticUpdate(dt)
        Update(dt)
    end
end

------------------------------------------------------------------
-- funções soltas do executável
------------------------------------------------------------------

function stringidsorter(a, b) return tostring(a) < tostring(b) end
-- variáveis de rede: guardam o valor e avisam a entidade, sem rede nenhuma
for _, kind in ipairs({ "bool", "tinybyte", "smallbyte", "byte", "shortint", "ushortint", "int", "uint", "float",
    "hash", "string", "entity", "bytearray", "smallbytearray", "smallbyte_array", "event", "smallbytearray" }) do
    _G["net_" .. kind] = function(guid, name, dirty)
        local v = nil
        return {
            value = function() return v end,
            set = function(_, x) v = x end,
            set_local = function(_, x) v = x end,
            push = function() end,
            GetDebugString = function() return tostring(v) end,
        }
    end
end
function toarray(...) return { ... } end
function toarrayornil(...)
    if select("#", ...) == 0 then return nil end
    return { ... }
end
net_ushortarray = net_bytearray

local tile_groups = 0
TileGroupManager = engine_object("TileGroupManager", {
    AddTileGroup = function() tile_groups = tile_groups + 1 return tile_groups end,
})
MapLayerManager = engine_object("MapLayerManager", { CreateRenderLayer = const(1) })
ShadeRenderer = engine_object("ShadeRenderer", {})
TheGameService = engine_object("TheGameService", {})
TheHaptics = engine_object("TheHaptics", {})
PhysicsWaker = { SetMaxPhysicsRadius = function() end }
Entity = { AddNetwork = function() end }
for _, n in ipairs({ "AnimState", "SoundEmitter", "Transform", "Physics", "MiniMapEntity", "Light", "DynamicShadow", "Follower", "UITransform", "ImageWidget", "TextWidget", "Network" }) do
    _G[n] = _G[n] or {}
end
-- o jogo troca os.clock por este relógio de alta resolução (scripts/profiler.lua)
walltime = os.clock
WorldSim = TheSim
function kleiregistermods() end
-- arquivos de eventos encerrados não vêm no scripts.zip
function requireeventfile()
    local stub = {}
    return setmetatable(stub, { __index = function() return function() return stub end end })
end
