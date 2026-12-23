-- ww_screen: a tela do Workshop Weaver (aberta pelo menu e pelo painel).
-- Abas: Mods · Tarefas · Desempenho · IA · Registros. Estilo do jogo via
-- TEMPLATES; toda ação passa por U.safe e por ww_game.
--
-- opts (de modmain): { bridge, ctx = { start_session, stop_session } }

local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Text = require("widgets/text")

local U = require("ww_util")
local Store = require("ww_store")
local Mods = require("ww_mods")
local Perf = require("ww_perf")
local ww_env = require("ww_env")
local ww_game = require("ww_game")
local UI = require("ww_ui")

local G = type(GLOBAL) == "table" and GLOBAL or _G

local WeaverScreen = Class(Screen, function(self, opts)
    Screen._ctor(self, "WeaverScreen")
    opts = opts or {}
    self.bridge = opts.bridge
    self.ctx = opts.ctx or {}
    self.store = self.bridge and self.bridge.store or nil

    self.tab = "mods"
    self.mods_filter = { kind = "all", q = "" }
    self.selected = nil
    self.show_slots = false
    self.page = 1
    self.tasks_selected = nil
    self.live_acc = 0

    local TEMPLATES = UI.templates()

    self.root = self:AddChild(TEMPLATES.ScreenRoot("root"))
    self.bg = self.root:AddChild(TEMPLATES.PlainBackground())
    self.title = self.root:AddChild(TEMPLATES.ScreenTitle("Workshop Weaver", "gerenciador de mods · IAs · desempenho"))

    self.window = self.root:AddChild(TEMPLATES.RectangleWindow(1020, 580))
    self.window:SetPosition(0, -25)

    -- abas
    local tabdefs = {
        { id = "mods", label = "Mods" },
        { id = "tasks", label = "Tarefas" },
        { id = "perf", label = "Desempenho" },
        { id = "ai", label = "IA" },
        { id = "log", label = "Registros" },
    }
    self.tab_buttons = {}
    for i, def in ipairs(tabdefs) do
        local b = UI.sbutton(self.root, def.label, function() self:SetTab(def.id) end, { 150, 44 },
            { -408 + (i - 1) * 204, 268 })
        self.tab_buttons[def.id] = b
    end

    self.back = self.root:AddChild(TEMPLATES.BackButton(function() self:Close() end, STRINGS and STRINGS.UI and STRINGS.UI.SERVERLISTINGSCREEN and STRINGS.UI.SERVERLISTINGSCREEN.BACK or "Voltar"))
    self.back:SetPosition(-560, -320)

    self.default_focus = self.tab_buttons.mods
    self:SetTab("mods")
end)

------------------------------------------------------------------
-- infraestrutura de abas
------------------------------------------------------------------

function WeaverScreen:ClearBody()
    if self.body ~= nil then
        self.body:Kill()
    end
    self.body = self.window:AddChild(Widget("body_" .. self.tab))
    self.body:SetPosition(0, -25)
end

function WeaverScreen:SetTab(id)
    self.tab = id
    self.show_slots = false
    self.page = 1
    self:ClearBody()
    if id == "mods" then
        self:BuildMods()
    elseif id == "tasks" then
        self:BuildTasks()
    elseif id == "perf" then
        self:BuildPerf()
    elseif id == "ai" then
        self:BuildAI()
    elseif id == "log" then
        self:BuildLog()
    end
    local b = self.tab_buttons[id]
    if b ~= nil and not G.TheInput:ControllerAttached() then
        pcall(b.SetFocus, b)
    end
end

function WeaverScreen:world_ctx()
    return (G.TheWorld ~= nil) and "world" or "frontend"
end

function WeaverScreen:in_world()
    return G.TheWorld ~= nil
end

------------------------------------------------------------------
-- aba Mods
------------------------------------------------------------------

local MOD_ROWS = 6
local ROW_W, ROW_H = 940, 58
local ROW_Y0 = 158
local ROW_STEP = 66

function WeaverScreen:current_mods()
    if self.entries == nil then
        self.entries = ww_env.entries(self.store, self:world_ctx())
    end
    local f = self.mods_filter
    if self:in_world() then
        f.status = "active" -- dentro do mundo só faz sentido ver o que está ativo
    else
        f.status = nil
    end
    return Mods.filter(self.entries, f)
end

function WeaverScreen:BuildMods()
    local W = self.body
    local f = self.mods_filter

    -- filtro por tipo
    local kinds = { { id = "all", label = "Todos" }, { id = "client", label = "Cliente" }, { id = "server", label = "Servidor" } }
    for i, k in ipairs(kinds) do
        UI.sbutton(W, (f.kind == k.id and "● " or "") .. k.label, function()
            f.kind = k.id
            self.entries = nil
            self.page = 1
            self:SetTab("mods")
        end, { 118, 38 }, { -400 + (i - 1) * 128, 216 })
    end

    -- busca (recriada a cada rebuild: o corpo é descartado; o texto fica no filtro)
    do
        local TEMPLATES = UI.templates()
        self.search_entry = TEMPLATES.StandardSingleLineTextEntry("", 380, 36)
        self.search_entry.textbox:SetString(f.q or "")
        self.search_entry.textbox:SetFn(function()
            f.q = self.search_entry.textbox:GetLineEditString() or ""
            self.entries = nil
            self.page = 1
            if self.tab == "mods" then
                self:BuildMods()
            end
        end)
        W:AddChild(self.search_entry)
        self.search_entry:SetPosition(280, 216)
    end

    local list = self:current_mods()
    local pages = math.max(1, math.ceil(#list / MOD_ROWS))
    if self.page > pages then
        self.page = pages
    end

    -- linhas
    local start = (self.page - 1) * MOD_ROWS
    for i = 1, MOD_ROWS do
        local e = list[start + i]
        if e == nil then
            break
        end
        local row = UI.row_entry(W, e, ROW_W, ROW_H, function()
            self.selected = e.name
            self.show_slots = false
            self:BuildMods()
        end, self.selected == e.name)
        row:SetPosition(0, ROW_Y0 - (i - 1) * ROW_STEP)
        if e.description and e.description ~= "" then
            row.backing:SetHoverText(U.one_line(e.description, 160), { font = G.NEWFONT, size = 20 })
        end
    end

    -- paginação
    local page_text = UI.text(W, G.CHATFONT, 17, ("página %d/%d · %d mods"):format(self.page, pages, #list),
        G.UICOLOURS and G.UICOLOURS.GREY or { 0.62, 0.62, 0.62, 1 }, 2)
    page_text:SetRegionSize(200, 22)
    page_text:SetPosition(400, -232)
    if pages > 1 then
        UI.tbutton(W, "◀", function() self.page = math.max(1, self.page - 1); self:BuildMods() end, 20, { 320, -232 })
        UI.tbutton(W, "▶", function() self.page = math.min(pages, self.page + 1); self:BuildMods() end, 20, { 480, -232 })
    end

    self:BuildModActions(list)
end

function WeaverScreen:selected_entry(list)
    for _, e in ipairs(list or {}) do
        if e.name == self.selected then
            return e
        end
    end
    return nil
end

function WeaverScreen:BuildModActions(list)
    local W = self.body
    local e = self:selected_entry(list)

    if e == nil then
        UI.text(W, G.CHATFONT, 18, "Escolha um mod na lista. Ações: ligar/desligar, atualizar, favoritar, criar branch.",
            G.UICOLOURS and G.UICOLOURS.GREY or { 0.7, 0.7, 0.7, 1 })
            :SetPosition(0, -238)
        return
    end

    local on = e.enabled

    UI.sbutton(W, on and "Desligar" or "Ligar", function()
        if self:in_world() then
            -- dentro do mundo não é seguro recarregar: registra como tarefa
            self.bridge:task((on and "Desligar " or "Ligar ") .. (e.title or e.name),
                "Pedido feito dentro do mundo. O Weaver altera o estado e vale ao entrar no mundo novamente.",
                "toggle", e.name)
        else
            U.safe("toggle_mod", function()
                ww_game.set_client_enabled(e.name, not on)
                ww_game.refresh_mod_info()
            end)
        end
        self.entries = nil
        self:SetTab("mods")
    end, { 150, 44 }, { -380, -238 })

    if e.source == "workshop" then
        UI.sbutton(W, e.out_of_date and "Atualizar" or "Verificar", function()
            U.safe("update_mod", function()
                if e.out_of_date then
                    ww_game.update_workshop_mod(e.name)
                else
                    ww_game.workshop_query()
                    ww_game.refresh_mod_info()
                end
            end)
            self.entries = nil
            self:SetTab("mods")
        end, { 150, 44 }, { -220, -238 })
    end

    UI.sbutton(W, e.fav and "☆ Favorito" or "☆ Favoritar", function()
        if self.store ~= nil then
            self.store:toggle(e.name, "fav")
        end
        self.entries = nil
        self:SetTab("mods")
    end, { 150, 44 }, { -60, -238 })

    UI.sbutton(W, "Branch/IA", function()
        self.bridge:task("Criar branch de " .. (e.title or e.name),
            "Pedido feito pela tela do Weaver. O companheiro clona o mod numa branch (pasta wwb-…), " ..
            "informando quando ficar pronta para testar no jogo.", "branch", e.name)
    end, { 150, 44 }, { 100, -238 })

    if e.kind == "server" and not self.show_slots then
        UI.sbutton(W, "Por mundo…", function()
            self.show_slots = true
            self:BuildMods()
        end, { 150, 44 }, { 260, -238 })
    end

    -- sub-visão: ligar/desligar por mundo
    if self.show_slots and e.kind == "server" then
        local TEMPLATES = UI.templates()
        local slots = ww_env.world_slots()
        for i, slot in ipairs(slots) do
            if i > 6 then
                break
            end
            local is_on = slot.mods[e.name] ~= nil and slot.mods[e.name].enabled
            local row = W:AddChild(Widget("slot_" .. slot.slot))
            row:SetPosition(0, ROW_Y0 - (i - 1) * ROW_STEP)
            local bg = row:AddChild(TEMPLATES.ListItemBackground_Static(ROW_W, ROW_H))
            local label = UI.text(row, G.CHATFONT, 19, ("[%s] %s"):format(tostring(slot.slot), slot.label), { 1, 1, 1, 1 })
            label:SetPosition(-ROW_W / 2 + 240, 0)
            UI.sbutton(row, is_on and "Desligar" or "Ligar", function()
                U.safe("set_slot_mod", function()
                    ww_game.set_slot_mod(slot.slot, e.name, not is_on, slot.mods[e.name] and slot.mods[e.name].configuration_options or nil)
                end)
                self:SetTab("mods")
            end, { 130, 40 }, { ROW_W / 2 - 90, 0 })
        end
    end
end

------------------------------------------------------------------
-- aba Tarefas
------------------------------------------------------------------

local TASK_ROWS = 7

function WeaverScreen:BuildTasks()
    local W = self.body
    local board = self.store ~= nil and self.store:read_board() or nil
    local counts = Store.task_counts(board)
    UI.text(W, G.CHATFONT, 19, ("Tarefas — planejadas %d · em andamento %d · bloqueadas %d · concluídas %d"):
        format(counts.planned or 0, counts.in_progress or 0, counts.blocked or 0, counts.done or 0),
        G.UICOLOURS and G.UICOLOURS.GOLD_UNIMPORTANT or { 0.85, 0.8, 0.6, 1 })
        :SetPosition(0, 216)

    local tasks = Store.tasks_array(board)
    local TEMPLATES = UI.templates()
    for i = 1, TASK_ROWS do
        local t = tasks[i]
        if t == nil then
            break
        end
        local row = W:AddChild(Widget("task_" .. U.safe_key(t.id)))
        row:SetPosition(0, ROW_Y0 - (i - 1) * ROW_STEP)
        row:AddChild(TEMPLATES.ListItemBackground_Static(ROW_W, ROW_H))
        local left = UI.text(row, G.BODYTEXTFONT, 19, U.truncate(("[%s] %s"):format(t.id, t.title or ""), 78), { 1, 1, 1, 1 })
        left:SetPosition(-ROW_W / 2 + 330, 0)
        local right = UI.text(row, G.CHATFONT, 16,
            ("%s · %s · %s"):format(t.status or "?", t.owner or "—", U.ago(t.updated)),
            G.UICOLOURS and G.UICOLOURS.GOLD_UNIMPORTANT or { 0.85, 0.8, 0.6, 1 }, 2)
        right:SetRegionSize(300, 20)
        right:SetPosition(ROW_W / 2 - 160, 0)

        if self.tasks_selected == t.id then
            local det = UI.text(W, G.CHATFONT, 17,
                U.one_line(t.summary ~= nil and t.summary ~= "" and t.summary or t.detail or "", 200) ..
                (t.refs and #t.refs > 0 and ("   ·   refs: " .. table.concat(t.refs, ", ")) or ""),
                G.UICOLOURS and G.UICOLOURS.IVORY or { 0.95, 0.95, 0.9, 1 })
            det:SetRegionSize(ROW_W, 40)
            det:SetPosition(0, -268)
        end
    end
    if #tasks == 0 then
        UI.text(W, G.CHATFONT, 18, "Nenhuma tarefa no quadro. Peça algo na aba IA ou deixe o companheiro criar.",
            G.UICOLOURS and G.UICOLOURS.GREY or { 0.7, 0.7, 0.7, 1 })
    end
    UI.text(W, G.CHATFONT, 15, "O quadro é mantido pelo companheiro e pelas IAs (state/shared/board.json).",
        G.UICOLOURS and G.UICOLOURS.GREY or { 0.6, 0.6, 0.6, 1 })
        :SetPosition(0, -296)
end

------------------------------------------------------------------
-- aba Desempenho
------------------------------------------------------------------

function WeaverScreen:BuildPerf()
    local W = self.body
    local info = ww_game.perf_info()

    self.live_text = UI.text(W, G.BODYTEXTFONT, 21, "", { 1, 1, 1, 1 })
    self.live_text:SetRegionSize(940, 60)
    self.live_text:SetPosition(0, 190)

    local measuring = info ~= nil
    UI.sbutton(W, measuring and "Parar e salvar" or "Medir 30 s", function()
        if measuring then
            U.safe("stop_session", function() self.ctx.stop_session() end)
        else
            U.safe("start_session", function() self.ctx.start_session(30) end)
        end
        self:SetTab("perf")
    end, { 220, 46 }, { -370, 130 })

    UI.text(W, G.CHATFONT, 15, "Enquanto mede, continue jogando normalmente. O relatório fica em state/perf/ e aparece nas IAs.",
        G.UICOLOURS and G.UICOLOURS.GREY or { 0.6, 0.6, 0.6, 1 })
        :SetPosition(80, 130)

    self.report_text = UI.text(W, G.BODYTEXTFONT, 19, "", { 1, 1, 1, 1 })
    self.report_text:SetRegionSize(940, 380)
    self.report_text:SetPosition(0, -60)
    self:UpdatePerfTexts()
end

function WeaverScreen:UpdatePerfTexts()
    local info = ww_game.perf_info()
    if self.live_text ~= nil and self.live_text.inst ~= nil and self.live_text.inst:IsValid() then
        local live = ww_game.perf_live()
        if info ~= nil then
            self.live_text:SetString(("Medindo… %s/%s s%s"):format(
                tostring(os.time() - info.started), tostring(info.duration),
                info.deep and "  ·  com amostragem de Lua" or ""))
        elseif live ~= nil then
            self.live_text:SetString(("Agora: %s fps · pior frame %s ms"):format(
                U.fmt_num(live.fps_avg), U.fmt_num(live.ms_max, 1)))
        else
            self.live_text:SetString("Medidor pronto. Inicie uma medição para gerar um relatório completo.")
        end
    end
    if self.report_text ~= nil and self.report_text.inst ~= nil and self.report_text.inst:IsValid() then
        local rep = self.store ~= nil and self.store:read_json("perf/latest.json") or nil
        self.report_text:SetString(rep ~= nil and table.concat(Perf.format(rep), "\n") or
            "Sem relatório ainda.\n\nA medição grava: fps (média e 1% mais lento), engasgos, entidades (acordadas,\nanimadas, luzes, perto de você), memória Lua com tendência e custo por mod.")
    end
end

------------------------------------------------------------------
-- aba IA
------------------------------------------------------------------

function WeaverScreen:BuildAI()
    local W = self.body
    local inbox = self.bridge:read_inbox()
    local alive, age = self.bridge:companion_alive(inbox)

    UI.text(W, G.BODYTEXTFONT, 20, alive and
        ("Companheiro ativo (visto " .. U.ago(inbox.hb) .. ")") or
        "Companheiro inativo — inicie-o com: node workspace/ww.mjs serve",
        alive and (G.UICOLOURS and G.UICOLOURS.WHITE or { 1, 1, 1, 1 }) or (G.UICOLOURS and G.UICOLOURS.RED or { 1, 0.3, 0.3, 1 }))
        :SetPosition(-140, 216)

    local lines = {}
    local unread = self.bridge:unread(inbox)
    if #unread > 0 then
        lines[#lines + 1] = "— mensagens novas —"
        for _, it in ipairs(unread) do
            lines[#lines + 1] = U.truncate(("[%s] %s: %s"):format(it.kind or "?", it.agent or "?", it.text or ""), 118)
        end
        self.bridge:mark_seen(inbox)
    end
    if inbox and inbox.items then
        local shown = 0
        for i = #inbox.items, 1, -1 do
            if shown >= 10 then
                break
            end
            local it = inbox.items[i]
            if type(it) == "table" and type(it.id) == "number" and it.id <= (self.bridge.seen.inbox or 0) then
                lines[#lines + 1] = U.truncate(("%s  [%s] %s: %s"):format(U.ago(it.ts), it.kind or "?", it.agent or "?", it.text or ""), 118)
                shown = shown + 1
            end
        end
    end
    if #lines == 0 then
        lines[#lines + 1] = "Nenhuma mensagem ainda."
    end
    local msg = UI.text(W, G.BODYTEXTFONT, 18, table.concat(lines, "\n"), { 1, 1, 1, 1 })
    msg:SetRegionSize(940, 300)
    msg:SetPosition(0, 30)

    if self.ai_entry == nil or true then -- recriado a cada rebuild (o corpo é descartado)
        local TEMPLATES = UI.templates()
        self.ai_entry = TEMPLATES.StandardSingleLineTextEntry("", 640, 42)
        self.ai_entry.textbox:SetTextPrompt("Pedido para a IA (aparece no quadro de tarefas)", G.UICOLOURS and G.UICOLOURS.GREY or { 0.6, 0.6, 0.6, 1 })
    end
    W:AddChild(self.ai_entry)
    self.ai_entry:SetPosition(-130, -180)

    UI.sbutton(W, "Enviar", function()
        local text = self.ai_entry.textbox:GetLineEditString() or ""
        if U.trim(text) ~= "" then
            self.bridge:task(text, "", "other")
            self.ai_entry.textbox:SetString("")
            self:SetTab("ai")
        end
    end, { 160, 44 }, { 300, -180 })
end

------------------------------------------------------------------
-- aba Registros
------------------------------------------------------------------

function WeaverScreen:BuildLog()
    local W = self.body
    local L = {}
    L[#L + 1] = "Weaver v" .. U.VERSION .. " · contexto: " .. (self:in_world() and "mundo" or "menu") .. " · jogo " .. tostring(G.APP_VERSION or "?")
    L[#L + 1] = "E/S de arquivos: " .. (self.bridge:io_ok() and "OK" or "FALHANDO (" .. tostring(self.bridge.fs.last_error) .. ")")
    if U.last_error ~= nil then
        L[#L + 1] = "Último erro interno: " .. U.last_error.label .. " — " .. U.one_line(U.last_error.err, 120)
    end
    local fl = ww_game.failed_loads()
    if #fl > 0 then
        L[#L + 1] = ""
        L[#L + 1] = "Mods que falharam ao carregar neste mundo:"
        for _, f in ipairs(fl) do
            L[#L + 1] = "  " .. f.name .. ": " .. U.one_line(f.error, 110)
        end
    end
    local tail = self.bridge.fs:read_tail("log/game-errors.log", 2500)
    if tail ~= "" then
        L[#L + 1] = ""
        L[#L + 1] = "Erros capturados (state/log/game-errors.log):"
        for line in tail:gmatch("[^\n]+") do
            L[#L + 1] = "  " .. U.truncate(line, 116)
        end
    end
    local text = UI.text(W, G.BODYTEXTFONT, 18, table.concat(L, "\n"), { 1, 1, 1, 1 })
    text:SetRegionSize(940, 430)
    text:SetPosition(0, -60)
end

------------------------------------------------------------------
-- atualização contínua
------------------------------------------------------------------

function WeaverScreen:OnUpdate(dt)
    local info = ww_game.perf_info()
    if info ~= nil and info.driver == "screen" then
        ww_game.perf_frame(dt)
        self.perf_acc = (self.perf_acc or 0) + dt
        if self.perf_acc >= 5 then
            self.perf_acc = 0
            ww_game.perf_census(30)
            ww_game.perf_mem()
        end
        if os.time() - info.started >= info.duration then
            if self.ctx.stop_session ~= nil then
                U.safe("auto_stop_session", function() self.ctx.stop_session() end)
            else
                ww_game.perf_end({})
            end
        end
    end
    self.live_acc = self.live_acc + dt
    if self.tab == "perf" and self.live_acc >= 0.5 then
        self.live_acc = 0
        self:UpdatePerfTexts()
    end
end

function WeaverScreen:OnControl(control, down)
    if WeaverScreen._base.OnControl(self, control, down) then
        return true
    end
    if not down and control == G.CONTROL_CANCEL then
        self:Close()
        G.TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_move")
        return true
    end
    return false
end

function WeaverScreen:Close()
    G.TheFrontEnd:PopScreen(self)
end

return { WeaverScreen = WeaverScreen }
