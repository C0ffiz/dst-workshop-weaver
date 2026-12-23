-- ww_game: ações no motor (ligar/desligar, workshop, mundos) e as medições
-- dentro do jogo. Toda função devolve (ok, resultado|erro) e nunca propaga
-- erro: chame sempre dentro de U.safe. Testável: ww_game.bind() injeta falsos.

local U = require("ww_util")
local Perf = require("ww_perf")

local G = type(GLOBAL) == "table" and GLOBAL or _G

local WG = { overrides = {} }

-- Substitui por inteiro (não mescla): cada teste começa do zero.
function WG.bind(t)
    WG.overrides = {}
    for k, v in pairs(t or {}) do
        WG.overrides[k] = v
    end
end

local function game(k)
    return WG.overrides[k] ~= nil and WG.overrides[k] or G[k]
end

------------------------------------------------------------------
-- atribuição de origem pelo caminho do arquivo
------------------------------------------------------------------

local SRC_MOD = "mods[/\\]([^/\\]+)"
local SRC_FILE = "([^/\\]+)%.lua"

function WG.mod_from_source(src)
    return tostring(src or "?"):match(SRC_MOD) or "game"
end

function WG.file_from_source(src)
    return tostring(src or "?"):match(SRC_FILE) or "?"
end

------------------------------------------------------------------
-- ações de gerenciamento
------------------------------------------------------------------

-- trava a pasta de mods, relê os modinfo e destrava (padrão da tela de mods).
function WG.refresh_mod_info()
    local sim, idx = game("TheSim"), game("KnownModIndex")
    if sim == nil or idx == nil then
        return false, "sem motor"
    end
    local locked = false
    local ok, err = pcall(function()
        locked = sim:TryLockModDir() and true or false
        idx:UpdateModInfo()
    end)
    if locked then
        pcall(sim.UnlockModDir, sim)
    end
    return ok, err
end

function WG.set_client_enabled(name, on)
    local idx = game("KnownModIndex")
    if idx == nil then
        return false, "sem KnownModIndex"
    end
    local ok, err
    if on then
        ok, err = pcall(idx.Enable, idx, name)
    else
        ok, err = pcall(idx.Disable, idx, name)
    end
    if not ok then
        return false, err
    end
    return pcall(idx.Save, idx)
end

-- liga/desliga um mod de servidor num mundo (slot). O formato do mapa é o
-- mesmo do modoverrides.lua (ver ShardSaveIndex:SetEnabledServerMods).
function WG.set_slot_mod(slotnum, modname, on, config)
    local ssi = game("ShardSaveGameIndex")
    if ssi == nil then
        return false, "sem ShardSaveGameIndex"
    end
    local ok, shard = pcall(ssi.GetShardIndex, ssi, slotnum, "Master")
    if not ok or shard == nil then
        return false, "mundo sem shard Master"
    end
    local ok2, mods = pcall(shard.GetEnabledServerMods, shard)
    if not ok2 or type(mods) ~= "table" then
        mods = {}
    end
    mods = U.deep_copy(mods)
    if on then
        mods[modname] = { enabled = true, configuration_options = config or {} }
    else
        mods[modname] = nil
    end
    local ok3, err3 = pcall(shard.SetEnabledServerMods, shard, mods)
    if not ok3 then
        return false, err3
    end
    pcall(shard.MarkDirty, shard)
    return pcall(ssi.Save, ssi)
end

function WG.update_workshop_mod(name)
    local sim = game("TheSim")
    if sim == nil or type(sim.UpdateWorkshopMod) ~= "function" then
        return false, "sem TheSim"
    end
    return pcall(sim.UpdateWorkshopMod, sim, name)
end

function WG.subscribe(name)
    local sim = game("TheSim")
    if sim == nil or type(sim.SubscribeToMod) ~= "function" then
        return false, "sem TheSim"
    end
    return pcall(sim.SubscribeToMod, sim, name)
end

function WG.workshop_query()
    local sim = game("TheSim")
    if sim == nil or type(sim.StartWorkshopQuery) ~= "function" then
        return false, "sem TheSim"
    end
    local ok, logged = pcall(sim.IsLoggedOn, sim)
    if ok and logged then
        return pcall(sim.StartWorkshopQuery, sim)
    end
    return true -- sem login não é erro; só não há como consultar
end

function WG.failed_loads()
    local mm = game("ModManager")
    if mm == nil or type(mm.failedmods) ~= "table" then
        return {}
    end
    local out = {}
    for _, f in ipairs(mm.failedmods) do
        if type(f) == "table" and f.name then
            out[#out + 1] = { name = f.name, error = tostring(f.error or "") }
        end
    end
    return out
end

------------------------------------------------------------------
-- estado do mundo e censo de entidades
------------------------------------------------------------------

function WG.world_state()
    local out = {}
    local w = game("TheWorld")
    if w ~= nil and type(w.state) == "table" then
        out.day = type(w.state.cycles) == "number" and (w.state.cycles + 1) or nil
        out.season = w.state.season
        out.phase = w.state.phase
    end
    local net = game("TheNet")
    if net ~= nil and type(net.GetServerName) == "function" then
        local ok, name = pcall(net.GetServerName, net)
        if ok then
            out.name = name or ""
        end
    end
    if net ~= nil and type(net.GetClientTable) == "function" then
        local ok, clients = pcall(net.GetClientTable, net)
        if ok and type(clients) == "table" then
            out.players = #clients
        end
    end
    return out
end

-- c = { total, awake, animated, lights, networked, near, top }
-- animated é aproximado: tem animstate e está acordado.
function WG.census(radius)
    local ents = G.Ents or game("Ents")
    if ents == nil then
        return nil
    end
    radius = radius or 30
    local total, awake, animated, lights, networked, near = 0, 0, 0, 0, 0, 0
    local by_prefab = {}
    local px, pz = nil, nil
    local player = game("ThePlayer")
    if player ~= nil and player.IsValid and player:IsValid() and player.Transform ~= nil then
        local ok, x, _, z = pcall(player.Transform.GetWorldPosition, player.Transform)
        if ok and x ~= nil then
            px, pz = x, z
        end
    end
    for _, inst in pairs(ents) do
        if type(inst) == "table" and inst.IsValid and inst:IsValid() then
            total = total + 1
            if inst.IsAsleep and not inst:IsAsleep() then
                awake = awake + 1
                if inst.animstate ~= nil then
                    animated = animated + 1
                end
            end
            if inst.Light ~= nil then
                lights = lights + 1
            end
            if inst.Network ~= nil then
                networked = networked + 1
            end
            if px ~= nil and inst.Transform ~= nil then
                local ok, x, _, z = pcall(inst.Transform.GetWorldPosition, inst.Transform)
                if ok and x ~= nil then
                    local dx, dz = x - px, z - pz
                    if dx * dx + dz * dz <= radius * radius then
                        near = near + 1
                    end
                end
            end
            local p = inst.prefab
            if p ~= nil then
                by_prefab[p] = (by_prefab[p] or 0) + 1
            end
        end
    end
    local top = {}
    for prefab, n in pairs(by_prefab) do
        top[#top + 1] = { prefab = prefab, n = n }
    end
    table.sort(top, function(a, b)
        return a.n > b.n
    end)
    for i = #top, 11, -1 do
        top[i] = nil
    end
    return U.mark_array({
        total = total, awake = awake, animated = animated,
        lights = lights, networked = networked, near = near,
        top = U.mark_array(top),
    })
end

------------------------------------------------------------------
-- perfilador de callbacks (atribuição por mod, padrão do claude_bridge)
------------------------------------------------------------------

local stats = {} -- key -> { mod, file, t, n, max, spikes }
local stats_snapshot = nil
local profiler_installed = false

local function timed(fn, kind)
    local dbg = G.debug
    local src = "?"
    if dbg ~= nil and type(dbg.getinfo) == "function" then
        local ok, info = pcall(dbg.getinfo, fn, "S")
        src = ok and info and info.source or "?"
    end
    local mod = WG.mod_from_source(src)
    local file = kind .. ":" .. WG.file_from_source(src)
    local key = mod .. "|" .. file
    return function(a, b, c, d, e, f)
        local t0 = os.clock()
        local r1, r2, r3, r4, r5, r6 = fn(a, b, c, d, e, f)
        local dt = os.clock() - t0
        local s = stats[key]
        if s == nil then
            s = { mod = mod, file = file, t = 0, n = 0, max = 0, spikes = 0 }
            stats[key] = s
        end
        s.t = s.t + dt
        s.n = s.n + 1
        if dt > s.max then
            s.max = dt
        end
        if dt >= 0.010 then
            s.spikes = s.spikes + 1
        end
        return r1, r2, r3, r4, r5, r6
    end
end

local function wrap_onupdate(obj)
    local cls = getmetatable(obj)
    if type(cls) ~= "table" or rawget(cls, "ww_prof") then
        return obj
    end
    local fn = rawget(cls, "OnUpdate")
    if type(fn) ~= "function" then
        return obj
    end
    rawset(cls, "ww_prof", true)
    rawset(cls, "OnUpdate", timed(fn, obj._ww_kind or "update"))
    return obj
end

local function install_profiler()
    if profiler_installed then
        return
    end
    local sch = game("scheduler")
    if sch ~= nil and rawget(sch, "ww_prof") ~= true then
        rawset(sch, "ww_prof", true)
        local oldP, oldT = sch.ExecutePeriodic, sch.ExecuteInTime
        sch.ExecutePeriodic = function(self, period, fn, ...)
            if type(fn) == "function" then
                fn = timed(fn, "tarefa")
            end
            return oldP(self, period, fn, ...)
        end
        sch.ExecuteInTime = function(self, t, fn, ...)
            if type(fn) == "function" then
                fn = timed(fn, "tarefa")
            end
            return oldT(self, t, fn, ...)
        end
    end
    local ES = game("EntityScript")
    if ES ~= nil and rawget(ES, "ww_prof") ~= true then
        rawset(ES, "ww_prof", true)
        local oldS = ES.StartUpdatingComponent
        ES.StartUpdatingComponent = function(self, cmp, ...)
            if type(cmp) == "table" then
                local cls = getmetatable(cmp)
                if type(cls) == "table" and rawget(cls, "OnUpdate") ~= nil and rawget(cls, "ww_prof") ~= true then
                    cls._ww_kind = "update"
                    wrap_onupdate(cmp)
                end
            end
            return oldS(self, cmp, ...)
        end
    end
    local fe = game("TheFrontEnd")
    if fe ~= nil and rawget(fe, "ww_prof") ~= true then
        rawset(fe, "ww_prof", true)
        local oldW = fe.StartUpdatingWidget
        fe.StartUpdatingWidget = function(self, w, ...)
            if type(w) == "table" then
                local cls = getmetatable(w)
                if type(cls) == "table" and rawget(cls, "OnUpdate") ~= nil and rawget(cls, "ww_prof") ~= true then
                    cls._ww_kind = "UI"
                    wrap_onupdate(w)
                end
            end
            return oldW(self, w, ...)
        end
    end
    profiler_installed = true
end

------------------------------------------------------------------
-- amostragem da pilha Lua (medição profunda, opcional)
------------------------------------------------------------------

local deep = { on = false }

local function deep_start()
    if deep.on then
        return
    end
    local dbg = G.debug
    if dbg == nil or type(dbg.sethook) ~= "function" then
        return
    end
    deep.on = true
    deep.self, deep.any, deep.src = {}, {}, {}
    deep.prev = (type(dbg.gethook) == "function") and dbg.gethook() or nil
    dbg.sethook(function()
        local info = dbg.getinfo(2, "S")
        if info == nil then
            return
        end
        local top = WG.mod_from_source(info.source)
        deep.self[top] = (deep.self[top] or 0) + 1
        local sc = deep.src[top]
        if sc == nil then
            sc = {}
            deep.src[top] = sc
        end
        sc[info.source] = (sc[info.source] or 0) + 1
        for lvl = 3, 4 do
            local up = dbg.getinfo(lvl, "S")
            if up ~= nil then
                local m = WG.mod_from_source(up.source)
                deep.any[m] = (deep.any[m] or 0) + 1
            end
        end
    end, "", 250000)
end

local function deep_stop()
    if not deep.on then
        return nil
    end
    local dbg = G.debug
    deep.on = false
    if dbg ~= nil and type(dbg.sethook) == "function" then
        pcall(dbg.sethook, type(deep.prev) == "function" and deep.prev or nil)
    end
    local total = 0
    for _, n in pairs(deep.self) do
        total = total + n
    end
    deep.self, deep.any, deep.src = {}, {}, {}
    if total == 0 then
        return nil
    end
    local rows = {}
    for mod, n in pairs(deep.self) do
        rows[#rows + 1] = {
            mod = mod,
            self_pct = n / total * 100,
            incl_pct = (deep.any[mod] or 0) / total * 100,
        }
    end
    table.sort(rows, function(a, b)
        return a.self_pct > b.self_pct
    end)
    return rows
end

------------------------------------------------------------------
-- sessão de medição (uma por vez)
------------------------------------------------------------------

local session = nil

function WG.perf_begin(ctx, opts)
    opts = opts or {}
    if session ~= nil then
        WG.perf_end({ cancelled = true })
    end
    install_profiler()
    stats_snapshot = {}
    for k, s in pairs(stats) do
        stats_snapshot[k] = { t = s.t, n = s.n }
    end
    session = {
        perf = Perf.new({ clock = opts.clock or os.clock }),
        ctx = ctx or "client",
        started = os.time(),
        deep = opts.deep and true or false,
        duration = opts.duration or 30,
        driver = opts.driver or "panel",
    }
    session.perf:begin({ duration = session.duration })
    if session.deep then
        pcall(deep_start)
    end
    return true
end

function WG.perf_recording()
    return session ~= nil
end

function WG.perf_info()
    return session ~= nil and
        { ctx = session.ctx, deep = session.deep, started = session.started,
          duration = session.duration, driver = session.driver } or nil
end

function WG.perf_frame(dt)
    if session ~= nil then
        session.perf:frame(dt)
    end
end

function WG.perf_mem()
    if session ~= nil and type(collectgarbage) == "function" then
        local ok, kb = pcall(collectgarbage, "count")
        if ok and type(kb) == "number" then
            session.perf:record_mem(math.floor(kb))
        end
    end
end

function WG.perf_census(radius)
    if session ~= nil then
        local c = WG.census(radius)
        if c ~= nil then
            session.perf:record_census(c)
        end
    end
end

function WG.perf_live()
    return session ~= nil and session.perf:live() or nil
end

-- encerra a sessão e devolve o relatório (formato: BRIDGE-PROTOCOL §9).
-- extra = { mods, game_version } — o resto vem das leituras daqui.
function WG.perf_end(extra)
    if session == nil then
        return nil, "sem medição em andamento"
    end
    extra = extra or {}
    local period = os.time() - session.started
    local rows = {}
    for key, s in pairs(stats) do
        local snap = stats_snapshot and stats_snapshot[key] or nil
        local base_t = snap and snap.t or 0
        local base_n = snap and snap.n or 0
        local dt = s.t - base_t
        local dn = s.n - base_n
        -- inclui quem teve chamadas na janela mesmo com tempo ~0: some com
        -- o custo, não com a atribuição.
        if dt > 0 or dn > 0 then
            rows[#rows + 1] = {
                mod = s.mod,
                ms_per_s = dt / math.max(period, 0.2) * 1000,
                calls = dn,
                max_ms = U.fmt_num(s.max * 1000, 1) + 0,
                spikes = s.spikes,
                worst = s.file,
            }
        end
    end
    table.sort(rows, function(a, b)
        return a.ms_per_s > b.ms_per_s
    end)
    local lua_profile
    if session.deep then
        lua_profile = deep_stop()
    end
    local rep, err = session.perf:finish({
        ctx = session.ctx,
        mods_cpu = U.mark_array(rows),
        lua_profile = lua_profile and U.mark_array(lua_profile) or nil,
        world = WG.world_state(),
        mods = extra.mods or U.mark_array({}),
        game_version = extra.game_version or "",
    })
    stats_snapshot = nil
    session = nil
    return rep, err
end

return WG
