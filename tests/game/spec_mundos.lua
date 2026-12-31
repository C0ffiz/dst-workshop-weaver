-- Meus mundos e Servidores: trocar de mundo e de servidor sem as telas do menu. O motor é de mentira: aqui se confere o que é
-- pedido a ele, e em que ordem. A troca de verdade foi provada no jogo (docs/TESTING.md).

local app, Worlds, Servers, R, V
local feitos, filhos, busca, listas, senha = {}, 0, false, {}, false
local sessao, hospeda, cliente = "S-AQUI", false, true
local net, sys, sim, usada

local function fez(o) feitos[#feitos + 1] = o end
local function tudo() return table.concat(feitos, " ") end
local function top() return TheFrontEnd:GetActiveScreen() end

local function textos(root, out)
    out = out or {}
    if root.shown == false then return out end
    if root.GetString ~= nil and root:GetString() ~= "" then out[#out + 1] = root:GetString() end
    for _, c in pairs(root.children or {}) do textos(c, out) end
    return out
end
local function mostra(root, s) return table.concat(textos(root), "\n"):find(s, 1, true) ~= nil end
local function achar(root, pred)
    if root.shown == false then return end
    if pred(root) then return root end
    for _, c in pairs(root.children or {}) do
        local f = achar(c, pred)
        if f ~= nil then return f end
    end
end
local function botao(root, label)
    return T.ok(achar(root, function(w) return w.onclick ~= nil and w.text ~= nil and w.text:GetString() == label end), "sem botão " .. label)
end

local function ent(prefab, tags)
    local inst = CreateEntity(prefab)
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.prefab = prefab
    for _, t in ipairs(tags or {}) do inst:AddTag(t) end
    return inst
end

-- os mundos deste PC
local MUNDOS = {
    [1] = { nome = "Ilha dos Amigos", sessao = "S-1", cavernas = true, senha = "segredo-de-teste", mods = { ["workshop-3333"] = { enabled = true } }, dia = "Outono dia 12", jogado = 5000 },
    [2] = { nome = "Só meu", sessao = "S-2", cavernas = false, mods = {}, dia = "Inverno dia 24", jogado = 9000 },
    [3] = { nome = "Com mod que falta", sessao = "S-3", cavernas = false, mods = { ["workshop-999"] = { enabled = true } }, dia = "Verão dia 60", jogado = 100 },
    [4] = { nome = "Antigo", sessao = "S-4", cavernas = false, mods = {}, dia = "Primavera dia 3", jogado = 50, antigo = true },
}
local function parte(slot, nome)
    local m = MUNDOS[slot]
    if m == nil or nome == "Caves" and not m.cavernas then return nil end
    return {
        IsValid = function() return true end,
        GetServerData = function() return { name = m.nome, password = m.senha or "", description = "", online_mode = false, privacy_type = 2, game_mode = "survival", max_players = 6, pvp = false, encode_user_path = true, playstyle = "social" } end,
        GetGenOptions = function() return not m.antigo and { id = nome, overrides = { day = "default" } } or nil end,
        GetEnabledServerMods = function() return nome == "Master" and m.mods or {} end,
        GetSession = function() return m.sessao end,
        LoadEnabledServerMods = function() fez("mods" .. slot) end,
        SetServerShardData = function(_, _, dados, cb) T.eq(dados.encode_user_path, true) fez("ficha" .. slot) cb() end,
    }
end

T.test("preparo", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true, ["workshop-3333"] = true } })
    app, Worlds, Servers, R, V = require("ww_main").app, require("ww_worlds"), require("ww_servers"), require("ww_reconnect"), require("ww_travel")
    open_menu()
    TheFrontEnd:PopScreen()
    net, sim = getmetatable(TheNet).__index, getmetatable(TheSim).__index
    sim.GetSaveFiles = function() local r = {} for s, m in pairs(MUNDOS) do r[s] = m.cavernas end return r end
    ShardSaveGameIndex = { slots = {}, slot_cache = {}, GetShardIndex = function(_, s, n) return parte(s, n) end,
        GetSlotDayAndSeasonText = function(_, s) return MUNDOS[s].dia end, GetSlotLastTimePlayed = function(_, s) return MUNDOS[s].jogado end, GetSlotCharacter = function() return "wilson" end }
    ShardGameIndex = { SaveCurrent = function(_, cb, fim) T.eq(fim, true) fez("salvou") cb() end }
    TheWorld = ent("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    TheWorld.net = { components = { shardstate = { GetMasterSessionId = function() return sessao end } } }
    ThePlayer = ent("wilson", { "player" })
    ThePlayer.OnDespawn = function() fez("despediu") end
    AllPlayers = { ThePlayer }
    ENGINE.is_client = true
    net.GetIsClient = function() return cliente end
    net.GetIsHosting = function() return hospeda end
    net.IsDedicated = function() return false end
    net.GetSessionIdentifier = function() return sessao end
    net.GetServerListing = function() return { ip = "10.0.0.7", port = 10999 } end
    net.GetServerHasPassword = function() return senha end
    net.GetServerName = function() return "Mundo dos Amigos" end
    net.Disconnect = function() fez("saiu") end
    net.GetChildProcessStatus = function() return filhos end
    net.GetChildProcessError = function() return false end
    net.SetServerPlaystyle = function() end
    net.JoinServerResponse = function() end
    net.SendRemoteExecute = function(_, s) T.eq(s, "c_shutdown(true)") fez("pediu") end
    net.SetCheckVersionOnQuery = function(_, v) T.eq(v, true) end
    net.SearchServers = function() busca = true fez("buscou") end
    net.IsSearchingServers = function() return busca end
    net.GetServerListings = function() return listas end
    net.DownloadServerDetails = function(_, row) fez("detalhes " .. row) end
    net.GetServerListingFromActualIndex = function(_, i) return listas[i] end
    sys = getmetatable(TheSystemService).__index
    sys.StopDedicatedServers = function() fez("fechou") filhos = 0 end
    sys.EnableStorage = function() end
    sys.StartDedicatedServers = function(_, slot, cavernas, ficha)
        fez("ligou" .. slot)
        sys.ficha = ficha
        filhos = cavernas and 1 or 0
        return true
    end
    StartNextInstance = function(p)
        p = p or {}
        fez(p.reset_action == RESET_ACTION.JOIN_SERVER and "entra " .. p.serverIp .. ":" .. p.serverPort or p.reset_action == RESET_ACTION.LOAD_SLOT and "abre" .. p.save_slot or "menu")
        usada = p.serverPassword
    end
    net.StartClient = function(_, ip, port, _, senha_usada) fez("direto " .. ip .. ":" .. port) usada = senha_usada return true end
    rawset(_G, "DoWorldOverseerShutdown", function() end)
    SerializeUserSession = function() fez("mapa") end
    GetDefaultServerData = function() return {} end
    -- a tela de carregamento do próprio jogo; as dicas dela leem as teclas, que aqui não existem
    TheLoadingTips.PickLoadingTip = function() end
    rawset(_G, "global_loading_widget", require("widgets/redux/loadingwidget")())
    global_loading_widget:SetHAnchor(ANCHOR_LEFT) global_loading_widget:SetVAnchor(ANCHOR_BOTTOM) global_loading_widget:SetScaleMode(SCALEMODE_PROPORTIONAL)
    app:entries(true)
end)

T.test("a lista: do mais recente para o mais antigo, com o que impede de abrir", function()
    local l = Worlds.list()
    T.eq(#l, 4) T.eq(l[1].slot, 2) T.eq(l[2].slot, 1)
    T.eq(l[2].caves, true) T.eq(l[2].password, true) T.eq(#l[2].missing, 0)
    T.eq(l[3].missing[1], "workshop-999")
    T.ok(l[4].blocked ~= nil, "antigo sem aviso")
    app:open("worlds")
    T.ok(mostra(top(), "Ilha dos Amigos") and mostra(top(), "Inverno dia 24"))
    shot("mundos")
end)

T.test("de um servidor para um mundo com cavernas: sai, liga, espera os dois programas e entra", function()
    feitos = {}
    top().page:Select(1)
    botao(top(), "Ir para este mundo").onclick()
    shot("mundos-confirmar")
    T.ok(mostra(top(), "Ilha dos Amigos") and mostra(top(), "Outono dia 12"), "não diz qual mundo é")
    T.eq(#feitos, 0, "saiu sem confirmar")
    botao(top(), "Ir").onclick()
    T.eq(top().name, "WeaverTravel") T.eq(#feitos, 0, "a tela tem de aparecer antes de o jogo parar para salvar")
    T.eq(global_loading_widget.shown, true) T.ok(mostra(global_loading_widget, "Salvando e saindo."))
    shot("indo-salvando")
    ENGINE.advance(.6)
    T.eq(tudo(), "mapa saiu mods1 ligou1")
    T.eq(sys.ficha.settings.NETWORK.cluster_name, "Ilha dos Amigos") T.eq(sys.ficha.settings.NETWORK.cluster_password, "segredo-de-teste")
    T.eq(sys.ficha.settings.NETWORK.lan_only_cluster, "true") T.eq(sys.ficha.settings.NETWORK.offline_cluster, "true")
    T.ok(sys.ficha.world1gen:find("Master", 1, true) and sys.ficha.world2gen:find("Caves", 1, true), "opções trocadas")
    ENGINE.advance(3)
    T.eq(tudo(), "mapa saiu mods1 ligou1", "entrou antes da hora")
    ENGINE.advance(20)
    T.ok(global_loading_widget.shown and global_loading_widget.is_enabled, "o carregamento se escondeu sozinho")
    T.ok(mostra(global_loading_widget, "Ligando a superfície e as cavernas."))
    shot("indo-ligando")
    filhos = 3
    ENGINE.advance(1)
    T.eq(tudo(), "mapa saiu mods1 ligou1 direto 127.0.0.1:10999")
    T.eq(usada, "segredo-de-teste")
    T.ok(mostra(global_loading_widget, "Entrando no mundo."))
    shot("indo-entrando")
    -- só uma tela: a janela "Conectando" do jogo não entra por cima
    ShowConnectingToGamePopup()
    T.eq(top().name, "WeaverTravel")
    -- mas um aviso dele aparece, e o carregamento sai da frente
    local K = require("ww_ui")
    K.popup("Aviso", "do jogo")
    T.eq(global_loading_widget.shown, false, "taparia o aviso")
    TheFrontEnd:PopScreen()
    T.eq(global_loading_widget.shown, true, "não voltou")
end)

T.test("clicar de novo não recomeça nada, e nenhuma tecla passa para o jogo", function()
    local antes = tudo()
    T.eq(Worlds.open(2), false)
    Worlds.join({ ip = "10.1.1.1", port = 11000, net = "", pass = true })
    app:open("worlds")
    T.eq(top().name, "WeaverTravel")
    T.eq(top():OnControl(CONTROL_CANCEL, false), true, "não dá para desistir já entrando") T.eq(top():OnControl(CONTROL_ACCEPT, false), true)
    ENGINE.advance(3)
    T.eq(tudo(), antes)
    V.stop()
end)

T.test("cancelar enquanto liga: desliga os programas e vai ao menu, sem entrar depois", function()
    feitos, filhos = {}, 0
    Worlds.open(1)
    top():OnControl(CONTROL_CANCEL, false) -- no meio de um salvamento não
    ENGINE.advance(1)
    T.eq(tudo(), "mapa saiu mods1 ligou1")
    filhos = 1
    top():OnControl(CONTROL_CANCEL, false)
    ENGINE.advance(5)
    T.ok(mostra(global_loading_widget, "Cancelando. O mundo só fecha depois que termina de ligar."))
    T.eq(tudo(), "mapa saiu mods1 ligou1", "mandou fechar no meio: o jogo congela até o mundo terminar de ligar")
    filhos = 3
    ENGINE.advance(2)
    T.eq(tudo(), "mapa saiu mods1 ligou1 fechou saiu menu")
    T.eq(global_loading_widget.shown, false) T.ok(rawget(global_loading_widget, "OnUpdate") == nil, "não devolveu a peça do jogo")
    filhos = 0
end)

T.test("de um mundo com cavernas para um sem: os programas fecham antes de abrir o outro", function()
    feitos, hospeda, sessao = {}, true, "S-1"
    sys.StopDedicatedServers = function() fez("fechou") end -- demoram a fechar
    filhos = 3
    Worlds.open(2)
    ENGINE.advance(.3)
    -- a parte em que ele está fecha sozinha, e a queda da conexão que vem disso não vira aviso
    T.eq(tudo(), "mapa pediu")
    OnNetworkDisconnect("ID_CONNECTION_LOST", true)
    T.eq(top().name, "WeaverTravel")
    ENGINE.advance(3)
    T.eq(tudo(), "mapa pediu saiu saiu fechou", "não esperou fechar")
    filhos = 0
    ENGINE.advance(3)
    T.eq(tudo(), "mapa pediu saiu saiu fechou mods2 ligou2 ficha2 abre2")
    T.eq(sys.ficha.world2gen, "")
    V.stop()
end)

T.test("de um mundo sem cavernas: salva, vai ao menu e abre sozinho, uma vez só", function()
    feitos, hospeda, sessao, cliente, TheWorld.ismastersim = {}, false, "S-2", false, true
    Worlds.open(1)
    shot("indo-pelo-menu")
    ENGINE.advance(.3)
    T.eq(tudo(), "despediu salvou saiu menu", "não pode esperar nada depois de sair")
    V.stop()
    local mundo = TheWorld
    TheWorld, feitos, filhos = nil, {}, 0
    T.eq(Worlds.resume(), true)
    ENGINE.advance(.2)
    T.eq(tudo(), "mods1 ligou1")
    filhos = 3
    ENGINE.advance(1)
    T.eq(tudo(), "mods1 ligou1 direto 127.0.0.1:10999")
    V.stop()
    feitos = {}
    T.eq(Worlds.resume(), false, "abriria de novo a cada volta ao menu")
    ENGINE.storage.ww_next_world = "1 " .. (os.time() - 4000)
    T.eq(Worlds.resume(), false, "anotação velha")
    T.eq(#feitos, 0)
    TheWorld = mundo
end)

T.test("para um servidor, de um mundo sem cavernas: salva e entra na hora", function()
    feitos = {}
    Worlds.join({ ip = "10.1.1.1", port = 11000, net = "x", pass = false })
    ENGINE.advance(.2)
    T.eq(tudo(), "despediu salvou saiu entra 10.1.1.1:11000", "sem o personagem, o jogo quebra se o mundo der mais um passo: só recomeçando")
    V.stop()
    cliente, TheWorld.ismastersim, sessao = true, false, "S-AQUI"
end)

T.test("se os programas não ligam, sobra o aviso do jogo, e não uma tela preta", function()
    local aviso
    local antes = OnNetworkDisconnect
    OnNetworkDisconnect = function(m) aviso = m end
    sys.StartDedicatedServers = function() return false end
    Worlds.open(1)
    ENGINE.advance(R.WAIT + 1)
    T.eq(aviso, "ID_DST_DEDICATED_SERVER_STARTUP_FAILED")
    V.stop()
    OnNetworkDisconnect = antes
end)

T.test("servidores visitados: anotados ao entrar, sem a senha", function()
    senha = true
    T.eq(Servers.note(), true)
    hospeda = true
    T.eq(Servers.note(), false, "o mundo é dele")
    hospeda = false
    local v = Servers.visited()
    T.eq(#v, 1) T.eq(v[1].name, "Mundo dos Amigos") T.eq(v[1].ip, "10.0.0.7") T.eq(v[1].pass, true) T.eq(v[1].current, true)
    sessao = "S-OUTRO"
    T.eq(Servers.visited()[1].current, false)
    app:open("servers")
    T.ok(mostra(top(), "Mundo dos Amigos") and mostra(top(), "Já visitados"))
    shot("servidores-visitados")
end)

local function lista()
    local r = {}
    local function s(t)
        r[#r + 1] = { name = t[1], ip = "10.2.0." .. (#r + 1), port = 10999, has_password = t.senha == true, current_players = t.n or 0, max_players = t.max or 6, ping = t.ping or -1, mods_enabled = t.mods ~= nil,
            mods_description = t.mods or {}, has_details = true, friend_playing = t.amigo == true, description = t.desc or "", row = tostring(#r + 1), session = "X" .. #r, allow_new_players = t.fechado ~= true, friends_only = t.so_amigos == true, lan_only = false }
    end
    s({ "Brasil Survival #1", n = 4, ping = 30, desc = "Servidor calmo, sem PVP." })
    s({ "BRASIL cheio", n = 6, ping = 20 })
    s({ "Brasil com senha", n = 2, ping = 25, senha = true })
    s({ "Brasil modado", n = 5, ping = 40, mods = { { mod_name = "workshop-1111", modinfo_name = "Relógio", all_clients_require_mod = true }, { mod_name = "workshop-777", modinfo_name = "Mapa Grande", all_clients_require_mod = true }, { mod_name = "workshop-778", modinfo_name = "Só do servidor", all_clients_require_mod = false } } })
    s({ "Longe daqui", n = 1, ping = 300 })
    s({ "Só para amigos", n = 1, ping = 10, so_amigos = true })
    s({ "Casa da Ana", n = 1, ping = 80, amigo = true })
    for i = 1, 300 do s({ "Vazio " .. i }) end
    return r
end

T.test("a busca: palavras no nome, filtros, os melhores primeiro, e só o que dá para entrar", function()
    listas, feitos = lista(), {}
    botao(top(), "Buscar").onclick()
    T.eq(tudo(), "buscou")
    T.ok(mostra(top(), "Buscando servidores"))
    busca = false
    ENGINE.advance(.2)
    T.eq(#Servers.results, 306, "o que é só para amigos ficaria na lista")
    local p, total = Servers.pick("", "all")
    T.eq(#p, Servers.SHOW) T.eq(total, 306) T.eq(p[1].name, "Casa da Ana", "com amigos primeiro")
    T.eq(#Servers.pick("brasil", "all"), 4) T.eq(#Servers.pick("  SURVIVAL brasil ", "all"), 1)
    for _, s in ipairs((Servers.pick("brasil", "open"))) do T.ok(not s.pass and s.n < s.max, s.name) end
    T.eq(#Servers.pick("", "friends"), 1)
    app.server_query.text = "brasil"
    top().page:Refresh()
    shot("servidores")
end)

T.test("mods que faltam: diz quais, e não deixa entrar; os que são só do servidor não contam", function()
    local pg = top().page
    pg:Select(function(s) return s.name == "Brasil modado" end)
    ENGINE.advance(.2)
    T.ok(mostra(top(), "Mapa Grande") and not mostra(top(), "Só do servidor"), table.concat(textos(top()), "|"))
    T.eq(botao(top(), "Entrar neste servidor"):IsEnabled(), false)
    shot("servidores-mods")
    pg:Select(function(s) return s.name == "BRASIL cheio" end)
    T.ok(mostra(top(), "Este servidor está cheio."))
end)

T.test("com senha: pede antes de sair, e cancelar fica no mundo", function()
    feitos = {}
    top().page:Select(function(s) return s.name == "Brasil com senha" end)
    botao(top(), "Entrar neste servidor").onclick()
    botao(top(), "Entrar").onclick()
    T.eq(top().name, "InputDialogScreen")
    botao(top(), STRINGS.UI.SERVERLISTINGSCREEN.CANCEL).onclick()
    ENGINE.advance(3)
    T.eq(#feitos, 0, "saiu: " .. tudo())
    Worlds.join({ ip = "10.2.0.3", port = 10999, net = "", pass = true })
    top().edit_text:SetString("segredo-de-teste")
    botao(top(), STRINGS.UI.SERVERLISTINGSCREEN.JOIN).onclick()
    ENGINE.advance(.6)
    T.eq(tudo(), "mapa saiu direto 10.2.0.3:10999")
    T.eq(usada, "segredo-de-teste")
    shot("entrando-servidor")
    -- senha errada: pergunta de novo, por cima da tela
    OnNetworkDisconnect("ID_INVALID_PASSWORD", true)
    T.eq(top().name, "InputDialogScreen")
    top().edit_text:SetString("segredo-de-teste-2")
    botao(top(), STRINGS.UI.SERVERLISTINGSCREEN.JOIN).onclick()
    T.eq(usada, "segredo-de-teste-2")
    V.stop()
end)

T.test("nenhuma senha foi parar em arquivo ou no registro", function()
    for nome, texto in pairs(ENGINE.storage) do T.ok(not tostring(texto):find("segredo-de-teste", 1, true), "em " .. nome) end
    for _, l in ipairs(T.log or {}) do T.ok(not l:find("segredo-de-teste", 1, true), "no registro") end
end)

T.test("esquecer um servidor", function()
    Servers.results = nil
    app:open("servers")
    botao(top(), "Esquecer").onclick()
    T.eq(#Servers.visited(), 0)
    T.ok(mostra(top(), "aparecem aqui"))
end)
