-- As telas da página da Oficina, em inglês, com mods inventados. Quem roda é o imagens.py.

local app, S

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function find(root, pred)
    if pred(root) then return root end
    for _, c in pairs(root.children or {}) do
        local f = find(c, pred)
        if f ~= nil then return f end
    end
end

local function click(root, label)
    T.ok(find(root, function(w) return w.onclick ~= nil and w.text ~= nil and w.text:GetString() == label end), "sem botão " .. label).onclick()
end

local function ent(prefab, tags)
    local inst = CreateEntity(prefab)
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.prefab = prefab
    for _, t in ipairs(tags or {}) do inst:AddTag(t) end
    return inst
end

-- os avisos do canto somem antes da foto
local function photo(name)
    ENGINE.advance(12)
    shot(name)
end

T.test("vitrine", function()
    local on = { ["workshop-9990001"] = true }
    for _, n in ipairs({ 101, 102, 103, 105, 107, 110 }) do on["workshop-" .. n] = true end
    boot_game({ enabled = on })
    app = require("ww_main").app
    open_menu()
    TheFrontEnd:PopScreen()
    TheWorld = ent("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    TheWorld.net = { components = { shardstate = { GetMasterSessionId = function() return "A" end } } }
    ThePlayer = ent("wilson", { "player" })
    ENGINE.server_name, ENGINE.is_client = "Friends' world", true
    local net = getmetatable(TheNet).__index
    net.GetServerListing = function() return { ip = "10.0.0.7", port = 10999 } end
    net.GetSessionIdentifier = function() return "A" end
    net.GetServerHasPassword = function() return false end
    net.GetIsHosting = function() return false end

    local store = app.store
    store:toggle_in("workshop-102", "groups", store:group_add("With friends"))
    store:toggle_in("workshop-102", "tags", "bosses")
    for _, n in ipairs({ 101, 102 }) do store:set("workshop-" .. n, "fav", true) end
    app:entries(true)
    app:open("mods")
    S = top()
    S.page:Select("workshop-102")
    photo("1-mods")

    S.page:Select("workshop-104")
    S.page:Toggle(S.page.entry)
    S:Apply()
    photo("2-reconnect")
    click(top(), "Cancel")

    -- a medição, com um mod pesado de propósito
    local heavy = loadstring("local s = ... return function() WW_BUSY(0.0021) end", "@../mods/workshop-105/scripts/numbers.lua")()
    local light = loadstring("local s = ... return function() WW_BUSY(0.0002) end", "@../mods/workshop-103/scripts/finder.lua")()
    local t = 5000
    rawset(_G, "walltime", function() t = t + 0.000002 return t end)
    rawset(_G, "WW_BUSY", function(s) t = t + s end)
    ThePlayer:DoPeriodicTask(0.1, heavy)
    ThePlayer:DoPeriodicTask(0.2, light)
    local Cmp = Class(function(self, inst) self.inst = inst end)
    function Cmp:OnUpdate() WW_BUSY(self.inst.cost) end
    for prefab, x in pairs({ wall_stone = { "structure", 0.0009 }, evergreen = { "tree", 0.0006 }, spider = { "monster", 0.0005 } }) do
        for _ = 1, 3 do
            local e = ent(prefab, { x[1] })
            e.cost = x[2]
            local c = Cmp(e)
            e.components.teste = c
            e:StartUpdatingComponent(c)
        end
    end
    app.settings:set("measure_seconds", 15)
    app:open("perf")
    click(top(), "Measure 15 s")
    for _ = 1, 1200 do
        t = t + 0.0095
        ENGINE.advance(0.0166, 0.0166)
        if not require("ww_game").perf_recording() then break end
    end
    if top() == nil or top().name ~= "WeaverScreen" then app:open("perf") end
    photo("3-performance")

    T.state_write("log/crashes.jsonl", ([[{"ts":%d,"culprit":"workshop-105","message":"attempt to index field 'inst' (a nil value)","file":"../mods/workshop-105/modmain.lua","line":42,"trace":"[string \"../mods/workshop-105/modmain.lua\"]:42: attempt to index field 'inst' (a nil value)\nLUA ERROR stack traceback:"}]]):format(os.time() - 9000) .. "\n")
    top():Open("diag")
    photo("5-diagnostics")
    top():Close()

    T.expect_error = true
    DisplayError('[string "../mods/workshop-105/modmain.lua"]:42: attempt to index field \'inst\' (a nil value)\nLUA ERROR stack traceback:\n    ../mods/workshop-105/modmain.lua:42 in (field) fn\n    scripts/scheduler.lua:186 in (method) OnTick')
    ENGINE.extra_roots = { global_error_widget }
    shot("4-crash")
end)
