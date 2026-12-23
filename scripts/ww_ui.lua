-- ww_ui: blocos visuais no estilo do DST, usados pela tela completa e pelo
-- painel dentro do mundo. Os widgets do jogo são carregados tarde (na primeira
-- chamada): assim este módulo carrega fora do jogo para os testes de sintaxe.

local U = require("ww_util")
local Mods = require("ww_mods")

local G = type(GLOBAL) == "table" and GLOBAL or _G

local UI = { overrides = {} }

function UI.bind(t)
    UI.overrides = {}
    for k, v in pairs(t or {}) do
        UI.overrides[k] = v
    end
end

local function game(k)
    return UI.overrides[k] ~= nil and UI.overrides[k] or G[k]
end

------------------------------------------------------------------
-- estado → cor e rótulo
------------------------------------------------------------------

function UI.status_color(status)
    local C = G.UICOLOURS or {}
    if status == "bad" then
        return C.RED or { 1, 0.3, 0.3, 1 }
    elseif status == "downloading" then
        return C.BLUE or { 0.4, 0.6, 1, 1 }
    elseif status == "update" then
        return C.GOLD_FOCUS or { 1, 0.8, 0.2, 1 }
    elseif status == "on" then
        return C.WHITE or { 1, 1, 1, 1 }
    end
    return C.GREY or { 0.62, 0.62, 0.62, 1 }
end

function UI.status_label(e)
    return Mods.STATUS_LABEL[Mods.status(e)] or ""
end

------------------------------------------------------------------
-- construtores básicos (widgets carregados na primeira chamada)
------------------------------------------------------------------

local libs = nil

local function libs_once()
    if libs == nil then
        libs = {
            widget = require("widgets/widget"),
            text = require("widgets/text"),
            image = require("widgets/image"),
            textbutton = require("widgets/textbutton"),
            screen = require("widgets/screen"),
            templates = require("widgets/redux/templates"),
        }
    end
    return libs
end

function UI.templates()
    return libs_once().templates
end

-- Text configurado (fonte/tamanho/cor) já filho do pai
function UI.text(parent, font, size, str, color, halign)
    local Text = libs_once().text
    local t = parent:AddChild(Text(font or G.BODYTEXTFONT, size or 22, str or "", unpack(color or { 1, 1, 1, 1 })))
    if halign ~= nil then
        t:SetHAlign(halign)
    end
    return t
end

-- botão de texto simples (padrão validado em jogo pelo claude_bridge)
function UI.tbutton(parent, label, onclick, size, pos)
    local TextButton = libs_once().textbutton
    local b = parent:AddChild(TextButton())
    b:SetFont(G.BODYTEXTFONT)
    b:SetTextSize(size or 22)
    b:SetText(label)
    b:SetOnClick(function()
        U.safe("ww_ui.tbutton", onclick)
    end)
    if pos ~= nil then
        b:SetPosition(pos[1], pos[2])
    end
    return b
end

-- botão padrão do jogo (imagem carny)
function UI.sbutton(parent, label, onclick, size, pos)
    local TEMPLATES = libs_once().templates
    local b = parent:AddChild(TEMPLATES.StandardButton(function()
        U.safe("ww_ui.sbutton", onclick)
    end, label, size))
    if pos ~= nil then
        b:SetPosition(pos[1], pos[2])
    end
    return b
end

-- botão de ícone do jogo (images/button_icons.xml)
function UI.ibutton(parent, tex, label, onclick, pos)
    local TEMPLATES = libs_once().templates
    local b = parent:AddChild(TEMPLATES.IconButton("images/button_icons.xml", tex, label, false, true, function()
        U.safe("ww_ui.ibutton", onclick)
    end))
    if pos ~= nil then
        b:SetPosition(pos[1], pos[2])
    end
    return b
end

-- linha de lista de mods: fundo clicável + nome + situação + tipo/versão
function UI.row_entry(parent, e, w, h, onclick, selected)
    local Widget, Text, TEMPLATES = libs_once().widget, libs_once().text, libs_once().templates
    local row = parent:AddChild(Widget("row_" .. U.safe_key(e.name)))
    row.backing = row:AddChild(TEMPLATES.ListItemBackground(w, h, function()
        U.safe("ww_ui.row", onclick)
    end))
    row.backing.move_on_click = true

    local color = UI.status_color(Mods.status(e))
    row.name = row:AddChild(Text(G.HEADERFONT, 20, e.title or e.name))
    row.name:SetPosition(-w / 2 + 170, 8)
    row.name:SetRegionSize(w - 320, 26)
    row.name:SetHAlign(0)
    row.name:SetColour(unpack(selected and (G.UICOLOURS and G.UICOLOURS.GOLD_SELECTED or color) or color))

    row.sub = row:AddChild(Text(G.CHATFONT, 15, tostring(Mods.type_label(e.style))))
    row.sub:SetPosition(-w / 2 + 170, -14)
    row.sub:SetRegionSize(260, 20)
    row.sub:SetHAlign(0)
    row.sub:SetColour(unpack(G.UICOLOURS and G.UICOLOURS.GREY or { 0.62, 0.62, 0.62, 1 }))

    local badge = ""
    if e.out_of_date then
        badge = "  ·  atualização"
    end
    row.right = row:AddChild(Text(G.CHATFONT, 17, UI.status_label(e) .. badge .. (e.version ~= "" and ("  ·  v" .. e.version) or "")))
    row.right:SetPosition(w / 2 - 140, 0)
    row.right:SetRegionSize(260, 22)
    row.right:SetHAlign(2)
    row.right:SetColour(unpack(color))

    if selected then
        row.backing:Select()
    end
    return row
end

------------------------------------------------------------------
-- painel dentro do mundo (tecla configurável abre/fecha)
------------------------------------------------------------------

local Panel = nil

-- opts: { get_lines = fn→lista de strings, on_open = fn, on_measure = fn,
--         measuring = fn→bool, title = str }
function UI.make_panel(owner, opts)
    local Widget, Text, Image, TextButton = libs_once().widget, libs_once().text, libs_once().image, libs_once().textbutton
    local W, H, BAR = 560, 420, 34

    Panel = Class(Widget, function(self)
        Widget._ctor(self, "WWPanel")
        self.opts = opts
        self.minimized = false
        self.has_new = false

        self.bg = self:AddChild(Image("images/global.xml", "square.tex"))
        self.bg:SetSize(W, H)
        self.bg:SetTint(0, 0, 0, 0.8)

        self.title = self:AddChild(Text(G.BODYTEXTFONT, 22))
        self.title:SetHAlign(0)
        self.title:SetColour(unpack(G.UICOLOURS and G.UICOLOURS.GOLD_SELECTED or { 1, 0.85, 0.5, 1 }))
        self.title:SetClickable(false)

        self.body = self:AddChild(Text(G.BODYTEXTFONT, 20))
        self.body:SetRegionSize(W - 30, H - BAR - 20)
        self.body:SetPosition(0, -BAR / 2)
        self.body:SetHAlign(0)
        self.body:SetVAlign(0)
        self.body:EnableWordWrap(true)
        self.body:SetClickable(false)

        local function mkbtn(label, fn, x)
            local b = self:AddChild(TextButton())
            b:SetFont(G.BODYTEXTFONT)
            b:SetTextSize(20)
            b:SetText(label)
            b:SetOnClick(function()
                U.safe("ww_panel." .. label, fn)
            end)
            b:SetPosition(x, BAR / 2)
            return b
        end
        self.btn_min = mkbtn("recolher", function() self:SetMinimized(not self.minimized) end, -W / 2 + 150)
        self.btn_open = mkbtn("tela", opts.on_open, -W / 2 + 240)
        self.btn_measure = mkbtn("medir", opts.on_measure, -W / 2 + 320)
        self.btn_close = mkbtn("fechar", function() self:Hide() end, -W / 2 + 396)

        self:SetMinimized(true)
        self:Hide()
        self:StartUpdating()
    end)

    function Panel:SetMinimized(mini)
        self.minimized = mini
        self.bg:SetSize(W, mini and BAR or H)
        self.bg:SetPosition(0, mini and 0 or 0)
        self.body:Hide()
        self.btn_open:Hide()
        self.btn_measure:Hide()
        self.title:SetRegionSize(W - 240, BAR)
        self.title:SetPosition(-30, 0)
        self.btn_min:SetText(mini and "abrir" or "recolher")
        self.btn_min:SetPosition(-W / 2 + 150, BAR / 2 - (mini and 0 or 0))
        if not mini then
            self.body:Show()
            self.btn_open:Show()
            self.btn_measure:Show()
        end
        self:UpdateTitle()
    end

    function Panel:UpdateTitle()
        local measuring = self.opts.measuring and self.opts.measuring() or false
        local base = measuring and "WW · medindo…" or (self.opts.title or "WORKSHOP WEAVER")
        self.title:SetString(self.has_new and (base .. " — mensagem nova") or base)
    end

    function Panel:Refresh()
        local lines = self.opts.get_lines and self.opts.get_lines() or {}
        self.body:SetString(table.concat(lines, "\n"))
        self:UpdateTitle()
    end

    function Panel:Notify()
        self.has_new = true
        self:UpdateTitle()
        if not self:IsVisible() then
            self:SetMinimized(true)
            self:Show()
        end
    end

    function Panel:OnUpdate(dt)
        if self.opts.on_frame ~= nil then
            self.opts.on_frame(dt)
        end
    end

    return Panel
end

return UI
