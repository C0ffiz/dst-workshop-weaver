-- A sessão da conta Klei cai no meio da partida, e a troca de mundo trava em tela preta.
-- A tela, a janela e a volta ao menu são as do jogo; a conta é a do motor de mentira.

local app, said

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
            A.waiting, A.token = false, works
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
    ENGINE.advance(1.2)
end

T.test("menu: com a sessão de pé, o Weaver não mexe na conta", function()
    klei(true)
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true } })
    app = require("ww_main").app
    said = {}
    app.toast = function(_, text) said[#said + 1] = text end
    open_menu()
    ENGINE.advance(5)
    T.eq(app.session:State(), "ok")
    T.eq(#ENGINE.account.logins, 0)
end)

T.test("mundo: a sessão cai e é renovada pelo mesmo caminho do menu do jogo", function()
    TheFrontEnd:PopScreen()
    TheWorld = CreateEntity("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    be_in_world()
    local A = klei(true)
    drop()
    ENGINE.advance(6)
    T.eq(table.concat(A.logins, ","), "Client Login", "uma vez só")
    T.eq(app.session:State(), "ok")
    T.ok(heard("renovada"), "o jogador fica sabendo")
    T.eq(app.settings:get("session_trial"), 1, "ainda em observação")
    ENGINE.advance(16)
    T.eq(app.settings:get("session_trial"), 0, "o jogo aguentou")
end)

T.test("a Klei não renova: avisa uma vez, espera e tenta de novo", function()
    said = {}
    local A = klei(false)
    drop()
    ENGINE.advance(20, 0.1)
    T.eq(#A.logins, 1)
    T.ok(heard("saia para o menu"), "diz o que fazer")
    ENGINE.advance(60, 0.1)
    T.eq(#A.logins, 2, "de novo depois de um minuto")
    T.eq(#said, 1, "sem repetir o aviso")
    klei(true)
    ENGINE.advance(130, 0.1)
    T.eq(app.session:State(), "ok")
end)

T.test("se o jogo não sobreviveu a duas renovações, ou se o jogador desligou, só avisa", function()
    for _, set in ipairs({ { "session_trial", 2, 0 }, { "renew_session", false, true } }) do
        ENGINE.account.token = true
        ENGINE.advance(20, 0.1)
        app.settings:set(set[1], set[2])
        said = {}
        local A = klei(true)
        drop()
        ENGINE.advance(5)
        T.eq(#A.logins, 0, set[1])
        T.ok(heard("saia para o menu"), set[1])
        app.settings:set(set[1], set[3])
        OnAccountEvent(true, 3)
    end
    ENGINE.account.token = true
    ENGINE.advance(2)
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

T.test("troca de mundo normal: nenhuma janela aparece", function()
    leave_world()
    ENGINE.advance(20, 0.1)
    T.eq(top(), nil)
    be_in_world()
    T.eq(app.session.black, 0)
end)

T.test("tela preta sem sessão: em 12 s aparece a saída, e ela leva ao menu", function()
    app.settings:set("renew_session", false)
    klei(false)
    drop()
    leave_world()
    ENGINE.advance(8, 0.1)
    T.eq(top(), nil, "cedo demais para dizer que travou")
    ENGINE.advance(8, 0.1)
    T.eq(top() ~= nil and top().name, "PopupDialogScreen")
    T.ok(TheFrontEnd:GetFadeLevel() <= 0, "a janela dá para ver")
    shot("tela-preta")
    T.ok(T.state_read("game/outbox.jsonl"):find("world.stuck", 1, true), "fica anotado para as IAs")

    button(top(), "Esperar mais").onclick()
    T.eq(top(), nil)
    T.eq(TheFrontEnd:GetFadeLevel(), 1)
    ENGINE.advance(16, 0.1)
    T.eq(top() ~= nil and top().name, "PopupDialogScreen", "se continuar presa, pergunta de novo")

    local asked
    DoRestart = function(save) asked = save end
    button(top(), "Voltar ao menu").onclick()
    T.eq(asked, false, "sem salvar por cima, como na queda de conexão do jogo")
end)

T.test("tela preta com a sessão de pé: espera 45 s, porque o servidor pode só estar lento", function()
    be_in_world()
    OnAccountEvent(true, 3)
    ENGINE.account.token = true
    ENGINE.advance(2)
    leave_world()
    ENGINE.advance(40, 0.1)
    T.eq(top(), nil)
    ENGINE.advance(8, 0.1)
    T.eq(top() ~= nil and top().name, "PopupDialogScreen")
    shot("tela-preta-lento")
    be_in_world()
    TheFrontEnd:PopScreen()
end)

T.test("ajustes: o botão renova na hora e responde", function()
    said = {}
    local A = klei(true)
    app:open("settings")
    shot("ajustes-conta")
    button(top(), "Renovar agora").onclick()
    ENGINE.advance(4)
    T.eq(#A.logins, 1)
    T.ok(heard("renovada"))
end)
