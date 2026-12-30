-- Página Desempenho: medir, ver para onde vai cada quadro e pedir solução.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Perf = require("ww_perf")
local ww_game = require("ww_game")
local DrawTest = require("ww_drawtest")
local Widget = require("widgets/widget")

local LEVEL = { ok = tr("Normal"), warn = tr("Atenção"), bad = tr("Anormal") }

-- linhas "nome … valor" com barra embaixo
local function bars(parent, x, y, w, n)
    local rows = {}
    for i = 1, n do
        local ry = y - (i - 1) * 36
        local r = parent:AddChild(Widget("bar_row"))
        r.label = K.text(r, "", x, ry, { w = w - 150, h = 22, size = 19, max = 60 })
        r.value = K.text(r, "", x + w - 150, ry, { w = 150, h = 22, size = 18, align = "right", color = K.C.dim })
        r.bar = K.bar(r, x, ry - 23, w, 8)
        rows[i] = r
    end
    function rows.Set(_, items)
        for i = 1, n do
            local it, r = items[i], rows[i]
            if it == nil then
                r:Hide()
            else
                r:Show()
                K.set(r.label, it.label)
                K.set(r.value, it.value)
                r.bar:Set(it.pct, it.color)
            end
        end
    end
    return rows
end

return function(app, root, screen)
    local page = {}
    local L, T = K.LEFT, K.TOP
    local C2, W2 = L + 450, 420

    local measure = K.button(root, tr("Medir"), L, T, 180, 44, function() page:Measure() end)
    local draw = K.button(root, tr("Teste de desenho"), L + 188, T, 190, 44, function() page:DrawTest() end)
    local live = K.text(root, "", L + 392, T, { w = K.W - 392, h = 44, size = 20, wrap = true })
    local progress = K.bar(root, L, T - 52, K.W, 6, K.C.focus)

    local hist = K.text(root, "", L, T - 66, { w = 10, h = 10 })
    hist:Hide()
    local report = root:AddChild(Widget("report"))
    local empty = K.text(root, "", L + 60, T - 130, { w = K.W - 120, h = 220, size = 22, wrap = true, align = "center", valign = "top", color = K.C.dim })

    local head = K.text(report, "", L, T - 66, { font = HEADERFONT, w = 600, h = 32, size = 24, color = K.C.gold, max = 90 })
    local sub = K.text(report, "", L, T - 98, { w = K.W, h = 24, size = 19, color = K.C.dim, max = 160 })

    K.heading(report, tr("Para onde vai cada quadro"), L, T - 130, 420)
    local budget = bars(report, L, T - 162, 420, 5)
    local cats_head = K.heading(report, tr("Por tipo de objeto"), L, T - 348, 420)
    local cats = bars(report, L, T - 380, 420, 4)

    K.heading(report, tr("Mods que mais pesam"), C2, T - 130, W2)
    local mods = bars(report, C2, T - 162, W2, 5)
    K.heading(report, tr("Conclusão"), C2, T - 348, 200)
    local findings = K.scroll_text(report, C2, T - 380, W2 + 4, 104, { size = 19 })
    local ask = K.button(report, tr("Pedir solução"), C2, T - 490, 150, 38, function() page:Ask() end)
    if app.steam then
        ask:Hide()
    end
    local compare = K.button(report, tr("Comparar"), C2 + 158, T - 490, 120, 38, function() page:Compare() end)
    K.button(report, tr("Anteriores"), C2 + 286, T - 490, 134, 38, function() page:History() end)

    function page:Measure()
        if ww_game.perf_recording() then
            app:stop_measure()
            self:Refresh()
        else
            DrawTest.stop(tr("começou uma medição"))
            app:start_measure()
            if app:context() == "world" then
                -- medir com a tela cheia aberta mediria a própria tela
                app:toast(tr("Medindo. Jogue normalmente; o resultado abre no fim."), "info")
                screen:Close()
            else
                self:Refresh()
            end
        end
    end

    function page:DrawTest()
        if DrawTest.running() then
            DrawTest.stop()
            return
        end
        if app:context() ~= "world" then
            app:toast(tr("O teste de desenho precisa de um mundo aberto."), "warn")
            return
        end
        K.confirm(tr("Teste de desenho"), tr("Por alguns segundos, estruturas, itens, plantas e efeitos somem e voltam só na sua tela, para medir quanto cada tipo pesa. Faça num lugar seguro; se você levar dano, o teste para."),
            tr("Começar"), function()
                screen:Close()
                app:start_drawtest()
            end)
    end

    function page:Ask()
        local rep = app.last_report
        if rep ~= nil then
            app:ask_perf(rep)
        end
    end

    function page:Compare()
        local rep, prev = app.last_report, app:previous_report(app.last_report)
        if prev == nil then
            app:toast(tr("Ainda não há medição anterior para comparar."), "warn")
            return
        end
        K.popup(tr("Antes e agora"), table.concat(Perf.diff(prev, rep), "\n"), nil, "bigger")
    end

    function page:History()
        local items = {}
        local d
        for _, h in ipairs(app:perf_history()) do
            items[#items + 1] = {
                label = ("%s  |  %s fps  |  %s"):format(U.ago(h.ts), U.fmt_num(h.fps), LEVEL[h.level] or "?"),
                on = app.last_report ~= nil and app.last_report.id == h.id,
                fn = function()
                    d:Close()
                    local rep = app:load_report(h.id)
                    if rep ~= nil then
                        app.last_report = rep
                        self:Refresh()
                    end
                end,
            }
        end
        d = K.checklist(tr("Medições anteriores"), items)
    end

    local function pct(v)
        return U.fmt_num(v, v < 10 and 1 or 0) .. "%"
    end

    function page:Refresh()
        local recording = ww_game.perf_recording()
        measure:SetText(recording and tr("Parar") or tr("Medir {1} s", app.settings:get("measure_seconds")))
        draw:SetText(DrawTest.running() and tr("Parar teste") or tr("Teste de desenho"))
        local rep = app.last_report
        if rep == nil then
            report:Hide()
            empty:Show()
            K.set(empty, tr("Meça enquanto joga normalmente. No fim, o Weaver mostra quanto de cada quadro vai para o motor do jogo, para o código do jogo e para cada mod, e diz se está normal."))
            return
        end
        report:Show()
        empty:Hide()
        local fr = rep.frame or {}
        local level = Perf.worst_level(rep.findings)
        K.set(head, tr("{1} fps em média, {2} nos piores momentos: {3}", U.fmt_num(fr.fps_avg), U.fmt_num(fr.fps_1pct_low), U.lower(LEVEL[level])))
        head:SetColour(unpack(K.LEVEL_COLOR[level] or K.C.gold))
        local w = rep.world or {}
        local bits = { U.ago(rep.ts), tr("{1} s medidos", U.fmt_num(rep.duration_s)), tr("engasgos: {1}", fr.hitches) }
        if rep.entities ~= nil then
            bits[#bits + 1] = tr("objetos ativos: {1}", U.fmt_num(rep.entities.awake))
        end
        if w.day ~= nil then
            bits[#bits + 1] = tr("dia {1}", w.day)
        end
        if rep.server ~= nil and rep.server.label ~= nil then
            bits[#bits + 1] = tr("servidor: {1}", rep.server.label)
        end
        if rep.server ~= nil and rep.server.ping ~= nil then
            bits[#bits + 1] = "ping " .. U.fmt_num(rep.server.ping) .. " ms"
        end
        K.set(sub, table.concat(bits, "  |  "))

        local rows = {}
        if rep.budget ~= nil then
            rows[1] = { label = tr("Motor: desenho, animação, física, rede"), value = pct(rep.budget.engine_pct), pct = rep.budget.engine_pct, color = K.C.info }
            for _, p in ipairs(rep.budget.phases or {}) do
                rows[#rows + 1] = { label = p.label, value = pct(p.pct), pct = p.pct }
            end
        end
        budget:Set(rows)

        rows = {}
        local drawn = {}
        for _, d in ipairs(rep.draw ~= nil and rep.draw.rows or {}) do
            drawn[d.id] = d
        end
        for _, c in ipairs(rep.categories or {}) do
            if c.id ~= "ui" then
                local d = drawn[c.id]
                rows[#rows + 1] = { label = c.label, value = tr("código {1}", pct(c.pct)) .. (d ~= nil and ", " .. tr("tela {1}", pct(d.pct)) or ""), pct = c.pct + (d ~= nil and d.pct or 0), color = K.C.title }
                drawn[c.id] = nil
            end
        end
        for _, d in pairs(drawn) do
            rows[#rows + 1] = { label = d.label, value = tr("tela {1}", pct(d.pct)), pct = d.pct, color = K.C.title }
        end
        table.sort(rows, function(a, b) return a.pct > b.pct end)
        cats:Set(rows)
        if #rows > 0 then cats_head:Show() else cats_head:Hide() end

        rows = {}
        local top = 0
        for _, m in ipairs(rep.mods_cpu or {}) do
            if m.mod ~= "game" then
                top = math.max(top, m.pct or 0)
                local bad = m.ms_per_s >= Perf.REF.mod_ms_bad
                rows[#rows + 1] = {
                    label = m.title or m.mod, value = U.fmt_num(m.ms_per_s, 1) .. " ms/s" .. (m.spikes > 0 and ", " .. tr("picos: {1}", m.spikes) or ""),
                    raw = m.ms_per_s, color = bad and K.C.bad or m.ms_per_s >= Perf.REF.mod_ms_warn and K.C.warn or K.C.ok,
                }
            end
        end
        -- barras relativas ao limite do anormal: meia barra já é atenção
        for _, r in ipairs(rows) do
            r.pct = r.raw / (Perf.REF.mod_ms_bad * 1.25) * 100
        end
        mods:Set(rows)
        if #rows == 0 then
            mods:Set({ { label = tr("Nenhum mod gastou tempo que apareça"), value = "", pct = 0 } })
        end

        local L3 = {}
        for _, f in ipairs(rep.findings or {}) do
            L3[#L3 + 1] = LEVEL[f.level] and (LEVEL[f.level] .. ": " .. f.text) or f.text
        end
        if rep.draw ~= nil and rep.draw.capped then
            L3[#L3 + 1] = tr("O fps estava preso no limite do monitor durante o teste de desenho; os números de tela podem estar abaixo do real.")
        end
        findings:Set(table.concat(L3, "\n"))
        K.enable(ask, rep.id ~= nil)
        K.enable(compare, app:previous_report(rep) ~= nil)
    end

    function page:Frame()
        local info = ww_game.perf_info()
        if info ~= nil then
            progress:Show()
            progress:Set(info.elapsed / info.duration * 100)
        elseif DrawTest.running() then
            progress:Show()
            progress:Set(DrawTest.progress() * 100)
        else
            progress:Hide()
        end
    end

    function page:Tick()
        local info = ww_game.perf_info()
        if info ~= nil then
            local lv = ww_game.perf_live()
            K.set(live, tr("Medindo, faltam {1} s", math.ceil(info.left)) .. (lv ~= nil and ": " .. U.fmt_num(lv.fps_avg) .. " fps" or ""))
            self.was = true
        else
            K.set(live, app:context() == "world" and "" or tr("No menu, a medição mostra só o peso do menu. Para saber do jogo, meça dentro de um mundo."))
            if self.was then
                self.was = false
                self:Refresh()
            end
        end
    end

    page:Refresh()
    page:Frame()
    page:Tick()
    return page
end
