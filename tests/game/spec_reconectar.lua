-- Reconectar e aplicar: sai do servidor e volta, com senha, recusa e senha errada. O motor é de
-- mentira: aqui se confere o que é pedido a ele. A prova da rede foi feita no jogo (docs/TESTING.md).

local app, R
local listing, password, started, left, saves = nil, false, {}, 0, 0
local master, here = "SUPERFICIE", "SUPERFICIE" -- a sessão do servidor e a da parte em que o jogador está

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

local function button(root, label)
    return T.ok(find(root, function(w) return w.onclick ~= nil and w.text ~= nil and w.text:GetString() == label end), "sem botão " .. label)
end

local function ent(prefab, tags)
    local inst = CreateEntity(prefab)
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.prefab = prefab
    for _, t in ipairs(tags or {}) do
        inst:AddTag(t)
    end
    return inst
end

local S

T.test("num servidor de outra pessoa, o botão vira Reconectar e aplicar", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true, ["workshop-2222"] = true } })
    app, R, S = require("ww_main").app, require("ww_reconnect"), STRINGS.UI.SERVERLISTINGSCREEN
    open_menu()
    TheFrontEnd:PopScreen()
    TheWorld = ent("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    TheWorld.net = { components = { shardstate = { GetMasterSessionId = function() return master end } } }
    ThePlayer = ent("wilson", { "player" })
    ENGINE.server_name, ENGINE.is_client = "Mundo dos Amigos", true
    local net = getmetatable(TheNet).__index
    net.GetServerListing = function() return listing end
    net.GetServerHasPassword = function() return password end
    net.GetSessionIdentifier = function() return here end
    net.GetIsHosting = function() return false end
    net.Disconnect = function() left = left + 1 end
    StartNextInstance = function(p) started[#started + 1] = p end
    net.StartClient = function(_, ip, port, _, pass) started[#started + 1] = { direto = true, serverIp = ip, serverPort = port, serverPassword = pass } return true end
    net.GetServerName = function() return "Mundo dos Amigos" end
    rawset(_G, "ShowLoading", function() end)
    SerializeUserSession = function() saves = saves + 1 end
    T.ok(not R.can(), "sem endereço não dá")
    listing = { ip = "10.0.0.7", port = 10999 }
    T.ok(R.can())
    app:entries(true)
    app:open("mods")
    local s = top()
    s.page:Select("workshop-3333")
    s.page:Toggle(s.page.entry)
    T.eq(s.apply:GetText(), "Reconectar e aplicar")
    s:Apply()
    shot("reconectar")
    button(top(), "Cancelar").onclick()
    T.eq(left, 0, "cancelou e saiu mesmo assim")
end)

T.test("sem senha: grava, sai, espera e só então pede para entrar", function()
    top():Apply()
    button(top(), "Reconectar").onclick()
    T.eq(top().name, "WeaverTravel", "sem tela de carregamento")
    ENGINE.advance(.15)
    T.eq(left, 1) T.eq(saves, 1, "mapa guardado")
    T.eq(#started, 0, "pediu para entrar sem esperar")
    shot("reconectar-voltando")
    ENGINE.advance(R.WAIT + 0.2)
    T.eq(#started, 1)
    local p = started[1]
    T.eq(p.serverIp .. ":" .. p.serverPort, "10.0.0.7:10999") T.eq(p.serverPassword, "") T.eq(p.direto, true, "recomeçou o jogo à toa")
    -- ainda guardam o personagem dele: insiste; e se der outro erro, vai como o jogo faz
    OnNetworkDisconnect("ID_DST_INCOMING_CONNECTIONS_DISABLED", true)
    ENGINE.advance(R.RETRY + .2)
    T.eq(#started, 2) T.eq(started[2].direto, true)
    OnNetworkDisconnect("ID_CONNECTION_ATTEMPT_FAILED", true)
    ENGINE.advance(.1)
    T.eq(#started, 3) T.eq(started[3].reset_action, RESET_ACTION.JOIN_SERVER) T.eq(started[3].ww_try, 1)
    require("ww_travel").stop()
    T.ok(ENGINE.storage.reconnect_address:find("10.0.0.7", 1, true), "guardou o endereço")
end)

T.test("com senha: pede antes de sair, cancelar fica no mundo, e ela não é guardada", function()
    password, started, left = true, {}, 0
    top():Apply()
    shot("reconectar-senha-aviso")
    button(top(), "Reconectar").onclick()
    T.eq(top().name, "InputDialogScreen")
    shot("reconectar-senha")
    T.eq(left, 0, "saiu antes da senha")
    button(top(), S.CANCEL).onclick()
    ENGINE.advance(3)
    T.eq(left + #started, 0, "cancelou a senha e saiu")
    T.eq(top().name, "WeaverScreen")
    top():Apply()
    button(top(), "Reconectar").onclick()
    top().edit_text:SetString("segredo-de-teste")
    button(top(), S.JOIN).onclick()
    ENGINE.advance(R.WAIT + 0.2)
    T.eq(started[1].serverPassword, "segredo-de-teste")
    require("ww_travel").stop()
    for nome, texto in pairs(ENGINE.storage) do
        T.ok(not tostring(texto):find("segredo-de-teste", 1, true), "a senha foi parar em " .. nome)
    end
    for _, l in ipairs(T.log or {}) do
        T.ok(not l:find("segredo-de-teste", 1, true), "a senha foi parar no log")
    end
end)

T.test("depois de reconectar o jogo esquece o endereço: vale o guardado, só para o mesmo servidor", function()
    listing = nil
    T.ok(R.can(), "esqueceu")
    T.eq(R.address().ip, "10.0.0.7")
    master, here = "OUTRO", "OUTRO"
    T.ok(not R.can(), "reconectaria no servidor errado")
    master, here = "SUPERFICIE", "SUPERFICIE"
    ENGINE.is_client = false
    T.ok(not R.can(), "o mundo é do próprio jogador")
    ENGINE.is_client = true
end)

T.test("nas cavernas: volta pela superfície, e a senha interna delas não conta", function()
    here, listing, password = "CAVERNA", { ip = "10.0.0.7", port = 10998 }, true
    T.eq(R.address().port, 10999, "iria direto nas cavernas, que recusam")
    T.ok(R.needs_password(), "o servidor tinha senha na superfície")
    here, listing, password = "SUPERFICIE", { ip = "10.0.0.7", port = 10999 }, false
    T.ok(not R.needs_password())
    T.eq(R.address().pass, false)
    here, listing, password = "CAVERNA", { ip = "10.0.0.7", port = 10998 }, true
    T.ok(not R.needs_password(), "pediria uma senha que não existe")
    master = "NUNCA VISTO"
    T.ok(not R.can(), "sem ter passado pela superfície não dá para saber")
    master, here, listing, password = "SUPERFICIE", "SUPERFICIE", nil, true
end)

T.test("no mundo que ele hospeda, com cavernas: volta pelo endereço deste computador", function()
    local net = getmetatable(TheNet).__index
    net.GetIsHosting = function() return true end
    master, here, listing, password = "MEU", "CAVERNA", { ip = "200.1.2.3", port = 10998 }, true
    T.eq(R.address().ip .. ":" .. R.address().port, "127.0.0.1:10999")
    T.ok(not R.needs_password(), "a senha interna das cavernas não é a dele")
    here, listing = "MEU", { ip = "200.1.2.3", port = 10999 }
    T.ok(R.needs_password() and R.address().pass, "na superfície dá para saber que tem")
    here = "CAVERNA"
    T.ok(R.needs_password(), "e nas cavernas ele lembra")
    -- a senha que ele pôs ao criar o mundo
    here, left, started = "MEU", 0, {}
    local was = rawget(_G, "ShardSaveGameIndex")
    getmetatable(TheSim).__index.GetSaveFiles = function() return { [1] = true, [3] = true } end
    rawset(_G, "ShardSaveGameIndex", { GetShardIndex = function(_, slot)
        return {
            GetSession = function() return slot == 3 and "MEU" or "OUTRO" end,
            GetServerData = function() return { password = slot == 3 and "senha-do-dono" or "de-outro-mundo" } end,
        }
    end })
    T.ok(not R.needs_password(), "perguntou a senha do mundo dele")
    R.start()
    ENGINE.advance(R.WAIT + 0.2)
    T.eq(started[1].serverPassword, "senha-do-dono")
    T.eq(started[1].serverIp .. ":" .. started[1].serverPort, "127.0.0.1:10999")
    require("ww_travel").stop()
    T.ok(not ENGINE.storage.reconnect_address:find("senha-do-dono", 1, true), "guardou a senha")
    rawset(_G, "ShardSaveGameIndex", was)
    net.GetIsHosting = function() return false end
    master, here, listing = "SUPERFICIE", "SUPERFICIE", nil
end)

T.test("sem cavernas o jogo dele é o servidor: salva e recomeça do ponto salvo", function()
    local net, steps = getmetatable(TheNet).__index, {}
    ENGINE.is_client, TheWorld.ismastersim = false, true
    net.IsDedicated = function() return false end
    net.SendWorldRollbackRequestToServer = function(_, n) steps[#steps + 1] = "recomeça " .. n end
    rawset(_G, "ShardGameIndex", { SaveCurrent = function(_, cb) steps[#steps + 1] = "salva" cb() end })
    local s = top()
    s:RefreshApply()
    T.eq(s.apply:GetText(), "Reconectar e aplicar")
    left, started = 0, {}
    s:Apply()
    shot("reconectar-mundo-dele")
    button(top(), "Reconectar").onclick()
    T.eq(table.concat(steps, ", "), "salva, recomeça 0")
    T.eq(left + #started, 0, "não é para sair do próprio servidor")
    ENGINE.is_client, TheWorld.ismastersim = true, false
end)

-- o que o mod faz no recomeço seguinte, já conectando
local function restart(settings)
    rawset(_G, "DST_RECONNECT_HOOKED", nil)
    Settings = settings
    local gave = {}
    OnNetworkDisconnect = function(m) gave[#gave + 1] = m end
    package.loaded.ww_reconnect = nil
    require("ww_reconnect").install()
    return gave
end

T.test("servidor ainda ocupado: insiste, com limite", function()
    started = {}
    local base = { reset_action = RESET_ACTION.JOIN_SERVER, serverIp = "10.0.0.7", serverPort = 10999, serverPassword = "x", ww_try = 1 }
    local gave = restart(base)
    OnNetworkDisconnect("ID_DST_INCOMING_CONNECTIONS_DISABLED", true)
    T.eq(#gave, 0) T.eq(#started, 0, "sem esperar")
    ENGINE.advance(R.RETRY + 0.2)
    T.eq(started[1].ww_try, 2) T.eq(started[1].serverPassword, "x")
    base.ww_try = R.TRIES
    gave = restart(base)
    OnNetworkDisconnect("ID_DST_INCOMING_CONNECTIONS_DISABLED", true)
    ENGINE.advance(R.RETRY + 0.2)
    T.eq(#started, 1, "não parou") T.eq(gave[1], "ID_DST_INCOMING_CONNECTIONS_DISABLED")
end)

T.test("senha errada: pergunta de novo; cancelar mostra o aviso do jogo", function()
    started = {}
    local gave = restart({ reset_action = RESET_ACTION.JOIN_SERVER, serverIp = "10.0.0.7", serverPort = 10999, serverPassword = "x", ww_try = 1 })
    OnNetworkDisconnect("ID_INVALID_PASSWORD", true)
    T.eq(top().name, "InputDialogScreen") T.eq(#gave, 0)
    top().edit_text:SetString("agora vai")
    button(top(), S.JOIN).onclick()
    T.eq(started[1].serverPassword, "agora vai")
    OnNetworkDisconnect("ID_INVALID_PASSWORD", true)
    button(top(), S.CANCEL).onclick()
    T.eq(gave[1], "ID_INVALID_PASSWORD")
end)

T.test("a troca de mundo do próprio jogo e os outros erros ficam como sempre foram", function()
    local gave = restart({ reset_action = RESET_ACTION.JOIN_SERVER, serverIp = "10.0.0.7", serverPort = 10999 })
    OnNetworkDisconnect("ID_INVALID_PASSWORD", true)
    T.eq(gave[1], "ID_INVALID_PASSWORD")
    gave = restart({ reset_action = RESET_ACTION.JOIN_SERVER, serverIp = "10.0.0.7", serverPort = 10999, ww_try = 1 })
    OnNetworkDisconnect("E_BANNED", true)
    T.eq(gave[1], "E_BANNED")
end)

-- o c_connect do jogo nasce depois dos mods e chama TheNet:StartClient: é ali que o mod escuta
T.test("quem entra pelo console do menu também pode reconectar, mesmo com o Otimizador do Cliente ligado antes", function()
    rawset(_G, "DST_RECONNECT_HOOKED", true)
    Settings = {}
    local net = getmetatable(TheNet).__index
    net.StartClient = function() return true end
    package.loaded.ww_reconnect = nil
    require("ww_reconnect").install()
    T.ok(TheNet:StartClient("10.0.0.9", 11000, 0, "segredo-de-teste"))
    -- o recomeço seguinte, já no mundo
    rawset(_G, "DST_RECONNECT_HOOKED", nil)
    package.loaded.ww_reconnect = nil
    local novo = require("ww_reconnect")
    novo.install()
    listing, master, here = nil, "NOVE", "CAVERNA"
    ENGINE.advance(5.2)
    T.eq(novo.address().ip .. ":" .. novo.address().port, "10.0.0.9:11000")
    T.ok(novo.needs_password())
    master = "OUTRO"
    T.ok(not novo.can(), "reconectaria no servidor errado")
    T.ok(not ENGINE.storage.reconnect_address:find("segredo", 1, true), "guardou a senha")
end)

T.test("quem entra pela lista com o personagem nas cavernas também", function()
    rawset(_G, "DST_RECONNECT_HOOKED", nil)
    Settings = {}
    local joined
    JoinServer = function(s) joined = s end
    package.loaded.ww_reconnect = nil
    require("ww_reconnect").install()
    JoinServer({ ip = "10.0.0.5", port = 10999, steamnat = true, steamnatstr = "77", has_password = false, name = "Outro" })
    T.eq(joined.name, "Outro", "não entrou")
    -- o jogo encaminha para as cavernas: essa conexão não pode ser anotada
    getmetatable(TheNet).__index.StartClient = function() return true end -- o recomeço zera os ganchos
    rawset(_G, "DST_RECONNECT_HOOKED", nil)
    Settings = { reset_action = RESET_ACTION.JOIN_SERVER, serverIp = "10.0.0.5", serverPort = 10998 }
    package.loaded.ww_reconnect = nil
    require("ww_reconnect").install()
    TheNet:StartClient("10.0.0.5", 10998, nil, "interna", "78")
    rawset(_G, "DST_RECONNECT_HOOKED", nil)
    Settings = {}
    package.loaded.ww_reconnect = nil
    local novo = require("ww_reconnect")
    novo.install()
    listing, password, master, here = { ip = "10.0.0.5", port = 10998 }, true, "CINCO", "CAVERNA"
    ENGINE.advance(5.2)
    T.eq(novo.address().port .. " " .. novo.address().net, "10999 77")
    T.ok(not novo.needs_password())
    T.ok(not ENGINE.storage.reconnect_address:find("interna", 1, true), "guardou a senha das cavernas")
end)
