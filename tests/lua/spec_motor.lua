-- Testes dos módulos ligados ao motor (ww_env, ww_game) com objetos falsos,
-- e verificação de sintaxe dos arquivos que só rodam dentro do jogo.

local U = require("ww_util")
local Store = require("ww_store")
local ww_env = require("ww_env")
local ww_game = require("ww_game")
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
            animstate = d.anim and {} or nil,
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
    T.eq(by["workshop-1"].enabled, false, "o estado do mundo não olha o KnownModIndex")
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
            { prefab = "torch", x = 1, z = 1, anim = true, light = true, net = true },
        }),
        ThePlayer = { IsValid = function(_) return true end, Transform = { GetWorldPosition = function(_) return 0, 0, 0 end } },
    })
    local c = ww_game.census(10)
    T.eq(c.total, 5, "inválido não conta")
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

T.test("game: sessão de medição atribui callbacks ao mod e fecha relatório", function()
    local clock = { now = 0 }
    clock.clock = function() return clock.now end
    -- função de um mod fictício: o nome do chunk define a origem
    local modfn = loadstring("return 1", "@../mods/fake_mod/scripts/heavy.lua")
    local sch = { ExecutePeriodic = function(self, period, fn) self.last = fn end }
    ww_game.bind({ scheduler = sch, Ents = ents_stub({ { prefab = "a", x = 0, z = 0 } }) })
    T.ok(ww_game.perf_begin("client", { clock = clock.clock }))
    T.eq(ww_game.perf_recording(), true)
    sch:ExecutePeriodic(5, modfn)
    T.ok(sch.last ~= nil, "a função foi embrulhada")
    for _ = 1, 60 do
        clock.now = clock.now + 1 / 60
        ww_game.perf_frame(1 / 60)
    end
    ww_game.perf_census(10)
    ww_game.perf_mem()
    sch.last() -- roda uma vez pelo embrulho, alimenta stats
    local rep, err = ww_game.perf_end({ game_version = "768736" })
    T.ok(rep ~= nil, tostring(err))
    T.eq(ww_game.perf_recording(), false)
    T.ok(rep.frame ~= nil and rep.frame.samples == 60)
    T.ok(rep.entities ~= nil and rep.entities.total == 1, "censo entrou no relatório")
    T.ok(rep.world ~= nil)
    T.eq(rep.game_version, "768736")
    local row = rep.mods_cpu[1]
    T.ok(row ~= nil and row.mod == "fake_mod", row and row.mod or "sem linha")
    T.ok(row.calls >= 1)
    T.ok(row.worst == "tarefa:heavy")
    local rep2 = ww_game.perf_end({})
    T.eq(rep2, nil)
    -- nova sessão zera o delta (não soma o que já foi medido)
    ww_game.bind({ scheduler = sch })
    ww_game.perf_begin("client", { clock = clock.clock })
    local rep3, err3 = ww_game.perf_end({})
    T.eq(rep3, nil, "sessão sem frames não gera relatório")
    T.ok(type(err3) == "string")
    T.eq(ww_game.perf_recording(), false)
end)

------------------------------------------------------------------
-- verificação de sintaxe dos arquivos só-de-jogo
------------------------------------------------------------------

T.test("motor: arquivos do jogo compilam (sintaxe Lua 5.1)", function()
    for _, rel in ipairs({ "modinfo.lua", "ww_ui.lua", "ww_screen.lua", "modmain.lua" }) do
        local path = WW_SCRIPTS_DIR .. "/" .. rel
        local f = io.open(path, "rb")
        if f then
            local text = f:read("*a")
            f:close()
            local fn, err = loadstring(text, "@" .. rel)
            T.ok(fn ~= nil, rel .. " não compila: " .. tostring(err))
        else
            T.ok(true, rel .. " ainda não existe (etapa futura)")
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
    T.eq(names, { "KEY_PANEL", "MENU_BUTTON", "POLL_INTERVAL", "CENSUS_INTERVAL", "DEEP_PROFILE" })
end)
