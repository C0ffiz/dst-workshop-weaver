-- ww_perf: medição de desempenho do ponto de vista de quem joga.
-- Não depende do motor: recebe dt de cada frame e censos prontos.
--
-- Duas camadas:
--   * ao vivo   — janela deslizante dos últimos frames (painel aberto)
--   * sessão    — gravação completa de N segundos que vira um relatório JSON
--
-- O que é medido e o que é estimado:
--   MEDIDO   fps, tempo de frame, engasgos, contagem de entidades, memória Lua,
--            tempo gasto em callbacks de mods (relógio em volta da callback)
--   AMOSTRADO tempo de Lua por mod (amostragem da pilha; só em medição profunda)
--   ESTIMADO  nada: o Weaver não inventa custo de textura ou de GPU, que o motor
--            não expõe. O relatório diz isso quando a IA pedir.

local U = require("ww_util")

local Perf = {}
Perf.__index = Perf

-- Um frame isolado mais lento que isto conta como engasgo.
Perf.HITCH_MS = 33.4

-- Referências para "normal / atenção / anormal". São empíricas, para um cliente
-- comum; não são limites do motor. Ajuste aqui se o seu normal for outro.
Perf.REF = {
    fps_avg_warn = 50, fps_avg_bad = 30,
    ms_p95_warn = 25, ms_p95_bad = 40,
    hitch_per_min_warn = 12, hitch_per_min_bad = 40,
    awake_warn = 1500, awake_bad = 2500,
    animated_warn = 2500, animated_bad = 4000,
    lights_warn = 400, lights_bad = 800,
    mem_growth_kb_per_min_warn = 10240,
    mod_ms_warn = 2.0, mod_ms_bad = 8.0,
    mod_self_pct_warn = 6, mod_self_pct_bad = 15,
}

local LEVEL_ORDER = { bad = 1, warn = 2, ok = 3, info = 4 }

------------------------------------------------------------------
-- ao vivo
------------------------------------------------------------------

function Perf.new(opts)
    opts = opts or {}
    local p = setmetatable({}, Perf)
    p.ring_size = opts.ring_size or 600
    p.clock = opts.clock or os.clock
    p.ring, p.ring_n = {}, 0
    p.rec = nil
    return p
end

local function is_hitch(ms, avg_ms)
    return ms > Perf.HITCH_MS and ms > 2.5 * avg_ms
end

function Perf:frame(dt)
    if type(dt) ~= "number" or dt ~= dt or dt <= 0 or dt > 2 then
        return
    end
    local ms = dt * 1000
    self.ring_n = self.ring_n + 1
    self.ring[((self.ring_n - 1) % self.ring_size) + 1] = ms
    if self.rec then
        self:record_frame(ms)
    end
end

local function sorted_values(t)
    local out = {}
    for k, v in pairs(t) do
        if type(k) == "number" and type(v) == "number" then
            out[#out + 1] = v
        end
    end
    table.sort(out)
    return out
end

-- percentil por posto mais próximo (p em 0..100)
function Perf.percentile(sorted, p)
    local n = #sorted
    if n == 0 then
        return 0
    end
    local k = math.ceil(p / 100 * n)
    if k < 1 then
        k = 1
    elseif k > n then
        k = n
    end
    return sorted[k]
end

local function summarize_frames(sorted, duration_s, hitches)
    local n = #sorted
    if n == 0 or duration_s <= 0 then
        return nil
    end
    local total = 0
    for i = 1, n do
        total = total + sorted[i]
    end
    -- "1% low": média dos 1% piores frames
    local k = math.max(1, math.floor(n / 100))
    local worst = 0
    for i = n - k + 1, n do
        worst = worst + sorted[i]
    end
    local worst_avg = worst / k
    return {
        samples = n,
        duration_s = U.fmt_num(duration_s, 2) + 0,
        ms_avg = total / n,
        fps_avg = n / duration_s,
        ms_p95 = Perf.percentile(sorted, 95),
        ms_p99 = Perf.percentile(sorted, 99),
        ms_max = sorted[n],
        fps_1pct_low = worst_avg > 0 and 1000 / worst_avg or 0,
        hitches = hitches,
        hitch_per_min = hitches / duration_s * 60,
    }
end

-- resumo da janela deslizante
function Perf:live()
    local sorted = sorted_values(self.ring)
    local n = #sorted
    if n < 10 then
        return nil
    end
    local total = 0
    for i = 1, n do
        total = total + sorted[i]
    end
    local avg = total / n
    local r = summarize_frames(sorted, n * avg / 1000, 0)
    -- na janela ao vivo só dá para contar os engasgos que ainda estão no anel
    local hitches = 0
    for _, ms in pairs(self.ring) do
        if type(ms) == "number" and is_hitch(ms, avg) then
            hitches = hitches + 1
        end
    end
    r.hitches = hitches
    return r
end

------------------------------------------------------------------
-- sessão
------------------------------------------------------------------

function Perf:begin(opts)
    opts = opts or {}
    self.rec = {
        frames = {}, hitches = 0, mem = {}, census = {},
        start = self.clock(), last = nil, target_s = opts.duration or 30,
        avg = 16.7,
    }
    return self.rec
end

function Perf:recording()
    return self.rec ~= nil
end

function Perf:elapsed()
    if not self.rec then
        return 0
    end
    return self.clock() - (self.rec.last or self.rec.start)
end

function Perf:record_frame(ms)
    local rec = self.rec
    if not rec then
        return
    end
    rec.frames[#rec.frames + 1] = ms
    rec.last = self.clock()
    -- média móvel leve, para o critério de engasgo não depender da sessão inteira
    rec.avg = rec.avg * 0.95 + ms * 0.05
    if is_hitch(ms, rec.avg) then
        rec.hitches = rec.hitches + 1
    end
end

function Perf:record_mem(kb)
    if self.rec and type(kb) == "number" then
        local mem = self.rec.mem
        mem[#mem + 1] = { t = self.clock() - self.rec.start, kb = kb }
    end
end

-- c = {total, awake, animated, lights, networked, near, top={{prefab=, n=}}}
function Perf:record_census(c)
    if self.rec and type(c) == "table" then
        local list = self.rec.census
        list[#list + 1] = { t = self.clock() - self.rec.start, c = c }
    end
end

local function mean(t)
    local s = 0
    for _, v in ipairs(t) do
        s = s + v
    end
    return #t > 0 and s / #t or 0
end

-- tendência de memória: média do último quarto menos média do primeiro quarto,
-- por minuto. GC é cíclico; por isso usa quartos e não primeiro/último.
local function mem_growth(mem)
    local n = #mem
    if n < 8 then
        return 0
    end
    local q = math.floor(n / 4)
    local first, last_t, first_t = {}, 0, 0
    for i = 1, q do
        first[#first + 1] = mem[i].kb
    end
    first_t = mem[q].t
    local last = {}
    for i = n - q + 1, n do
        last[#last + 1] = mem[i].kb
        last_t = mem[i].t
    end
    local dt_min = (last_t - first_t) / 60
    if dt_min <= 0 then
        return 0
    end
    return (mean(last) - mean(first)) / dt_min
end

local CENSUS_FIELDS = { "total", "awake", "animated", "lights", "networked", "near" }

local function census_summary(list)
    if #list == 0 then
        return nil
    end
    local out = {}
    for _, field in ipairs(CENSUS_FIELDS) do
        local vals, max = {}, 0
        for _, row in ipairs(list) do
            local v = row.c[field]
            if type(v) == "number" then
                vals[#vals + 1] = v
                if v > max then
                    max = v
                end
            end
        end
        if #vals > 0 then
            out[field] = U.fmt_num(mean(vals), 0) + 0
            out[field .. "_max"] = max
        end
    end
    out.samples = #list
    local last = list[#list].c.top
    out.top = type(last) == "table" and last or {}
    return out
end

-- encerra a gravação e devolve o relatório (formato em docs/BRIDGE-PROTOCOL.md §9).
-- extra = { ctx, mods, world, mods_cpu, lua_profile, game_version, lua_mem_kb }
function Perf:finish(extra)
    local rec = self.rec
    self.rec = nil
    if not rec then
        return nil, "sem gravação"
    end
    extra = extra or {}
    local sorted = {}
    for i, v in ipairs(rec.frames) do
        sorted[i] = v
    end
    table.sort(sorted)
    local duration = rec.last and (rec.last - rec.start) or 0
    if #sorted == 0 or duration < 0.5 then
        return nil, "gravação curta demais"
    end
    local report = {
        id = extra.id or (U.stamp(os.time()) .. "_" .. (extra.ctx or "session")),
        ts = os.time(),
        ctx = extra.ctx or "client",
        duration_s = U.fmt_num(duration, 2) + 0,
        frame = summarize_frames(sorted, duration, rec.hitches),
        entities = census_summary(rec.census),
        lua_mem_kb = U.fmt_num(extra.lua_mem_kb or (rec.mem[#rec.mem] and rec.mem[#rec.mem].kb) or 0, 0) + 0,
        lua_mem_growth_kb_per_min = U.fmt_num(mem_growth(rec.mem), 0) + 0,
        mods_cpu = extra.mods_cpu or {},
        mods = extra.mods or {},
        world = extra.world or {},
        game_version = extra.game_version or "",
        ww = U.VERSION,
    }
    if extra.lua_profile and #extra.lua_profile > 0 then
        report.lua_profile = extra.lua_profile
    end
    report.findings = Perf.assess(report)
    return report
end

------------------------------------------------------------------
-- tempo por callback (relógio em volta da callback)
------------------------------------------------------------------

local Tasks = {}
Tasks.__index = Tasks
Tasks.SPIKE_MS = 10

function Perf.new_tasks()
    return setmetatable({ stats = {}, total_s = 0, since = nil, clock = os.clock }, Tasks)
end

-- mod: pasta do mod ou "game"; key: "tipo:arquivo"; seconds: quanto durou
function Tasks:acc(mod, key, seconds)
    if type(seconds) ~= "number" or seconds < 0 then
        return
    end
    if not self.since then
        self.since = self.clock()
    end
    self.total_s = self.total_s + seconds
    local k = mod .. "|" .. key
    local e = self.stats[k]
    if not e then
        e = { mod = mod, key = key, t = 0, n = 0, max = 0, spikes = 0 }
        self.stats[k] = e
    end
    e.t = e.t + seconds
    e.n = e.n + 1
    if seconds > e.max then
        e.max = seconds
    end
    if seconds * 1000 >= Tasks.SPIKE_MS then
        e.spikes = e.spikes + 1
    end
end

-- agrega por mod e devolve linhas ordenadas; zera os acumuladores
function Tasks:report(max_rows)
    local now = self.clock()
    local period = self.since and (now - self.since) or 0
    local per_mod, total = {}, 0
    for _, e in pairs(self.stats) do
        local m = per_mod[e.mod]
        if not m then
            m = { mod = e.mod, t = 0, n = 0, max = 0, spikes = 0, worst = "" }
            per_mod[e.mod] = m
        end
        m.t = m.t + e.t
        m.n = m.n + e.n
        m.spikes = m.spikes + e.spikes
        if e.max > m.max then
            m.max = e.max
            m.worst = e.key
        end
        total = total + e.t
    end
    local rows = {}
    for _, m in pairs(per_mod) do
        rows[#rows + 1] = {
            mod = m.mod,
            ms_per_s = period > 0.2 and m.t / period * 1000 or 0,
            calls = m.n,
            max_ms = U.fmt_num(m.max * 1000, 1) + 0,
            spikes = m.spikes,
            worst = m.worst,
        }
    end
    table.sort(rows, function(a, b)
        return a.ms_per_s > b.ms_per_s
    end)
    if max_rows and #rows > max_rows then
        for i = #rows, max_rows + 1, -1 do
            rows[i] = nil
        end
    end
    self.stats, self.since = {}, now
    return rows, period, total
end

------------------------------------------------------------------
-- avaliação: normal, atenção ou anormal
------------------------------------------------------------------

-- Os textos explicam o número e a referência, para caberem num pedido à IA.
function Perf.assess(rep)
    local f = {}
    local REF = Perf.REF
    local function add(level, code, text)
        f[#f + 1] = { level = level, code = code, text = text }
    end
    local fr = rep.frame
    if fr and fr.fps_avg then
        local fps, fps1 = fr.fps_avg, fr.fps_1pct_low or 0
        if fps < REF.fps_avg_bad then
            add("bad", "FPS", ("Média de %s fps (anormal abaixo de %s)."):format(U.fmt_num(fps), REF.fps_avg_bad))
        elseif fps < REF.fps_avg_warn then
            add("warn", "FPS", ("Média de %s fps (atenção abaixo de %s)."):format(U.fmt_num(fps), REF.fps_avg_warn))
        else
            add("ok", "FPS", ("Média de %s fps, com 1%% mais lento em %s fps: dentro do esperado."):format(U.fmt_num(fps), U.fmt_num(fps1)))
        end
        if fr.ms_p95 >= REF.ms_p95_bad then
            add("bad", "FRAME_P95", ("5%% dos frames passam de %s ms (anormal a partir de %s ms)."):format(U.fmt_num(fr.ms_p95, 1), REF.ms_p95_bad))
        elseif fr.ms_p95 >= REF.ms_p95_warn then
            add("warn", "FRAME_P95", ("5%% dos frames passam de %s ms (atenção a partir de %s ms)."):format(U.fmt_num(fr.ms_p95, 1), REF.ms_p95_warn))
        end
        local hpm = fr.hitch_per_min or 0
        if hpm >= REF.hitch_per_min_bad then
            add("bad", "HITCH", ("%s engasgos em %s min: travamentos frequentes."):format(fr.hitches, U.fmt_num(fr.duration_s / 60, 2)))
        elseif hpm >= REF.hitch_per_min_warn then
            add("warn", "HITCH", ("%s engasgos em %s min (atenção a partir de %s por minuto)."):format(fr.hitches, U.fmt_num(fr.duration_s / 60, 2), REF.hitch_per_min_warn))
        end
    end
    local en = rep.entities
    if en then
        local function scale(field, label, unit)
            local v = en[field]
            if type(v) ~= "number" then
                return
            end
            if v >= REF[field .. "_bad"] then
                add("bad", field:upper(), ("Média de %s %s (anormal a partir de %s)."):format(U.fmt_num(v), label, U.fmt_num(REF[field .. "_bad"])))
            elseif v >= REF[field .. "_warn"] then
                add("warn", field:upper(), ("Média de %s %s (atenção a partir de %s)."):format(U.fmt_num(v), label, U.fmt_num(REF[field .. "_warn"])))
            end
        end
        scale("awake", "entidades acordadas")
        scale("animated", "entidades animadas")
        scale("lights", "luzes")
    end
    local growth = rep.lua_mem_growth_kb_per_min or 0
    if growth >= REF.mem_growth_kb_per_min_warn then
        add("warn", "LUA_MEM", ("Memória Lua crescendo %s KB por minuto: possível vazamento."):format(U.fmt_num(growth)))
    end
    for _, row in ipairs(rep.mods_cpu or {}) do
        if row.ms_per_s >= REF.mod_ms_bad then
            add("bad", "MOD_CPU", ("Callbacks de %s gastam %s ms por segundo (anormal a partir de %s). Onde: %s"):format(row.title or row.mod, U.fmt_num(row.ms_per_s, 1), U.fmt_num(REF.mod_ms_bad, 1), row.worst))
        elseif row.ms_per_s >= REF.mod_ms_warn then
            add("warn", "MOD_CPU", ("Callbacks de %s gastam %s ms por segundo (atenção a partir de %s). Onde: %s"):format(row.title or row.mod, U.fmt_num(row.ms_per_s, 1), U.fmt_num(REF.mod_ms_warn, 1), row.worst))
        end
    end
    for _, row in ipairs(rep.lua_profile or {}) do
        if (row.self_pct or 0) >= REF.mod_self_pct_bad then
            add("bad", "MOD_LUA", ("Código de %s ocupa %s%% das amostras de Lua (anormal a partir de %s%%)."):format(row.title or row.mod, U.fmt_num(row.self_pct), REF.mod_self_pct_bad))
        elseif (row.self_pct or 0) >= REF.mod_self_pct_warn then
            add("warn", "MOD_LUA", ("Código de %s ocupa %s%% das amostras de Lua (atenção a partir de %s%%)."):format(row.title or row.mod, U.fmt_num(row.self_pct), REF.mod_self_pct_warn))
        end
    end
    if #f == 0 then
        add("ok", "OK", "Nada fora do esperado nos números medidos.")
    end
    table.sort(f, function(a, b)
        return LEVEL_ORDER[a.level] < LEVEL_ORDER[b.level]
    end)
    return f
end

function Perf.worst_level(findings)
    for _, f in ipairs(findings or {}) do
        if f.level == "bad" then
            return "bad"
        end
    end
    for _, f in ipairs(findings or {}) do
        if f.level == "warn" then
            return "warn"
        end
    end
    return "ok"
end

local LEVEL_LABEL = { bad = "ANORMAL", warn = "atenção", ok = "normal", info = "info" }

-- linhas prontas para a tela
function Perf.format(rep)
    local L = {}
    local fr = rep.frame
    if fr then
        L[#L + 1] = ("FPS média %s   ·   1%% mais lento %s   ·   %s s medidos"):format(U.fmt_num(fr.fps_avg), U.fmt_num(fr.fps_1pct_low), U.fmt_num(fr.duration_s, 1))
        L[#L + 1] = ("Frame médio %s ms   ·   p95 %s ms   ·   pior %s ms"):format(U.fmt_num(fr.ms_avg, 1), U.fmt_num(fr.ms_p95, 1), U.fmt_num(fr.ms_max, 1))
        L[#L + 1] = ("Engasgos (frame > %s ms): %s"):format(U.fmt_num(Perf.HITCH_MS, 1), fr.hitches)
    end
    local en = rep.entities
    if en then
        L[#L + 1] = ("Entidades %s   ·   acordadas %s   ·   animadas %s   ·   luzes %s   ·   perto de você %s"):format(
            U.fmt_num(en.total), U.fmt_num(en.awake), U.fmt_num(en.animated), U.fmt_num(en.lights), U.fmt_num(en.near))
        local top = {}
        for i, t in ipairs(en.top or {}) do
            if i > 6 then
                break
            end
            top[#top + 1] = tostring(t.prefab) .. " x" .. tostring(t.n)
        end
        if #top > 0 then
            L[#L + 1] = "Mais numerosos: " .. table.concat(top, ", ")
        end
    end
    L[#L + 1] = ("Memória Lua %s MB   ·   tendência %s KB/min"):format(U.fmt_num((rep.lua_mem_kb or 0) / 1024, 1), U.fmt_num(rep.lua_mem_growth_kb_per_min or 0))
    if #(rep.mods_cpu or {}) > 0 then
        L[#L + 1] = "Callbacks de mods (ms por segundo de jogo):"
        for i, row in ipairs(rep.mods_cpu) do
            if i > 8 then
                break
            end
            L[#L + 1] = ("  %s. %s — %s ms/s, %s chamadas, %s picos"):format(i, U.truncate(row.title or row.mod, 38), U.fmt_num(row.ms_per_s, 1), row.calls, row.spikes)
        end
    end
    if #(rep.lua_profile or {}) > 0 then
        L[#L + 1] = "Amostragem de Lua (parte das amostras em código do mod):"
        for i, row in ipairs(rep.lua_profile) do
            if i > 8 then
                break
            end
            L[#L + 1] = ("  %s. %s — próprio %s%%, com chamadas %s%%"):format(i, U.truncate(row.title or row.mod, 38), U.fmt_num(row.self_pct), U.fmt_num(row.incl_pct))
        end
    end
    return L
end

-- compara a sessão b com a sessão a ("antes" e "depois")
function Perf.diff(a, b)
    local L = {}
    local function line(label, va, vb, dec, unit, higher_bad)
        if type(va) ~= "number" or type(vb) ~= "number" then
            return
        end
        local d = vb - va
        local pct = va ~= 0 and d / va * 100 or 0
        local text = ("%s: %s → %s%s%s (%s%%)"):format(label, U.fmt_num(va, dec), U.fmt_num(vb, dec),
            unit ~= "" and " " or "", unit, U.fmt_num(pct, 1))
        if math.abs(d) > 1e-9 and higher_bad ~= nil then
            text = text .. "  " .. ((d > 0) == higher_bad and "(piorou)" or "(melhorou)")
        end
        L[#L + 1] = text
    end
    local fa, fb = a.frame or {}, b.frame or {}
    line("FPS médio", fa.fps_avg, fb.fps_avg, 1, "fps", false)
    line("FPS 1% mais lento", fa.fps_1pct_low, fb.fps_1pct_low, 1, "fps", false)
    line("Frame p95", fa.ms_p95, fb.ms_p95, 1, "ms", true)
    line("Engasgos por minuto", fa.hitch_per_min, fb.hitch_per_min, 1, "", true)
    local ea, eb = a.entities or {}, b.entities or {}
    line("Entidades acordadas", ea.awake, eb.awake, 0, "", true)
    line("Entidades animadas", ea.animated, eb.animated, 0, "", true)
    line("Luzes", ea.lights, eb.lights, 0, "", true)
    line("Memória Lua", a.lua_mem_kb and a.lua_mem_kb / 1024 or nil, b.lua_mem_kb and b.lua_mem_kb / 1024 or nil, 1, "MB", true)
    local ma, mb = {}, {}
    for _, r in ipairs(a.mods_cpu or {}) do
        ma[r.mod] = r.ms_per_s
    end
    for _, r in ipairs(b.mods_cpu or {}) do
        mb[r.mod] = r.ms_per_s
    end
    local seen = {}
    for _, r in ipairs(b.mods_cpu or {}) do
        seen[r.mod] = true
        line("  " .. U.truncate(r.title or r.mod, 30), ma[r.mod], mb[r.mod], 1, "ms/s", true)
    end
    for _, r in ipairs(a.mods_cpu or {}) do
        if not seen[r.mod] then
            line("  " .. U.truncate(r.title or r.mod, 30), ma[r.mod], nil, 1, "ms/s", true)
        end
    end
    return L
end

return Perf
