-- Clica em tudo o que dá para clicar, em cada página e cada janela, com dados na tela.
-- Um erro dentro de um clique fecha o jogo do jogador, e abrir a página não o acusa.

local app

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function text_of(w)
    local t = w.text ~= nil and w.text.GetString ~= nil and w.text:GetString() or nil
    return t ~= nil and t ~= "" and t or w.hovertext ~= nil and w.hovertext.GetString ~= nil and w.hovertext:GetString() or tostring(w.name)
end

-- o que se clica numa tela, sempre na mesma ordem
local function clickables(root)
    local out = {}
    local function walk(w)
        if not w.shown then
            return
        end
        if w.onclick ~= nil and (w.IsEnabled == nil or w:IsEnabled()) then
            out[#out + 1] = w
        end
        local list = {}
        for _, c in pairs(w.children or {}) do
            list[#list + 1] = c
        end
        table.sort(list, function(a, b) return a.inst.GUID < b.inst.GUID end)
        for _, c in ipairs(list) do
            walk(c)
        end
    end
    walk(root)
    return out
end

local function data()
    local now = os.time()
    T.state_write("game/inbox.json", ([[{"hb":%d,"seq":1,"items":[{"id":1,"ts":%d,"kind":"notice","agent":"codex","text":"OK"}]}]]):format(now, now))
    T.state_write("shared/board.json", ([[{"version":1,"tasks":{"T-0001":{"id":"T-0001","title":"Um","status":"done","owner":"claude","updated":%d,"detail":"x"},"T-0002":{"id":"T-0002","title":"Dois","status":"planned","updated":%d,"detail":"x"}}}]]):format(now, now))
    T.state_write("shared/index.json", [[{"branches":[{"folder":"wwb-ws1111-minha","upstream":"workshop-1111","branch":"minha","title":"Relógio","state":"ready","base_version":"1.0","new_version":"1.1","upstream_changed":3,"mine_changed":1,"files":["modmain.lua"]},{"folder":"wwb-ws3333-leve","upstream":"workshop-3333","branch":"leve","title":"Painel","state":"conflict","base_version":"2.9","new_version":"3.0","conflicts":["a.lua"]}]}]])
    T.state_write("shared/mods-index.json", ([[{"updated":%d,"mods":{"workshop-1111":{"hooks":{"files":["strings.lua"]}},"workshop-3333":{"hooks":{"files":["strings.lua"]}}},"duplicates":[{"name":"relógio","mods":["workshop-1111","workshop-3333"],"reason":"x"}]}]]):format(now))
    T.state_write("log/crashes.jsonl", ([[{"ts":%d,"culprit":"workshop-3333","message":"attempt to index field","file":"a.lua","line":42,"trace":"x"}]]):format(now) .. "\n")
    app.ws_results = require("ww_workshop").read(require("ww_util").json_decode(T.fixture("workshop-answer.json")))
    local rep = {
        id = "t", ts = now - 100, ctx = "client", duration_s = 30, frame = { fps_avg = 38, fps_1pct_low = 21, ms_p95 = 34, hitches = 12, hitch_per_min = 24, duration_s = 30 },
        entities = { awake = 2800, animated = 900, lights = 12 }, world = { day = 12 }, budget = { frame_ms = 26, engine_pct = 61, lua_pct = 39, phases = {} }, categories = {},
        mods_cpu = { { mod = "workshop-3333", title = "Painel Avançado", ms_per_s = 14, pct = 1.4, spikes = 4, max_ms = 22, worst = "ui:Painel" } },
    }
    rep.findings = require("ww_perf").assess(rep)
    app.last_report = rep
    -- os mundos e os servidores, sem sair de verdade
    local Worlds, Servers = require("ww_worlds"), require("ww_servers")
    Worlds.list = function()
        return { { slot = 1, name = "Um", caves = true, online = true, password = true, mods = 3, missing = {}, day = "Outono dia 2", played = now - 500, current = true },
            { slot = 2, name = "Dois", caves = false, online = false, mods = 0, missing = {}, day = "Verão dia 9", played = now - 900 } }
    end
    Worlds.open, Worlds.join = function() end, function() end
    Servers.visited = function() return { { id = "a", name = "Casa", ip = "10.0.0.1", port = 1, pass = false, at = now - 60, visited = true } } end
    app:entries(true)
end

-- volta à página, do zero
local function back(id)
    while app.screen ~= nil and top() ~= app.screen do
        TheFrontEnd:PopScreen()
    end
    if app.screen == nil then
        app:open(id)
    else
        app.screen:Open(id)
    end
    data()
    return app.screen.page_root
end

local function click_all(where)
    local wrong, done = {}, 0
    local function try(path, w)
        done = done + 1
        local ok, err = pcall(function()
            w.onclick()
            ENGINE.advance(0.05)
        end)
        if not ok then
            wrong[#wrong + 1] = path .. ": " .. tostring(err)
        end
        return ok
    end
    for _, p in ipairs(require("ww_screen").PAGES) do
        local n = #clickables(back(p.id))
        T.ok(n > 0, p.id .. " sem nada para clicar")
        for i = 1, n do
            local w = clickables(back(p.id))[i]
            local path = w ~= nil and where .. " > " .. p.id .. " > " .. text_of(w) or nil
            if w ~= nil and try(path, w) and app.screen ~= nil and top() ~= app.screen then
                -- abriu uma janela: cada botão dela também, sempre numa janela nova
                for k = 1, #clickables(top()) do
                    w = clickables(back(p.id))[i]
                    local b = w ~= nil and pcall(w.onclick) and top() ~= app.screen and clickables(top())[k] or nil
                    if b ~= nil then
                        try(path .. " > " .. text_of(b), b)
                    end
                end
            end
        end
    end
    T.ok(done > 60, "só cliquei em " .. done)
    T.ok(#wrong == 0, #wrong .. " cliques derrubam o jogo:\n    " .. table.concat(wrong, "\n    "))
    HOST.print("  cliques em " .. where .. ": " .. done)
end

T.test("nenhum nome sem dono em scripts/", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true, ["workshop-3333"] = true } })
    app = require("ww_main").app
    open_menu()
    local declared = getmetatable(_G).__declared
    local bad = {}
    for line in HOST.names("dst-workshop-weaver"):gmatch("[^\n]+") do
        local name = line:match(" (%S+)$")
        if rawget(_G, name) == nil and not declared[name] then
            bad[#bad + 1] = line
        end
    end
    T.ok(#bad == 0, "nomes que não existem:\n    " .. table.concat(bad, "\n    "))
end)

T.test("menu: todo clique responde sem erro", function()
    -- fora do teste: recarregar, sair e abrir o navegador
    require("ww_actions").apply = function() end
    VisitURL = function() end
    TheFrontEnd.lastx, TheFrontEnd.lasty = 640, 360 -- o mouse já se mexeu
    click_all("menu")
end)

T.test("mundo: todo clique responde sem erro", function()
    back("mods")
    app.screen:Close()
    TheFrontEnd:PopScreen()
    TheWorld = CreateEntity("world")
    TheWorld.state = { cycles = 11, season = "winter", phase = "dusk" }
    TheWorld.ismastersim = false
    ThePlayer = CreateEntity("wilson")
    ThePlayer.entity:AddTransform()
    ThePlayer.prefab = "wilson"
    app:entries(true)
    click_all("mundo")
end)

T.test("um erro num clique vira aviso; o jogo segue", function()
    T.expect_error = true
    back("workshop")
    local s = app.screen
    s.page.Frame = function() error("quadro quebrado") end
    ENGINE.advance(0.1)
    T.eq(s.page.Frame, nil, "não repete o erro a cada quadro")
    local said
    local toast = app.toast
    app.toast = function(_, text) said = text end
    for _, w in ipairs(clickables(s.page_root)) do
        w.OnControl = function() error("clique quebrado") end
        w.focus = true
        local p = w.parent
        while p ~= nil and p ~= s do
            p.focus = true
            p = p.parent
        end
    end
    T.eq(s:OnControl(CONTROL_ACCEPT, true), true)
    app.toast = toast
    T.ok(said ~= nil and said:find("Esta página falhou", 1, true), "o jogador é avisado")
    T.ok(T.state_read("log/game-errors.log"):find("clique quebrado", 1, true), "e a IA consegue ler")
    T.eq(top(), s)
end)
