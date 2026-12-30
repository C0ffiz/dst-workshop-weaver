-- O Weaver como chega pela Steam: só a parte do jogo, sem o companheiro. Nada pode pedir um arquivo que
-- ali não existe, e o que depende do programa não aparece. Roda uma vez por idioma.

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

T.test("abre só com os arquivos que vão para a Steam", function()
    boot_game({ enabled = { ["workshop-9990001"] = true, ["workshop-1111"] = true } })
    app, Lang = require("ww_main").app, require("ww_lang")
    T.ok(app ~= nil and app.steam, "não percebeu de onde veio")
    open_menu()
    TheFrontEnd:PopScreen()
end)

T.test("as páginas que dependem do companheiro não aparecem; as outras abrem", function()
    app:open("mods")
    local s = top()
    T.eq(s.name, "WeaverScreen")
    T.ok(s.tabs.versions == nil and s.tabs.ai == nil)
    for _, id in ipairs({ "mods", "workshop", "perf", "diag", "settings" }) do
        T.ok(s.tabs[id] ~= nil, id)
        s:Open(id)
        clean(id)
    end
    T.ok(clean("settings"):find("github.com/C0ffiz/dst-workshop-weaver", 1, true), "não diz onde está o resto")
    s:Open("versions")
    T.eq(app.last_page, "mods", "abriu uma página escondida")
end)

T.test("abrir a pasta mostra onde o mod está", function()
    app:open_folder({ name = "workshop-1111", title = "Relógio de Bolso" })
    T.ok(clean("pasta"):find("workshop-1111", 1, true))
    TheFrontEnd:PopScreen()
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
