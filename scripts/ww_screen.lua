-- ww_screen: a tela do Weaver. Moldura igual à da tela de Mods do jogo, com as
-- páginas na coluna da esquerda. Cada página vive em ww_pages/ e só é montada
-- quando aberta; um erro numa página aparece nela e não derruba as outras.

local tr = require("ww_lang").tr
local U = require("ww_util")
local G = require("ww_g")
local K = require("ww_ui")
local Icons = require("ww_icons")
local Nav = require("ww_nav")
local ww_actions = require("ww_actions")
local Reconnect = require("ww_reconnect")
local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local TEMPLATES = require("widgets/redux/templates")

local PAGES = {
    { id = "mods", title = tr("Mods"), hint = tr("Ligar, desligar, organizar e configurar") },
    { id = "worlds", title = tr("Meus mundos"), hint = tr("Trocar para outro mundo seu, sem voltar ao menu") },
    { id = "servers", title = tr("Servidores"), hint = tr("Entrar em outro servidor, sem voltar ao menu") },
    { id = "workshop", title = "Workshop", hint = tr("Buscar, instalar e atualizar mods") },
    { id = "versions", title = tr("Versões suas"), hint = tr("Cópias editadas e uniões com atualizações"), companion = true },
    { id = "perf", title = tr("Desempenho"), hint = tr("Medir e descobrir o que pesa") },
    { id = "ai", title = tr("Assistentes"), hint = tr("Pedidos, tarefas e mensagens das IAs"), companion = true },
    { id = "diag", title = tr("Diagnóstico"), hint = tr("Quedas, falhas e conflitos entre mods") },
    { id = "settings", title = tr("Ajustes"), hint = tr("Tecla, avisos, atualizações e permissões") },
}

local WeaverScreen = Class(Screen, function(self, app, page)
    Screen._ctor(self, "WeaverScreen")
    self.app = app
    self.in_world = app:context() == "world"

    if self.in_world then
        self.back = self:AddChild(TEMPLATES.BackgroundTint(0.82, { 0.05, 0.035, 0.02 }))
    else
        self.letterbox = self:AddChild(TEMPLATES.old.ForegroundLetterbox())
    end
    self.root = self:AddChild(TEMPLATES.ScreenRoot("WeaverRoot"))
    if not self.in_world then
        self.bg = self.root:AddChild(TEMPLATES.PlainBackground())
    end
    self.title = self.root:AddChild(TEMPLATES.ScreenTitle("Workshop Weaver", ""))

    self.window = self.root:AddChild(TEMPLATES.RectangleWindow(830, 555))
    self.window:SetPosition(140, 0)
    self.holder = self.window:InsertWidget(Widget("ww_pages"))

    self.hint = K.text(self.root, "", -590, -190, { w = 240, h = 60, size = 20, wrap = true, valign = "top", color = K.C.dim })

    -- StandardMenu numera de baixo para cima
    local items = {}
    self.tabs = {}
    for i = #PAGES, 1, -1 do
        local p = PAGES[i]
        if not (app.steam and p.companion) then
            local b = TEMPLATES.MenuButton(p.title, function() self:Open(p.id) end, p.hint, self.hint)
            self.tabs[p.id] = b
            items[#items + 1] = { widget = b }
        end
    end
    self.menu = self.root:AddChild(TEMPLATES.StandardMenu(items, #items > 7 and 33 or 38, nil, nil, true))
    self.menu:SetPosition(-465, -90)

    self.apply = self.root:AddChild(TEMPLATES.StandardButton(function() self:Apply() end, tr("Aplicar mudanças"), { 230, 50 }))
    K.fit_button(self.apply, 200, 24)
    self.apply:SetPosition(480, -310)
    self.apply:Hide()
    self.apply_text = K.text(self.root, "", 60, -293, { w = 300, h = 34, size = 20, align = "right", color = K.C.warn })

    self.close = self.root:AddChild(TEMPLATES.BackButton(function() self:Close() end))
    if self.in_world then
        K.text(self.root, tr("O mundo continua rodando."), -590, 235, { w = 240, h = 26, size = 20, color = K.C.dim })
    end

    self.default_focus = self.menu
    Nav.attach(self)
    Icons.load(app:entries(true))
    self:Open(page or app.last_page or "mods")
    self.clock = 0
end)

function WeaverScreen:Open(id)
    local def = nil
    for _, p in ipairs(PAGES) do
        if p.id == id and self.tabs[id] ~= nil then
            def = p
        end
    end
    def = def or PAGES[1]
    if self.page_root ~= nil then
        self.page_root:Kill()
        self.page_root = nil
        self.page = nil
    end
    for pid, b in pairs(self.tabs) do
        if pid == def.id then
            b:Select()
        else
            b:Unselect()
        end
    end
    self.app.last_page = def.id
    if def.id == "mods" then
        U.safe("procurar mods novos", self.app.look_for_new, self.app)
    end
    self.title.small:SetString(def.title)
    self.page_root = self.holder:AddChild(Widget("ww_page_" .. def.id))
    local ok, page = U.safe("página " .. def.id, function()
        return require("ww_pages/" .. def.id)(self.app, self.page_root, self)
    end)
    if ok then
        self.page = page
    else
        self.page_root:KillAllChildren()
        K.heading(self.page_root, tr("Esta página falhou"), K.LEFT, 100, K.W)
        K.text(self.page_root, tr("O erro foi anotado para uma IA poder ler. As outras páginas continuam funcionando.") .. "\n\n" .. U.truncate(tostring(page), 600),
            K.LEFT, 60, { w = K.W, h = 260, size = 20, wrap = true, valign = "top" })
    end
    self:RefreshApply()
end

function WeaverScreen:Goto(id, arg)
    self.app.page_arg = arg
    self:Open(id)
end

-- chamado pelas páginas depois de mudar algo nos mods
function WeaverScreen:Changed()
    self.app:entries(true)
    self:RefreshApply()
    if self.page ~= nil and self.page.Refresh ~= nil then
        U.safe("atualizar página", self.page.Refresh, self.page)
    end
end

function WeaverScreen:RefreshApply()
    local n = #ww_actions.pending(self.app:entries())
    if n > 0 then
        self.apply:Show()
        self.apply:SetText(self:ApplyTitle(tr("Aplicar mudanças"), tr("Sair e aplicar"), tr("Reconectar e aplicar")))
        K.set(self.apply_text, n == 1 and tr("1 mudança esperando") or tr("{1} mudanças esperando", n))
    elseif self.app.needs_reload then
        self.apply:Show()
        self.apply:SetText(self:ApplyTitle(tr("Recarregar mods"), tr("Sair e recarregar"), tr("Reconectar e recarregar")))
        K.set(self.apply_text, self.app.needs_reload)
    else
        self.apply:Hide()
        K.set(self.apply_text, "")
    end
end

function WeaverScreen:ApplyTitle(menu, leave, reconnect)
    return not self.in_world and menu or Reconnect.can() and reconnect or leave
end

function WeaverScreen:Apply()
    if self.in_world and Reconnect.can() then
        local body = Reconnect.own_world() and tr("O mundo é salvo e recomeça no mesmo lugar, já com os mods trocados, sem passar pelo menu. Quem estiver com você recarrega junto.")
            or tr("Você sai e volta para este servidor, no mesmo lugar, já com os mods trocados. Leva uns 20 segundos e não passa pelo menu.")
        if Reconnect.needs_password() then
            body = body .. " " .. tr("A senha do servidor é pedida antes.")
        end
        K.popup(tr("Reconectar e aplicar"), body, {
            { tr("Reconectar"), function() ww_actions.reconnect() end },
            { tr("Sair do mundo"), function()
                self:Close()
                ww_actions.apply()
            end },
            { tr("Cancelar") },
        })
    elseif self.in_world then
        K.confirm(tr("Sair e aplicar"), tr("O mundo é salvo e você volta ao menu com os mods já trocados. Num servidor de outra pessoa, é só entrar de novo."),
            tr("Sair do mundo"), function()
                self:Close()
                ww_actions.apply()
            end)
    else
        ww_actions.apply()
    end
end

function WeaverScreen:Close()
    if not self.closing then
        self.closing = true
        TheFrontEnd:PopScreen(self)
    end
end

function WeaverScreen:OnDestroy()
    require("ww_workshop").cancel()
    U.safe("ícones", Icons.unload)
    if self.app.screen == self then
        self.app.screen = nil
    end
    WeaverScreen._base.OnDestroy(self)
end

function WeaverScreen:OnUpdate(dt)
    if self.page == nil then
        return
    end
    -- parado no primeiro erro: repetir a cada quadro só encheria o log
    if self.page.Frame ~= nil and not U.safe("quadro da página", self.page.Frame, self.page, dt) then
        self.page.Frame = nil
    end
    self.clock = self.clock + dt
    if self.clock >= 1 then
        self.clock = 0
        if self.page.Tick ~= nil then
            U.safe("relógio da página", self.page.Tick, self.page)
        end
    end
end

function WeaverScreen:OnControl(control, down)
    if WeaverScreen._base.OnControl(self, control, down) then
        return true
    end
    if not down and control == CONTROL_MENU_START and TheInput:ControllerAttached() and self.apply:IsVisible() then
        self:Apply()
        return true
    end
    if not down and control == CONTROL_CANCEL then
        self:Close()
        TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_move")
        return true
    end
    return false
end

function WeaverScreen:GetHelpText()
    local pad = TheInput:GetControllerID()
    local help = TheInput:GetLocalizedControl(pad, CONTROL_CANCEL) .. " " .. STRINGS.UI.HELP.BACK
    if self.apply:IsVisible() then
        help = TheInput:GetLocalizedControl(pad, CONTROL_MENU_START) .. " " .. self.apply:GetText() .. "  " .. help
    end
    return help
end

K.protect(WeaverScreen)

return { WeaverScreen = WeaverScreen, PAGES = PAGES }
