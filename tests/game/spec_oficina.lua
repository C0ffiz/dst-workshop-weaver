-- O Weaver como chega pela Steam: só a parte do jogo. É o mod inteiro; o companheiro é um programa à parte, e cada
-- página que precisa dele diz isso e leva a quem o instala. Roda uma vez por idioma.

local app, Lang

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function walk(w, fn)
    if not w.shown then
        return
    end
    fn(w)
    for _, c in pairs(w.children) do
        walk(c, fn)
    end
end

local function texts()
    local out = {}
    walk(top(), function(w)
        if w.GetString ~= nil then
            out[#out + 1] = w:GetString() or ""
        end
    end)
    return table.concat(out, "\n")
end

local function clean(where)
    ENGINE.advance(0.1)
    if HOST.shots then
        shot("oficina-" .. Lang.code .. "-" .. where)
    end
    local all = texts()
    T.ok(not all:find("install-uninstall", 1, true), where .. ": manda abrir um arquivo que a Steam não entrega")
    walk(top(), function(w)
        if w.ww_wrap then
            local lines = 0
            for line in ((w:GetString() or "") .. "\n"):gmatch("(.-)\n") do
                lines = lines + math.max(1, math.ceil(HOST.text_width(w.font or CHATFONT, w.size, line) / w.ww_w))
            end
            T.ok(lines * w.size <= w.ww_h * 1.12, where .. ": não cabe: " .. (w:GetString() or ""))
        end
    end)
    return all
end

local function press(label)
    local found
    walk(top(), function(w)
        if found == nil and w.onclick ~= nil and w.text ~= nil and w.text:GetString() == label then found = w end
    end)
    T.ok(found, "sem o botão " .. label)
    found.onclick()
end

local function shows(label)
    local yes = false
    walk(top(), function(w) yes = yes or w.onclick ~= nil and w.text ~= nil and w.text:GetString() == label end)
    return yes
end

-- roda fn e devolve o endereço que ela abriu no navegador
local function visited(fn)
    local url
    local visit = VisitURL
    VisitURL = function(u) url = u end
    fn()
    VisitURL = visit
    return url
end

local PAGE = "https://github.com/C0ffiz/dst-workshop-weaver#companion"

T.test("abre só com os arquivos que vão para a Steam", function()
    boot_game({ enabled = { ["workshop-9990001"] = true, ["workshop-1111"] = true } })
    app, Lang = require("ww_main").app, require("ww_lang")
    T.ok(app ~= nil and tostring(app.root):find("workshop-9990001", 1, true), "não percebeu de onde veio")
    T.ok(next(app.excluded_set) ~= nil, "a lista dos mods que as IAs não podem ler vai junto")
    open_menu()
    TheFrontEnd:PopScreen()
end)

T.test("todas as páginas abrem, e as que precisam do companheiro levam a ele", function()
    app:open("mods")
    local s = top()
    T.eq(s.name, "WeaverScreen")
    local get = Lang.tr("Baixar o companheiro no GitHub")
    for _, id in ipairs({ "mods", "worlds", "servers", "workshop", "versions", "perf", "ai", "diag", "settings" }) do
        T.ok(s.tabs[id] ~= nil, id)
        s:Open(id)
        clean(id)
        local needs = id == "workshop" or id == "versions" or id == "ai" or id == "settings"
        T.eq(shows(get), needs, id)
        if needs then T.eq(visited(function() press(get) end), PAGE, id) end
    end
end)

T.test("um botão que precisa dele explica, e só abre o navegador se pedirem", function()
    local s = top()
    s:Open("mods")
    s.page:Select("workshop-1111")
    local entry = s.page.entry
    for where, fn in pairs({ pasta = function() app:open_folder(entry) end, versao = function() app:new_branch(entry) end,
        pedido = function() app:task("x", "y", "other") end, analise = function() s:Open("diag") press(Lang.tr("Analisar mods")) end }) do
        fn()
        T.eq(top().name, "PopupDialogScreen", where)
        local all = clean(where)
        if where == "pasta" then T.ok(all:find("workshop%-1111"), all) end
        T.eq(visited(function() top().dialog.actions.items[2].onclick() end), nil, where)
        T.eq(top(), s, where .. ": voltou")
    end
    app:new_branch(entry)
    T.eq(visited(function() top().dialog.actions.items[1].onclick() end), PAGE)
end)

T.test("só inscritos: sem o companheiro, a lista é a do jogo, e desinscrever explica", function()
    local s = top()
    s:Open("workshop")
    press(Lang.tr("Só inscritos"))
    clean("inscritos")
    T.ok(shows(Lang.tr("Desinscrever")))
    press(Lang.tr("Desinscrever"))
    T.eq(top().name, "PopupDialogScreen")
    clean("inscritos-sem-companheiro")
    TheFrontEnd:PopScreen()
    press(Lang.tr("Ver todos"))
end)

T.test("instalado mas fechado: diz como abrir, sem mandar instalar de novo", function()
    T.state_write("game/inbox.json", '{"hb":0,"seq":0,"items":[],"ww":"' .. require("ww_util").VERSION .. '"}')
    local s = top()
    for _, id in ipairs({ "workshop", "versions", "ai" }) do
        s:Open(id)
        T.ok(clean(id .. "-fechado"):find("Workshop Weaver", 1, true))
        T.ok(not shows(Lang.tr("Baixar o companheiro no GitHub")), id)
    end
end)

T.test("com o companheiro, a cópia da Steam faz tudo: ele responde onde o jogo enxerga", function()
    T.state_write("game/inbox.json", ('{"hb":%d,"seq":0,"items":[],"ww":"0.1.0"}'):format(os.time()))
    T.state_write("shared/board.json", '{"version":1,"seq":3,"updated":1,"tasks":{"T-0001":{"id":"T-0001","title":"Feito fora do jogo","status":"planned","updated":1}}}')
    local s = top()
    s:Open("ai")
    T.ok(clean("ai-ligado"):find("Feito fora do jogo", 1, true), "não leu o quadro")
    s:Open("settings")
    T.ok(clean("settings-velho"):find("0.1.0", 1, true) and shows(Lang.tr("Baixar o companheiro no GitHub")), "não avisa que ele ficou para trás")
    s:Open("versions")
    T.ok(not shows(Lang.tr("Baixar o companheiro no GitHub")))
    s:Open("workshop")
    press(Lang.tr("Só inscritos"))
    require("ww_actions").set_client(s.page.installed["workshop-1111"], true)
    app:entries(true)
    s.page:Refresh()
    press(Lang.tr("Desinscrever"))
    clean("desinscrever")
    TheFrontEnd:PopScreen()
    press(Lang.tr("Ver todos"))
end)

T.test("na tela de erro do jogo, o nosso botão cabe", function()
    while top() ~= nil and top().name == "WeaverScreen" do TheFrontEnd:PopScreen() end
    T.expect_error = true
    DisplayError('[string "../mods/workshop-1111/modmain.lua"]:42: attempt to index field \'inst\' (a nil value)')
    local w = T.ok(rawget(_G, "global_error_widget"), "sem a tela de erro")
    local b = w.menu.items[1]
    T.eq(b.text:GetString(), Lang.tr("Desligar só ele"))
    -- o botão tem 200 de largura e desenha a letra a dois terços; "Disable Mods", do jogo, mede 233
    local size = HOST.text_width(b.text.font, b.text.size, b.text:GetString())
    T.ok(size <= 290, ("%s: %d em 290"):format(b.text:GetString(), size))
    T.expect_error = false
end)

T.test("nenhum erro nosso", function()
    for _, l in ipairs(T.log or {}) do
        T.ok(not l:find("[WW] ERRO", 1, true), l)
    end
end)
