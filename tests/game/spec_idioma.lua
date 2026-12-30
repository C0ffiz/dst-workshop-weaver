-- Todas as páginas e janelas num idioma. run.py repete este arquivo para cada um dos
-- idiomas do jogo: o Weaver precisa segui-lo sozinho, e nenhum texto pode vazar.

local app, Lang

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function walk(w, fn, path)
    if not w.shown or (w.IsFullyInView ~= nil and not w:IsFullyInView()) then
        return
    end
    fn(w)
    for _, c in pairs(w.children) do
        walk(c, fn)
    end
end

-- largura do texto solto, sem mexer na caixa dele
local function natural(t)
    local ok, w = pcall(function() return HOST.text_width(t.font or CHATFONT, t.size, t:GetString() or "") end)
    return ok and w or 0
end

local function check(where)
    local bad = {}
    walk(top(), function(w)
        local text, room = nil, nil
        if w.ww_w ~= nil and not w.ww_wrap then
            text, room = w, w.ww_w
        elseif w.ww_wrap then
            local lines = 0
            for line in ((w:GetString() or "") .. "\n"):gmatch("(.-)\n") do
                lines = lines + math.max(1, math.ceil(HOST.text_width(w.font or CHATFONT, w.size, line) / w.ww_w))
            end
            if lines * w.size > w.ww_h * 1.12 then
                bad[#bad + 1] = ("%s (%d linhas, letra %d, caixa %d)"):format(w:GetString():sub(1, 60), lines, w.size, w.ww_h)
            end
        elseif w.onclick ~= nil and w.text ~= nil and w.size_x ~= nil and (w.text:GetString() or "") ~= "" then
            text, room = w.text, w.size_x
        elseif w.changing ~= nil and w.Prev ~= nil then
            text, room = w.text, w.width
        end
        if text ~= nil and natural(text) > room * 1.02 then
            bad[#bad + 1] = ("%s (%d em %d)"):format(text:GetString(), natural(text), room)
        end
    end)
    T.ok(#bad == 0, where .. ": não cabe: " .. table.concat(bad, " | "))
end

local function look(where)
    ENGINE.advance(0.1)
    if HOST.shots then
        shot("idioma-" .. Lang.code .. "-" .. where)
    end
    check(where)
end

T.test("segue o idioma do jogo", function()
    ENGINE.ws_versions["workshop-2222"] = "2.2"
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true, ["workshop-3333"] = true } })
    Lang = require("ww_lang")
    app = require("ww_main").app
    local code = LOC.GetLocaleCode()
    T.eq(Lang.code, ({ mex = "es" })[code] or code)
    T.eq(KnownModIndex:GetModInfo("dst-workshop-weaver").configuration_options[2].options[1].description, ({
        pt = "Sim", en = "Yes", es = "Sí", fr = "Oui", de = "Ja", it = "Sì", pl = "Tak", ru = "Да", ko = "예", zh = "是", zht = "是" })[Lang.code])
    T.eq(T.logged("[WW] ERRO"), nil)
    T.ok(T.state_read("game/outbox.jsonl"):find('"lang":"' .. Lang.code .. '"', 1, true), "o companheiro precisa saber o idioma")
end)

T.test("páginas vazias", function()
    open_menu()
    app:open("mods")
    for _, p in ipairs(require("ww_screen").PAGES) do
        top():Open(p.id)
        T.ok(top().page ~= nil, p.id)
        check(p.id .. " vazia")
    end
end)

T.test("páginas com dados", function()
    local now = os.time()
    T.state_write("game/inbox.json", ([[{"hb":%d,"seq":1,"items":[{"id":1,"ts":%d,"kind":"notice","agent":"codex","text":"OK"}]}]]):format(now, now - 400))
    T.state_write("shared/board.json", ([[{"version":1,"tasks":{"T-0001":{"id":"T-0001","title":"Relógio","status":"done","owner":"claude","updated":%d},
        "T-0002":{"id":"T-0002","title":"Mapa","status":"in_progress","owner":"codex","updated":%d}}}]]):format(now - 60, now - 700))
    T.state_write("shared/index.json", [[{"branches":[{"folder":"wwb-ws1111-minha","upstream":"workshop-1111","branch":"minha","title":"Relógio de Bolso","state":"ready","base_version":"1.0.0","new_version":"1.1","upstream_changed":3,"mine_changed":1,"files":["modmain.lua"]},
        {"folder":"wwb-ws3333-leve","upstream":"workshop-3333","branch":"leve","title":"Painel","state":"conflict","base_version":"2.9","new_version":"3.0","conflicts":["a.lua"]}]}]])
    T.state_write("shared/mods-index.json", ([[{"updated":%d,"mods":{"workshop-1111":{"hooks":{"files":["strings.lua"]}},"workshop-3333":{"hooks":{"files":["strings.lua"]}}},"duplicates":[]}]]):format(now - 100))
    T.state_write("log/crashes.jsonl", ([[{"ts":%d,"culprit":"workshop-3333","message":"attempt to index field","file":"a.lua","line":42,"trace":"x"}]]):format(now - 9000) .. "\n")
    app.store:toggle_in("workshop-1111", "groups", app.store:group_add("HUD"))
    local rep = require("ww_perf").new ~= nil and {
        id = "t", ts = now - 100, ctx = "client", duration_s = 30, frame = { fps_avg = 38, fps_1pct_low = 21, ms_p95 = 34, hitches = 12, hitch_per_min = 24, duration_s = 30 },
        entities = { awake = 2800, animated = 900, lights = 12 }, world = { day = 12 }, server = { label = Lang.tr("sobrecarregado"), level = 2, ping = 220 },
        budget = { frame_ms = 26, engine_pct = 61, lua_pct = 39, phases = {} }, categories = {},
        mods_cpu = { { mod = "workshop-3333", title = "Painel Avançado", ms_per_s = 14, pct = 1.4, spikes = 4, max_ms = 22, worst = "ui:Painel" } },
    } or nil
    local P = require("ww_profiler")
    for id, label in pairs(P.PHASE_LABEL) do rep.budget.phases[#rep.budget.phases + 1] = { id = id, label = label, pct = 3 } end
    for id, label in pairs(P.CATEGORY_LABEL) do rep.categories[#rep.categories + 1] = { id = id, label = label, pct = 2 } end
    rep.findings = require("ww_perf").assess(rep)
    app.last_report = rep
    app.ws_results = require("ww_workshop").read(require("ww_util").json_decode(T.fixture("workshop-answer.json")))
    app:entries(true)
    for _, p in ipairs(require("ww_screen").PAGES) do
        top():Open(p.id)
        look(p.id)
    end
    -- um grupo escolhido mostra outros botões
    app.mods_filter.group = "g:hud"
    top():Open("mods")
    check("mods com grupo")
    app.mods_filter.group = "all"
end)

-- o texto cabe na moldura de uma janela do jogo
local function fits(what)
    local body = top().dialog.body
    local w, h = body:GetRegionSize()
    local used = 0
    for line in (body:GetString() .. "\n"):gmatch("(.-)\n") do
        used = used + math.max(1, math.ceil(HOST.text_width(body.font, body.size, line) / w * 1.05))
    end
    T.ok(used * body.size <= h, ("%s: %d linhas de %d em %d"):format(what, used, body.size, h))
end

T.test("janelas", function()
    local s = top()
    s:Open("mods")
    s.page:Select("workshop-1111")
    require("ww_profiles")(app, s)
    look("perfis")
    TheFrontEnd:PopScreen()
    s.page:EditTags()
    check("etiqueta")
    TheFrontEnd:PopScreen()
    s:Open("versions")
    require("ww_changes")(app, s, s.page.item)
    look("mudancas")
    TheFrontEnd:PopScreen()
    s.page:Merge()
    check("unir")
    TheFrontEnd:PopScreen()
    -- sem companheiro, o botão da pasta explica: o caminho é comprido em todo idioma
    T.state_write("game/inbox.json", '{"hb":0,"seq":1,"items":[]}')
    s:Open("mods")
    app:open_folder(s.page.entry)
    look("pasta")
    fits("janela da pasta")
    TheFrontEnd:PopScreen()
    for _, lost in ipairs({ true, false }) do
        app.session:Rescue(lost)
        ENGINE.advance(0.5)
        look(lost and "tela-preta" or "tela-preta-lento")
        fits("janela da tela preta")
        TheFrontEnd:PopScreen()
    end
    -- tipo de texto que mais cresce: aviso no canto
    app.hud:Toast(Lang.tr("Pedido guardado. Será lido quando o companheiro abrir."), "ok")
    ENGINE.advance(0.1)
    T.ok(app.hud.text:GetString() ~= "")
    app.hud:Toast(Lang.tr("A sessão da sua conta Klei expirou. Antes de ir para as cavernas ou voltar delas, saia para o menu e entre no servidor de novo."), "warn")
    ENGINE.advance(3, 0.1)
    local t = app.hud.text
    T.ok(not t:GetString():find("…", 1, true) and not t:GetString():find("...", 1, true), "aviso cortado: " .. t:GetString())
    local lines = math.ceil(HOST.text_width(t.font or CHATFONT, t.size, t:GetString()) / t.ww_w * 1.05)
    T.ok(lines * t.size <= t.ww_h * 1.12, ("aviso: %d linhas de %d em %d"):format(lines, t.size, t.ww_h))
    shot("idioma-" .. Lang.code .. "-aviso")
end)
