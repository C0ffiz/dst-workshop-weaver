-- Página Assistentes: pedidos para as IAs, quadro de tarefas e mensagens.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Store = require("ww_store")

local KINDS = {
    { text = tr("Criar um mod"), data = "mod" }, { text = tr("Mudar um mod"), data = "change" },
    { text = tr("Desempenho"), data = "perf" }, { text = tr("Erro ou queda"), data = "crash" }, { text = tr("Outro"), data = "other" },
}
local STATUS = {
    planned = { tr("Planejada"), "link" }, in_progress = { tr("Em andamento"), "info" }, blocked = { tr("Parada"), "warn" },
    done = { tr("Concluída"), "ok" }, cancelled = { tr("Cancelada"), "off" },
}

return function(app, root)
    local page = { kind = "mod" }
    local L, T = K.LEFT, K.TOP

    local state = K.text(root, "", L, T, { w = K.W, h = 28, size = 21, max = 140 })

    K.heading(root, tr("Novo pedido"), L, T - 36, 200)
    K.spinner(root, KINDS, page.kind, L + 640, T - 34, 230, 36, function(v) page.kind = v end)
    local field
    local function send()
        local text = field:Get()
        if text ~= "" then
            app:task(U.truncate(text, 90), text, page.kind)
            field:Put("")
        end
    end
    field = K.field(root, tr("Ex.: mostrar a temperatura da pedra térmica no inventário"), L, T - 76, 740, 40, { limit = 250, on_enter = send })
    K.button(root, tr("Enviar"), L + 750, T - 76, 120, 40, send)

    local W1, X2 = 430, L + 450
    K.heading(root, tr("Tarefas"), L, T - 126, 200)
    local counts = K.text(root, "", L + 140, T - 130, { w = 290, h = 24, size = 18, align = "right", color = K.C.dim })
    local tasks = K.list(root, {
        x = L, y = T - 158, w = W1, row_h = 60, rows = 6,
        empty = tr("Nenhuma tarefa ainda. Os pedidos que você enviar aparecem aqui, e as IAs marcam o andamento."),
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(t) page:ShowTask(t) end)
            row.title = K.text(row, "", 16, -7, { w = w - 40, h = 26, size = 21, color = K.C.gold, max = 60 })
            row.status = K.text(row, "", 16, -32, { w = w - 40, h = 22, size = 18, max = 60 })
        end,
        apply = function(row, t)
            K.set(row.title, U.one_line(t.title or "", 90))
            local s = STATUS[t.status] or { tostring(t.status), "dim" }
            K.set(row.status, s[1] .. (t.owner ~= nil and "  |  " .. tostring(t.owner) or "") .. "  |  " .. U.ago(t.updated or 0))
            row.status:SetColour(unpack(K.C[s[2]]))
        end,
    })

    K.heading(root, tr("Mensagens"), X2, T - 126, 200)
    local messages = K.scroll_text(root, X2, T - 162, K.W - 450, 356, { size = 20 })

    function page:ShowTask(t)
        local parts = { U.one_line(t.detail or "", 700) }
        if t.summary ~= nil and t.summary ~= "" then
            parts[#parts + 1] = tr("Resultado: {1}", U.one_line(t.summary, 500))
        end
        K.popup((t.id or "") .. "  " .. U.truncate(U.one_line(t.title or "", 60), 40), table.concat(parts, "\n\n"), nil, "big")
    end

    function page:Refresh()
        local alive, age = app:check_companion()
        if alive then
            K.set(state, tr("Companheiro ligado. As IAs conectadas recebem os pedidos na hora."))
            state:SetColour(unpack(K.C.ok))
        elseif age ~= nil and age > 0 then
            K.set(state, tr("Companheiro parado. Os pedidos ficam guardados e são lidos quando ele ou uma IA abrir a pasta do mod."))
            state:SetColour(unpack(K.C.warn))
        else
            K.set(state, tr("Para usar IAs, abra {1} na pasta do mod. Sem isso, os pedidos ficam guardados.", "install-uninstall.bat"))
            state:SetColour(unpack(K.C.warn))
        end
        local board = app.store:read_board()
        local c = Store.task_counts(board)
        K.set(counts, tr("A fazer: {1}   Em andamento: {2}   Prontas: {3}", c.planned + c.blocked, c.in_progress, c.done))
        local list = Store.tasks_array(board)
        for _, p in ipairs(app.sent) do
            if not page.known(list, p.title) then
                table.insert(list, 1, { title = p.title, status = "planned", owner = tr("aguardando o companheiro"), updated = p.ts, detail = p.body })
            end
        end
        tasks:Set(list, true)

        local inbox = app.bridge:read_inbox()
        local L2 = {}
        local items = inbox ~= nil and inbox.items or {}
        for i = #items, math.max(1, #items - 29), -1 do
            local it = items[i]
            L2[#L2 + 1] = ("%s, %s\n%s"):format(tostring(it.agent or "?"), U.ago(it.ts or 0), tostring(it.text or ""))
        end
        messages:Set(#L2 > 0 and table.concat(L2, "\n\n") or tr("Nenhuma mensagem ainda."))
        app:take_inbox(inbox)
    end

    function page.known(list, title)
        for _, t in ipairs(list) do
            if t.title == title then
                return true
            end
        end
        return false
    end

    function page:Tick()
        self.n = (self.n or 0) + 1
        if self.n % 3 == 0 then
            self:Refresh()
        end
    end

    page:Refresh()
    return page
end
