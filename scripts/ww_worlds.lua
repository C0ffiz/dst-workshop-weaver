-- ww_worlds: trocar de mundo sem passar pelo menu: outro mundo seu, ou o servidor de outra pessoa.
--
-- O jogo só abre mundos pela tela de criação, no menu. Medido em 31/12/2026, na 770015:
-- * De dentro de um mundo, ShardSaveGameIndex.slots vem vazia, mas TheSim:GetSaveFiles() diz quais existem ({ [vaga] =
--   tem cavernas }) e GetShardIndex lê cada um do disco.
-- * A tela de criação só junta o que está salvo numa ficha (cluster_info) e chama StartDedicatedServers. Montada aqui, com os
--   dados salvos, a ficha sai igual, campo por campo.
-- * Com cavernas, são dois programas à parte, e entra-se neles por este PC, na porta 10999. Sem cavernas, o mundo roda no
--   próprio jogo.
-- * Só dá para hospedar um de cada vez: antes de abrir outro, os programas do mundo atual precisam ter salvo e fechado.
-- * Num mundo sem cavernas, desconectar tira o personagem, e o resto do jogo quebra se o mundo der mais um passo sem ele. Não dá
--   para esperar nada ali: para abrir outro mundo seu, o Weaver anota qual é, vai ao menu e abre de lá, sem ninguém clicar.
--   Tentado direto, mesmo sem espera nenhuma: o jogo fecha.
-- * Tempos: 16 s para um servidor; 30 para um mundo sem cavernas, ou 56 quando passa pelo menu; 61 a 85 para um com cavernas.
-- Sair segue os passos do DoRestart do jogo, que é o "Desconectar" do menu de pausa.
-- A senha de um mundo seu vai do arquivo dele direto para o jogo, como na tela de criação. Nunca é anotada.

local tr = require("ww_lang").tr
local G = require("ww_g")
local U = require("ww_util")
local Reconnect = require("ww_reconnect")
local Travel = require("ww_travel")

-- quantos segundos esperar os programas fecharem e abrirem, e por quanto tempo vale o mundo anotado para abrir no menu
local M = { STOP = 60, START = 240, FRESH = 180, CLOSE = 1.5 }
local FILE = "ww_next_world"

local function index() return G.get("ShardSaveGameIndex") end
local function net() return G.get("TheNet") end
local function system() return G.get("TheSystemService") end

------------------------------------------------------------------
-- os mundos deste PC
------------------------------------------------------------------

-- { [vaga] = tem cavernas }. Num mundo a lista do jogo está vazia: enche como ele faz no menu, porque as funções dele a consultam
local function slots()
    local i = index()
    if i == nil then
        return {}
    end
    if type(i.slots) ~= "table" or next(i.slots) == nil then
        local ok, files = pcall(function() return G.get("TheSim"):GetSaveFiles() end)
        i.slots = ok and type(files) == "table" and files or {}
    end
    return i.slots
end

local function shard(slot, name)
    local ok, s = pcall(function() return index():GetShardIndex(slot, name) end)
    return ok and s ~= nil and s:IsValid() and s or nil
end

-- a sessão do servidor em que o jogador está, para saber se um destes mundos é o que está aberto
local function here()
    local world = G.get("TheWorld")
    if world == nil then
        return nil
    end
    local state = world.net ~= nil and world.net.components ~= nil and world.net.components.shardstate or nil
    local id = state ~= nil and state:GetMasterSessionId() or nil
    return id ~= nil and id ~= "" and id or net():GetSessionIdentifier()
end

-- mods de servidor que o mundo usa e que não estão instalados
local function missing(master)
    local out = {}
    for name, mod in pairs(master:GetEnabledServerMods() or {}) do
        if mod.enabled and G.call("KnownModIndex", "GetModInfo", name) == nil then
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out
end

-- Do mais recente para o mais antigo. blocked = por que não dá para abrir daqui
function M.list()
    local out, now = {}, here()
    for slot, caves in pairs(slots()) do
        local master = shard(slot, "Master")
        local data = master ~= nil and master:GetServerData() or nil
        if type(data) == "table" and data.name ~= nil then
            local w = {
                slot = slot, caves = caves == true, name = U.name(data.name) ~= "" and U.name(data.name) or tr("Mundo {1}", slot), online = data.online_mode == true,
                password = (data.password or "") ~= "", players = data.max_players, session = master:GetSession(), mods = 0,
                played = G.call(index(), "GetSlotLastTimePlayed", slot), day = G.call(index(), "GetSlotDayAndSeasonText", slot),
                who = G.call(index(), "GetSlotCharacter", slot), missing = missing(master),
            }
            for _, mod in pairs(master:GetEnabledServerMods() or {}) do
                w.mods = w.mods + (mod.enabled and 1 or 0)
            end
            w.current = now ~= nil and w.session == now and net():GetIsHosting() == true or now ~= nil and w.session == now and Reconnect.own_world()
            if master:GetGenOptions() == nil or w.caves and (shard(slot, "Caves") == nil or shard(slot, "Caves"):GetGenOptions() == nil) then
                w.blocked = tr("Este mundo é antigo. Abra uma vez pelo menu do jogo, e daí em diante ele abre daqui.")
            elseif w.online and G.call("TheFrontEnd", "GetIsOfflineMode") == true then
                w.blocked = tr("Você está jogando offline, e este mundo é online.")
            end
            out[#out + 1] = w
        end
    end
    table.sort(out, function(a, b)
        if (a.played or 0) ~= (b.played or 0) then
            return (a.played or 0) > (b.played or 0)
        end
        return a.slot < b.slot
    end)
    return out
end

-- a ficha que a tela de criação entrega ao jogo (ServerCreationScreen:Create)
function M.sheet(slot)
    index().slot_cache[slot] = nil -- o arquivo pode ter mudado desde a última leitura
    local master = shard(slot, "Master")
    local caves = slots()[slot] == true and shard(slot, "Caves") or nil
    local d, dump, kinds = master:GetServerData(), G.get("DataDumper"), G.get("PRIVACY_TYPE")
    local limit = G.get("GetGameModeMaxPlayers")(d.game_mode)
    local sheet = {
        mods_config = dump(master:GetEnabledServerMods() or {}, nil, false),
        world1gen = dump(master:GetGenOptions(), nil, false),
        world2gen = caves ~= nil and dump(caves:GetGenOptions(), nil, false) or "",
        friends_only = d.privacy_type == kinds.FRIENDS,
        settings = {
            NETWORK = {
                cluster_name = d.name, cluster_password = d.password or "", cluster_description = d.description or "",
                lan_only_cluster = tostring(d.privacy_type == kinds.LOCAL), offline_cluster = tostring(not d.online_mode),
                cluster_language = G.get("LOC").GetLocaleCode(),
            },
            GAMEPLAY = {
                game_mode = d.game_mode, pvp = tostring(d.pvp),
                max_players = tostring(limit ~= nil and math.min(d.max_players, limit) or d.max_players),
            },
        },
    }
    if d.privacy_type == kinds.CLAN and type(d.clan) == "table" then
        sheet.settings.STEAM = { steam_group_only = tostring(d.clan.only), steam_group_id = tostring(d.clan.id), steam_group_admins = tostring(d.clan.admin) }
    end
    return sheet, master, caves ~= nil
end

------------------------------------------------------------------
-- sair daqui
------------------------------------------------------------------

local later = Travel.later

-- Salva o que for preciso, desconecta e chama fn quando este PC estiver livre. Num mundo sem cavernas, fn tem de trocar de
-- instância na hora, sem esperar por nada.
local function leave(fn, wait)
    local world, player, hosting = G.get("TheWorld"), G.get("ThePlayer"), net():GetIsHosting() == true
    wait = wait or .2
    local function out()
        net():Disconnect(true)
        if not hosting then
            return later(wait, fn)
        end
        system():StopDedicatedServers(true) -- salvam e fecham, e o jogo fica parado esperando
        local begun = G.get("GetStaticTime")()
        local function check()
            if net():GetChildProcessStatus() == 0 or G.get("GetStaticTime")() - begun >= M.STOP then
                return later(wait, fn)
            end
            later(.1, check)
        end
        check()
    end
    if world == nil then
        out()
    elseif world.ismastersim then
        G.get("DoWorldOverseerShutdown")()
        for _, p in ipairs(G.get("AllPlayers")) do
            p:OnDespawn()
        end
        system():EnableStorage(true)
        G.get("ShardGameIndex"):SaveCurrent(function()
            net():Disconnect(true)
            fn()
        end, true)
    else
        if player ~= nil then
            pcall(G.get("SerializeUserSession"), player) -- o mapa já visto
        end
        if not hosting then
            return out()
        end
        -- A parte do mundo em que ele está salva e fecha sozinha, com a tela viva. Sobra a outra para esperar parado: uns 2 s em
        -- vez de 3 a 5. O pedido precisa de um instante para chegar antes de sair.
        Reconnect.closing()
        net():SendRemoteExecute("c_shutdown(true)")
        later(.3, function()
            net():Disconnect(true)
            later(M.CLOSE, out)
        end)
    end
end

------------------------------------------------------------------
-- abrir um mundo seu
------------------------------------------------------------------

-- Se algo der errado depois de já ter saído, sobra o menu, com o aviso do próprio jogo.
local function failed()
    Reconnect.leaving = false
    pcall(function() system():StopDedicatedServers() end)
    if G.get("TheWorld") == nil then
        Travel.stop() -- num mundo ela fica atrás do aviso, que leva ao menu; no menu, taparia tudo
    end
    G.get("OnNetworkDisconnect")("ID_DST_DEDICATED_SERVER_STARTUP_FAILED", true, false)
end

-- Desistir enquanto o mundo novo liga, ou o servidor não responde: o antigo já foi salvo e fechado, então sobra o menu.
-- Um programa que ainda está ligando só fecha quando termina, e quem pede fica parado esperando: o jogo congelou por 31 s
-- (31/12/2026). Por isso primeiro esperamos ele terminar, com a tela viva.
local function cancel()
    local begun = G.get("GetStaticTime")()
    Travel.say(net():GetChildProcessStatus() ~= 0 and tr("Cancelando. O mundo só fecha depois que termina de ligar.") or tr("Cancelando."))
    local function check()
        local status = net():GetChildProcessStatus()
        if status ~= 0 and status ~= 3 and not net():GetChildProcessError() and G.get("GetStaticTime")() - begun < M.START then
            return later(.25, check)
        end
        system():StopDedicatedServers()
        net():JoinServerResponse(true)
        net():Disconnect(false)
        Travel.stop()
        if G.get("TheWorld") ~= nil then
            G.get("StartNextInstance")()
        end
    end
    check()
end

local function launch(slot)
    local sheet, master, caves = M.sheet(slot)
    local data = master:GetServerData()
    local cloud = slot > (G.get("CLOUD_SAVES_SAVE_OFFSET") or math.huge)
    local function start()
        return system():StartDedicatedServers(slot, caves, sheet, data.encode_user_path == true, data.use_legacy_session_path == true, cloud,
            G.call("Profile", "GetUseZipFileForNormalSaves") == true)
    end
    -- os mods do mundo passam a valer, como quando ele é escolhido na tela de criação
    master:LoadEnabledServerMods()
    G.get("KnownModIndex"):Save(function()
        if not start() then
            return failed()
        end
        if caves then
            local begun = G.get("GetStaticTime")()
            local function check()
                local waited = G.get("GetStaticTime")() - begun
                if net():GetChildProcessError() or waited >= M.START then
                    return failed()
                elseif net():GetChildProcessStatus() == 3 then -- prontos para receber gente
                    Travel.step(3)
                    return later(.1, function() Reconnect.connect({ ip = G.get("DEFAULT_JOIN_IP"), port = 10999, net = "" }, data.password or "") end)
                end
                later(.25, check)
            end
            return later(.25, check)
        end
        index().slot_cache[slot] = nil
        local own = index():GetShardIndex(slot, "Master", true)
        local defaults = G.get("GetDefaultServerData")()
        defaults.encode_user_path, defaults.use_legacy_session_path = data.encode_user_path == true, data.use_legacy_session_path == true
        own:SetServerShardData(nil, defaults, function()
            index().slot_cache[slot] = nil
            net():SetServerPlaystyle(data.playstyle or G.get("PLAYSTYLE_DEFAULT"))
            G.get("StartNextInstance")({ reset_action = G.get("RESET_ACTION").LOAD_SLOT, save_slot = slot })
        end)
    end)
end

local function try_launch(slot)
    Travel.step(2)
    later(.1, function()
        if not U.safe("abrir mundo", launch, slot) then
            failed()
        end
    end)
end

-- o carregamento, com as etapas do que vai acontecer
local function show(slot)
    local saving = net():GetIsHosting() == true and tr("Salvando e fechando o mundo de agora.") or tr("Salvando e saindo.")
    local steps = { { G.get("TheWorld") ~= nil and saving or tr("Abrindo o mundo.") } }
    if slots()[slot] == true and not Reconnect.own_world() then
        steps[2] = { tr("Ligando a superfície e as cavernas."), cancel = true, quiet = true }
        steps[3] = { tr("Entrando no mundo.") }
    else
        steps[2] = { tr("Abrindo o mundo.") }
    end
    return Travel.start({ steps = steps, cancel = cancel })
end

-- false = já há uma troca em andamento
function M.open(slot)
    if not show(slot) then
        return false
    end
    -- a tela precisa de um quadro para aparecer antes de o jogo parar para salvar
    later(.1, function()
        if G.get("TheWorld") == nil then -- já no menu
            return try_launch(slot)
        elseif not Reconnect.own_world() then
            return leave(function() try_launch(slot) end)
        end
        Travel.step(2)
        later(.1, function()
            G.get("TheSim"):SetPersistentString(FILE, tostring(slot) .. " " .. tostring(os.time()), false, function()
                leave(function() G.get("StartNextInstance")() end)
            end)
        end)
    end)
    return true
end

-- o mundo que ficou anotado para abrir ao chegar no menu
function M.noted()
    local slot
    G.get("TheSim"):GetPersistentString(FILE, function(ok, text)
        local n, at = tostring(ok and text or ""):match("^(%d+) (%d+)$")
        if n ~= nil and math.abs(os.time() - tonumber(at)) < M.FRESH then
            slot = tonumber(n)
        end
    end)
    return slot
end

-- Chamada quando o menu do jogo aparece: abre o mundo anotado. true = está abrindo
function M.resume()
    local slot = M.noted()
    if slot == nil then
        return false
    end
    G.get("TheSim"):ErasePersistentString(FILE)
    if show(slot) then
        try_launch(slot)
    end
    return true
end

------------------------------------------------------------------
-- entrar num servidor
------------------------------------------------------------------

-- to = { ip, port, net, pass = tem senha, name }. Pede a senha antes de sair: quem cancelar continua no mundo.
function M.join(to)
    local function go(password)
        local own, hosting = Reconnect.own_world(), net():GetIsHosting() == true
        local steps = { { hosting and tr("Salvando e fechando o mundo de agora.") or G.get("TheWorld") ~= nil and tr("Salvando e saindo.") or tr("Conectando ao servidor.") },
            { tr("Conectando ao servidor."), cancel = not own } }
        if not Travel.start({ steps = steps, cancel = cancel }) then
            return
        end
        later(.1, function()
            local here = Reconnect.address()
            local same = here ~= nil and here.ip == to.ip and here.port == to.port -- ele ainda guarda o personagem por um instante
            leave(function()
                Travel.step(2)
                if own then
                    return Reconnect.enter(to, password)
                end
                Reconnect.connect(to, password)
            end, same and Reconnect.WAIT or nil)
        end)
    end
    if Travel.busy() then
        return
    elseif to.pass then
        Reconnect.ask_password(go)
    else
        go("")
    end
end

return M
