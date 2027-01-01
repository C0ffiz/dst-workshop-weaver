-- ww_env: monta a lista de mods a partir do jogo (KnownModIndex, TheSim,
-- ModManager, ShardSaveGameIndex) e cruza com o catálogo do jogador.
-- Não executa nada do motor no carregamento: só quando as funções são chamadas.
-- Testável fora do jogo: ww_env.bind() substitui os objetos do jogo por falsos.

local U = require("ww_util")
local Mods = require("ww_mods")
local G = require("ww_g")

local E = {}
E.bind = G.bind -- os testes trocam os objetos do jogo por falsos
local game = G.get

------------------------------------------------------------------
-- leituras do motor, todas protegidas
------------------------------------------------------------------

function E.dir_names()
    local sim = game("TheSim")
    if sim == nil or type(sim.GetModDirectoryNames) ~= "function" then
        return {}
    end
    local ok, names = pcall(sim.GetModDirectoryNames, sim)
    if ok and type(names) == "table" then
        return names
    end
    return {}
end

function E.info_of(idx, name)
    if idx == nil or type(idx.GetModInfo) ~= "function" then
        return nil
    end
    local ok, info = pcall(idx.GetModInfo, idx, name)
    return ok and type(info) == "table" and info or nil
end

-- espelha ModIndex:IsModEnabledAny (mods.lua / modindex.lua)
function E.enabled_any(idx, name)
    if idx == nil then
        return false
    end
    local ok, on = pcall(function()
        return (idx:IsModEnabled(name) or idx:IsModForceEnabled(name) or idx:IsModTempEnabled(name))
            and not idx:IsModTempDisabled(name)
    end)
    return ok and on or false
end

-- nome da pasta → { [slot] = true } dos mundos em que está ligado
function E.slot_sets()
    local ssi = game("ShardSaveGameIndex")
    if ssi == nil or type(ssi.GetValidSlots) ~= "function" then
        return {}
    end
    local ok, slots = pcall(ssi.GetValidSlots, ssi)
    if not ok or type(slots) ~= "table" then
        return {}
    end
    local sets = {}
    for _, slot in ipairs(slots) do
        local okm, mods = pcall(ssi.GetSlotEnabledServerMods, ssi, slot)
        if okm and type(mods) == "table" then
            for name, data in pairs(mods) do
                if type(data) == "table" and data.enabled then
                    sets[name] = sets[name] or {}
                    sets[name][slot] = true
                end
            end
        end
    end
    return sets
end

-- listas de download do Steam: dois maps nome → true
function E.download_lists()
    local sim = game("TheSim")
    local client, server = {}, {}
    if sim == nil then
        return client, server
    end
    for _, get in ipairs({ "GetClientModsDownloading", "GetServerModsDownloading" }) do
        local ok, list = pcall(sim[get], sim)
        if ok and type(list) == "table" then
            local target = get:find("Client", 1, true) ~= nil and client or server
            for _, it in ipairs(list) do
                if type(it) == "table" and it.modname then
                    target[it.modname] = true
                end
            end
        end
    end
    return client, server
end

function E.workshop_version(name)
    local sim = game("TheSim")
    if sim == nil or type(sim.GetWorkshopVersion) ~= "function" then
        return ""
    end
    local ok, v = pcall(sim.GetWorkshopVersion, sim, name)
    return (ok and type(v) == "string") and v or ""
end

-- a consulta do jogo já respondeu? Leva uns segundos depois do menu; até lá, mod nenhum tem versão publicada
function E.workshop_answered()
    for _, name in ipairs(E.dir_names()) do
        if Mods.is_workshop(name) and E.workshop_version(name) ~= "" then
            return true
        end
    end
    return false
end

-- nome da pasta → true para o que está carregado nesta sessão do jogo
function E.loaded_set()
    local mm = game("ModManager")
    local set = {}
    if mm ~= nil and type(mm.GetEnabledModNames) == "function" then
        local ok, names = pcall(mm.GetEnabledModNames, mm)
        for _, n in ipairs(ok and type(names) == "table" and names or {}) do
            set[n] = true
        end
    end
    return set
end

------------------------------------------------------------------
-- entrada de mod
------------------------------------------------------------------

local function build_entry(store, name, ctx, slot_sets, dl, loaded)
    local idx = game("KnownModIndex")
    local info = E.info_of(idx, name)
    local version = info and info.version or ""
    local e = {
        name = name,
        title = (info and info.name and info.name ~= "" and info.name) or name,
        kind = Mods.kind(info),
        style = Mods.style(info),
        version = version,
        author = info and info.author or "",
        description = info and info.description or "",
        source = Mods.source(name),
        icon_atlas = info and info.icon_atlas or nil,
        icon = info and info.icon or nil,
        iconpath = info and info.iconpath or nil,
        has_config = info ~= nil and type(info.configuration_options) == "table"
            and (info.configuration_options[1] ~= nil or next(info.configuration_options) ~= nil),
    }

    -- loaded  = carregado nesta sessão do jogo (o que está valendo agora)
    -- enabled = como o jogador quer (vale a partir do próximo carregamento)
    -- pending = os dois diferem: falta reaplicar (menu) ou sair do mundo
    e.loaded = loaded[name] == true
    if ctx == "world" and e.kind == "server" then
        e.enabled = e.loaded -- quem manda é o mundo, não o cliente
    elseif ctx == "world" and idx == nil then
        e.enabled = e.loaded
    else
        e.enabled = E.enabled_any(idx, name)
        if e.kind == "server" and not e.enabled then
            e.in_slots = slot_sets[name]
            e.enabled = e.in_slots ~= nil
        end
    end
    e.pending = e.kind == "client" and e.enabled ~= e.loaded

    if Mods.is_workshop(name) then -- o próprio Weaver também, quando veio da Oficina
        e.ws_version = E.workshop_version(name)
        e.out_of_date = info ~= nil and e.ws_version ~= "" and string.lower(e.ws_version) ~= string.lower(version)
        e.downloading = dl.client[name] ~= nil or dl.server[name] ~= nil
    end

    local idx_ok, known_bad = false, nil
    if idx ~= nil and type(idx.IsModKnownBad) == "function" then
        idx_ok, known_bad = pcall(idx.IsModKnownBad, idx, name)
    end
    e.known_bad = idx_ok and known_bad and true or false
    e.load_failed = info ~= nil and info.failed and true or false

    -- padrões antes do catálogo: toda entrada tem os mesmos campos
    e.fav, e.tags, e.groups, e.order, e.note, e.hidden = false, {}, {}, 0, "", false

    -- o que o jogador organizou no catálogo tem prioridade na exibição
    if store ~= nil and store.cat ~= nil and type(store.cat.mods) == "table" then
        local ce = store.cat.mods[name]
        if type(ce) == "table" then
            e.fav = ce.fav and true or false
            e.tags = ce.tags or {}
            e.groups = ce.groups or {}
            e.order = ce.order or 0
            e.note = ce.note or ""
            e.hidden = ce.hidden and true or false
        end
    end

    e._search = Mods.search_text(e)
    return e
end

------------------------------------------------------------------
-- listas
------------------------------------------------------------------

-- ctx: "frontend" (menu) ou "world" (dentro de um mundo). Mod de cliente mostra
-- a escolha do jogador nos dois; mod de servidor, no menu, conta como ligado se
-- algum mundo salvo o usa e, no mundo, se está carregado.
-- Devolve lista ordenada no padrão de ww_mods (favoritos, ordem, título).
function E.entries(store, ctx)
    local slot_sets = E.slot_sets()
    local dl_client, dl_server = E.download_lists()
    local loaded = E.loaded_set()
    local list = {}
    for _, name in ipairs(E.dir_names()) do
        list[#list + 1] = build_entry(store, tostring(name), ctx or "frontend",
            slot_sets, { client = dl_client, server = dl_server }, loaded)
    end
    return Mods.sort(list)
end

-- mundos existentes: [{ slot, label, mods }] com o formato do modoverrides
function E.world_slots()
    local ssi = game("ShardSaveGameIndex")
    if ssi == nil or type(ssi.GetValidSlots) ~= "function" then
        return {}
    end
    local ok, slots = pcall(ssi.GetValidSlots, ssi)
    if not ok or type(slots) ~= "table" then
        return {}
    end
    local out = {}
    for _, slot in ipairs(slots) do
        local label = ("Mundo %s"):format(tostring(slot))
        local okd, data = pcall(ssi.GetSlotServerData, ssi, slot)
        if okd and type(data) == "table" and type(data.name) == "string" and data.name ~= "" then
            label = data.name
        end
        local okm, mods = pcall(ssi.GetSlotEnabledServerMods, ssi, slot)
        out[#out + 1] = {
            slot = slot,
            label = label,
            mods = (okm and type(mods) == "table") and mods or {},
        }
    end
    table.sort(out, function(a, b)
        return a.slot < b.slot
    end)
    return out
end

return E
