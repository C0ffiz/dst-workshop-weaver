-- ww_perf: medição de desempenho do ponto de vista de quem joga.
-- Não depende do motor: recebe dt de cada frame e censos prontos.
--
-- Duas camadas:
--   * ao vivo   — janela deslizante dos últimos frames (painel aberto)
--   * sessão    — gravação completa de N segundos que vira um relatório JSON
--
-- O que é medido e o que é estimado:
--   MEDIDO   fps, tempo de frame, engasgos, contagem de entidades, memória Lua,
--            tempo de cada fase do quadro, de cada mod e de cada tipo de
--            entidade (ww_profiler) e a nota do servidor dada pelo jogo
--   AMOSTRADO tempo próprio de Lua por mod (só com a amostragem ligada)
--   RESTO    o que sobra do quadro é do motor (desenho, animação, física, rede).
--            O motor não abre essa conta; o teste de desenho (ww_drawtest)
--            estima quanto pesa cada tipo de objeto na tela.

local tr = require("ww_lang").tr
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
    lua_pct_warn = 45, ping_warn = 150, ping_bad = 300,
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

-- c = {total, awake, animated, lights, networked, near, ui, top={{prefab=, n=}}}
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

local CENSUS_FIELDS = { "total", "awake", "animated", "lights", "networked", "near", "ui" }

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
        return nil, tr("sem gravação")
    end
    extra = extra or {}
    local sorted = {}
    for i, v in ipairs(rec.frames) do
        sorted[i] = v
    end
    table.sort(sorted)
    local duration = rec.last and (rec.last - rec.start) or 0
    if #sorted == 0 or duration < 0.5 then
        return nil, tr("gravação curta demais")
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
    report.budget = extra.budget
    report.server = extra.server
    if extra.categories and #extra.categories > 0 then
        report.categories = extra.categories
    end
    report.findings = Perf.assess(report)
    return report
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
            add("bad", "FPS", tr("Média de {1} fps (anormal abaixo de {2}).", U.fmt_num(fps), REF.fps_avg_bad))
        elseif fps < REF.fps_avg_warn then
            add("warn", "FPS", tr("Média de {1} fps (atenção abaixo de {2}).", U.fmt_num(fps), REF.fps_avg_warn))
        else
            add("ok", "FPS", tr("Média de {1} fps, com 1% mais lento em {2} fps: dentro do esperado.", U.fmt_num(fps), U.fmt_num(fps1)))
        end
        if fr.ms_p95 >= REF.ms_p95_bad then
            add("bad", "FRAME_P95", tr("5% dos quadros passam de {1} ms (anormal a partir de {2} ms).", U.fmt_num(fr.ms_p95, 1), REF.ms_p95_bad))
        elseif fr.ms_p95 >= REF.ms_p95_warn then
            add("warn", "FRAME_P95", tr("5% dos quadros passam de {1} ms (atenção a partir de {2} ms).", U.fmt_num(fr.ms_p95, 1), REF.ms_p95_warn))
        end
        local hpm = fr.hitch_per_min or 0
        if hpm >= REF.hitch_per_min_bad then
            add("bad", "HITCH", tr("Engasgos: {1} em {2} min, travamentos frequentes.", fr.hitches, U.fmt_num(fr.duration_s / 60, 2)))
        elseif hpm >= REF.hitch_per_min_warn then
            add("warn", "HITCH", tr("Engasgos: {1} em {2} min (atenção a partir de {3} por minuto).", fr.hitches, U.fmt_num(fr.duration_s / 60, 2), REF.hitch_per_min_warn))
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
                add("bad", field:upper(), tr("{1}: {2} em média (anormal a partir de {3}).", label, U.fmt_num(v), U.fmt_num(REF[field .. "_bad"])))
            elseif v >= REF[field .. "_warn"] then
                add("warn", field:upper(), tr("{1}: {2} em média (atenção a partir de {3}).", label, U.fmt_num(v), U.fmt_num(REF[field .. "_warn"])))
            end
        end
        scale("awake", tr("Entidades acordadas"))
        scale("animated", tr("Entidades animadas"))
        scale("lights", tr("Luzes"))
    end
    local b = rep.budget
    if b and b.frame_ms and b.frame_ms > 1000 / REF.fps_avg_warn then
        -- só aponta culpado quando há lentidão de verdade para explicar
        if b.lua_pct >= REF.lua_pct_warn then
            local top = b.phases and b.phases[1]
            add("warn", "LUA_SHARE", tr("O código Lua (jogo e mods) toma {1}% de cada quadro. O que mais pesa: {2}.", U.fmt_num(b.lua_pct), top and top.label or "?"))
        else
            add("warn", "ENGINE_SHARE", tr("{1}% de cada quadro é do motor (desenho, animação, física, rede), não de mods.", U.fmt_num(b.engine_pct)))
        end
    end
    local sv = rep.server
    if sv and sv.level == 2 then
        add("bad", "SERVER", tr("O servidor está sobrecarregado: travadas de resposta vêm de lá, não do seu computador."))
    elseif sv and sv.level == 1 then
        add("warn", "SERVER", tr("O servidor está no limite (nota razoável)."))
    end
    if sv and sv.ping and sv.ping >= REF.ping_warn then
        add(sv.ping >= REF.ping_bad and "bad" or "warn", "PING", tr("Ping de {1} ms: o atraso das ações vem da rede.", U.fmt_num(sv.ping)))
    end
    local growth = rep.lua_mem_growth_kb_per_min or 0
    if growth >= REF.mem_growth_kb_per_min_warn then
        add("warn", "LUA_MEM", tr("Memória Lua crescendo {1} KB por minuto: possível vazamento.", U.fmt_num(growth)))
    end
    for _, row in ipairs(rep.mods_cpu or {}) do
        -- "game" é o código do próprio jogo: aparece no orçamento, não como culpado
        if row.mod ~= "game" and row.ms_per_s >= REF.mod_ms_warn then
            local bad = row.ms_per_s >= REF.mod_ms_bad
            add(bad and "bad" or "warn", "MOD_CPU", bad
                and tr("{1} gasta {2} ms por segundo (anormal a partir de {3}). Onde: {4}", row.title or row.mod, U.fmt_num(row.ms_per_s, 1), REF.mod_ms_bad, row.worst)
                or tr("{1} gasta {2} ms por segundo (atenção a partir de {3}). Onde: {4}", row.title or row.mod, U.fmt_num(row.ms_per_s, 1), REF.mod_ms_warn, row.worst))
        end
        if row.mod ~= "game" and (row.spikes or 0) >= 3 and (row.max_ms or 0) >= 16 then
            add("warn", "MOD_SPIKE", tr("{1} travou o jogo {2} vezes, a pior por {3} ms.", row.title or row.mod, row.spikes, U.fmt_num(row.max_ms)))
        end
    end
    for _, row in ipairs(rep.lua_profile or {}) do
        if row.mod == "game" then
            -- idem: não é um mod
        elseif (row.self_pct or 0) >= REF.mod_self_pct_bad then
            add("bad", "MOD_LUA", tr("Código de {1} ocupa {2}% das amostras de Lua (anormal a partir de {3}%).", row.title or row.mod, U.fmt_num(row.self_pct), REF.mod_self_pct_bad))
        elseif (row.self_pct or 0) >= REF.mod_self_pct_warn then
            add("warn", "MOD_LUA", tr("Código de {1} ocupa {2}% das amostras de Lua (atenção a partir de {3}%).", row.title or row.mod, U.fmt_num(row.self_pct), REF.mod_self_pct_warn))
        end
    end
    if #f == 0 then
        add("ok", "OK", tr("Nada fora do esperado nos números medidos."))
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
            text = text .. "  " .. ((d > 0) == higher_bad and tr("(piorou)") or tr("(melhorou)"))
        end
        L[#L + 1] = text
    end
    local fa, fb = a.frame or {}, b.frame or {}
    line(tr("FPS médio"), fa.fps_avg, fb.fps_avg, 1, "fps", false)
    line(tr("FPS 1% mais lento"), fa.fps_1pct_low, fb.fps_1pct_low, 1, "fps", false)
    line(tr("Quadro p95"), fa.ms_p95, fb.ms_p95, 1, "ms", true)
    line(tr("Engasgos por minuto"), fa.hitch_per_min, fb.hitch_per_min, 1, "", true)
    local ea, eb = a.entities or {}, b.entities or {}
    line(tr("Entidades acordadas"), ea.awake, eb.awake, 0, "", true)
    line(tr("Entidades animadas"), ea.animated, eb.animated, 0, "", true)
    line(tr("Luzes"), ea.lights, eb.lights, 0, "", true)
    line(tr("Memória Lua"), a.lua_mem_kb and a.lua_mem_kb / 1024 or nil, b.lua_mem_kb and b.lua_mem_kb / 1024 or nil, 1, "MB", true)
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
