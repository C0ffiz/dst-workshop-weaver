-- ww_ui: peças de tela do Weaver, montadas com as texturas e fontes do jogo.
-- Coordenadas: x, y são o canto superior ESQUERDO da peça dentro da página
-- (y cresce para cima, como no jogo). Quem precisa do centro usa K.at.

local tr = require("ww_lang").tr
local U = require("ww_util")
local Nav = require("ww_nav")
local Widget = require("widgets/widget")
local Image = require("widgets/image")
local ImageButton = require("widgets/imagebutton")
local Text = require("widgets/text")
local TEMPLATES = require("widgets/redux/templates")
local TrueScrollArea = require("widgets/truescrollarea")
local PopupDialogScreen = require("screens/redux/popupdialog")

local K = {}

-- área útil da página, dentro da moldura
K.W, K.H = 870, 530
K.LEFT, K.TOP = -435, 262

K.C = {
    gold = UICOLOURS.GOLD_SELECTED, link = UICOLOURS.GOLD_CLICKABLE, focus = UICOLOURS.GOLD_FOCUS,
    text = UICOLOURS.IVORY, dim = UICOLOURS.IVORY_70, title = UICOLOURS.HIGHLIGHT_GOLD,
    ok = { 0.55, 0.80, 0.42, 1 }, warn = { 0.98, 0.76, 0.36, 1 }, bad = { 0.93, 0.42, 0.36, 1 },
    info = { 0.55, 0.72, 0.90, 1 }, off = { 0.60, 0.57, 0.52, 1 },
}
K.LEVEL_COLOR = { ok = K.C.ok, warn = K.C.warn, bad = K.C.bad, info = K.C.info }

local H = { left = ANCHOR_LEFT, center = ANCHOR_MIDDLE, right = ANCHOR_RIGHT }
local V = { top = ANCHOR_TOP, middle = ANCHOR_MIDDLE, bottom = ANCHOR_BOTTOM }

------------------------------------------------------------------
-- texto
------------------------------------------------------------------

-- O mesmo texto varia muito de tamanho entre idiomas. O que não cabe encolhe até
-- 70% da letra; daí para baixo ninguém lê, então títulos longos (max) ganham
-- reticências.
local SMALLEST = 0.7

-- largura da linha mais larga, com a letra que o texto tem agora
local function natural_width(t)
    t:ResetRegionSize()
    return (t:GetRegionSize())
end

local function fit(t, str)
    local w, h, size = t.ww_w, t.ww_h, t.ww_size
    t:SetSize(size)
    local scale = 1
    if t.ww_wrap then
        t:EnableWordWrap(false)
        local widths = {}
        for line in (str .. "\n"):gmatch("(.-)\n") do
            t:SetString(line)
            widths[#widths + 1] = natural_width(t)
        end
        t:EnableWordWrap(true)
        while scale > SMALLEST do
            local lines = 0
            for _, lw in ipairs(widths) do
                lines = lines + math.max(1, math.ceil(lw * scale * 1.06 / w))
            end
            if lines * size * scale * 1.05 <= h then
                break
            end
            scale = scale - 0.04
        end
    else
        t:SetString(str)
        scale = math.min(1, w / math.max(1, natural_width(t)))
    end
    if scale < 1 then
        t:SetSize(size * math.max(SMALLEST, scale))
    end
    t:SetString(str)
    t:SetRegionSize(w, h)
end

-- o = { size, w, h, align, valign, color, font, wrap, max }
function K.text(parent, str, x, y, o)
    o = o or {}
    local w, h = o.w or 300, o.h or ((o.size or 22) + 6)
    local t = parent:AddChild(Text(o.font or CHATFONT, o.size or 22, "", o.color or K.C.text))
    t:SetRegionSize(w, h)
    t:SetHAlign(H[o.align or "left"])
    t:SetVAlign(V[o.valign or "middle"])
    if o.wrap then
        t:EnableWordWrap(true)
    end
    t:SetPosition(x + w / 2, y - h / 2)
    t.ww_w, t.ww_h, t.ww_size, t.ww_wrap, t.ww_max = w, h, o.size or 22, o.wrap, o.max
    K.set(t, str)
    return t
end

-- troca o texto de um K.text. Use sempre isto, não SetString: é aqui que ele se ajusta
function K.set(t, str)
    str = tostring(str or "")
    if str == t.ww_str then
        return
    end
    t.ww_str = str
    if t.ww_max == nil then
        fit(t, str)
        return
    end
    -- encolhe um pouco e só então corta. Sem soltar a caixa antes, o motor mede a caixa
    -- em vez do texto e nada é cortado
    t:SetSize(t.ww_size)
    t:SetString(str)
    t:SetSize(t.ww_size * math.max(0.8, math.min(1, t.ww_w / math.max(1, natural_width(t)))))
    t:SetTruncatedString(str, t.ww_w, t.ww_max, true)
    t:SetRegionSize(t.ww_w, t.ww_h)
end

-- encolhe o texto de um botão do jogo para caber em w, agora e a cada troca
local function fit_button(b, w, size)
    local set = b.SetText
    local function adjust()
        b:SetTextSize(size)
        local tw = b.text:GetRegionSize()
        if tw > w then
            b:SetTextSize(size * math.max(SMALLEST * 0.9, w / tw))
        end
    end
    function b:SetText(...)
        set(self, ...)
        adjust()
    end
    adjust()
    return b
end
K.fit_button = fit_button

function K.heading(parent, str, x, y, w)
    local t = K.text(parent, str, x, y, { font = HEADERFONT, size = 24, w = w or 400, h = 30, color = K.C.title })
    return t
end

------------------------------------------------------------------
-- formas
------------------------------------------------------------------

function K.box(parent, x, y, w, h, rgba)
    local img = parent:AddChild(Image("images/global.xml", "square.tex"))
    img:SetSize(w, h)
    img:SetPosition(x + w / 2, y - h / 2)
    rgba = rgba or { 0, 0, 0, 0.28 }
    img:SetTint(rgba[1], rgba[2], rgba[3], rgba[4] or 1)
    img:SetClickable(false)
    return img
end

function K.line(parent, x, y, w)
    local img = parent:AddChild(Image("images/frontend_redux.xml", "achievements_divider_top.tex"))
    img:SetSize(w, 3)
    img:SetPosition(x + w / 2, y)
    img:SetClickable(false)
    return img
end

-- barra de porcentagem; bar:Set(pct 0..100, cor)
function K.bar(parent, x, y, w, h, color)
    local root = parent:AddChild(Widget("ww_bar"))
    root:SetPosition(x, y - h / 2)
    local back = root:AddChild(Image("images/global.xml", "square.tex"))
    back:SetSize(w, h)
    back:SetPosition(w / 2, 0)
    back:SetTint(0, 0, 0, 0.35)
    local fill = root:AddChild(Image("images/global.xml", "square.tex"))
    root.color = color or K.C.link
    function root:Set(pct, c)
        local fw = math.max(1, w * math.min(100, math.max(0, pct)) / 100)
        c = c or self.color
        fill:SetSize(fw, h - 2)
        fill:SetPosition(fw / 2, 0)
        fill:SetTint(c[1], c[2], c[3], 0.9)
    end
    root:Set(0)
    return root
end

------------------------------------------------------------------
-- botões
------------------------------------------------------------------

function K.button(parent, label, x, y, w, h, fn)
    h = h or 38
    local b = parent:AddChild(TEMPLATES.StandardButton(fn, label, { w, h }))
    b:SetPosition(x + w / 2, y - h / 2)
    return fit_button(b, w - 22, math.floor(h * 0.52))
end

-- botão quadrado com ícone do jogo e dica ao passar o mouse
function K.icon(parent, tex, hint, x, y, fn, size, atlas)
    size = size or 40
    local b = parent:AddChild(TEMPLATES.IconButton(atlas or "images/button_icons.xml", tex, hint, false, false, fn, { offset_y = 40 }))
    b:SetScale(size / 70)
    b:SetPosition(x + size / 2, y - size / 2)
    return b
end

-- seta solta (subir/descer), do mesmo desenho da barra de rolagem
function K.arrow(parent, up, hint, x, y, fn, size)
    local b = parent:AddChild(ImageButton("images/global_redux.xml", up and "scrollbar_arrow_up.tex" or "scrollbar_arrow_down.tex"))
    b:SetScale((size or 40) / 100)
    b:SetHoverText(hint, { font = NEWFONT_OUTLINE, offset_y = 40, colour = UICOLOURS.WHITE })
    b:SetOnClick(fn)
    b:SetPosition(x + (size or 40) / 2, y - (size or 40) / 2)
    return b
end

function K.enable(b, on)
    if on then
        b:Enable()
    else
        b:Disable()
    end
end

-- texto clicável, sem moldura
function K.link(parent, label, x, y, w, fn, o)
    o = o or {}
    local size = o.size or 21
    local b = parent:AddChild(ImageButton("images/ui.xml", "blank.tex", "blank.tex", "blank.tex", nil, nil, { 1, 1 }, { 0, 0 }))
    b:ForceImageSize(w, size + 8)
    b.scale_on_focus = false
    b:SetFont(CHATFONT)
    b:SetDisabledFont(CHATFONT)
    b:SetTextSize(size)
    b:SetTextColour(unpack(o.color or K.C.link))
    b:SetTextFocusColour(unpack(K.C.focus))
    b:SetText(label)
    b.text:SetRegionSize(w, size + 6)
    b.text:SetHAlign(H[o.align or "left"])
    b:SetOnClick(fn)
    b:SetPosition(x + w / 2, y - (size + 8) / 2)
    return b
end

function K.check(parent, label, x, y, value, fn, o)
    o = o or {}
    local root = parent:AddChild(Widget("ww_check"))
    root:SetPosition(x, y - 14)
    root.value = value and true or false
    local box
    local function flip()
        root.value = not root.value
        fn(root.value, root)
        return root.value
    end
    box = root:AddChild(TEMPLATES.StandardCheckbox(flip, 28, root.value))
    box:SetPosition(14, 0)
    K.text(root, label, 38, 14, { size = o.size or 22, w = (o.w or 380) - 38, h = 28, color = o.color or K.C.text })
    root.focus_forward = box
    return root
end

function K.spinner(parent, options, selected, x, y, w, h, fn)
    h = h or 36
    local s = parent:AddChild(TEMPLATES.StandardSpinner(options, w, h, CHATFONT, 20, nil, K.C.link))
    s:SetPosition(x + w / 2, y - h / 2)
    if selected ~= nil then
        s:SetSelected(selected)
    end
    s:SetOnChangedFn(fn) -- depois do SetSelected, que também dispara o aviso
    return s
end

-- campo de texto de uma linha; field:Get(), field:Put(txt)
function K.field(parent, prompt, x, y, w, h, o)
    o = o or {}
    h = h or 36
    local f = parent:AddChild(TEMPLATES.StandardSingleLineTextEntry(o.value or "", w, h, CHATFONT, 25, prompt))
    f:SetPosition(x + w / 2, y - h / 2)
    f.textbox:SetTextLengthLimit(o.limit or 200)
    if o.on_change ~= nil then
        f.textbox:SetFn(function() o.on_change(f.textbox:GetString() or "") end)
    end
    if o.on_enter ~= nil then
        f.textbox.OnTextEntered = function(str) o.on_enter(str or "") end
    end
    f.focus_forward = f.textbox
    function f:Get()
        return U.trim(self.textbox:GetString() or "")
    end
    function f:Put(str)
        self.textbox:SetString(str or "")
    end
    return f
end

------------------------------------------------------------------
-- listas e texto longo
------------------------------------------------------------------

-- o = { x, y, w, row_h, rows, cols, ctor(row, w, h), apply(row, item, index), empty }
-- ctor recebe um Widget vazio cuja origem é o canto superior esquerdo da linha.
function K.list(parent, o)
    local cols = o.cols or 1
    local cw = o.w / cols
    local root = parent:AddChild(Widget("ww_list"))
    root:SetPosition(o.x + o.w / 2, o.y - o.row_h * o.rows / 2)
    local grid = root:AddChild(TEMPLATES.ScrollingGrid({}, {
        context = {}, widget_width = cw, widget_height = o.row_h,
        num_visible_rows = o.rows, num_columns = cols,
        peek_height = 0, force_peek = true,
        scrollbar_offset = 10, scrollbar_height_offset = -40,
        item_ctor_fn = function()
            local cell = Widget("ww_row")
            local row = cell:AddChild(Widget("ww_row_in"))
            row:SetPosition(-cw / 2, o.row_h / 2)
            cell.row = row
            o.ctor(row, cw, o.row_h)
            cell.focus_forward = row.hit
            return cell
        end,
        apply_fn = function(_, cell, item, index)
            cell.item = item
            if item == nil then
                cell.row:Hide()
            else
                cell.row:Show()
                cell.row.item = item
                o.apply(cell.row, item, index)
            end
        end,
    }))
    root.grid = grid
    root.focus_forward = grid
    root.none = K.text(root, o.empty or "", -o.w / 2 + 20, o.row_h * o.rows / 2 - 20, { w = o.w - 40, h = 120, size = 22, wrap = true, align = "center", color = K.C.dim })
    function root:Set(items, keep)
        self.items = items
        grid:SetItemsData(items)
        if not keep then
            grid:ResetScroll()
        end
        if #items == 0 then
            self.none:Show()
        else
            self.none:Hide()
        end
    end
    function root:Refresh()
        grid:RefreshView()
    end
    function root:Empty(text)
        K.set(self.none, text)
    end
    return root
end

-- fundo clicável de uma linha, igual ao das listas do jogo
function K.row_hit(row, w, h, fn)
    local hit = row:AddChild(TEMPLATES.ListItemBackground(w - 6, h - 4, function() fn(row.item, row) end))
    hit:SetPosition(w / 2, -h / 2)
    row.hit = hit
    return hit
end

-- altura aproximada de um texto com quebra, para a rolagem
local function text_height(str, w, size)
    local per_line = math.max(10, math.floor(w / (size * 0.42)))
    local lines = 0
    for line in (str .. "\n"):gmatch("(.-)\n") do
        lines = lines + math.max(1, math.ceil(U.utf8len(line) / per_line))
    end
    return lines * (size + 2) + 8
end

-- caixa de texto com rolagem; box:Set(texto)
function K.scroll_text(parent, x, y, w, h, o)
    o = o or {}
    local root = parent:AddChild(Widget("ww_scroll_text"))
    root:SetPosition(x, y)
    local size = o.size or 21
    function root:Set(str)
        str = tostring(str or "")
        if str == self.str then
            return
        end
        self.str = str
        if self.area ~= nil then
            self.area:Kill()
        end
        local th = math.max(h, text_height(str, w - 24, size))
        local holder = Widget("ww_text")
        local t = holder:AddChild(Text(o.font or CHATFONT, size, "", o.color or K.C.text))
        t:SetRegionSize(w - 24, th)
        t:SetHAlign(ANCHOR_LEFT)
        t:SetVAlign(ANCHOR_TOP)
        t:EnableWordWrap(true)
        t:SetString(str)
        t:SetPosition((w - 24) / 2, -th / 2)
        self.area = self:AddChild(TrueScrollArea(
            { widget = holder, offset = { x = 0, y = 0 }, size = { w = w - 24, height = th } },
            { x = 0, y = -h, width = w - 24, height = h },
            { h_offset = -14, v_offset = 10, scroll_per_click = 40 }))
    end
    root:Set(o.str or "")
    return root
end

------------------------------------------------------------------
-- janelas
------------------------------------------------------------------

local function pop()
    TheFrontEnd:PopScreen()
end

-- buttons = { { texto, fn } }; todo botão fecha a janela antes de agir
function K.popup(title, body, buttons, long)
    local list = {}
    for _, b in ipairs(buttons or { { tr("Entendi") } }) do
        list[#list + 1] = { text = b[1], cb = function()
            pop()
            if b[2] ~= nil then
                U.safe("popup:" .. tostring(b[1]), b[2])
            end
        end }
    end
    local s = PopupDialogScreen(title, body, list, nil, long or "medium", "dark")
    for _, b in ipairs(s.dialog ~= nil and s.dialog.actions ~= nil and s.dialog.actions.items or {}) do
        fit_button(b, 190, 30)
    end
    TheFrontEnd:PushScreen(s)
    return s
end

function K.confirm(title, body, yes, fn, size)
    return K.popup(title, body, { { yes, fn }, { tr("Cancelar") } }, size)
end

-- Um erro do Weaver dentro de um clique, de uma tecla ou de um quadro não pode fechar o
-- jogo. Protege a entrada das telas; ww_main diz em K.on_fail como avisar o jogador.
function K.protect(class)
    for _, name in ipairs({ "OnControl", "OnRawKey", "OnTextInput", "OnUpdate" }) do
        local fn = class[name]
        if fn ~= nil then
            class[name] = function(self, a, b, c)
                local ok, r = U.safe(tostring(self.name) .. ":" .. name, fn, self, a, b, c)
                if ok then
                    return r
                end
                if K.on_fail ~= nil then
                    pcall(K.on_fail)
                end
                return true
            end
        end
    end
    return class
end

local Screen = require("widgets/screen")

-- janela simples com moldura do jogo; build(root, close)
local Dialog = Class(Screen, function(self, w, h, title, build, buttons)
    Screen._ctor(self, "WeaverDialog")
    self.black = self:AddChild(TEMPLATES.BackgroundTint(0.7))
    self.proot = self:AddChild(TEMPLATES.ScreenRoot("ROOT"))
    local list = {}
    for _, b in ipairs(buttons or { { tr("Fechar") } }) do
        list[#list + 1] = { text = b[1], cb = function()
            if b[2] == nil or b[2]() ~= false then
                self:Close()
            end
        end }
    end
    self.window = self.proot:AddChild(TEMPLATES.RectangleWindow(w, h, title, list))
    self.window:SetBackgroundTint(0.13, 0.09, 0.05, 1) -- opaco: há uma tela inteira atrás
    for _, b in ipairs(self.window.actions ~= nil and self.window.actions.items or {}) do
        fit_button(b, 190, 30)
    end
    self.body = self.proot:AddChild(Widget("ww_dialog_body"))
    self.w, self.h = w, h
    build(self.body, self)
    self.default_focus = self.body
    Nav.attach(self)
end)

function Dialog:Close()
    if not self.closed then
        self.closed = true
        TheFrontEnd:PopScreen(self)
    end
end

function Dialog:OnControl(control, down)
    if Dialog._base.OnControl(self, control, down) then
        return true
    end
    if not down and control == CONTROL_CANCEL then
        self:Close()
        return true
    end
    return false
end

K.protect(Dialog)

function K.dialog(w, h, title, build, buttons)
    local d = Dialog(w, h, title, build, buttons)
    TheFrontEnd:PushScreen(d)
    return d
end

-- pergunta um texto curto; fn(texto) só com texto não vazio
function K.ask(title, prompt, initial, fn, limit)
    local field
    local function done()
        local v = field:Get()
        if v ~= "" then
            U.safe("ask", fn, v)
        end
    end
    local d
    d = K.dialog(520, 130, title, function(body)
        field = K.field(body, prompt, -230, 14, 460, 40, {
            value = initial, limit = limit or 120,
            on_enter = function() done() d:Close() end,
        })
        body.focus_forward = field
    end, { { tr("Confirmar"), done }, { tr("Cancelar") } })
    field.textbox:SetEditing(true)
    return d
end

-- lista de caixas de marcar. items = { { label, on, fn(novo) } }
-- extra = { label, fn } vira um botão a mais (ex.: "Nova etiqueta")
function K.checklist(title, items, extra)
    local d
    local buttons = { { tr("Pronto") } }
    if extra ~= nil then
        table.insert(buttons, 1, { extra[1], function() d:Close() extra[2]() return false end })
    end
    d = K.dialog(480, 330, title, function(body)
        local list = K.list(body, {
            x = -220, y = 112, w = 440, row_h = 38, rows = 6,
            empty = tr("Nada por aqui ainda."),
            ctor = function(row, w)
                row.check = row:AddChild(TEMPLATES.StandardCheckbox(function()
                    local it = row.item
                    it.on = not it.on
                    U.safe("checklist", it.fn, it.on)
                    return it.on
                end, 28, false))
                row.check:SetPosition(24, -19)
                row.hit = row.check
                row.label = K.text(row, "", 50, -4, { w = w - 60, h = 30, max = 60 })
            end,
            apply = function(row, item)
                K.set(row.label, item.label)
                local tex = item.on and "checkbox_normal_check.tex" or "checkbox_normal.tex"
                local hot = item.on and "checkbox_focus_check.tex" or "checkbox_focus.tex"
                row.check:SetTextures("images/global_redux.xml", tex, hot, tex, nil, nil, { 1, 1 }, { 0, 0 })
            end,
        })
        list:Set(items)
        body.focus_forward = list
    end, buttons)
    return d
end

return K
