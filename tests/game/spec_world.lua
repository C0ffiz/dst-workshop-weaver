-- O Weaver dentro de um mundo. O mundo é de mentira (só o necessário), mas as
-- telas, o menu de pausa e a tela de erro são os do jogo.

local app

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

T.test("entra num mundo e a tela abre por cima do jogo", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true, ["workshop-2222"] = true } })
    app = require("ww_main").app
    open_menu()
    TheFrontEnd:PopScreen()
    TheWorld = ent("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    ThePlayer = ent("wilson", { "player" })
    ENGINE.server_name = "Mundo dos Amigos"
    app:entries(true)
    app:open("mods")
    T.eq(top().name, "WeaverScreen")
    T.eq(app:context(), "world")
    shot("mundo-mods")
end)

T.test("mod de servidor não muda daqui; mod de cliente fica pendente até sair", function()
    local s = top()
    s.page:Select("workshop-2222")
    local before = KnownModIndex:IsModEnabled("workshop-2222")
    s.page:Toggle(s.page.entry)
    T.eq(KnownModIndex:IsModEnabled("workshop-2222"), before, "nada mudou")
    s.page:Select("workshop-3333")
    s.page:Toggle(s.page.entry)
    T.ok(s.apply:IsVisible())
    ENGINE.advance(0.2)
    shot("mundo-aviso")
    s:Apply()
    shot("mundo-aplicar")
    button(top(), "Cancelar").onclick()
end)

local P = STRINGS.UI.PAUSEMENU
local S = { VIEW = P.PLAYERSTATUSSCREEN, OPT = P.OPTIONS, ISSUE = P.ISSUE, BOOK = P.SCRAPBOOK, QUIT = P.DISCONNECT, CLOSE = P.CLOSE }

-- confere o arranjo: na ordem certa, espaçado por igual e dentro da moldura
local function check_pause(p, labels)
    local got, ys = {}, {}
    for i, it in ipairs(p.menu.items) do
        got[i] = it.text:GetString()
        ys[i] = it:GetWorldPosition().y / p.proot:GetScale().y
    end
    T.eq(table.concat(got, ", "), table.concat(labels, ", "))
    local _, h = p.bg:GetSize()
    local middle = p.bg:GetWorldPosition().y / p.proot:GetScale().y
    for i = 2, #ys do
        T.ok(math.abs((ys[i - 1] - ys[i]) - (ys[1] - ys[2])) < 0.1, "espaço desigual")
    end
    T.ok(ys[1] - ys[2] >= 30, "botões encavalados")
    T.ok(math.abs((ys[1] + ys[#ys]) / 2 - middle) < 1, "menu fora do centro da moldura")
    T.ok(ys[1] - ys[#ys] + 30 <= h, "botões passam da moldura")
    T.ok(h <= 600, "moldura maior que a tela")
end

-- como o Map Markers faz: põe o botão e recentraliza tudo com outra conta
local function foreign_button(p, label)
    p.menu:AddItem(label, function() end):SetScale(0.7)
    p.menu:SetPosition(0, 0, 0)
    local n = #p.menu.items
    for i, it in ipairs(p.menu.items) do
        it:SetPosition(0, ((n - 1) * 0.5 - (i - 1)) * 42.5, 0)
    end
end

T.test("menu de pausa: arrumado com mods que mexem nele antes e depois do Weaver", function()
    local PauseScreen = require("screens/redux/pausescreen")
    local build = PauseScreen.BuildMenu
    PauseScreen.BuildMenu = function(s) build(s) foreign_button(s, "Mod de antes") end
    local p = PauseScreen()
    PauseScreen.BuildMenu = build
    TheFrontEnd:PushScreen(p)
    check_pause(p, { S.VIEW, S.OPT, S.ISSUE, S.BOOK, "Mod de antes", "Workshop Weaver", S.QUIT, S.CLOSE })
    foreign_button(p, "Mod de depois")
    ENGINE.advance(0.1)
    check_pause(p, { S.VIEW, S.OPT, S.ISSUE, S.BOOK, "Mod de antes", "Mod de depois", "Workshop Weaver", S.QUIT, S.CLOSE })
    shot("mundo-pausa-outros")
    for i = 1, 6 do foreign_button(p, "Extra " .. i) end
    ENGINE.advance(0.1)
    app:LayoutPause(p)
    local names = {}
    for i, it in ipairs(p.menu.items) do names[i] = it.text:GetString() end
    check_pause(p, names)
    T.eq(names[#names], S.CLOSE)
    shot("mundo-pausa-cheia")
    p:unpause()
end)

T.test("menu de pausa do jogo ganha o botão", function()
    top():Close()
    local PauseScreen = require("screens/redux/pausescreen")
    local p = PauseScreen()
    TheFrontEnd:PushScreen(p)
    T.ok(p.menu.ww_button ~= nil)
    T.eq(p.menu.items[#p.menu.items - 2], p.menu.ww_button, "antes de Desconectar e Fechar")
    shot("mundo-pausa")
    p.menu.ww_button.onclick()
    T.eq(top().name, "WeaverScreen", "abre pelo menu de pausa")
end)

T.test("medição no mundo: componentes por tipo, mods e etiqueta na tela", function()
    local pesado = kleiloadlua and loadstring("local s = ... return function() WW_BUSY(0.004) end", "@../mods/workshop-1111/scripts/painel.lua")
    local t = 5000
    rawset(_G, "walltime", function() t = t + 0.000002 return t end)
    rawset(_G, "WW_BUSY", function(s) t = t + s end)
    local task = ThePlayer:DoPeriodicTask(0.1, pesado())
    local Cmp = Class(function(self, inst) self.inst = inst end)
    function Cmp:OnUpdate() WW_BUSY(0.001) end
    for i = 1, 3 do
        local wall = ent("wall_stone", { "structure" })
        local c = Cmp(wall)
        wall.components.teste = c
        wall:StartUpdatingComponent(c)
    end
    app.settings:set("measure_seconds", 15)
    top():Open("perf")
    button(top(), "Medir 15 s").onclick()
    T.ok(top() == nil or top().name ~= "WeaverScreen", "a tela fecha para não medir a si mesma")
    for i = 1, 1200 do
        t = t + 0.012
        ENGINE.advance(0.0166, 0.0166)
        if i == 60 then shot("mundo-medindo") end
        if not require("ww_game").perf_recording() then break end
    end
    local rep = T.ok(app.last_report, "sem relatório")
    local by = {}
    for _, m in ipairs(rep.mods_cpu) do by[m.mod] = m end
    T.ok(by["workshop-1111"] ~= nil and by["workshop-1111"].ms_per_s > 20, "a tarefa pesada do mod aparece")
    T.eq(by["workshop-1111"].title, "Relógio de Bolso")
    local cat = nil
    for _, c in ipairs(rep.categories) do if c.id == "structure" then cat = c end end
    T.ok(cat ~= nil and cat.pct > 5, "estruturas aparecem por tipo")
    T.ok(rep.budget ~= nil and rep.budget.engine_pct > 30)
    task:Cancel()
    ENGINE.advance(0.1, 0.0166)
    T.eq(top() ~= nil and top().name, "WeaverScreen", "o resultado abre sozinho no fim")
    T.eq(app.last_page, "perf")
    shot("mundo-perf")
end)

T.test("teste de desenho esconde, mede e devolve tudo", function()
    top():Close()
    local DrawTest = require("ww_drawtest")
    local tree = ent("evergreen", { "tree" })
    WW_BUSY(65) -- faz mais de um minuto que a última medição acabou
    app:start_drawtest()
    T.ok(DrawTest.running())
    local hidden = false
    for _ = 1, 1500 do
        WW_BUSY(tree.entity:IsVisible() and 0.022 or 0.014)
        ENGINE.advance(0.0166, 0.0166)
        hidden = hidden or not tree.entity:IsVisible()
        if not DrawTest.running() then break end
    end
    T.ok(hidden, "a árvore sumiu durante o teste")
    T.ok(tree.entity:IsVisible(), "e voltou")
    T.eq(DrawTest.running(), false)
    T.eq(app.last_draw.rows[1].id, "plant")
    T.ok(app.last_draw.base_ms < 60, "o tempo parado antes do teste não entra na conta: " .. tostring(app.last_draw.base_ms))
    app:open("perf")
    shot("mundo-perf-desenho")
    top():Close()
end)

T.test("queda por culpa de um mod: registra e oferece desligar só ele", function()
    T.expect_error = true
    DisplayError('[string "../mods/workshop-1111/modmain.lua"]:42: attempt to index field \'inst\' (a nil value)\nLUA ERROR stack traceback:\n    ../mods/workshop-1111/modmain.lua:42 in (field) fn\n    scripts/scheduler.lua:186 in (method) OnTick')
    local rec = T.state_read("log/crashes.jsonl")
    T.ok(rec ~= nil, "nenhum registro; instalado: " .. tostring(require("ww_crash").installed) .. " widget: " .. tostring(rawget(_G, "global_error_widget")))
    T.ok(rec:find('"culprit":"workshop-1111"', 1, true), "queda registrada")
    local w = T.ok(rawget(_G, "global_error_widget"), "a tela de erro do jogo continua aparecendo")
    ENGINE.extra_roots = { w }
    shot("queda")
    ENGINE.extra_roots = nil
    local b = button(w, "Desligar só ele")
    local resets = ENGINE.resets
    b.onclick()
    T.eq(ENGINE.resets, resets + 1)
    T.ok(not KnownModIndex:IsModEnabled("workshop-1111"))
    T.ok(KnownModIndex:IsModEnabled("dst-workshop-weaver"), "os outros continuam ligados")
end)
