-- ww_game: ações no motor (ligar/desligar, workshop, mundos) e as medições
-- dentro do jogo. Toda função devolve (ok, resultado|erro) e nunca propaga
-- erro: chame sempre dentro de U.safe. Testável: ww_game.bind() injeta falsos.

local U = require("ww_util")
local tr = require("ww_lang").tr
local G = require("ww_g")
local Perf = require("ww_perf")
local Profiler = require("ww_profiler")

local WG = {}
WG.bind = G.bind -- os testes trocam os objetos do jogo por falsos
local game = G.get

WG.mod_from_source = Profiler.mod_from_source
WG.file_from_source = Profiler.file_from_source

------------------------------------------------------------------
-- ações de gerenciamento
------------------------------------------------------------------

-- trava a pasta de mods, relê os modinfo e destrava (padrão da tela de mods).
-- only_new: lê só pastas que o jogo ainda não conhece. Dentro de um mundo é o
-- único jeito seguro: reler um mod que mudou de versão apaga as opções dele.
function WG.refresh_mod_info(only_new)
    local sim, idx = game("TheSim"), game("KnownModIndex")
    if sim == nil or idx == nil then
        return false, "sem motor"
    end
    local locked = false
    local ok, err = pcall(function()
        locked = sim:TryLockModDir() and true or false
        if not only_new then
            idx:UpdateModInfo()
            return
        end
        for _, name in ipairs(sim:GetModDirectoryNames()) do
            if idx.savedata.known_mods[name] == nil then
                idx:UpdateSingleModInfo(name)
            end
        end
    end)
    if locked then
        pcall(sim.UnlockModDir, sim)
    end
    return ok, err
end

-- a versão que está no disco agora, sem mexer no que o jogo já leu. nil se não deu para ler
function WG.version_on_disk(name)
    local idx = game("KnownModIndex")
    if idx == nil then
        return nil
    end
    local ok, info = pcall(idx.InitializeModInfo, idx, name)
    if not ok or type(info) ~= "table" or info.failed or type(info.version) ~= "string" then
        return nil
    end
    return string.lower(U.trim(info.version)) -- como o jogo guarda
end

-- relê um mod só. Não dentro de um mundo: apaga as opções dele
function WG.reread_mod(name)
    local idx = game("KnownModIndex")
    return pcall(idx.UpdateSingleModInfo, idx, name)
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

-- c = { total, awake, animated, lights, networked, near, ui, top }
-- Só o que está no mundo. Cada peça de interface também é uma entidade para o jogo,
-- e com muitos mods são milhares: vão à parte, em ui.
function WG.census(radius)
    local ents = game("Ents")
    if ents == nil then
        return nil
    end
    radius = radius or 30
    local total, awake, animated, lights, networked, near, ui = 0, 0, 0, 0, 0, 0, 0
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
        if type(inst) == "table" and inst.widget ~= nil then
            ui = ui + 1
        elseif type(inst) == "table" and inst.IsValid and inst:IsValid() then
            total = total + 1
            if inst.IsAsleep and not inst:IsAsleep() then
                awake = awake + 1
                if inst.AnimState ~= nil then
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
    return {
        total = total, awake = awake, animated = animated,
        lights = lights, networked = networked, near = near, ui = ui,
        top = U.mark_array(top),
    }
end

-- Saúde do servidor vista daqui. O jogo publica a nota da simulação do host
-- (0 bom, 1 razoável, 2 ruim) na lista de jogadores; quem hospeda também
-- aparece aí. Não é o fps do servidor, que ele não envia aos clientes.
WG.SERVER_LABEL = { [0] = tr("bom"), [1] = tr("razoável"), [2] = tr("sobrecarregado") }

function WG.server_state()
    local net = game("TheNet")
    if net == nil or type(net.GetClientTable) ~= "function" then
        return nil
    end
    local out = { hosting = (G.call(net, "GetIsServer") or G.call(net, "GetIsServerOwner")) and true or false }
    local ok, clients = pcall(net.GetClientTable, net)
    for _, c in ipairs(ok and type(clients) == "table" and clients or {}) do
        if type(c.performance) == "number" then
            out.level = c.performance
            out.label = WG.SERVER_LABEL[c.performance]
        end
    end
    local ping = G.call(net, "GetAveragePing")
    if type(ping) == "number" and ping >= 0 then
        out.ping = ping
    end
    return out
end

------------------------------------------------------------------
-- sessão de medição (uma por vez)
------------------------------------------------------------------

local session = nil

-- opts = { duration, deep, clock, driver }
function WG.perf_begin(ctx, opts)
    opts = opts or {}
    if session ~= nil then
        WG.perf_end({ cancelled = true })
    end
    local clock = opts.clock or G.clock()
    session = {
        perf = Perf.new({ clock = clock }),
        ctx = ctx or "client",
        clock = clock,
        t0 = clock(),
        started = os.time(),
        deep = opts.deep and true or false,
        duration = opts.duration or 30,
    }
    session.perf:begin({ duration = session.duration })
    local ok, err = Profiler.start({ clock = clock, deep = session.deep })
    if not ok then
        session.profiler_error = tostring(err)
    end
    return true
end

function WG.perf_recording()
    return session ~= nil
end

function WG.perf_info()
    if session == nil then
        return nil
    end
    local elapsed = session.clock() - session.t0
    return {
        ctx = session.ctx, deep = session.deep, started = session.started, duration = session.duration,
        elapsed = elapsed, left = math.max(0, session.duration - elapsed),
    }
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
-- extra = { mods, titles, skip, game_version, cancelled }
function WG.perf_end(extra)
    if session == nil then
        return nil, tr("não há medição em andamento")
    end
    extra = extra or {}
    local s = session
    session = nil
    local raw = Profiler.stop()
    if extra.cancelled then
        return nil, tr("medição cancelada")
    end
    local data = raw ~= nil and Profiler.report(raw, extra.skip) or {}
    local titles = extra.titles or {}
    for _, list in ipairs({ data.mods_cpu or {}, data.lua_profile or {} }) do
        for _, row in ipairs(list) do
            row.title = row.mod == "game" and tr("Jogo (sem mods)") or titles[row.mod] or row.mod
        end
    end
    return s.perf:finish({
        ctx = s.ctx,
        mods_cpu = U.mark_array(data.mods_cpu or {}),
        categories = data.categories and U.mark_array(data.categories) or nil,
        budget = data.budget,
        lua_profile = data.lua_profile and U.mark_array(data.lua_profile) or nil,
        world = WG.world_state(),
        server = WG.server_state(),
        mods = extra.mods or U.mark_array({}),
        game_version = extra.game_version or "",
    })
end

return WG
