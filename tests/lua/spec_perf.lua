-- Testes de scripts/ww_perf.lua
local Perf = require("ww_perf")

-- relógio controlado pelos testes
local function fake_clock(start)
    local c = { now = start or 0 }
    c.clock = function()
        return c.now
    end
    return c
end

T.test("perf: frame ignora dt inválido e a janela ao vivo exige amostras", function()
    local p = Perf.new({ ring_size = 10 })
    p:frame(nil)
    p:frame(0)
    p:frame(-1)
    p:frame(0 / 0)
    p:frame(5)
    T.eq(p.ring_n, 0)
    T.eq(p:live(), nil)
    for _ = 1, 9 do
        p:frame(1 / 60)
    end
    T.eq(p:live(), nil, "menos de 10 amostras: ainda sem resumo")
    p:frame(1 / 60)
    T.ok(p:live() ~= nil)
end)

T.test("perf: janela ao vivo calcula fps e percentis", function()
    local p = Perf.new({ ring_size = 100 })
    for _ = 1, 60 do
        p:frame(1 / 60)
    end
    local live = p:live()
    T.near(live.fps_avg, 60, 0.01)
    T.near(live.ms_avg, 16.6667, 0.001)
    T.near(live.ms_p95, 16.6667, 0.001)
    T.eq(live.samples, 60)
    T.eq(live.hitches, 0)
    -- o anel guarda só os últimos 100
    for _ = 1, 100 do
        p:frame(1 / 30)
    end
    T.eq(p:live().samples, 100)
    T.near(p:live().fps_avg, 30, 0.01)
end)

T.test("perf: percentil por posto", function()
    T.eq(Perf.percentile({}, 95), 0)
    T.eq(Perf.percentile({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, 95), 10)
    T.eq(Perf.percentile({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, 50), 5)
    T.eq(Perf.percentile({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, 0), 1)
    T.eq(Perf.percentile({ 4, 8 }, 99), 8)
end)

T.test("perf: sessão — fps, 1% low, p95, engasgos e duração", function()
    local c = fake_clock(100)
    local p = Perf.new({ clock = c.clock })
    p:begin({ duration = 5 })
    T.ok(p:recording())
    for i = 1, 300 do
        local dt = (i == 100 or i == 200 or i == 290) and 0.050 or 1 / 60
        c.now = c.now + dt
        p:frame(dt)
    end
    local rep = p:finish({ ctx = "client", game_version = "768736" })
    T.ok(rep ~= nil)
    T.eq(p:recording(), false)
    local fr = rep.frame
    T.eq(fr.samples, 300)
    T.near(fr.duration_s, (297 / 60 + 0.15), 0.001)
    T.near(fr.fps_avg, 300 / (297 / 60 + 0.15), 0.01)
    T.near(fr.ms_avg, (297 * 1000 / 60 + 150) / 300, 0.001)
    T.near(fr.ms_p95, 1000 / 60, 0.001, "os 5% piores ainda são frames normais")
    T.near(fr.ms_max, 50, 0.001)
    T.near(fr.fps_1pct_low, 20, 0.01, "os 1% piores são os três frames de 50 ms")
    T.eq(fr.hitches, 3)
    T.near(fr.hitch_per_min, 3 / (297 / 60 + 0.15) * 60, 0.01)
    T.eq(rep.ctx, "client")
    T.eq(rep.game_version, "768736")
    T.eq(rep.ww, require("ww_util").VERSION)
    T.ok(rep.id:match("^%d%d%d%d%-%d%d%-%d%d_%d%d%-%d%d%-%d%d_client$") ~= nil, rep.id)
    T.eq(rep.entities, nil, "sem censo não há bloco de entidades")
    T.eq(rep.lua_profile, nil, "sem amostragem não há bloco de Lua")
    local ok, err = p:finish({})
    T.eq(ok, nil)
    T.ok(type(err) == "string")
end)

T.test("perf: sessão curta demais é recusada", function()
    local c = fake_clock(0)
    local p = Perf.new({ clock = c.clock })
    p:begin()
    c.now = 0.1
    p:frame(1 / 60)
    local rep, err = p:finish({})
    T.eq(rep, nil)
    T.ok(type(err) == "string")
    T.eq(p:recording(), false)
end)

T.test("perf: censo e tendência de memória entram no relatório", function()
    local c = fake_clock(0)
    local p = Perf.new({ clock = c.clock })
    p:begin()
    local function top()
        return { { prefab = "rabbit", n = 3 } }
    end
    for i = 1, 3 do
        c.now = c.now + 1
        p:frame(1 / 60)
        p:record_census({ total = 100, awake = 40 + i * 10, animated = 80, lights = 12, networked = 90, near = 30, top = top() })
    end
    -- memória sobe 100 KB por segundo durante 60 s = 6000 KB por minuto
    for i = 0, 60 do
        c.now = c.now + 1
        p:frame(1 / 60)
        p:record_mem(1000 + i * 400)
    end
    local rep = p:finish({ lua_mem_kb = 4000 })
    local en = rep.entities
    T.eq(en.samples, 3)
    T.eq(en.total, 100)
    T.eq(en.awake, 60, "média de 50, 60, 70")
    T.eq(en.awake_max, 70)
    T.eq(en.lights, 12)
    T.eq(en.top[1].prefab, "rabbit")
    T.near(rep.lua_mem_growth_kb_per_min, 24000, 2, "quartos: (22200-3800)/(46/60)")
    T.eq(rep.lua_mem_kb, 4000)
    local fmem = U_find(rep.findings, "LUA_MEM")
    T.ok(fmem ~= nil and fmem.level == "warn", "crescimento forte dá atenção")
end)

function U_find(findings, code)
    for _, f in ipairs(findings or {}) do
        if f.code == code then
            return f
        end
    end
    return nil
end

local function report_with(overrides)
    local rep = {
        frame = { fps_avg = 60, fps_1pct_low = 40, ms_avg = 16.7, ms_p95 = 20, ms_max = 30, hitches = 1, hitch_per_min = 2, duration_s = 30 },
        entities = { awake = 500, animated = 800, lights = 100 },
        lua_mem_growth_kb_per_min = 0,
        mods_cpu = {},
        lua_profile = {},
    }
    for k, v in pairs(overrides or {}) do
        if type(v) == "table" and type(rep[k]) == "table" and k ~= "mods_cpu" and k ~= "lua_profile" then
            for k2, v2 in pairs(v) do
                rep[k][k2] = v2
            end
        else
            rep[k] = v
        end
    end
    return rep
end

T.test("perf: avaliação classifica anormal, atenção e normal", function()
    local REF = Perf.REF
    local ok = Perf.assess(report_with())
    T.eq(#ok, 1, "tudo em ordem: só o FPS dentro do esperado")
    T.eq(ok[1].level, "ok")
    T.eq(Perf.worst_level(ok), "ok")

    local bad = Perf.assess(report_with({ frame = { fps_avg = 20, ms_p95 = 50, hitch_per_min = 60 }, entities = { awake = 3000 } }))
    T.eq(bad[1].level, "bad", "anormal vem primeiro")
    T.eq(Perf.worst_level(bad), "bad")
    T.eq(U_find(bad, "FPS").level, "bad")
    T.eq(U_find(bad, "FRAME_P95").level, "bad")
    T.eq(U_find(bad, "HITCH").level, "bad")
    T.eq(U_find(bad, "AWAKE").level, "bad")
    T.ok(U_find(bad, "LIGHTS") == nil, "100 luzes é normal")

    local warn = Perf.assess(report_with({ frame = { fps_avg = 45, ms_p95 = 30, hitch_per_min = 20 }, entities = { animated = 3000 } }))
    T.eq(Perf.worst_level(warn), "warn")
    T.eq(U_find(warn, "FPS").level, "warn")
    T.eq(U_find(warn, "FRAME_P95").level, "warn")
    T.eq(U_find(warn, "HITCH").level, "warn")
    T.eq(U_find(warn, "ANIMATED").level, "warn")

    -- limite de atenção ainda não é anormal
    T.eq(U_find(Perf.assess(report_with({ frame = { fps_avg = REF.fps_avg_bad } })), "FPS").level, "warn")
    T.eq(Perf.assess({})[1].code, "OK", "relatório vazio não quebra")

    local cpu = Perf.assess(report_with({ mods_cpu = {
        { mod = "workshop-1", title = "Um", ms_per_s = 9, worst = "tarefa:x.lua" },
        { mod = "workshop-2", title = "Dois", ms_per_s = 3, worst = "UI:y.lua" },
        { mod = "workshop-3", title = "Tres", ms_per_s = 0.5, worst = "" },
    } }))
    T.eq(U_find(cpu, "MOD_CPU").level, "bad")
    local n_cpu = 0
    for _, f in ipairs(cpu) do
        if f.code == "MOD_CPU" then
            n_cpu = n_cpu + 1
        end
    end
    T.eq(n_cpu, 2, "só os dois mods acima do limite aparecem")
    T.eq(#cpu, 3, "mais a linha do FPS dentro do esperado")
    T.ok(cpu[2].text:find("Dois", 1, true) and cpu[2].text:find("UI:y.lua", 1, true), cpu[2].text)
    T.eq(cpu[2].text:find("Tres", 1, true), nil)

    local lua = Perf.assess(report_with({ lua_profile = { { mod = "workshop-1", title = "Um", self_pct = 20, incl_pct = 30 } } }))
    T.eq(U_find(lua, "MOD_LUA").level, "bad")
end)

T.test("perf: format produz linhas legíveis com os números do relatório", function()
    local rep = report_with({
        duration_s = 30,
        mods_cpu = { { mod = "workshop-1", title = "Minimap HUD", ms_per_s = 1.5, calls = 900, spikes = 2, worst = "tarefa:x.lua" } },
        lua_mem_kb = 41200,
    })
    local L = Perf.format(rep)
    T.ok(#L >= 5)
    T.ok(L[1]:find("FPS média 60", 1, true) and L[1]:find("30.0 s medidos", 1, true), L[1])
    T.ok(L[3]:find("Engasgos", 1, true), L[3])
    T.ok(L[4]:find("500", 1, true), L[4])
    T.ok(L[5]:find("40.2 MB", 1, true), L[5])
    T.eq(L[6], "Callbacks de mods (ms por segundo de jogo):")
    T.ok(L[7]:find("Minimap HUD", 1, true) and L[7]:find("1.5 ms/s", 1, true), L[7])
    T.eq(Perf.format({})[1] ~= nil, true, "relatório vazio ainda formata memória")
end)

T.test("perf: diff antes e depois marca o que piorou", function()
    local a = {
        frame = { fps_avg = 50, fps_1pct_low = 25, ms_p95 = 30, hitch_per_min = 20 },
        entities = { awake = 900, animated = 1200, lights = 100 },
        lua_mem_kb = 40960,
        mods_cpu = { { mod = "workshop-1", title = "Um", ms_per_s = 2 }, { mod = "workshop-9", title = "Só antes", ms_per_s = 1 } },
    }
    local b = {
        frame = { fps_avg = 60, fps_1pct_low = 30, ms_p95 = 20, hitch_per_min = 10 },
        entities = { awake = 1000, animated = 1200, lights = 200 },
        lua_mem_kb = 81920,
        mods_cpu = { { mod = "workshop-1", title = "Um", ms_per_s = 4 }, { mod = "workshop-2", title = "Só depois", ms_per_s = 1 } },
    }
    local text = table.concat(Perf.diff(a, b), "\n")
    T.ok(text:find("FPS médio: 50.0 → 60.0 fps (20.0%)  (melhorou)", 1, true), text)
    T.ok(text:find("Frame p95: 30.0 → 20.0 ms (-33.3%)  (melhorou)", 1, true), text)
    T.ok(text:find("Engasgos por minuto: 20.0 → 10.0 (-50.0%)  (melhorou)", 1, true), text)
    T.ok(text:find("Entidades acordadas: 900 → 1000 (11.1%)  (piorou)", 1, true), text)
    T.ok(text:find("Luzes: 100 → 200 (100.0%)  (piorou)", 1, true), text)
    T.ok(text:find("Memória Lua: 40.0 → 80.0 MB (100.0%)  (piorou)", 1, true), text)
    T.ok(text:find("Um: 2.0 → 4.0 ms/s (100.0%)  (piorou)", 1, true), text)
    T.ok(text:find("Entidades animadas: 1200 → 1200 (0.0%)\n", 1, true), "sem mudança não tem marca: " .. text)
    T.eq(text:find("Só depois", 1, true), nil, "mod que só existe numa sessão não entra")
    T.eq(text:find("Só antes", 1, true), nil)
    T.eq(#Perf.diff({}, {}), 0)
end)

T.test("perf: profilador de callbacks agrega por mod e zera a cada relatório", function()
    local c = fake_clock(0)
    local tp = Perf.new_tasks()
    tp.clock = c.clock
    for _ = 1, 10 do
        tp:acc("workshop-1", "tarefa:x.lua", 0.002)
    end
    tp:acc("workshop-1", "UI:y.lua", 0.001)
    tp:acc("game", "UI:controls.lua", 0.015)
    tp:acc("game", "tarefa:z.lua", -1, "negativo é ignorado")
    tp:acc("game", "tarefa:z.lua", "texto")
    c.now = 10
    local rows, period, total = tp:report()
    T.near(period, 10, 1e-9)
    T.near(total, 0.036, 1e-9)
    T.eq(#rows, 2)
    T.eq(rows[1].mod, "workshop-1")
    T.near(rows[1].ms_per_s, 2.1, 0.001)
    T.eq(rows[1].calls, 11)
    T.eq(rows[1].spikes, 0)
    T.eq(rows[1].worst, "tarefa:x.lua")
    T.eq(rows[2].mod, "game")
    T.eq(rows[2].spikes, 1)
    T.eq(rows[2].max_ms, 15)
    local rows2 = tp:report()
    T.eq(#rows2, 0, "zera depois do relatório")
    tp:acc("a", "k", 0.001)
    c.now = 12
    for i = 1, 5 do
        tp:acc("m" .. i, "k", 0.001)
    end
    local rows3 = tp:report(2)
    T.eq(#rows3, 2, "max_rows corta a lista")
end)
