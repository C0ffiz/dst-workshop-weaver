-- ww_hud: a única peça do Weaver que fica viva fora da tela dele. Mostra um
-- aviso curto no canto e, durante uma medição, uma etiqueta com o tempo que
-- falta. É também o relógio do mod: um OnUpdate leve, sem tarefas no mundo.

local U = require("ww_util")
local K = require("ww_ui")
local Widget = require("widgets/widget")
local Image = require("widgets/image")

local SHOW = 5
local W, H = 380, 58

local Hud = Class(Widget, function(self, app)
    Widget._ctor(self, "WeaverHud")
    self.app = app
    self.queue = {}
    self:SetHAnchor(ANCHOR_RIGHT)
    self:SetVAnchor(ANCHOR_TOP)
    self:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self:SetClickable(false)

    -- abaixo do relógio do jogo no mundo; no menu, abaixo do topo
    self.toast = self:AddChild(Widget("toast"))
    self.bg = self.toast:AddChild(Image("images/global.xml", "square.tex"))
    self.bg:SetSize(W, H)
    self.bg:SetTint(0.10, 0.07, 0.04, 0.88)
    self.mark = self.toast:AddChild(Image("images/global.xml", "square.tex"))
    self.mark:SetSize(5, H)
    self.mark:SetPosition(-W / 2 + 2, 0)
    self.text = K.text(self.toast, "", -W / 2 + 16, H / 2 - 4, { w = W - 28, h = H - 8, size = 20, wrap = true })
    self.toast:Hide()

    self.pill = self:AddChild(Widget("pill"))
    self.pill_bg = self.pill:AddChild(Image("images/global.xml", "square.tex"))
    self.pill_bg:SetSize(200, 30)
    self.pill_bg:SetTint(0.10, 0.07, 0.04, 0.8)
    self.pill_text = K.text(self.pill, "", -94, 14, { w = 188, h = 28, size = 19, align = "center", color = K.C.focus })
    self.pill:Hide()
    self:Place()
end)

function Hud:Place()
    local world = self.app:context() == "world"
    local y = world and -250 or -34
    self.toast:SetPosition(-W / 2 - 20, y)
    self.pill:SetPosition(world and -120 or -W - 130, world and y + 52 or y)
end

function Hud:Toast(text, level)
    if #self.queue >= 4 then
        table.remove(self.queue, 1)
    end
    self.queue[#self.queue + 1] = { text = U.truncate(U.one_line(text, 260), 170), level = level or "info" }
end

function Hud:OnUpdate(dt)
    self.app:Frame(dt)

    local cur = self.current
    if cur == nil and #self.queue > 0 then
        cur = table.remove(self.queue, 1)
        cur.t = 0
        self.current = cur
        local c = K.C[cur.level] or K.C.info
        self.mark:SetTint(c[1], c[2], c[3], 1)
        K.set(self.text, cur.text)
        self:Place()
        self.toast:Show()
        self:MoveToFront()
    elseif cur ~= nil then
        cur.t = cur.t + dt
        if cur.t > SHOW or (#self.queue > 0 and cur.t > 2) then
            self.current = nil
            self.toast:Hide()
        end
    end

    local pill = self.app:pill_text()
    if pill ~= self.pill_shown then
        self.pill_shown = pill
        if pill == nil then
            self.pill:Hide()
        else
            self:Place()
            K.set(self.pill_text, pill)
            self.pill:Show()
        end
    end
end

return Hud
