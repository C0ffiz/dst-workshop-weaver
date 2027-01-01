-- A sessão da conta Klei cai no meio da partida, e a troca de mundo para em tela preta: o Weaver entra na conta
-- e no servidor de novo, sem o menu. A tela e as janelas são as do jogo; a conta e a rede são do motor de mentira,
-- que, como o de verdade, ignora a resposta da Klei enquanto há um servidor conectado.

local app, said, Account, Reconnect
local connected, left, joins = false, 0, {}
local dead = false -- a Klei já encerrou a sessão, e o motor ainda não sabe

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function button(root, label)
    if root.onclick ~= nil and root.text ~= nil and root.text:GetString() == label then
        return root
    end
    for _, c in pairs(root.children or {}) do
        local b = button(c, label)
        if b ~= nil then return b end
    end
end

local function heard(text)
    for _, s in ipairs(said) do
        if s:find(text, 1, true) then return true end
    end
    return false
end

-- como o motor: a resposta chega depois, e ele avisa pelo OnAccountEvent
local function klei(works, delay)
    local A = ENGINE.account
    A.logins = {}
    A.login = function()
        A.waiting = true
        TheFrontEnd.overlayroot.inst:DoStaticTaskInTime(delay or 1, function()
            A.waiting = false
            if dead and A.token then -- o motor só confere a que já tem (resposta 6)
                dead, A.token = false, false
                return OnAccountEvent(false, 6, "E_INVALID_TOKEN")
            end
            if connected then return end -- "Ignored: [200] Account Communication Success (3)"
            A.token = works
            OnAccountEvent(works, 3, not works and "E_INVALID_TOKEN" or nil)
        end)
    end
    return A
end

local function drop()
    ENGINE.account.token = false
    OnAccountEvent(false, 6, "E_INVALID_TOKEN")
end

-- o que OnPlayerDeactivated (gamelogic.lua) faz quando o personagem entra na caverna
local function leave_world()
    ThePlayer = nil
    TheFrontEnd:ClearScreens()
    TheFrontEnd:SetFadeLevel(1)
end

local function be_in_world()
    ThePlayer = CreateEntity("wilson")
    ThePlayer.entity:AddTransform()
    ThePlayer.prefab = "wilson"
    TheFrontEnd:SetFadeLevel(0)
    connected = true
    ENGINE.advance(1.2)
end

-- um servidor de outra pessoa, com cavernas
local function server(pass)
    local net = getmetatable(TheNet).__index
    ENGINE.is_client = true
    net.GetServerListing = function() return { ip = "10.0.0.7", port = 10999 } end
    net.GetServerHasPassword = function() return pass == true end
    net.GetSessionIdentifier = function() return "SUPERFICIE" end
    net.GetIsHosting = function() return false end
    net.Disconnect = function() left, connected = left + 1, false end
    net.StartClient = function(_, ip, port, _, password)
        joins[#joins + 1] = { to = ip .. ":" .. port, pass = password, token = ENGINE.account.token }
        return true
    end
    rawset(_G, "StartNextInstance", function(p) joins[#joins + 1] = { to = p.serverIp .. ":" .. p.serverPort, pass = p.serverPassword, reset = true } end)
    TheWorld.net = { components = { shardstate = { GetMasterSessionId = function() return "SUPERFICIE" end } } }
    left, joins = 0, {}
end

-- cada troca de mundo começa com estes scripts novos
local function fresh()
    app.session.recovered, app.session.black = nil, 0
    Reconnect.leaving = false
end

T.test("menu: com a sessão de pé, o Weaver não mexe na conta; se ela cai, renova", function()
    local A = klei(true)
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true } })
    app, Account, Reconnect = require("ww_main").app, require("ww_account"), require("ww_reconnect")
    said = {}
    app.toast = function(_, text) said[#said + 1] = text end
    open_menu()
    ENGINE.advance(5)
    T.eq(Account.state(), "ok")
    T.eq(#A.logins, 0)
    drop()
    ENGINE.advance(5)
    T.eq(table.concat(A.logins, ","), "Client Login", "uma vez só")
    T.eq(Account.state(), "ok")
end)

T.test("menu: a Klei não responde, e ele espera antes de tentar de novo", function()
    local A = klei(false)
    drop()
    ENGINE.advance(20, 0.1)
    T.eq(#A.logins, 1)
    ENGINE.advance(60, 0.1)
    T.eq(#A.logins, 2, "de novo depois de um minuto")
    klei(true)
    ENGINE.advance(130, 0.1)
    T.eq(Account.state(), "ok")
end)

T.test("mundo: a sessão cai e ele não insiste à toa, nem incomoda quem joga", function()
    TheFrontEnd:PopScreen()
    TheWorld = CreateEntity("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    server()
    be_in_world()
    ENGINE.advance(8, 0.1)
    T.ok(app.session.home ~= nil, "anotou por onde se volta")
    T.eq(app.session.home.to.port, 10999)
    said = {}
    local A = klei(true)
    drop()
    ENGINE.advance(200, 0.1)
    T.eq(#A.logins, 0, "o motor ignoraria")
    T.eq(#said, 0)
    T.ok(T.state_read("game/outbox.jsonl"):find("session.lost", 1, true), "fica anotado para as IAs")
end)

T.test("troca de mundo sem sessão: sai, entra na conta, e só então volta ao servidor", function()
    local A = klei(true)
    drop()
    leave_world()
    ENGINE.advance(3)
    T.eq(left, 0, "cedo demais para dizer que parou")
    ENGINE.advance(1.6)
    T.eq(top() ~= nil and top().name, "WeaverTravel", "a tela de carregamento, não uma janela")
    shot("renovando")
    T.eq(left, 1)
    T.eq(#joins, 0, "pediu para entrar sem a sessão")
    ENGINE.advance(4)
    T.eq(#A.logins, 1)
    T.eq(#joins, 1)
    T.eq(joins[1].to, "10.0.0.7:10999") T.eq(joins[1].token, true) T.eq(joins[1].reset, nil, "sem recomeçar o jogo")
    T.ok(T.state_read("game/outbox.jsonl"):find("world.stuck", 1, true), "fica anotado para as IAs")
    shot("voltando")
end)

T.test("se o servidor não responde, abre a janela com saída, e dá para tentar de novo", function()
    ENGINE.advance(Reconnect.STUCK + 1)
    T.eq(top() ~= nil and top().name, "PopupDialogScreen")
    T.ok(TheFrontEnd:GetFadeLevel() <= 0, "a janela dá para ver")
    shot("tela-preta")
    button(top(), "Reconectar").onclick()
    T.eq(top().name, "WeaverTravel")
    ENGINE.advance(5)
    T.eq(#joins, 2)
    ENGINE.advance(Reconnect.STUCK + 1)
    local asked
    DoRestart = function(save) asked = save end
    button(top(), "Voltar ao menu").onclick()
    T.eq(asked, false, "sem salvar por cima, como na queda de conexão do jogo")
end)

T.test("a sessão morreu e o motor ainda não sabe: a troca para do mesmo jeito, e ele resolve", function()
    fresh() server()
    be_in_world()
    OnAccountEvent(true, 3)
    local A = klei(true)
    A.token, dead = true, true
    ENGINE.advance(2)
    leave_world()
    ENGINE.advance(7)
    T.eq(left, 0, "uma troca lenta ainda pode dar certo")
    ENGINE.advance(7)
    T.eq(left, 1) T.eq(#A.logins, 2, "o primeiro pedido só descobre que a velha morreu") T.eq(#joins, 1) T.eq(joins[1].token, true)
end)

T.test("a Klei recusa bem na hora de entrar: renova mais uma vez, e depois vai como o jogo faz", function()
    local A = ENGINE.account
    local n = #A.logins
    OnNetworkDisconnect("INVALID_GAME_SESSION_TOKEN", true)
    ENGINE.advance(3)
    T.eq(#joins, 2, "já tinha renovado: recomeça como o jogo")
    T.eq(joins[2].reset, true) T.eq(#A.logins, n)
    require("ww_travel").stop()
    fresh() server()
    ENGINE.account.token = true
    Reconnect.connect({ ip = "10.0.0.7", port = 10999, net = "" }, "abc", 1)
    T.eq(#joins, 1)
    OnNetworkDisconnect("INVALID_GAME_SESSION_TOKEN", true)
    ENGINE.advance(3)
    T.eq(#A.logins, n + 1, "numa entrada comum também")
    T.eq(#joins, 2) T.eq(joins[2].reset, nil) T.eq(joins[2].pass, "abc", "com a mesma senha")
    require("ww_travel").stop()
end)

T.test("servidor com senha: pede por cima do carregamento; cancelar leva à janela", function()
    fresh() server(true)
    be_in_world()
    app.session.home = Reconnect.home()
    T.eq(app.session.home.ask, true)
    klei(true)
    drop()
    leave_world()
    ENGINE.advance(5)
    T.eq(top().name, "InputDialogScreen")
    T.ok(TheFrontEnd:GetFadeLevel() <= 0, "a janela dá para ver")
    shot("senha")
    T.eq(left, 0)
    button(top(), STRINGS.UI.SERVERLISTINGSCREEN.CANCEL).onclick()
    ENGINE.advance(1)
    T.eq(top().name, "PopupDialogScreen")
    button(top(), "Reconectar").onclick()
    top().edit_text:SetString("segredo-de-teste")
    button(top(), STRINGS.UI.SERVERLISTINGSCREEN.JOIN).onclick()
    ENGINE.advance(5)
    T.eq(#joins, 1) T.eq(joins[1].pass, "segredo-de-teste")
    require("ww_travel").stop()
    for nome, texto in pairs(ENGINE.storage) do
        T.ok(not tostring(texto):find("segredo-de-teste", 1, true), "a senha foi parar em " .. nome)
    end
end)

T.test("desligado nos Ajustes: avisa quando cai, e na tela preta só mostra a janela", function()
    fresh() server()
    app.settings:set("renew_session", false)
    be_in_world()
    OnAccountEvent(true, 3)
    ENGINE.account.token = true
    ENGINE.advance(2)
    said = {}
    local A = klei(true)
    drop()
    ENGINE.advance(5)
    T.ok(heard("saia para o menu"), "diz o que fazer")
    leave_world()
    ENGINE.advance(6)
    T.eq(top() ~= nil and top().name, "PopupDialogScreen")
    T.eq(left + #A.logins, 0)
    TheFrontEnd:PopScreen()
    app.settings:set("renew_session", true)
end)

T.test("troca de mundo normal, ou o servidor recomeçando o mundo: nada aparece", function()
    fresh() server()
    be_in_world()
    OnAccountEvent(true, 3)
    ENGINE.account.token = true
    ENGINE.advance(2)
    leave_world()
    ENGINE.advance(5)
    T.eq(top(), nil)
    be_in_world()
    T.eq(app.session.black, 0)
    TheWorld.isdeactivated = true
    leave_world()
    ENGINE.advance(40)
    T.eq(top(), nil)
    T.eq(left, 0)
    TheWorld.isdeactivated = nil
    be_in_world()
end)

T.test("jogo offline: sem sessão é o normal, não é problema", function()
    said = {}
    TheFrontEnd:SetOfflineMode(true)
    local A = klei(true)
    ENGINE.account.token = false
    ENGINE.advance(5)
    T.eq(#A.logins + #said, 0)
    T.eq(app.session:Renew(true), false)
    TheFrontEnd:SetOfflineMode(false)
    ENGINE.account.token = true
    ENGINE.advance(2)
end)

T.test("ajustes: num mundo, o botão avisa que vai sair e voltar", function()
    fresh() server()
    local A = klei(true)
    app:open("settings")
    shot("ajustes-conta")
    button(top(), "Renovar agora").onclick()
    T.eq(top().name, "PopupDialogScreen")
    shot("ajustes-renovar")
    button(top(), "Cancelar").onclick()
    ENGINE.advance(2)
    T.eq(left + #A.logins, 0, "cancelou e saiu mesmo assim")
    button(top(), "Renovar agora").onclick()
    button(top(), "Reconectar").onclick()
    ENGINE.advance(6)
    T.eq(left, 1) T.eq(#A.logins, 1, "renova mesmo com a sessão parecendo boa")
    T.eq(#joins, 1)
    require("ww_travel").stop()
end)

T.test("ajustes: no menu, o botão renova na hora e responde", function()
    while top() ~= nil do TheFrontEnd:PopScreen() end
    TheWorld, ThePlayer = nil, nil
    connected, said = false, {}
    local A = klei(true)
    app:open("settings")
    button(top(), "Renovar agora").onclick()
    ENGINE.advance(4)
    T.eq(#A.logins, 1)
    T.ok(heard("renovada"))
end)
