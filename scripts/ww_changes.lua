-- ww_changes: a janela Mudanças de uma versão. Mostra o que você mudou, o que o
-- autor mudou na atualização e os pontos guardados, com volta a qualquer um.
-- Quem compara os arquivos é o companheiro; aqui se pede (branch.view) e se lê a
-- resposta em shared/branch-view.json.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")

local VIEW = "shared/branch-view.json"
local W = 860
local X = -W / 2 + 30

-- a primeira letra de cada linha diz o que ela é
local STYLE = {
    ["#"] = { K.C.gold, 0 }, ["@"] = { K.C.info, 12 }, ["+"] = { K.C.ok, 12 },
    ["-"] = { K.C.bad, 12 }, [" "] = { K.C.dim, 12 }, ["!"] = { K.C.warn, 0 },
}

-- b: item da página Versões suas
return function(app, screen, b)
    local d, lines, points, status
    local req = ("%d-%d"):format(os.time(), math.random(1, 1e6))
    local view = b.state ~= "clean" and "theirs" or "mine"
    local data, waited = nil, 0

    local function show()
        lines:Hide()
        points:Hide()
        K.set(status, "")
        if data == nil then
            K.set(status, waited > 15 and tr("O companheiro não respondeu. Veja se ele está aberto.") or tr("Comparando os arquivos…"))
        elseif data.error ~= nil then
            K.set(status, tostring(data.error))
        elseif view == "log" then
            points:Show()
            points:Set(data.log)
        else
            lines:Show()
            lines:Set(data[view])
            if #data[view] == 0 then
                K.set(status, view == "mine" and tr("Você ainda não mudou nada nesta versão.") or tr("Não há atualização do autor esperando."))
            end
        end
    end

    d = K.dialog(W, 480, b.title .. ": " .. b.branch, function(body)
        K.spinner(body, {
            { text = tr("O que você mudou"), data = "mine" }, { text = tr("O que o autor mudou"), data = "theirs" }, { text = tr("Pontos guardados"), data = "log" },
        }, view, X, 196, 300, 36, function(v) view = v show() end)
        status = K.text(body, "", X, 130, { w = W - 60, h = 60, size = 22, wrap = true, align = "center", color = K.C.dim })
        lines = K.list(body, {
            x = X, y = 152, w = W - 80, row_h = 23, rows = 16,
            ctor = function(row, w, h)
                row.back = K.box(row, 0, 0, w, h, { 1, 1, 1, 0.03 })
                row.str = K.text(row, "", 8, 0, { w = w - 16, h = h, size = 18, max = 140 })
                row.hit = row.back
            end,
            apply = function(row, line)
                local s = STYLE[line:sub(1, 1)] or STYLE[" "]
                K.set(row.str, line:sub(1, 1) == "+" and line or line:sub(1, 1) == "-" and line or line:sub(2))
                row.str:SetColour(unpack(s[1]))
                if line:sub(1, 1) == "#" then row.back:Show() else row.back:Hide() end
            end,
        })
        points = K.list(body, {
            x = X, y = 152, w = W - 80, row_h = 46, rows = 8,
            ctor = function(row, w, h)
                K.box(row, 0, -2, w, h - 4)
                row.name = K.text(row, "", 14, -4, { w = w - 190, h = 22, size = 20, max = 90 })
                row.when = K.text(row, "", 14, -24, { w = w - 190, h = 18, size = 16, color = K.C.dim })
                row.back = K.button(row, tr("Voltar a este"), w - 160, -5, 150, 36, function()
                    local p = row.item
                    K.confirm(tr("Voltar a este ponto?"), U.truncate(p.text, 120) .. "\n\n" .. tr("O estado de agora também fica guardado, então dá para desfazer."), tr("Voltar"), function()
                        app.bridge:emit("branch.restore", { folder = b.folder, id = p.id })
                        app:toast(tr("Pedido enviado."), "info")
                        d:Close()
                    end)
                end)
                row.hit = row.back
            end,
            apply = function(row, p, i)
                K.set(row.name, p.text)
                K.set(row.when, U.ago(p.ts or 0) .. (i == 1 and "  |  " .. tr("o mais recente") or ""))
            end,
        })
        show()
    end, {
        { tr("Guardar um ponto"), function()
            K.ask(tr("Guardar um ponto"), tr("O que mudou até aqui"), "", function(text)
                app.bridge:emit("branch.commit", { folder = b.folder, message = text })
                app:toast(tr("Pedido enviado."), "info")
                d:Close()
            end, 100)
            return false
        end },
        { tr("Pedir explicação à IA"), function()
            local theirs = view == "theirs"
            app:task(theirs and tr("Explicar a atualização de {1}", b.title) or tr("Explicar minhas mudanças em {1}", b.title),
                (theirs and tr("Resuma em poucas linhas, sem jargão, o que o autor mudou e se algo briga com a minha versão.") or tr("Resuma em poucas linhas, sem jargão, o que a minha versão muda no mod."))
                    .. " " .. tr("Responda com {1}.", "ww_message_player") .. "\n" .. b.folder .. " (ww_branch_diff)", "other", b.upstream)
        end },
        { tr("Fechar") },
    })

    function d:OnUpdate(dt)
        if data ~= nil or waited > 15 then
            return
        end
        local before = math.floor(waited * 2)
        waited = waited + dt
        if math.floor(waited * 2) ~= before then
            local v = app.store:read_json(VIEW)
            if v ~= nil and v.req == req then
                data = v
                data.mine, data.theirs, data.log = data.mine or {}, data.theirs or {}, data.log or {}
            end
            if data ~= nil or waited > 15 then
                show()
            end
        end
    end

    app.bridge:emit("branch.view", { folder = b.folder, req = req })
    return d
end
