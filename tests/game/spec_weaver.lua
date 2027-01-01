-- O Weaver dentro do jogo de verdade: main.lua, menu, tela e cada página.

local app

local function widgets(root, out)
    out = out or {}
    out[#out + 1] = root
    for _, c in pairs(root.children or {}) do
        widgets(c, out)
    end
    return out
end

-- botão visível cujo texto é `label`
function find_button(root, label)
    for _, w in ipairs(widgets(root)) do
        if w.onclick ~= nil and w.text ~= nil and w.text:GetString() == label and w:IsVisible() then
            return w
        end
    end
end

function click(root, label)
    local b = find_button(root, label)
    T.ok(b ~= nil, "botão não encontrado: " .. label)
    T.ok(b:IsEnabled(), "botão desligado: " .. label)
    b.onclick()
end

local function top()
    return TheFrontEnd:GetActiveScreen()
end

T.test("o jogo abre com o Weaver ligado, sem erro", function()
    ENGINE.ws_versions["workshop-2222"] = "2.2"
    ENGINE.ws_versions["workshop-1111"], ENGINE.ws_versions["workshop-3333"] = "1.0.0", "3.0"
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true } })
    app = require("ww_main").app
    T.ok(app ~= nil, "ww_main não iniciou")
    T.ok(T.logged("Workshop Weaver v"), "sem linha de início no log")
    T.ok(not KnownModIndex:IsModKnownBad("dst-workshop-weaver"))
    T.ok(T.state_read("game/outbox.jsonl"):find('"hello"', 1, true) ~= nil)
end)

T.test("botão no menu principal, acima de Mods, abre a tela", function()
    local main = open_menu()
    T.ok(main.menu.ww_button ~= nil, "botão não entrou no menu")
    T.eq(main.menu.items[3], main.menu.ww_button)
    shot("menu")
    main.menu.ww_button.onclick()
    T.eq(top().name, "WeaverScreen")
    shot("mods")
end)

T.test("página Mods: lista, filtros, ligar, dependência e aplicar", function()
    local s = top()
    local page = s.page
    T.eq(#page.items, 5)
    page:Select("workshop-3333")
    click(s, "Ligar")
    T.ok(KnownModIndex:IsModEnabled("workshop-3333"))
    T.ok(s.apply:IsVisible(), "botão de aplicar aparece")
    shot("mods-pendente")
    page:Select("workshop-1111")
    click(s, "Desligar")
    T.eq(top().name, "PopupDialogScreen", "avisa que outro mod precisa deste")
    shot("mods-dependencia")
    click(top(), "Cancelar")
    T.ok(KnownModIndex:IsModEnabled("workshop-1111"))
    app.mods_filter.q = "bau"
    page:RefreshList()
    T.eq(#page.items, 1, "busca sem acento")
    app.mods_filter.q = ""
    page:RefreshList()
    page:Select("workshop-1111")
    click(s, "Configurar")
    T.ok(top().name ~= "WeaverScreen", "abre a tela de opções do jogo")
    shot("mods-config")
    TheFrontEnd:PopScreen()
end)

T.test("organizar: favorito, etiqueta, grupo, anotação e ordem ficam gravados", function()
    local s = top()
    local page = s.page
    page:Select("workshop-1111")
    page:Set("fav")
    page:EditTags()
    T.eq(top().name, "WeaverDialog")
    shot("dialogo-etiqueta")
    TheFrontEnd:PopScreen()
    app.store:toggle_in("workshop-1111", "tags", "hud")
    app.store:toggle_in("workshop-1111", "groups", app.store:group_add("Com amigos"))
    app.store:set("workshop-1111", "note", "deixar no canto direito")
    s:Open("mods")
    s.page:Select("workshop-1111")
    shot("mods-organizado")
    s.page:EditTags()
    shot("dialogo-lista")
    TheFrontEnd:PopScreen()
    local text = T.state_read("catalog.json")
    T.ok(text:find('"hud"', 1, true) and text:find("Com amigos", 1, true))
    -- um grupo inteiro de uma vez; o Weaver e os de servidor ficam de fora
    local id = app.store:group_add("Leves")
    for _, m in ipairs({ "workshop-1111", "mod_local", "workshop-2222", "dst-workshop-weaver" }) do
        app.store:toggle_in(m, "groups", id)
    end
    app.mods_filter.group = "g:" .. id
    app:entries(true)
    s:Open("mods")
    shot("mods-grupo")
    local was = KnownModIndex:IsModEnabled("workshop-1111")
    click(s, "Ligar todos")
    shot("mods-grupo-confirmar")
    click(top(), "Ligar")
    T.ok(KnownModIndex:IsModEnabled("workshop-1111") and KnownModIndex:IsModEnabled("mod_local"))
    T.ok(not KnownModIndex:IsModEnabled("workshop-2222"), "mod de servidor não é ligado aqui")
    click(s, "Desligar todos")
    click(top(), "Desligar")
    T.ok(not KnownModIndex:IsModEnabled("mod_local") and KnownModIndex:IsModEnabled("dst-workshop-weaver"))
    require("ww_game").set_client_enabled("workshop-1111", was)
    app.mods_filter.group = "all"
    s:Open("mods")
    s.page:Select("workshop-3333")
    local before = s.page.items[#s.page.items].name
    s.page:Move(1)
    T.ok(#s.page.items == 5 and before ~= nil)
end)

T.test("perfis: guardar, trocar vendo o que muda, e voltar ao anterior", function()
    local s = top()
    s:Open("mods")
    local function on(name) return KnownModIndex:IsModEnabled(name) end
    local before = { on("workshop-1111"), on("mod_local"), on("workshop-3333") }
    click(s, "Perfis")
    T.eq(top().name, "WeaverDialog")
    click(top(), "Guardar o conjunto atual")
    for _, w in ipairs(widgets(top())) do
        if w.SetEditing ~= nil then w:SetString("Completo") end
    end
    click(top(), "Confirmar")
    T.eq(app.store:profile_named("completo"), "completo")
    -- uma IA sugeriu outro, com um mod que saiu do Workshop
    app.store.cat.profiles.leve = { name = "Leve", mods = { "mod_local", "workshop-9999" }, by = "codex", updated = 1 }
    top():Refresh()
    shot("perfis")
    for _, w in ipairs(widgets(top())) do
        if w.onclick ~= nil and w:IsVisible() and w.parent.item ~= nil and w.parent.hit == w and w.parent.item.id == "leve" then
            w.onclick()
            break
        end
    end
    shot("perfis-usar")
    click(top(), "Usar")
    T.eq(top(), s, "a janela fecha")
    T.ok(on("mod_local") and not on("workshop-1111") and not on("workshop-3333"))
    T.ok(on("dst-workshop-weaver"), "o Weaver nunca sai")
    local r = require("ww_actions").use_profile(app.store, app.store.PREVIOUS, app:entries(true))
    T.ok(r.ok, r.text)
    s:Changed()
    T.eq(on("workshop-1111"), before[1])
    T.eq(on("mod_local"), before[2])
    T.eq(on("workshop-3333"), before[3])
    app.store:profile_delete("leve")
end)

-- o companheiro de mentira: ligado ou não, e o último pedido que o jogo gravou
local function companion(on)
    T.state_write("game/inbox.json", ('{"hb":%d,"seq":0,"items":[]}'):format(on and os.time() or 0))
end
local function last_request(kind)
    local found
    for line in T.state_read("game/outbox.jsonl"):gmatch("[^\n]+") do
        if line:find('"kind":"' .. kind .. '"', 1, true) then
            found = require("ww_util").json_decode(line).data
        end
    end
    return found
end

T.test("página Workshop: sem companheiro, avisa na hora e oferece o navegador", function()
    local opened
    local visit = VisitURL
    VisitURL = function(url) opened = url end
    companion(false)
    local s = top()
    s:Open("workshop")
    shot("workshop-desligado")
    click(s, "Buscar no navegador")
    VisitURL = visit
    T.ok(opened:find("^https://steamcommunity.com/workshop/browse/") and opened:find("client_only_mod", 1, true), opened)
    T.eq(last_request("workshop.search"), nil, "não deixa pedido para trás")
    T.eq(ENGINE.http_refused, nil, "não tenta um endereço que o jogo recusa")
end)

T.test("página Workshop: busca, resultado, instalação com confirmação", function()
    local s = top()
    companion(true)
    ENGINE.advance(1.2)
    local asked = last_request("workshop.search")
    T.ok(asked ~= nil, "ligou o companheiro com a página aberta: busca sozinha")
    T.eq(asked.kind, "client", "começa pelos mods de cliente")
    shot("workshop-buscando")
    local answer = T.fixture("workshop-answer.json")
    T.state_write("shared/workshop-search.json", (answer:gsub('"req":null', '"req":"outra"')))
    ENGINE.advance(0.6)
    T.eq(app.ws_results, nil, "resposta de outra busca não serve")
    T.state_write("shared/workshop-search.json", (answer:gsub('"req":null', '"req":"' .. asked.req .. '"')))
    ENGINE.advance(0.6)
    T.eq(#app.ws_results.items, 3)
    shot("workshop")
    click(s, "Instalar")
    T.eq(#ENGINE.subscribed, 0, "nada acontece antes de confirmar")
    shot("workshop-confirmar")
    click(top(), "Instalar")
    T.eq(#ENGINE.subscribed, 1)
    s.page:Search()
    T.state_write("shared/workshop-search.json", ('{"req":"%s","error":"a Steam não respondeu (código 503)"}'):format(last_request("workshop.search").req))
    ENGINE.advance(0.6)
    shot("workshop-erro")
    T.ok(find_button(s, "Buscar no navegador") ~= nil)
    s.page:Search()
    T.eq(find_button(s, "Buscar no navegador"), nil)
    ENGINE.advance(21)
    T.ok(find_button(s, "Buscar no navegador") ~= nil, "sem resposta: desiste em vez de esperar para sempre")
    shot("workshop-sem-resposta")
    click(s, "Atualizar tudo")
    T.eq(#ENGINE.updated, 1)
end)

T.test("página Workshop: só inscritos, com e sem companheiro, e desinscrever", function()
    local s = top()
    s:Open("mods") s:Open("workshop")
    companion(false)
    click(s, "Só inscritos")
    local function shown()
        local out = {}
        for _, it in ipairs(s.page:Listed()) do out[#out + 1] = it.title end
        return table.concat(out, ", ")
    end
    T.eq(shown(), "Baús Maiores, Painel Avançado, Relógio de Bolso", "na hora, em ordem, sem os locais")
    shot("workshop-inscritos")
    T.ok(find_button(s, "Buscar no navegador") == nil and find_button(s, "Anterior") == nil)
    click(s, "Desinscrever")
    T.eq(top().name, "PopupDialogScreen", "sem o companheiro, explica")
    TheFrontEnd:PopScreen()
    T.eq(last_request("workshop.unsubscribe"), nil)
    companion(true)
    click(s, "Ver todos")
    T.ok(find_button(s, "Anterior") ~= nil, "voltou à busca")
    T.eq(last_request("workshop.search").kind, "client", "com o filtro que tinha")
    click(s, "Só inscritos")
    local req = last_request("workshop.mine").req
    T.state_write("shared/workshop-search.json", ([[{"req":"%s","total":2,"page":1,"items":[
        {"id":"1111","title":"Pocket Watch","style":"client","tags":[],"desc":"x","subs":1200,"votes":0,"size":2048,"updated":1700000000},
        {"id":"777","title":"Ainda Baixando","style":"client","version":"2.0","tags":["hud"],"desc":"y","subs":5,"votes":0,"size":10,"updated":1700000000}]}]]):format(req))
    ENGINE.advance(0.6)
    T.eq(shown(), "Ainda Baixando, Relógio de Bolso", "a Steam manda: o que só veio de um servidor sai, e o que falta baixar entra; o título é o do jogo")
    s.page:Pick("1111")
    shot("workshop-inscritos-steam")
    local e = s.page.installed["workshop-1111"]
    if not e.enabled then require("ww_actions").set_client(e, true) app:entries(true) s.page:Refresh() end
    click(s, "Desinscrever")
    shot("workshop-desinscrever")
    T.eq(last_request("workshop.unsubscribe"), nil, "nada antes de confirmar")
    click(top(), "Desinscrever")
    local ask = last_request("workshop.unsubscribe")
    T.eq(ask.id, "1111")
    T.ok(find_button(s, "Aguarde…") ~= nil)
    T.state_write("shared/workshop-action.json", '{"req":"' .. ask.req .. '","error":"a Steam não está aberta"}')
    ENGINE.advance(0.6)
    T.ok(find_button(s, "Desinscrever") ~= nil, "não deu: continua inscrito")
    click(s, "Desinscrever") click(top(), "Desinscrever")
    T.state_write("shared/workshop-action.json", '{"req":"' .. last_request("workshop.unsubscribe").req .. '","done":true}')
    ENGINE.advance(0.6)
    T.ok(app.unsubscribed["workshop-1111"] and find_button(s, "Instalar") ~= nil, "dá para voltar atrás")
    T.eq(KnownModIndex:IsModEnabled("workshop-1111"), false, "desligou junto")
    shot("workshop-desinscrito")
    local n = #ENGINE.subscribed
    click(s, "Instalar") click(top(), "Instalar")
    T.ok(app.subscribed["workshop-1111"] == nil, "os arquivos ainda estão aqui: nada a baixar")
    T.ok(#ENGINE.subscribed == n + 1 and find_button(s, "Desinscrever") ~= nil, "voltou")
    require("ww_actions").set_client(app:entries(true)[1] and require("ww_mods").by_name(app:entries())["workshop-1111"], true) -- como estava, para os testes seguintes
    click(s, "Ver todos")
    -- na busca: tem os arquivos (vieram de um servidor), mas a Steam diz que não assina
    local function search(flag)
        s.page:Search()
        T.state_write("shared/workshop-search.json", ([[{"req":"%s","total":1,"page":1,"items":[{"id":"1111","title":"Pocket Watch","style":"client","tags":[],"desc":"x","subs":1,"votes":0,"size":1,"updated":1700000000,"mine":%s}]}]]):format(last_request("workshop.search").req, flag))
        ENGINE.advance(0.6)
    end
    search("false")
    T.ok(find_button(s, "Instalar") ~= nil and find_button(s, "Desinscrever") == nil, "não inscrito")
    search("true")
    T.ok(find_button(s, "Desinscrever") ~= nil, "inscrito")
    search("null")
    T.ok(find_button(s, "Desinscrever") ~= nil, "a Steam não disse: vale ter os arquivos")
end)

T.test("abrir a pasta do mod: pede ao companheiro; sem ele, mostra onde está", function()
    local s = top()
    s:Open("mods")
    s.page:Select("workshop-1111")
    app:open_folder(s.page.entry)
    T.eq(last_request("folder.open").mod, "workshop-1111")
    T.eq(top(), s, "nenhuma janela no caminho")
    companion(false)
    app:open_folder(s.page.entry)
    T.eq(top().name, "PopupDialogScreen")
    shot("pasta-desligado")
    TheFrontEnd:PopScreen()
end)

T.test("demais páginas abrem vazias", function()
    local s = top()
    for _, id in ipairs({ "versions", "perf", "ai", "diag", "settings" }) do
        s:Open(id)
        T.ok(s.page ~= nil, "página não montou: " .. id)
        ENGINE.advance(1.2)
        shot(id .. "-vazia")
    end
end)

T.test("páginas com dados do companheiro", function()
    local now = os.time()
    T.state_write("game/inbox.json", ([[{"hb":%d,"seq":2,"items":[
        {"id":1,"ts":%d,"kind":"notice","agent":"companheiro","text":"Saiu a versão 1.1 de Relógio de Bolso. A sua versão \"minha\" está pronta para unir."},
        {"id":2,"ts":%d,"kind":"task","agent":"claude","text":"T-0001 concluída: o painel agora lembra a posição."}]}]]):format(now, now - 400, now - 60))
    T.state_write("shared/board.json", ([[{"version":1,"seq":3,"updated":1,"tasks":{
        "T-0001":{"id":"T-0001","title":"Lembrar a posição do painel do relógio","status":"done","owner":"claude","updated":%d,"detail":"x","summary":"feito"},
        "T-0002":{"id":"T-0002","title":"Mostrar a temperatura da pedra térmica","status":"in_progress","owner":"codex","updated":%d,"detail":"x"},
        "T-0003":{"id":"T-0003","title":"Descobrir por que o jogo engasga ao abrir o mapa","status":"planned","updated":%d,"detail":"x"}}}]]):format(now - 60, now - 700, now - 5000))
    T.state_write("shared/index.json", [[{"updated":1,"branches":[
        {"folder":"wwb-ws1111-minha","upstream":"workshop-1111","branch":"minha","title":"Relógio de Bolso","state":"ready","base_version":"1.0.0","new_version":"1.1","upstream_changed":3,"mine_changed":1,"files":["modmain.lua"]},
        {"folder":"wwb-ws3333-leve","upstream":"workshop-3333","branch":"leve","title":"Painel Avançado","state":"conflict","base_version":"2.9","new_version":"3.0","conflicts":["scripts/painel.lua"]}]}]])
    T.state_write("shared/mods-index.json", ([[{"updated":%d,"mods":{
        "workshop-1111":{"hooks":{"classes":["widgets/controls"],"files":["strings.lua"]}},"workshop-3333":{"hooks":{"classes":["widgets/controls"],"files":["strings.lua"]}}},
        "duplicates":[{"name":"relógio na tela","mods":["workshop-1111","workshop-3333"],"reason":"Os dois desenham um painel de hora."}]}]]):format(now - 100))
    T.state_write("log/crashes.jsonl", ([[{"ts":%d,"culprit":"workshop-3333","message":"attempt to index field 'inst' (a nil value)","file":"../mods/workshop-3333/modmain.lua","line":42,"trace":"[string \"../mods/workshop-3333/modmain.lua\"]:42: attempt to index field 'inst' (a nil value)\nLUA ERROR stack traceback:"}]]):format(now - 9000) .. "\n")
    local s = top()
    for _, id in ipairs({ "versions", "ai", "diag" }) do
        s:Open(id)
        T.ok(s.page ~= nil, id)
        shot(id)
    end
    T.eq(#s.page:Items(), 3, "queda, arquivo trocado pelos dois e função repetida; tela em comum não é conflito")
    s:Open("versions")
    click(s, "Unir atualização")
    shot("versoes-unir")
    click(top(), "Unir")
    T.ok(T.state_read("game/outbox.jsonl"):find('"branch.merge"', 1, true))
    s:Open("ai")
    app:task("Pedido de teste", "corpo", "other")
    T.ok(T.state_read("game/outbox.jsonl"):find("Pedido de teste", 1, true))
end)

T.test("ajustes: trocar a tecla, fechar e abrir com ela", function()
    local s = top()
    s:Open("settings")
    click(s, "Trocar tecla")
    TheInput:OnRawKey(KEY_F12, true)
    TheInput:OnRawKey(KEY_F12, false)
    T.eq(app:key(), KEY_F12)
    shot("ajustes")
    TheInput:OnRawKey(KEY_F12, true)
    T.ok(top().name ~= "WeaverScreen", "a tecla fecha")
    TheInput:OnRawKey(KEY_F12, false)
    TheInput:OnRawKey(KEY_F12, true)
    T.eq(top().name, "WeaverScreen", "a tecla abre")
    TheInput:OnRawKey(KEY_F12, false)
end)

T.test("esconder o botão Mods do jogo: desligado de fábrica, e nunca deixa o jogador sem saída", function()
    local menu = app.main.menu
    local mods, count = menu.ww_mods, #menu.items
    T.eq(app.settings:get("hide_mods"), false, "vem desligado")
    T.ok(mods.shown and mods.text:GetString() == STRINGS.UI.MAINSCREEN.MODS)
    local function places()
        for i, it in ipairs(menu.items) do
            T.eq(it:GetPosition().y, (i - 1) * menu.offset, "sem buraco no menu, item " .. i)
        end
    end
    local function flip()
        for _, w in ipairs(widgets(top())) do
            if w.name == "ww_check" and w.children ~= nil then
                for _, t in ipairs(widgets(w)) do
                    if t.GetString ~= nil and tostring(t:GetString()):find("^Esconder o botão") then
                        w.focus_forward.onclick()
                        return
                    end
                end
            end
        end
        T.ok(false, "opção não encontrada em Ajustes")
    end
    top():Open("settings")
    flip()
    T.ok(T.state_read("settings.json"):find('"hide_mods":true', 1, true), "fica gravado")
    T.ok(not mods.shown and #menu.items == count - 1, "saiu do menu")
    T.eq(menu.items[2], menu.ww_button, "o Weaver ocupa o lugar")
    places()
    shot("ajustes-sem-mods")
    -- a tela do jogo continua a um clique
    click(top(), "Abrir a tela de Mods do jogo")
    ENGINE.advance(2)
    T.eq(top().name, "ModsScreen")
    TheFrontEnd:PopScreen()
    ENGINE.advance(0.5)
    shot("menu-sem-mods")
    -- o Weaver com defeito devolve o botão em vez de prender o jogador
    local screen = require("ww_screen")
    local good = screen.WeaverScreen
    T.expect_error = true
    screen.WeaverScreen = function() error("defeito de teste") end
    menu.ww_button.onclick()
    screen.WeaverScreen = good
    T.ok(mods.shown and #menu.items == count and menu.items[2] == mods, "voltou com o Weaver quebrado")
    places()
    app.broken = nil
    menu.ww_button.onclick()
    T.eq(top().name, "WeaverScreen")
    top():Open("settings")
    flip()
    T.ok(mods.shown and menu.items[2] == mods and menu.items[3] == menu.ww_button, "desmarcar devolve o botão")
    places()
end)

T.test("medição no menu gera relatório e desfaz os ganchos", function()
    local s = top()
    local push = getmetatable(TheSim).__index.ProfilerPush
    app.settings:set("measure_seconds", 15)
    local t = 1000
    rawset(_G, "walltime", function() t = t + 0.00001 return t end)
    s:Open("perf")
    click(s, "Medir 15 s")
    T.ok(getmetatable(TheSim).__index.ProfilerPush ~= push, "ganchos instalados")
    for _ = 1, 1000 do
        t = t + 0.0166
        ENGINE.advance(0.0166, 0.0166)
        if not require("ww_game").perf_recording() then break end
    end
    T.eq(require("ww_game").perf_recording(), false, "parou sozinha")
    T.eq(getmetatable(TheSim).__index.ProfilerPush, push, "ganchos removidos")
    T.ok(app.last_report ~= nil)
    s:Open("perf")
    shot("perf-menu")
end)

T.test("aplicar no menu salva e recarrega", function()
    local s = top()
    s:Open("mods")
    local before = ENGINE.resets
    click(s, "Aplicar mudanças")
    ENGINE.advance(2)
    T.eq(ENGINE.resets, before + 1)
    T.ok(ENGINE.storage["modindex"]:find("workshop%-3333") ~= nil)
end)
