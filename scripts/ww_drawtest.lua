-- ww_drawtest: quanto pesa DESENHAR cada tipo de objeto.
--
-- O motor não conta quanto gasta com cada coisa na tela. O jeito honesto de
-- descobrir é tirar um tipo da tela por um instante e comparar o tempo de
-- quadro: com, sem, com, sem. Só esconde no seu computador; nada muda no mundo.
--
-- Não esconde criaturas nem jogadores (você ficaria cego para o perigo) e para
-- sozinho se você levar dano, sair do mundo ou apertar de novo.
-- Com o fps preso no limite do monitor a diferença some; o resultado avisa.

local tr = require("ww_lang").tr
local G = require("ww_g")
local U = require("ww_util")
local Profiler = require("ww_profiler")

local D = {}
D.STEP = 1.2      -- segundos por trecho
D.SETTLE = 0.25   -- começo de cada trecho, que não conta
D.ROUNDS = 2
D.KINDS = { "structure", "item", "plant", "fx" }

local run = nil

local function visible_ents()
    local groups, counts = {}, {}
    for _, k in ipairs(D.KINDS) do
        groups[k], counts[k] = {}, 0
    end
    local player = G.get("ThePlayer")
    for _, inst in pairs(G.get("Ents") or {}) do
        if type(inst) == "table" and inst ~= player and inst.entity ~= nil and inst.AnimState ~= nil
            and inst.widget == nil and inst.IsAsleep ~= nil and not inst:IsAsleep() and inst.entity:IsVisible() then
            local ok, k = pcall(Profiler.classify, inst)
            if ok and groups[k] ~= nil then
                counts[k] = counts[k] + 1
                groups[k][counts[k]] = inst
            end
        end
    end
    return groups, counts
end

local function hide(list, hidden)
    for _, inst in ipairs(list) do
        if inst:IsValid() and inst.entity:IsVisible() then
            inst.entity:Hide(false)
            hidden[#hidden + 1] = inst
        end
    end
end

local function show(hidden)
    for i = #hidden, 1, -1 do
        local inst = hidden[i]
        if inst:IsValid() then
            inst.entity:Show(false)
        end
        hidden[i] = nil
    end
end

function D.running()
    return run ~= nil
end

local function health()
    local p = G.get("ThePlayer")
    local h = p ~= nil and p.replica ~= nil and p.replica.health or nil
    local ok, v = pcall(function() return h:GetCurrent() end)
    return ok and v or nil
end

-- cb(resultado) no fim; resultado = { rows, base_ms, capped } ou { error }
function D.start(cb)
    if run ~= nil then
        return false, tr("já está rodando")
    end
    if not G.in_world() then
        return false, tr("entre num mundo primeiro")
    end
    local groups, counts = visible_ents()
    local plan = {}
    for _ = 1, D.ROUNDS do
        for _, k in ipairs(D.KINDS) do
            if counts[k] > 0 then
                plan[#plan + 1] = { kind = "base" }
                plan[#plan + 1] = { kind = k }
            end
        end
    end
    plan[#plan + 1] = { kind = "base" }
    run = { cb = cb, groups = groups, counts = counts, plan = plan, i = 0, t = 0, hidden = {}, sum = {}, n = {}, hp = health() }
    run.total = #plan * D.STEP
    D.next_step()
    return true
end

function D.next_step()
    show(run.hidden)
    run.i = run.i + 1
    run.t = 0
    local step = run.plan[run.i]
    if step == nil then
        return D.finish()
    end
    if step.kind ~= "base" then
        hide(run.groups[step.kind], run.hidden)
    end
end

function D.stop(reason)
    if run == nil then
        return
    end
    local r = run
    show(r.hidden)
    run = nil
    if r.cb ~= nil then
        r.cb({ error = reason or "interrompido" })
    end
end

function D.finish()
    local r = run
    run = nil
    local base = (r.sum.base or 0) / math.max(1, r.n.base or 0)
    local rows = {}
    for _, k in ipairs(D.KINDS) do
        if (r.n[k] or 0) > 0 then
            local ms = r.sum[k] / r.n[k]
            local saved = math.max(0, base - ms)
            rows[#rows + 1] = {
                id = k, label = Profiler.CATEGORY_LABEL[k], count = r.counts[k],
                ms = saved * 1000, pct = base > 0 and saved / base * 100 or 0,
            }
        end
    end
    table.sort(rows, function(a, b) return a.ms > b.ms end)
    local fps = base > 0 and 1 / base or 0
    -- 60 fps cravados = o jogo está esperando o monitor, não trabalhando
    local capped = math.abs(fps - 60) < 1.5 or math.abs(fps - 30) < 0.7
    r.cb({ rows = U.mark_array(rows), base_ms = base * 1000, capped = capped })
end

function D.frame(dt)
    if run == nil then
        return
    end
    if not G.in_world() then
        return D.stop(tr("você saiu do mundo"))
    end
    local hp = health()
    if hp ~= nil and run.hp ~= nil and hp < run.hp then
        return D.stop(tr("você levou dano"))
    end
    run.hp = hp
    run.t = run.t + dt
    if run.t > D.SETTLE then
        local k = run.plan[run.i].kind
        run.sum[k] = (run.sum[k] or 0) + dt
        run.n[k] = (run.n[k] or 0) + 1
    end
    if run.t >= D.STEP then
        D.next_step()
    end
end

function D.progress()
    if run == nil then
        return nil
    end
    return math.min(1, ((run.i - 1) * D.STEP + run.t) / run.total)
end

return D
