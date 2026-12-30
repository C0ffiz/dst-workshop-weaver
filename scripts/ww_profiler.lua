-- ww_profiler: mede para onde vai o tempo do jogo durante uma sessão.
--
-- Três cortes, todos com o relógio de alta resolução do jogo:
--   fases       o próprio jogo marca suas etapas (TheSim:ProfilerPush/Pop em
--               update.lua e frontend.lua). Enquanto medimos, essas marcas
--               passam por nós; o que sobra do quadro é o motor (desenho,
--               animação, física, rede), que o Lua não enxerga por dentro.
--   mods        relógio em volta de cada tarefa, OnUpdate de componente e
--               OnUpdate de widget, atribuído ao arquivo onde a função nasceu.
--               Quando um mod embrulha a função de outro, cada camada recebe
--               só o tempo próprio (ver follow).
--   categorias  o tempo dos componentes somado por tipo de entidade.
--
-- Regra de ouro: start() instala, stop() desfaz TUDO. Fora de uma medição o
-- jogo roda exatamente como sem o Weaver.

local tr = require("ww_lang").tr
local G = require("ww_g")

local P = {}

local active = nil -- sessão em andamento

------------------------------------------------------------------
-- origem de uma função
------------------------------------------------------------------

function P.mod_from_source(src)
    return tostring(src or "?"):match("mods[/\\]([^/\\]+)") or "game"
end

function P.file_from_source(src)
    return tostring(src or "?"):match("([^/\\]+)%.lua") or "?"
end

local function origin(fn)
    local ok, info = pcall(debug.getinfo, fn, "S")
    local src = ok and info and info.source or "?"
    return P.mod_from_source(src), P.file_from_source(src)
end

------------------------------------------------------------------
-- tipo de entidade
------------------------------------------------------------------

P.CATEGORY_LABEL = {
    player = tr("Jogadores"), creature = tr("Criaturas"), structure = tr("Estruturas"), item = tr("Itens"),
    plant = tr("Plantas e recursos"), fx = tr("Efeitos"), world = tr("Mundo e rede"), ui = tr("Interface"), other = tr("Outros"),
}

local CREATURE_TAGS = { "monster", "animal", "smallcreature", "largecreature", "character", "hostile", "companion", "insect", "bird", "epic" }
local PLANT_TAGS = { "plant", "tree", "bush", "boulder", "stump", "farm_plant", "silviculture", "rock" }

local function has(inst, tag)
    return inst:HasTag(tag)
end

function P.classify(inst)
    if type(inst) ~= "table" then
        return "other"
    elseif inst.widget ~= nil then
        return "ui"
    elseif type(inst.HasTag) ~= "function" then
        return "other"
    elseif has(inst, "player") then
        return "player"
    elseif has(inst, "CLASSIFIED") or inst == G.get("TheWorld") or (inst.prefab ~= nil and inst.prefab == "world") then
        return "world"
    elseif has(inst, "FX") or has(inst, "fx") then
        return "fx"
    elseif has(inst, "structure") or has(inst, "wall") then
        return "structure"
    end
    local replica = rawget(inst, "replica")
    if (type(inst.components) == "table" and inst.components.inventoryitem ~= nil)
        or has(inst, "_inventoryitem")
        or (type(replica) == "table" and type(rawget(replica, "_")) == "table" and rawget(replica, "_").inventoryitem ~= nil) then
        return "item"
    end
    for _, t in ipairs(CREATURE_TAGS) do
        if has(inst, t) then
            return "creature"
        end
    end
    for _, t in ipairs(PLANT_TAGS) do
        if has(inst, t) then
            return "plant"
        end
    end
    if has(inst, "NOCLICK") or has(inst, "DECOR") then
        return "fx"
    end
    return "other"
end

------------------------------------------------------------------
-- instalação reversível
------------------------------------------------------------------

-- troca t[k] por novo e lembra como desfazer (só desfaz se ninguém mexeu depois)
local function patch(s, t, k, new)
    local had = rawget(t, k)
    rawset(t, k, new)
    s.undo[#s.undo + 1] = function()
        if rawget(t, k) == new then
            rawset(t, k, had)
        end
    end
end

local function bucket(s, mod, kind, file)
    local key = mod .. "|" .. kind .. ":" .. file
    local b = s.stats[key]
    if b == nil then
        b = { mod = mod, file = kind .. ":" .. file, t = 0, n = 0, max = 0, spikes = 0 }
        s.stats[key] = b
    end
    return b
end

local function charge(s, b, dt)
    b.t = b.t + dt
    b.n = b.n + 1
    if dt > b.max then
        b.max = dt
    end
    if dt >= 0.010 then
        b.spikes = b.spikes + 1
    end
end

-- Devolve todos os resultados sem criar tabela por chamada. O que rodou dentro e
-- também é medido (s.child) sai desta conta.
local function finish(s, b, t0, outer, cat, ...)
    if active == s then
        local dt = s.clock() - t0
        charge(s, b, math.max(0, dt - s.child))
        s.child = outer + dt
        if cat ~= nil then
            s.cats[cat] = (s.cats[cat] or 0) + dt
        end
    end
    return ...
end

local function category(s, inst)
    local cat = s.cat_of[inst]
    if cat == nil then
        local ok, c = pcall(P.classify, inst)
        cat = ok and c or "other"
        s.cat_of[inst] = cat
    end
    return cat
end

local follow

local function timed(s, fn, kind, name, home, by_type)
    local mod, file = origin(fn)
    local b = bucket(s, mod, kind, name or file)
    local w = function(self, ...)
        if active ~= s then
            return fn(self, ...)
        end
        local cat = by_type and self.inst ~= nil and category(s, self.inst) or nil
        local outer = s.child
        s.child = 0
        return finish(s, b, s.clock(), outer, cat, fn(self, ...))
    end
    s.wrappers[w] = fn
    follow(s, fn, mod, kind, name, home)
    return w
end

-- Mod que muda uma função guarda a original numa variável: "local old = X.OnUpdate".
-- Sem isto, o tempo do jogo e o dos outros mods caem na conta de quem embrulhou por
-- último. home é o arquivo da classe: função que nasceu lá é a original.
local KEEP = { "old", "orig", "prev", "base", "super", "onupdate" }

local function is_original(name, fn, mod, home)
    local src = debug.getinfo(fn, "S").source
    local from = P.mod_from_source(src)
    if from ~= mod and (from ~= "game" or src == home) then
        return true
    end
    name = tostring(name):lower()
    for _, k in ipairs(KEEP) do
        if name:find(k, 1, true) then
            return true
        end
    end
    return false
end

function follow(s, fn, mod, kind, name, home)
    if mod == "game" or s.followed[fn] or type(debug.setupvalue) ~= "function" then
        return
    end
    s.followed[fn] = true
    for i = 1, 60 do
        local up, v = debug.getupvalue(fn, i)
        if up == nil then
            return
        end
        if type(v) == "function" and s.wrappers[v] == nil and is_original(up, v, mod, home) then
            local w = timed(s, v, kind, name, home)
            debug.setupvalue(fn, i, w)
            s.undo[#s.undo + 1] = function()
                local _, now = debug.getupvalue(fn, i)
                if now == w then
                    debug.setupvalue(fn, i, v)
                end
            end
        end
    end
end

local function timed_task(s, fn)
    return s.wrappers[fn] ~= nil and fn or timed(s, fn, "task")
end

-- arquivo onde a classe do objeto foi escrita
local function home_of(obj)
    local cls = getmetatable(obj)
    local ctor = type(cls) == "table" and rawget(cls, "_ctor") or nil
    return type(ctor) == "function" and debug.getinfo(ctor, "S").source or nil
end

-- OnUpdate pode estar na classe (caso comum) ou no próprio objeto (mods)
local function wrap_method(s, obj, method, kind, name)
    local own = rawget(obj, method)
    if type(own) == "function" then
        if s.wrappers[own] == nil then
            patch(s, obj, method, timed(s, own, kind, name, home_of(obj), kind == "component"))
        end
        return
    end
    local cls = getmetatable(obj)
    if type(cls) ~= "table" or s.seen[cls] == method then
        return
    end
    local fn = rawget(cls, method)
    if type(fn) == "function" and s.wrappers[fn] == nil then
        patch(s, cls, method, timed(s, fn, kind, name, home_of(obj), kind == "component"))
    end
    s.seen[cls] = method
end

local function wrap_periodics(s, sch)
    if type(sch) ~= "table" or type(sch.attime) ~= "table" then
        return
    end
    for _, list in pairs(sch.attime) do
        for task in pairs(list) do
            if type(task) == "table" and type(task.fn) == "function" and s.wrappers[task.fn] == nil then
                local orig = task.fn
                task.fn = timed_task(s, orig)
                s.tasks[task] = orig
            end
        end
    end
    local old = sch.ExecutePeriodic
    if type(old) == "function" then
        patch(s, sch, "ExecutePeriodic", function(self, ...)
            local task = old(self, ...)
            if active == s and type(task) == "table" and type(task.fn) == "function" and s.wrappers[task.fn] == nil then
                local orig = task.fn
                task.fn = timed_task(s, orig)
                s.tasks[task] = orig
            end
            return task
        end)
    end
end

local function wrap_ents(s, list, field, method)
    if type(list) ~= "table" then
        return
    end
    for _, inst in pairs(list) do
        local cmps = type(inst) == "table" and rawget(inst, field) or nil
        if type(cmps) == "table" then
            for cmp, name in pairs(cmps) do
                if type(cmp) == "table" then
                    wrap_method(s, cmp, method, "component", type(name) == "string" and name or nil)
                end
            end
        end
    end
end

-- id de cada fase: não muda com o idioma, para medições antigas serem comparáveis
local PHASE = {
    ["scheduler"] = "tasks", ["scheduler:OnTick"] = "tasks", ["scheduler:Run"] = "tasks",
    ["staticScheduler"] = "ui_tasks", ["staticScheduler:OnTick"] = "ui_tasks", ["staticScheduler:Run"] = "ui_tasks",
    ["updating components"] = "components", ["updating wall components"] = "components", ["static components"] = "components",
    ["static updating components"] = "components",
    ["LuaSG"] = "states", ["LuaEventSG"] = "states", ["LuaBrain"] = "brains",
    ["fe"] = "ui", ["update widgets"] = "ui", ["input"] = "input", ["camera"] = "camera",
    ["mixer"] = "camera", ["shade"] = "shade", ["RPC queue"] = "net",
}
P.PHASE_LABEL = {
    tasks = tr("Tarefas agendadas"), ui_tasks = tr("Tarefas da interface"), components = tr("Componentes"),
    states = tr("Estados e animações"), brains = tr("Comportamento das criaturas"), ui = tr("Interface"),
    input = tr("Teclado e mouse"), camera = tr("Câmera e som"), shade = tr("Sombras"), net = tr("Rede (Lua)"), other = tr("Outros (Lua)"),
}

function P.phase_of(name)
    return PHASE[name] or "other"
end

-- marcas de fase do jogo: pilha com tempo próprio (desconta as fases de dentro)
local function hook_phases(s)
    local sim = G.get("TheSim")
    local mt = sim ~= nil and getmetatable(sim) or nil
    local index = type(mt) == "table" and rawget(mt, "__index") or nil
    if type(index) ~= "table" then
        return false
    end
    local push, pop = index.ProfilerPush, index.ProfilerPop
    if type(push) ~= "function" or type(pop) ~= "function" then
        return false
    end
    local stack, n = {}, 0
    patch(s, index, "ProfilerPush", function(self, name, ...)
        if active == s then
            local t = s.clock()
            if name == "RPC queue" and n == 0 then
                -- primeira etapa de cada quadro: a distância até a anterior é
                -- o tempo total do quadro, motor incluído
                if s.frame_t ~= nil then
                    s.frame_total = s.frame_total + (t - s.frame_t)
                    s.frame_n = s.frame_n + 1
                end
                s.frame_t = t
                s.child = 0 -- um erro no meio de uma função deixaria a conta torta
            end
            n = n + 1
            local f = stack[n]
            if f == nil then
                f = {}
                stack[n] = f
            end
            f.name, f.t0, f.child = name, t, 0
        end
        return push(self, name, ...)
    end)
    patch(s, index, "ProfilerPop", function(self, ...)
        if active == s and n > 0 then
            local f = stack[n]
            n = n - 1
            local dt = s.clock() - f.t0
            local label = P.phase_of(f.name)
            s.phases[label] = (s.phases[label] or 0) + math.max(0, dt - f.child)
            if n > 0 then
                stack[n].child = stack[n].child + dt
            end
        end
        return pop(self, ...)
    end)
    return true
end

------------------------------------------------------------------
-- amostragem da pilha (opcional: tempo PRÓPRIO por mod)
------------------------------------------------------------------

local function hook_samples(s)
    if type(debug) ~= "table" or type(debug.sethook) ~= "function" then
        return
    end
    if debug.gethook() ~= nil then
        return -- outra ferramenta já está usando o gancho
    end
    s.samples, s.samples_n, s.sample_file = {}, 0, {}
    debug.sethook(function()
        local info = debug.getinfo(2, "S")
        if info == nil then
            return
        end
        local mod = P.mod_from_source(info.source)
        s.samples[mod] = (s.samples[mod] or 0) + 1
        s.samples_n = s.samples_n + 1
        if mod ~= "game" then
            local key = mod .. "|" .. P.file_from_source(info.source)
            s.sample_file[key] = (s.sample_file[key] or 0) + 1
        end
    end, "", 100000)
    s.undo[#s.undo + 1] = function() debug.sethook() end
end

------------------------------------------------------------------
-- API
------------------------------------------------------------------

function P.running()
    return active ~= nil
end

function P.start(opts)
    if active ~= nil then
        return false, tr("já há uma medição")
    end
    opts = opts or {}
    local s = {
        clock = opts.clock or G.clock(),
        undo = {}, stats = {}, cats = {}, phases = {}, tasks = {},
        wrappers = setmetatable({}, { __mode = "k" }),
        cat_of = setmetatable({}, { __mode = "k" }),
        seen = {}, followed = {}, child = 0, frame_total = 0, frame_n = 0,
    }
    s.t0 = s.clock()
    active = s
    local ok, err = pcall(function()
        s.has_phases = hook_phases(s)
        wrap_periodics(s, G.get("scheduler"))
        wrap_periodics(s, G.get("staticScheduler"))
        for _, name in ipairs({ "UpdatingEnts", "NewUpdatingEnts" }) do
            wrap_ents(s, G.get(name), "updatecomponents", "OnUpdate")
        end
        for _, name in ipairs({ "WallUpdatingEnts", "NewWallUpdatingEnts" }) do
            wrap_ents(s, G.get(name), "wallupdatecomponents", "OnWallUpdate")
        end
        local ES = G.get("EntityScript")
        if type(ES) == "table" and type(ES.StartUpdatingComponent) == "function" then
            local old = ES.StartUpdatingComponent
            patch(s, ES, "StartUpdatingComponent", function(self, cmp, ...)
                if active == s and type(cmp) == "table" then
                    pcall(wrap_method, s, cmp, "OnUpdate", "component")
                end
                return old(self, cmp, ...)
            end)
        end
        local fe = G.get("TheFrontEnd")
        if type(fe) == "table" then
            for w in pairs(type(fe.updating_widgets) == "table" and fe.updating_widgets or {}) do
                wrap_method(s, w, "OnUpdate", "ui", type(w.name) == "string" and w.name or nil)
            end
            local old = fe.StartUpdatingWidget
            if type(old) == "function" then
                patch(s, fe, "StartUpdatingWidget", function(self, w, ...)
                    if active == s and type(w) == "table" then
                        pcall(wrap_method, s, w, "OnUpdate", "ui", type(w.name) == "string" and w.name or nil)
                    end
                    return old(self, w, ...)
                end)
            end
        end
        if opts.deep then
            hook_samples(s)
        end
    end)
    if not ok then
        P.stop()
        return false, err
    end
    return true
end

-- desfaz tudo e devolve os números crus; nil se não havia medição
function P.stop()
    local s = active
    if s == nil then
        return nil
    end
    local elapsed = s.clock() - s.t0
    active = nil
    for i = #s.undo, 1, -1 do
        pcall(s.undo[i])
    end
    for task, orig in pairs(s.tasks) do
        if s.wrappers[task.fn] == orig then
            task.fn = orig
        end
    end
    return {
        elapsed = elapsed, stats = s.stats, cats = s.cats, phases = s.has_phases and s.phases or nil,
        frame_total = s.frame_total, frame_n = s.frame_n,
        samples = s.samples, samples_n = s.samples_n, sample_file = s.sample_file,
    }
end

------------------------------------------------------------------
-- números crus → linhas do relatório
------------------------------------------------------------------

local function sorted_rows(map, make)
    local rows = {}
    for k, v in pairs(map) do
        rows[#rows + 1] = make(k, v)
    end
    table.sort(rows, function(a, b)
        if a.ms_per_s ~= b.ms_per_s then
            return a.ms_per_s > b.ms_per_s
        end
        return tostring(a.id) < tostring(b.id)
    end)
    return rows
end

-- skip: { [mod] = true } mods que não podem aparecer em arquivo lido por IA
function P.report(raw, skip)
    skip = skip or {}
    local secs = math.max(raw.elapsed, 0.2)
    local total = raw.frame_total > 0 and raw.frame_total or raw.elapsed
    local function pct(t)
        return total > 0 and math.min(100, t / total * 100) or 0
    end

    local by_mod = {}
    for _, b in pairs(raw.stats) do
        if b.n > 0 then
            local id = skip[b.mod] and "(oculto)" or b.mod
            local m = by_mod[id]
            if m == nil then
                m = { t = 0, n = 0, max = 0, spikes = 0, worst_t = -1, worst = "?" }
                by_mod[id] = m
            end
            m.t, m.n, m.spikes = m.t + b.t, m.n + b.n, m.spikes + b.spikes
            m.max = math.max(m.max, b.max)
            if b.t > m.worst_t then
                m.worst_t, m.worst = b.t, skip[b.mod] and "?" or b.file
            end
        end
    end
    local mods = sorted_rows(by_mod, function(id, m)
        return {
            id = id, mod = id, ms_per_s = m.t / secs * 1000, pct = pct(m.t), calls = m.n,
            max_ms = m.max * 1000, spikes = m.spikes, worst = m.worst,
        }
    end)

    local cats = sorted_rows(raw.cats, function(id, t)
        return { id = id, label = P.CATEGORY_LABEL[id] or id, ms_per_s = t / secs * 1000, pct = pct(t) }
    end)

    local budget = nil
    if raw.phases ~= nil and raw.frame_total > 0 then
        local lua_t = 0
        for _, t in pairs(raw.phases) do
            lua_t = lua_t + t
        end
        local rows = sorted_rows(raw.phases, function(id, t)
            return { id = id, label = P.PHASE_LABEL[id], ms_per_s = t / secs * 1000, pct = pct(t) }
        end)
        budget = {
            frame_ms = raw.frame_total / math.max(1, raw.frame_n) * 1000,
            lua_pct = pct(lua_t),
            engine_pct = math.max(0, 100 - pct(lua_t)),
            phases = rows,
        }
    end

    local lua_profile = nil
    if raw.samples ~= nil and raw.samples_n > 0 then
        lua_profile = {}
        for mod, n in pairs(raw.samples) do
            local best, best_n = nil, 0
            for key, c in pairs(raw.sample_file) do
                local m, f = key:match("^(.-)|(.*)$")
                if m == mod and c > best_n then
                    best, best_n = f, c
                end
            end
            local hidden = skip[mod]
            lua_profile[#lua_profile + 1] = { mod = hidden and "(oculto)" or mod, self_pct = n / raw.samples_n * 100, incl_pct = 0, file = not hidden and best or nil }
        end
        table.sort(lua_profile, function(a, b) return a.self_pct > b.self_pct end)
    end
    return { mods_cpu = mods, categories = cats, budget = budget, lua_profile = lua_profile }
end

return P
