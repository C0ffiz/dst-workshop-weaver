-- ww_reconnect: sair do servidor e voltar a ele sem passar pelo menu, para trocar mods no meio da partida.
--
-- A cada recomeço dos scripts o jogo relê a lista de mods e as configurações do disco. É o que
-- acontece ao trocar de mundo, e aqui é provocado do mesmo jeito que o MigrateToServer do jogo faz.
--
-- Medido em 30/12/2026, num servidor de teste e num de verdade:
-- * Sem sair antes, o pedido novo chega enquanto o servidor ainda guarda o personagem, e ele
--   recusa (ID_DST_INCOMING_CONNECTIONS_DISABLED). Por isso: sair, esperar, conectar, e insistir.
-- * As cavernas têm uma senha interna, mesmo que o servidor não tenha nenhuma: quem chama direto
--   nelas é recusado. Entra-se sempre pela superfície, que manda cada um para onde está o personagem.
-- * O endereço da superfície só se vê de lá, e some depois de uma reconexão. Por isso ele fica
--   guardado pela sessão da superfície, que o jogo informa também nas cavernas. A senha nunca: ela
--   só passa do teclado para o jogo, como na janela dele, e some no recomeço seguinte.
-- * No meio da partida o c_connect recusa: é só uma trava dele. O pedido que ele faz ao motor funciona (connect, abaixo).
--
-- No mundo que o próprio jogador hospeda:
-- * Com cavernas, a superfície e as cavernas são dois programas à parte, que continuam ligados enquanto
--   o jogo estiver aberto. Sair e entrar funciona igual, pelo endereço deste computador. A senha é a que
--   ele pôs ao criar o mundo: o jogo a usa sozinho ao hospedar, e aqui também.
-- * Sem cavernas, o jogo é o servidor: salva e recomeça do ponto salvo, como o "voltar no tempo" dele.

local U = require("ww_util")
local G = require("ww_g")
local Travel = require("ww_travel")
local Account = require("ww_account")
local tr = require("ww_lang").tr

local M = {}

local FILE = "reconnect_address"    -- o Otimizador do Servidor usa o mesmo arquivo e a mesma marca
local MARK = "DST_RECONNECT_HOOKED"
M.WAIT = 1.5                        -- segundos entre sair e pedir para entrar
M.RETRY = 2
M.TRIES = 5
M.STUCK = 45                        -- a volta de uma troca de mundo que falhou: sem notícia por esse tempo, desiste

-- a Klei recusou a sessão da conta: entra nela de novo e repete, uma vez
local NO_SESSION = { INVALID_CLIENT_TOKEN = true, INVALID_GAME_SESSION_TOKEN = true, ID_DST_GAME_SESSION_AUTH_FAILED = true }

local FRESH = 600                   -- por quanto tempo um endereço usado no menu ainda pode ser o deste mundo
local KEEP = 20                     -- quantos servidores lembrar

-- known[sessão da superfície] = { ip, port, net, pass = tem senha, at }; pending = o último usado no menu
local known, pending = {}, nil

local function sim() return G.get("TheSim") end

local function valid(a)
    return type(a) == "table" and type(a.ip) == "string" and a.ip ~= "" and type(a.port) == "number" and a.port > 0
end

local function read()
    pcall(function()
        sim():GetPersistentString(FILE, function(ok, text)
            local good, t = pcall(U.json_decode, ok and text or "")
            if good and type(t) == "table" and type(t.known) == "table" then
                known = {}
                for session, a in pairs(t.known) do
                    if type(session) == "string" and valid(a) then
                        known[session] = a
                    end
                end
                pending = valid(t.pending) and t.pending or nil
            end
        end)
    end)
end

local function write()
    local order = {}
    for session in pairs(known) do order[#order + 1] = session end
    table.sort(order, function(a, b) return (known[a].at or 0) > (known[b].at or 0) end)
    for i = KEEP + 1, #order do known[order[i]] = nil end
    pcall(function() sim():SetPersistentString(FILE, U.json_encode({ known = known, pending = pending }), false) end)
end

-- a sessão da superfície, que é a do servidor inteiro, e se o jogador está nela
local function session()
    local world = G.get("TheWorld")
    local state = world ~= nil and world.net ~= nil and world.net.components ~= nil and world.net.components.shardstate or nil
    local id = state ~= nil and state:GetMasterSessionId() or nil
    if type(id) == "string" and id ~= "" then
        return id, id == G.call("TheNet", "GetSessionIdentifier")
    end
    -- um servidor de uma parte só não diz qual é a superfície: é onde se está
    if world ~= nil and not world:HasTag("cave") then
        id = G.call("TheNet", "GetSessionIdentifier")
        if type(id) == "string" and id ~= "" then
            return id, true
        end
    end
end
M.session = session

local function same(a, b)
    return a ~= nil and a.ip == b.ip and a.port == b.port and a.net == b.net and a.pass == b.pass
end

-- o servidor em que o jogador está, ou nil se não dá para saber (ou se o jogo dele é o servidor)
function M.address()
    if G.call("TheNet", "GetIsClient") ~= true then
        return nil
    end
    local id, surface = session()
    if id == nil then
        return nil
    end
    read() -- o Otimizador do Servidor também anota
    local l = G.call("TheNet", "GetServerListing")
    local found
    if G.call("TheNet", "GetIsHosting") == true then
        -- o mundo dele, com cavernas. A porta é a que o jogo usa em servercreationscreen.lua
        found = { ip = G.get("DEFAULT_JOIN_IP") or "127.0.0.1", port = 10999, net = "", pass = known[id] ~= nil and known[id].pass == true }
    elseif surface and valid(l) then
        found = { ip = l.ip, port = l.port, net = l.steamnat == true and l.steamnatstr or "" }
    elseif pending ~= nil and os.time() - (pending.at or 0) < FRESH and (not valid(l) or l.ip == pending.ip) then
        found = { ip = pending.ip, port = pending.port, net = pending.net or "", pass = pending.pass }
    end
    if found ~= nil then
        if surface then
            found.pass = G.call("TheNet", "GetServerHasPassword") == true
        end
        if pending ~= nil or not same(known[id], found) then
            found.at, pending = os.time(), nil
            known[id] = found
            write()
        end
    end
    return known[id]
end

-- o jogo dele é o servidor: um mundo hospedado sem cavernas
function M.own_world()
    local world = G.get("TheWorld")
    return world ~= nil and world.ismastersim == true and G.call("TheNet", "IsDedicated") ~= true and G.get("ShardGameIndex") ~= nil
end

-- os programas de um mundo dele, com cavernas, estão ligados
function M.hosting() return G.call("TheNet", "GetIsHosting") == true end

function M.can()
    return M.own_world() or G.get("StartNextInstance") ~= nil and G.get("RESET_ACTION") ~= nil and G.get("staticScheduler") ~= nil and M.address() ~= nil
end

-- a senha do mundo que ele hospeda, lida de onde o jogo a guarda; nil se o mundo não é dele ou não foi achado
local function own_password()
    if G.call("TheNet", "GetIsHosting") ~= true then
        return nil
    end
    local id, index, found = session(), G.get("ShardSaveGameIndex"), nil
    pcall(function()
        for slot in pairs(sim():GetSaveFiles()) do -- num mundo, a lista de mundos do jogo (index.slots) vem vazia
            local shard = index:GetShardIndex(slot, "Master")
            if shard ~= nil and shard:GetSession() == id then
                found = shard:GetServerData().password or ""
            end
        end
    end)
    return found
end

-- nas cavernas o jogo sempre diz que tem senha (a interna delas): vale o que se viu na superfície
function M.needs_password()
    if M.own_world() or own_password() ~= nil then
        return false
    end
    local _, surface = session()
    if surface then
        return G.call("TheNet", "GetServerHasPassword") == true
    end
    local a = M.address()
    return a == nil or a.pass ~= false
end

local function later(seconds, fn)
    G.get("staticScheduler"):ExecuteInTime(seconds, function() U.safe("reconectar", fn) end)
end

-- ww_try marca que a entrada é nossa: a troca de mundo do próprio jogo fica como sempre foi
local function enter(to, password, try)
    try = try or 1
    G.get("StartNextInstance")({
        reset_action = G.get("RESET_ACTION").JOIN_SERVER,
        serverIp = to.ip, serverPort = to.port, serverPassword = password or "", serverNetId = to.net or "",
        ww_try = try,
    })
end

M.enter = enter

-- Entra sem recomeçar o jogo antes. O enter acima faz como o jogo ao trocar de mundo: recomeça os scripts, conecta, e recomeça de
-- novo para abrir o mundo, com a imagem parada nas duas vezes. O menu conecta direto, e de dentro de um mundo também funciona,
-- desde que já desconectado e que o mundo de antes não seja do próprio jogo (own_world). Se for recusado, vai pelo enter.
local trying
local connect

local function renew(to, password, try)
    Travel.say(tr("Renovando a sessão da conta Klei."))
    Account.login(function()
        Travel.say(tr("Conectando ao servidor."))
        connect(to, password, try, true)
    end)
end

local hooked
local function hook()
    if hooked then
        return
    end
    hooked = true
    local popup = G.get("ShowConnectingToGamePopup")
    G.set("ShowConnectingToGamePopup", function(...)
        if not Travel.busy() then -- a tela de carregamento já diz isso
            return popup(...)
        end
    end)
    local refused = G.get("OnNetworkDisconnect")
    G.set("OnNetworkDisconnect", function(message, ...)
        local t = trying
        trying = nil
        if t == nil then
            if M.leaving then -- o mundo dele fechou porque nós pedimos
                return
            end
            return refused(message, ...)
        elseif message == "ID_INVALID_PASSWORD" then
            local args, n = { ... }, select("#", ...)
            local ok = pcall(M.ask_password, function(typed) connect(t.to, typed, t.try, t.renewed) end, function() refused(message, unpack(args, 1, n)) end)
            if ok then
                return
            end
            return refused(message, ...)
        elseif NO_SESSION[message] and not t.renewed then
            return renew(t.to, t.password, t.try)
        elseif message == "ID_DST_INCOMING_CONNECTIONS_DISABLED" and t.try < M.TRIES then
            return later(M.RETRY, function() connect(t.to, t.password, t.try + 1, t.renewed) end)
        end
        print("[WW] a entrada direta falhou (" .. tostring(message) .. "); tentando como o jogo faz")
        later(0, function() enter(t.to, t.password) end)
    end)
end

-- daqui até a próxima entrada, a queda da conexão é a que nós pedimos
function M.closing()
    hook()
    M.leaving, trying = true, nil
end

function connect(to, password, try, renewed)
    hook()
    M.leaving = false
    if not renewed and Account.state() == "lost" then
        return renew(to, password, try)
    end
    trying = { to = to, password = password or "", try = try or 1, renewed = renewed }
    if not G.get("TheNet"):StartClient(to.ip, to.port, nil, password or "", to.net or "") then
        trying = nil
        return enter(to, password)
    end
end
M.connect = connect

-- a janela de senha do próprio jogo
function M.ask_password(on_ok, on_cancel)
    local screen_class = require("screens/redux/inputdialog")
    local S = G.get("STRINGS").UI.SERVERLISTINGSCREEN
    local fe = G.get("TheFrontEnd")
    local s
    local function ok()
        local typed = s:GetActualString()
        fe:PopScreen(s)
        U.safe("senha", on_ok, typed)
    end
    s = screen_class(S.PASSWORDREQUIRED, {
        { text = S.JOIN, cb = ok },
        { text = S.CANCEL, cb = function()
            fe:PopScreen(s)
            if on_cancel ~= nil then
                U.safe("senha", on_cancel)
            end
        end },
    }, true)
    s.edit_text.OnTextEntered = function()
        if s:GetActualString() ~= "" then
            ok()
        else
            s.edit_text:SetEditing(true)
        end
    end
    if G.call("Profile", "GetShowPasswordEnabled") ~= true then
        s.edit_text:SetPassword(true)
    end
    fe:PushScreen(s)
    s.edit_text:SetForceEdit(true)
    s.edit_text:OnControl(G.get("CONTROL_ACCEPT"), false)
    return s
end

local function leave(to, password, renewing)
    Travel.start({ steps = { { tr("Salvando e saindo.") }, { tr("Conectando ao servidor.") } } })
    later(.1, function() -- a tela aparece antes de o jogo parar para salvar
        local player, save = G.get("ThePlayer"), G.get("SerializeUserSession")
        if player ~= nil and save ~= nil then
            pcall(save, player) -- guarda o mapa já visto, como o jogo faz ao trocar de mundo
        end
        G.get("TheNet"):Disconnect(true)
        later(M.WAIT, function()
            Travel.step(2);
            (renewing and renew or connect)(to, password, 1)
        end)
    end)
end

-- Por onde se volta a este servidor. Anotado enquanto se joga: depois que a conexão cai, o jogo não sabe mais dizer.
function M.home()
    if M.own_world() or G.get("staticScheduler") == nil then
        return nil
    end
    local to = M.address()
    return to ~= nil and { to = to, ask = M.needs_password() } or nil
end

-- A troca de mundo morreu no meio: o personagem saiu de um lado e não chegou ao outro. Volta pela superfície, que
-- o manda para onde ele estava indo. failed() se não der.
function M.recover(home, failed)
    local fe = G.get("TheFrontEnd")
    Travel.start({ steps = { { tr("Renovando a sessão da conta Klei.") } } })
    fe:SetFadeLevel(0) -- a tela de carregamento tem o próprio fundo, e a janela de senha precisa aparecer
    local function give_up()
        trying = nil
        Travel.stop()
        failed()
    end
    local function go(password)
        M.closing()
        G.get("TheNet"):Disconnect(true) -- é o que faz o motor voltar a aceitar a conta
        Travel.later(M.WAIT, function() renew(home.to, password, 1) end)
        local function watch()
            local s = fe:GetActiveScreen()
            if s ~= nil and s.name ~= "WeaverTravel" then -- a senha, ou um aviso do jogo: a vez é do jogador
                return Travel.later(M.STUCK, watch)
            end
            give_up()
        end
        Travel.later(M.STUCK, watch) -- só vale para esta volta
    end
    if home.ask then
        M.ask_password(go, give_up)
    else
        go(own_password() or "")
    end
end

-- Pede a senha antes de sair: quem cancelar continua no mundo. before(continuar) grava o que faltar.
-- renewing: entra na conta de novo no caminho, mesmo que o motor ache que a sessão está boa.
function M.start(before, renewing)
    if M.own_world() then
        local function again()
            G.get("ShardGameIndex"):SaveCurrent(function()
                G.get("TheNet"):SendWorldRollbackRequestToServer(0) -- 0 = o que acabou de ser salvo
            end)
        end
        if before ~= nil then before(again) else again() end
        return true
    end
    local to = M.address()
    if to == nil then
        return false
    end
    local function go(password)
        if before ~= nil then
            before(function() leave(to, password, renewing) end)
        else
            leave(to, password, renewing)
        end
    end
    if M.needs_password() then
        M.ask_password(go)
    else
        go(own_password() or "")
    end
    return true
end

-- Chamada ao carregar o mod, no menu e no mundo.
function M.install()
    read()
    local set, actions = G.get("Settings"), G.get("RESET_ACTION")
    local joining = type(set) == "table" and actions ~= nil and set.reset_action == actions.JOIN_SERVER

    -- No menu: o endereço usado, pela lista ou pelo console, é o da superfície. Só ali: depois, o jogo
    -- conecta sozinho às cavernas. O c_connect nasce depois dos mods, mas passa por StartClient.
    local function note(ip, port, id, pass)
        if ip ~= nil and tonumber(port) ~= nil then
            pending = { ip = ip, port = tonumber(port), net = type(id) == "string" and id or "", pass = pass, at = os.time() }
            write()
        end
    end
    local net, join = G.get("TheNet"), G.get("JoinServer")
    local class = net ~= nil and getmetatable(net) or nil
    local connect = class ~= nil and type(class.__index) == "table" and class.__index.StartClient or nil
    if not joining and type(connect) == "function" then
        class.__index.StartClient = function(self, ip, port, guid, password, id, ...)
            local ok = connect(self, ip, port, guid, password, id, ...)
            if ok and type(ip) == "string" then
                U.safe("endereço", note, ip, port, id, password ~= nil and password ~= "")
            end
            return ok
        end
    end
    if not joining and type(join) == "function" then
        G.set("JoinServer", function(server, ...)
            if valid(server) then
                U.safe("endereço", note, server.ip, server.port, server.steamnat == true and server.steamnatstr or "", server.has_password == true)
            end
            return join(server, ...)
        end)
    end
    if G.get("staticScheduler") ~= nil then
        later(5, M.address) -- já no mundo, anota de quem é o endereço
    end

    -- Insistir quando o servidor recusa é o mesmo nos dois mods: só um põe este gancho. Anotar o endereço, acima, é só daqui: com
    -- a marca valendo para os dois, quem tinha o Otimizador do Cliente ficava sem a anotação e voltava ao servidor errado.
    if rawget(_G, MARK) then
        return
    end
    rawset(_G, MARK, true)
    local refused = G.get("OnNetworkDisconnect")
    if not joining or set.ww_try == nil or type(refused) ~= "function" then
        return
    end
    local to = { ip = set.serverIp, port = set.serverPort, net = set.serverNetId }
    G.set("OnNetworkDisconnect", function(message, ...)
        local args, n = { ... }, select("#", ...)
        local function give_up()
            return refused(message, unpack(args, 1, n))
        end
        if message == "ID_DST_INCOMING_CONNECTIONS_DISABLED" and set.ww_try < M.TRIES then
            return later(M.RETRY, function() enter(to, set.serverPassword, set.ww_try + 1) end)
        elseif message == "ID_INVALID_PASSWORD" then
            local ok = pcall(M.ask_password, function(password) enter(to, password, set.ww_try) end, give_up)
            if ok then
                return
            end
        end
        return give_up()
    end)
end

return M
