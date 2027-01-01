-- Página Diagnóstico: quedas do jogo, mods que falharam e conflitos prováveis.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Mods = require("ww_mods")
local Crash = require("ww_crash")
local Actions = require("ww_actions")
local Companion = require("ww_companion")
local ww_game = require("ww_game")
local Widget = require("widgets/widget")

return function(app, root, screen)
    local page = {}
    local L, T = K.LEFT, K.TOP
    local selected = nil

    local summary = K.text(root, "", L, T, { w = 640, h = 30, size = 21, max = 120 })
    K.button(root, tr("Analisar mods"), L + 690, T, 180, 38, function()
        if Companion.missing(app, nil, tr("A análise lê os mods e mostra quais mexem no mesmo lugar e quais fazem a mesma coisa.")) then
            return
        end
        app.bridge:emit("scan", {})
        app:toast(tr("Análise pedida. Leva alguns segundos."), "info")
    end)

    local list
    list = K.list(root, {
        x = L, y = T - 46, w = 400, row_h = 60, rows = 8,
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(item) selected = item list:Refresh() page:ShowDetail() end)
            row.title = K.text(row, "", 16, -7, { w = w - 40, h = 26, size = 21, color = K.C.gold, max = 60 })
            row.info = K.text(row, "", 16, -32, { w = w - 40, h = 22, size = 18, max = 60 })
        end,
        apply = function(row, it)
            K.set(row.title, it.title)
            K.set(row.info, it.info)
            row.info:SetColour(unpack(K.C[it.color]))
            if it == selected then row.hit:Select() else row.hit:Unselect() end
        end,
    })

    local DX, DW = L + 440, 430
    local detail = root:AddChild(Widget("detail"))
    local title = K.text(detail, "", DX, T - 46, { font = HEADERFONT, size = 25, w = DW, h = 32, color = K.C.gold, max = 60 })
    local off = K.button(detail, tr("Desligar este mod"), DX, T - 84, 190, 42, function() page:TurnOff() end)
    local ask = K.button(detail, tr("Pedir a uma IA"), DX + 200, T - 84, 190, 42, function() page:Ask() end)
    local body = K.scroll_text(detail, DX, T - 138, DW + 4, 384, { size = 19 })

    function page:Items()
        local out = {}
        for _, c in ipairs(Crash.list(app.fs, 15)) do
            local who = c.culprit ~= nil and app:title_of(c.culprit) or tr("Origem não identificada")
            out[#out + 1] = {
                kind = "crash", mod = c.culprit, title = tr("Queda: {1}", who), info = U.ago(c.ts or 0) .. "  |  " .. tostring(c.message or ""), color = "bad",
                body = (c.message or "") .. (c.file ~= nil and "\n\n" .. tr("Arquivo: {1}", c.file .. ":" .. tostring(c.line or "?")) or "")
                    .. (c.trace ~= nil and "\n\n" .. c.trace or ""),
            }
        end
        for _, f in ipairs(ww_game.failed_loads()) do
            out[#out + 1] = {
                kind = "load", mod = f.name, title = tr("Falha ao carregar: {1}", app:title_of(f.name)), info = U.one_line(f.error, 90), color = "bad", body = f.error,
            }
        end
        for _, e in ipairs(app:entries()) do
            if e.known_bad or (e.load_failed and #ww_game.failed_loads() == 0) then
                out[#out + 1] = {
                    kind = "bad", mod = e.name, title = e.title, info = tr("Desligado pelo jogo depois de um erro"), color = "warn",
                    body = tr("O jogo marcou este mod como defeituoso numa abertura anterior e o desligou. Atualize o mod ou ligue de novo na página Mods para tentar outra vez."),
                }
            end
        end
        local enabled = {}
        for _, e in ipairs(app:entries()) do
            enabled[e.name] = e.enabled
        end
        local index = app.store:read_mods_index()
        local risky = {}
        for _, c in ipairs(Mods.conflicts(index, function(name) return enabled[name] end)) do
            if Mods.RISKY[c.category] and #risky < 25 then
                risky[#risky + 1] = c
            end
        end
        for _, c in ipairs(risky) do
            local names = {}
            for _, m in ipairs(c.mods) do
                names[#names + 1] = app:title_of(m)
            end
            out[#out + 1] = {
                kind = "conflict", title = tr("Disputam: {1}", c.label), info = table.concat(names, ", "), color = "warn", mods = c.mods,
                body = tr("Estes mods ligados alteram a mesma coisa ({1}):", c.label) .. "\n\n" .. table.concat(names, "\n")
                    .. "\n\n" .. tr("Aqui um pode desfazer o que o outro fez. Se algo nessa parte do jogo se comporta mal, desligue um de cada vez."),
            }
        end
        for _, d in ipairs(index ~= nil and type(index.duplicates) == "table" and index.duplicates or {}) do
            local names = {}
            for _, m in ipairs(d.mods or {}) do
                if enabled[m] then
                    names[#names + 1] = app:title_of(m)
                end
            end
            if #names > 1 then -- um só ligado não atrapalha ninguém
                out[#out + 1] = {
                    kind = "dup", title = tr("Fazem coisa parecida: {1}", d.name), info = table.concat(names, ", "), color = "info", mods = d.mods,
                    body = tostring(d.reason or tr("Funções parecidas.")) .. "\n\n" .. table.concat(names, "\n") .. "\n\n" .. tr("Manter só um costuma deixar o jogo mais leve e evita teclas duplicadas."),
                }
            end
        end
        return out, index
    end

    function page:ShowDetail()
        if selected == nil then
            detail:Hide()
            return
        end
        detail:Show()
        K.set(title, selected.title)
        local e = selected.mod ~= nil and Mods.by_name(app:entries())[selected.mod] or nil
        K.enable(off, e ~= nil and e.enabled and e.kind == "client" and e.source ~= "weaver")
        K.enable(ask, selected.mod == nil or not app:excluded(selected.mod))
        body:Set(selected.body)
    end

    function page:TurnOff()
        local e = Mods.by_name(app:entries())[selected.mod]
        local r = Actions.set_client(e, false)
        app:toast(r.text, r.ok and "ok" or "bad")
        screen:Changed()
    end

    function page:Ask()
        local it = selected
        app:task(tr("Investigar: {1}", U.truncate(it.title, 80)), U.truncate(it.body, 3000), it.kind == "crash" and "crash" or "conflict", it.mod)
    end

    function page:Refresh()
        app:check_companion()
        local items, index = self:Items()
        if selected ~= nil then
            local old = selected
            selected = nil
            for _, it in ipairs(items) do
                if it.title == old.title and it.info == old.info then
                    selected = it
                end
            end
        end
        selected = selected or items[1]
        list:Set(items, true)
        list:Empty(tr("Nenhuma queda, falha ou conflito registrado."))
        local crashes = 0
        for _, it in ipairs(items) do
            crashes = crashes + (it.kind == "crash" and 1 or 0)
        end
        K.set(summary, (crashes == 0 and tr("Nenhuma queda registrada.") or tr("Quedas registradas: {1}.", crashes))
            .. " " .. (index == nil and tr("A análise de conflitos ainda não rodou.") or tr("Conflitos analisados {1}.", U.ago(index.updated or 0))))
        self:ShowDetail()
    end

    page:Refresh()
    return page
end
