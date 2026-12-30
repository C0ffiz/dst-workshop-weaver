-- Testes dos módulos ligados ao motor (ww_env, ww_game) com objetos falsos,
-- e verificação de sintaxe dos arquivos que só rodam dentro do jogo.

local U = require("ww_util")
local Store = require("ww_store")
local ww_env = require("ww_env")
local ww_game = require("ww_game")
local Profiler = require("ww_profiler")
local Mods = require("ww_mods")

------------------------------------------------------------------
-- falsos do motor
------------------------------------------------------------------

local function fake_index(mods)
    -- mods: { [pasta] = { enabled, client, all, version, title, author, config, failed, bad } }
    local known = {}
    for name, m in pairs(mods) do
        known[name] = { enabled = m.enabled and true or false, disabled_bad = m.bad and true or false }
    end
    local idx = { calls = {} }
    function idx:IsModEnabled(n)
        return self.known[n] ~= nil and self.known[n].enabled or false
    end
    idx.known = known
    function idx:IsModForceEnabled(_) return false end
    function idx:IsModTempEnabled(_) return false end
    function idx:IsModTempDisabled(_) return false end
    function idx:IsModKnownBad(n) return self.known[n] ~= nil and self.known[n].disabled_bad or false end
    function idx:GetModInfo(n)
        local m = mods[n]
        if m == nil then
            return nil
        end
        return {
            name = m.title or n, version = m.version or "1.0", author = m.author or "",
            description = m.desc or "", client_only_mod = m.client and true or nil,
            all_clients_require_mod = m.all and true or nil,
            configuration_options = m.config, failed = m.failed and true or nil,
        }
    end
    function idx:Enable(n)
        self.known[n] = self.known[n] or {}
        self.known[n].enabled = true
        self.calls[#self.calls + 1] = "enable:" .. n
    end
    function idx:Disable(n)
        self.known[n] = self.known[n] or {}
        self.known[n].enabled = false
        self.calls[#self.calls + 1] = "disable:" .. n
    end
    function idx:Save() self.calls[#self.calls + 1] = "save" end
    function idx:UpdateModInfo() self.calls[#self.calls + 1] = "update" end
    return idx
end

local function fake_sim(dirs, ws, dl_client, dl_server)
    local sim = {
        dirs = dirs or {},
        ws = ws or {},
        dl_client = dl_client or {},
        dl_server = dl_server or {},
        calls = {},
        locked = false,
    }
    function sim:GetModDirectoryNames() return self.dirs end
    function sim:GetWorkshopVersion(n) return self.ws[n] or "" end
    function sim:GetClientModsDownloading() return self.dl_client end
    function sim:GetServerModsDownloading() return self.dl_server end
    function sim:TryLockModDir()
        self.locked = true
        self.calls[#self.calls + 1] = "lock"
        return true
    end
    function sim:UnlockModDir()
        self.locked = false
        self.calls[#self.calls + 1] = "unlock"
    end
    function sim:UpdateWorkshopMod(n) self.calls[#self.calls + 1] = "update:" .. n; return true end
    function sim:SubscribeToMod(n) self.calls[#self.calls + 1] = "sub:" .. n; return true end
    function sim:IsLoggedOn() return true end
    function sim:StartWorkshopQuery() self.calls[#self.calls + 1] = "query"; return true end
    return sim
end

local function fake_ssi(slots)
    -- slots: { [num] = { label, mods = { [pasta] = { enabled, configuration_options } } } }
    local ssi = { slots = slots or {}, calls = {} }
    function ssi:GetValidSlots()
        local out = {}
        for num in pairs(self.slots) do
            out[#out + 1] = num
        end
        table.sort(out)
        return out
    end
    function ssi:GetSlotServerData(slot) return { name = self.slots[slot].label } end
    function ssi:GetSlotEnabledServerMods(slot) return self.slots[slot].mods end
    function ssi:GetShardIndex(slot, shard)
        assert(shard == "Master", "só o Master é usado")
        if self.slots[slot] == nil then
            return nil
        end
        if self.slots[slot].shard == nil then
            local shard = { mods = self.slots[slot].mods, dirty = false }
            function shard:GetEnabledServerMods() return shard.mods end
            function shard:SetEnabledServerMods(mods)
                shard.mods = mods
                shard.dirty = true
                ssi.calls[#ssi.calls + 1] = "set:" .. slot
            end
            function shard:MarkDirty() shard.dirty = true end
            self.slots[slot].shard = shard
        end
        return self.slots[slot].shard
    end
    function ssi:Save() self.calls[#self.calls + 1] = "save" end
    return ssi
end

local function fake_mm(enabled)
    return { enabled = enabled or {}, GetEnabledModNames = function(_) return enabled or {} end }
end

local function ents_stub(defs)
    -- defs: { { prefab, asleep, anim, light, net, x, z } }
    local Ents = {}
    for i, d in ipairs(defs) do
        Ents[i] = {
            prefab = d.prefab,
            IsValid = function(_) return d.valid ~= false end,
            IsAsleep = function(_) return d.asleep and true or false end,
            AnimState = d.anim and {} or nil,
            widget = d.ui and {} or nil,
            Light = d.light and {} or nil,
            Network = d.net and {} or nil,
            Transform = d.x ~= nil and {
                GetWorldPosition = function(_) return d.x, 0, d.z end,
            } or nil,
        }
    end
    return Ents
end

------------------------------------------------------------------
-- ww_env
------------------------------------------------------------------

T.test("env: entradas no menu — origem, tipo, ativação e update do workshop", function()
    local idx = fake_index({
        ["workshop-1"] = { enabled = true, client = true, title = "Alfa", version = "1.0.9" },
        ["workshop-2"] = { version = "2.0", title = "Beta" },
        ["meu_mod"] = { client = true, version = "0.3", title = "Gamma" },
        ["wwb-ws2-x"] = { version = "2.0", title = "Branch" },
        ["dst-workshop-weaver"] = { client = true, version = "0.1.0", title = "Weaver" },
    })
    local sim = fake_sim({ "workshop-1", "workshop-2", "meu_mod", "wwb-ws2-x", "dst-workshop-weaver" },
        { ["workshop-1"] = "1.1.0" }, { { modname = "workshop-2", version = "2.0" } }, {})
    local ssi = fake_ssi({ [1] = { label = "Mundo 1", mods = { ["workshop-2"] = { enabled = true } } } })
    ww_env.bind({ TheSim = sim, KnownModIndex = idx, ShardSaveGameIndex = ssi })
    local list = ww_env.entries(nil, "frontend")
    local by = Mods.by_name(list)
    T.eq(#list, 5)
    local alfa = by["workshop-1"]
    T.eq(alfa.kind, "client")
    T.eq(alfa.source, "workshop")
    T.eq(alfa.enabled, true)
    T.eq(alfa.out_of_date, true, "workshop 1.1.0 x instalada 1.0.9")
    T.eq(alfa.ws_version, "1.1.0")
    T.eq(alfa.downloading, false)
    local beta = by["workshop-2"]
    T.eq(beta.kind, "server")
    T.eq(beta.enabled, true, "ligado no mundo 1")
    T.ok(beta.in_slots ~= nil and beta.in_slots[1] == true)
    T.eq(beta.downloading, true)
    T.eq(by["meu_mod"].source, "local")
    T.eq(by["wwb-ws2-x"].source, "branch")
    T.eq(by["dst-workshop-weaver"].source, "weaver")
    T.eq(alfa._search ~= nil, true)
end)

T.test("env: catálogo do jogador entra na entrada e afeta a ordenação", function()
    local idx = fake_index({
        ["workshop-1"] = { client = true, title = "Alfa" },
        ["workshop-2"] = { title = "Beta" },
    })
    ww_env.bind({ TheSim = fake_sim({ "workshop-1", "workshop-2" }), KnownModIndex = idx })
    local store = Store.new(U.fs(WW_TEST_TMP .. "/env_cat/"))
    store:set("workshop-2", "fav", true)
    store:toggle_in("workshop-2", "tags", "hud")
    store:set("workshop-2", "order", 3)
    local list = ww_env.entries(store, "frontend")
    T.eq(list[1].name, "workshop-2", "favorito vem primeiro")
    T.eq(list[1].fav, true)
    T.eq(list[1].tags, { "hud" })
    T.eq(list[1].order, 3)
    T.eq(list[2].fav, false)
end)

T.test("env: dentro do mundo usa o ModManager; estado ruim e falha aparecem", function()
    local idx = fake_index({
        ["workshop-1"] = { client = true, title = "Alfa", bad = true },
        ["workshop-2"] = { title = "Beta", failed = true },
        ["workshop-3"] = { title = "Gama" },
    })
    ww_env.bind({
        TheSim = fake_sim({ "workshop-1", "workshop-2", "workshop-3" }),
        KnownModIndex = idx,
        ModManager = fake_mm({ "workshop-3" }),
    })
    local list = ww_env.entries(nil, "world")
    local by = Mods.by_name(list)
    T.eq(by["workshop-3"].enabled, true)
    T.eq(by["workshop-3"].loaded, true)
    T.eq(by["workshop-1"].enabled, false)
    T.eq(Mods.status(by["workshop-1"]), "bad")
    T.eq(Mods.status(by["workshop-2"]), "bad", "load_failed também")
    T.eq(Mods.status(by["workshop-3"]), "on")
end)

T.test("env: mundos com rótulo e mapa de mods", function()
    local ssi = fake_ssi({ [2] = { label = "Base eterna", mods = { ["workshop-9"] = { enabled = true } } } })
    ww_env.bind({ ShardSaveGameIndex = ssi })
    local slots = ww_env.world_slots()
    T.eq(#slots, 1)
    T.eq(slots[1].slot, 2)
    T.eq(slots[1].label, "Base eterna")
    T.ok(slots[1].mods["workshop-9"] ~= nil)
    ww_env.bind({ ShardSaveGameIndex = nil })
    T.eq(#ww_env.world_slots(), 0)
end)

T.test("env: sem motor não quebra", function()
    ww_env.bind({})
    T.eq(#ww_env.entries(nil, "frontend"), 0)
    T.eq(#ww_env.world_slots(), 0)
end)

------------------------------------------------------------------
-- ww_game
------------------------------------------------------------------

T.test("game: ligar e desligar mod de cliente grava no índice", function()
    local idx = fake_index({ ["workshop-1"] = { client = true } })
    ww_game.bind({ KnownModIndex = idx })
    T.ok(ww_game.set_client_enabled("workshop-1", true))
    T.ok(U.contains(idx.calls, "enable:workshop-1"))
    T.ok(U.contains(idx.calls, "save"))
    T.ok(ww_game.set_client_enabled("workshop-1", false))
    T.ok(U.contains(idx.calls, "disable:workshop-1"))
end)

T.test("game: mod de servidor por mundo lê, altera e grava", function()
    local ssi = fake_ssi({ [1] = { label = "M", mods = { ["workshop-5"] = { enabled = true } } } })
    ww_game.bind({ ShardSaveGameIndex = ssi })
    T.ok(ww_game.set_slot_mod(1, "workshop-7", true, { OPT = 1 }))
    T.eq(ssi.slots[1].shard.mods["workshop-7"], { enabled = true, configuration_options = { OPT = 1 } })
    T.eq(ssi.slots[1].shard.mods["workshop-5"], { enabled = true }, "os outros permanecem")
    T.ok(ssi.calls[#ssi.calls] == "save")
    T.ok(ww_game.set_slot_mod(1, "workshop-5", false))
    T.eq(ssi.slots[1].shard.mods["workshop-5"], nil)
    T.eq(ssi.slots[1].shard.dirty, true)
    local ok, err = ww_game.set_slot_mod(9, "workshop-1", true)
    T.eq(ok, false)
    T.ok(type(err) == "string")
end)

T.test("game: workshop e leitura de modinfo", function()
    local idx = fake_index({})
    local sim = fake_sim({}, {})
    ww_game.bind({ TheSim = sim, KnownModIndex = idx })
    T.ok(ww_game.update_workshop_mod("workshop-1"))
    T.ok(U.contains(sim.calls, "update:workshop-1"))
    T.ok(ww_game.subscribe("workshop-2"))
    T.ok(ww_game.workshop_query())
    T.ok(U.contains(sim.calls, "query"))
    T.ok(ww_game.refresh_mod_info())
    T.ok(U.contains(sim.calls, "lock") and U.contains(sim.calls, "unlock"))
    T.eq(sim.locked, false, "destravou no fim")
end)

T.test("game: censo de entidades com distância e mais numerosos", function()
    ww_game.bind({
        Ents = ents_stub({
            { prefab = "evergreen", x = 0, z = 0 },
            { prefab = "evergreen", x = 5, z = 0, asleep = true },
            { prefab = "rabbit", x = 8, z = 0, anim = true },
            { prefab = "campfire", x = 100, z = 0, light = true, net = true },
            { prefab = "invalid", valid = false },
            { ui = true }, { ui = true },
            { prefab = "torch", x = 1, z = 1, anim = true, light = true, net = true },
        }),
        ThePlayer = { IsValid = function(_) return true end, Transform = { GetWorldPosition = function(_) return 0, 0, 0 end } },
    })
    local c = ww_game.census(10)
    T.eq(c.total, 5, "inválido e interface não contam")
    T.eq(c.ui, 2)
    T.eq(c.awake, 4)
    T.eq(c.animated, 2, "acordados com animstate")
    T.eq(c.lights, 2)
    T.eq(c.networked, 2)
    T.eq(c.near, 4, "raio 10 pega 0,0 / 5,0 / 8,0 / 1,1")
    T.eq(c.top[1], { prefab = "evergreen", n = 2 })
    T.ok(c.top[2].prefab == "rabbit" or c.top[2].prefab == "campfire" or c.top[2].prefab == "torch")
end)

T.test("game: estado do mundo lê TheWorld e TheNet", function()
    ww_game.bind({
        TheWorld = { state = { cycles = 11, season = "winter", phase = "day" } },
        TheNet = {
            GetServerName = function(_) return "Servidor X" end,
            GetClientTable = function(_) return { {}, {} } end,
        },
    })
    local w = ww_game.world_state()
    T.eq(w.day, 12)
    T.eq(w.season, "winter")
    T.eq(w.players, 2)
    T.eq(w.name, "Servidor X")
    ww_game.bind({})
    T.ok(next(ww_game.world_state()) == nil)
end)

T.test("game: atribuição por origem do arquivo", function()
    T.eq(ww_game.mod_from_source("@../mods/workshop-1/scripts/x.lua"), "workshop-1")
    T.eq(ww_game.mod_from_source("mods\\workshop-2\\a.lua"), "workshop-2")
    T.eq(ww_game.mod_from_source("=@main.lua"), "game")
    T.eq(ww_game.mod_from_source(nil), "game")
    T.eq(ww_game.file_from_source("@../mods/workshop-1/scripts/x.lua"), "x")
    T.eq(ww_game.file_from_source("=spec"), "?")
end)

T.test("game: sessão de medição atribui o tempo ao mod e desfaz os ganchos", function()
    local clock = { now = 0 }
    clock.clock = function() return clock.now end
    -- função de um mod fictício: o nome do chunk define a origem
    WW_TEST_WORK = function() clock.now = clock.now + 0.012 end
    local modfn = loadstring("WW_TEST_WORK() return 1, nil, 3", "@../mods/fake_mod/scripts/heavy.lua")
    local gamefn = loadstring("return 7", "@scripts/x.lua")
    local old_task = { fn = modfn }
    local sch = { attime = { [5] = { [old_task] = true } } }
    sch.ExecutePeriodic = function(self, period, fn) return { fn = fn } end
    local original = sch.ExecutePeriodic
    ww_game.bind({ scheduler = sch, Ents = ents_stub({ { prefab = "a", x = 0, z = 0 } }) })
    T.ok(ww_game.perf_begin("client", { clock = clock.clock }))
    T.eq(ww_game.perf_recording(), true)
    T.ok(old_task.fn ~= modfn, "tarefa que já existia também é medida")
    local new_task = sch:ExecutePeriodic(5, modfn)
    T.ok(new_task.fn ~= modfn, "tarefa nova é medida")
    local other = sch:ExecutePeriodic(5, gamefn)
    for _ = 1, 60 do
        clock.now = clock.now + 1 / 60
        ww_game.perf_frame(1 / 60)
    end
    ww_game.perf_census(10)
    ww_game.perf_mem()
    local a, b, c = old_task.fn()
    T.ok(a == 1 and b == nil and c == 3, "todos os retornos passam pelo embrulho")
    new_task.fn()
    T.eq(other.fn(), 7)
    ww_game.perf_frame(1 / 60)
    local rep, err = ww_game.perf_end({ game_version = "768736", titles = { fake_mod = "Mod Falso" } })
    T.ok(rep ~= nil, tostring(err))
    T.eq(ww_game.perf_recording(), false)
    T.eq(old_task.fn, modfn, "a tarefa volta ao original")
    T.eq(new_task.fn, modfn)
    T.eq(sch.ExecutePeriodic, original, "o agendador volta ao original")
    T.eq(rep.frame.samples, 61)
    T.eq(rep.entities.total, 1, "censo entrou no relatório")
    T.eq(rep.game_version, "768736")
    local row = rep.mods_cpu[1]
    T.eq(row.mod, "fake_mod")
    T.eq(row.title, "Mod Falso")
    T.eq(row.calls, 2)
    T.eq(row.spikes, 2, "12 ms conta como pico")
    T.eq(row.worst, "task:heavy")
    T.eq(ww_game.perf_end({}), nil)
    -- sessão nova começa do zero
    ww_game.perf_begin("client", { clock = clock.clock })
    local rep3, err3 = ww_game.perf_end({})
    T.eq(rep3, nil, "sessão sem frames não gera relatório")
    T.ok(type(err3) == "string")
    WW_TEST_WORK = nil
end)

T.test("profiler: fases do quadro, componentes por categoria e mod oculto", function()
    local clock = { now = 0 }
    local tick = function(ms) clock.now = clock.now + ms / 1000 end
    local index = { ProfilerPush = function() end, ProfilerPop = function() end }
    local sim = setmetatable({}, { __index = index })
    local push0, pop0 = index.ProfilerPush, index.ProfilerPop
    local Cmp = { OnUpdate = loadstring("WW_TEST_TICK(2)", "@../mods/workshop-9/scripts/components/pesado.lua") }
    Cmp.__index = Cmp
    WW_TEST_TICK = tick
    local function ent(tags)
        return { prefab = "x", components = {}, HasTag = function(_, t) return tags[t] == true end }
    end
    local wall = ent({ structure = true })
    local cmp = setmetatable({ inst = wall }, Cmp)
    wall.updatecomponents = { [cmp] = "pesado" }
    local onupdate = Cmp.OnUpdate
    require("ww_g").bind({ TheSim = sim, UpdatingEnts = { wall } })
    T.ok(Profiler.start({ clock = function() return clock.now end }))
    for _ = 1, 10 do
        sim:ProfilerPush("RPC queue") tick(1) sim:ProfilerPop()
        sim:ProfilerPush("updating components")
        cmp:OnUpdate(0.1)
        sim:ProfilerPush("LuaSG") tick(1) sim:ProfilerPop()
        sim:ProfilerPop()
        tick(16) -- motor
    end
    local raw = Profiler.stop()
    T.eq(index.ProfilerPush, push0, "marcas de fase devolvidas")
    T.eq(index.ProfilerPop, pop0)
    T.eq(Cmp.OnUpdate, onupdate, "classe do componente devolvida")
    local rep = Profiler.report(raw)
    T.near(rep.budget.frame_ms, 20, 0.01)
    T.near(rep.budget.lua_pct + rep.budget.engine_pct, 100, 0.01)
    T.ok(rep.budget.engine_pct > 70, "o motor é o que sobra")
    T.eq(rep.budget.phases[1].label, "Componentes", "2 ms por quadro, sem contar a fase de dentro")
    T.eq(rep.categories[1].id, "structure")
    T.eq(rep.mods_cpu[1].mod, "workshop-9")
    T.eq(rep.mods_cpu[1].worst, "component:pesado")
    local hidden = Profiler.report(raw, { ["workshop-9"] = true })
    T.eq(hidden.mods_cpu[1].mod, "(oculto)", "mod excluído das IAs não aparece pelo nome")
    T.eq(hidden.mods_cpu[1].worst, "?")
    WW_TEST_TICK = nil
    require("ww_g").bind(nil)
end)

------------------------------------------------------------------
-- verificação de sintaxe dos arquivos só-de-jogo
------------------------------------------------------------------

T.test("profiler: mod que embrulha outro recebe só o tempo próprio, e tudo volta ao lugar", function()
    local now = 0
    TEST_SPEND = function(ms) now = now + ms / 1000 end
    local function from(file, code) return assert(loadstring(code, "@../mods/" .. file))() end
    -- a classe é do mod_dono; o mod_medidor embrulha e o mod_hud embrulha por cima
    local Panel = from("mod_dono/scripts/widgets/painel.lua", [[
        local C = { _ctor = function() end }
        C.__index = C
        function C:OnUpdate(dt) TEST_SPEND(6) return "do dono", dt end
        return C]])
    local original = Panel.OnUpdate
    TEST_PANEL = Panel
    from("mod_medidor/modmain.lua", "local fn = TEST_PANEL.OnUpdate TEST_PANEL.OnUpdate = function(...) TEST_SPEND(1) return fn(...) end")
    from("mod_hud/modmain.lua", "local old = TEST_PANEL.OnUpdate local ajuda = tostring TEST_PANEL.OnUpdate = function(...) TEST_SPEND(2) ajuda(1) return old(...) end")
    local wrapped = Panel.OnUpdate
    local w = setmetatable({ name = "Painel" }, Panel)
    local real = rawget(_G, "TheFrontEnd")
    rawset(_G, "TheFrontEnd", { updating_widgets = { [w] = true } })
    T.ok(Profiler.start({ clock = function() return now end }))
    for _ = 1, 10 do
        local a, b = w:OnUpdate(0.1)
        T.eq({ a, b }, { "do dono", 0.1 })
    end
    local r = Profiler.report(Profiler.stop())
    rawset(_G, "TheFrontEnd", real)
    local ms = {}
    for _, m in ipairs(r.mods_cpu) do ms[m.id] = math.floor(m.pct + 0.5) end
    -- 6, 2 e 1 de um total de 9
    T.eq(ms, { mod_dono = 67, mod_hud = 22, mod_medidor = 11 })
    T.eq(Panel.OnUpdate, wrapped)
    local _, inner = debug.getupvalue(wrapped, 1)
    if type(inner) ~= "function" or inner == tostring then _, inner = debug.getupvalue(wrapped, 2) end
    local found = false
    for i = 1, 5 do local _, v = debug.getupvalue(inner, i) found = found or v == original end
    T.ok(found, "a original voltou para dentro do embrulho")
    TEST_SPEND, TEST_PANEL = nil, nil
end)

T.test("motor: arquivos do jogo compilam (sintaxe Lua 5.1)", function()
    for _, rel in ipairs({ "../modinfo.lua", "../modmain.lua", "ww_main.lua", "ww_ui.lua", "ww_screen.lua", "ww_hud.lua" }) do
        local path = WW_SCRIPTS_DIR .. "/" .. rel
        local f = io.open(path, "rb")
        if f then
            local text = f:read("*a")
            f:close()
            local fn, err = loadstring(text, "@" .. rel)
            T.ok(fn ~= nil, rel .. " não compila: " .. tostring(err))
        else
            T.ok(false, rel .. " não encontrado")
        end
    end
end)

T.test("motor: modinfo executa em ambiente limpo e define os campos mínimos", function()
    local f = io.open(WW_SCRIPTS_DIR .. "/../modinfo.lua", "rb")
    if f == nil then
        T.ok(false, "modinfo.lua não encontrado")
        return
    end
    local text = f:read("*a")
    f:close()
    local fn = assert(loadstring(text, "@modinfo.lua"))
    local env = { ChooseTranslationTable = function(t) return t[1] end, locale = "pt" }
    setfenv(fn, env)
    fn()
    T.eq(env.name, "Workshop Weaver")
    T.eq(env.api_version, 10)
    T.eq(env.client_only_mod, true)
    T.eq(env.all_clients_require_mod, false)
    T.ok(type(env.version) == "string" and #env.version > 0)
    T.ok(type(env.description) == "string" and #env.description > 0)
    T.ok(type(env.configuration_options) == "table")
    local names = {}
    for _, opt in ipairs(env.configuration_options) do
        T.ok(type(opt.name) == "string" and #opt.name > 0, "opção sem name")
        T.ok(opt.default ~= nil, "opção sem default: " .. tostring(opt.name))
        names[#names + 1] = opt.name
    end
    T.eq(names, { "KEY_PANEL", "MENU_BUTTON" })
end)
