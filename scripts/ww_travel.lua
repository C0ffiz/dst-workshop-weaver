-- ww_travel: o carregamento das trocas de mundo e de servidor.
--
-- É a tela de carregamento do próprio jogo, acesa desde o clique até ele entrar no mundo: uma só, com a mesma imagem do começo ao
-- fim, porque o jogo passa a imagem de um recomeço dos scripts para o outro. Sozinha ela se esconde no primeiro quadro quando a
-- tela não está escurecida (LoadingWidget:KeepAlive), e num mundo ela nunca está. Sem ela, quem clicava em "Ir" ficava um minuto
-- olhando o mundo antigo, parado, e clicava de novo: cada clique recomeçava tudo.
-- Nossa é só a linha que diz a etapa. Sem tempo previsto: varia demais de um PC para outro.

local G = require("ww_g")
local U = require("ww_util")
local K = require("ww_ui")
local Screen = require("widgets/screen")
local TEMPLATES = require("widgets/redux/templates")

local M = {}
local screen, trip = nil, 0
local line -- a etapa, escrita na tela do jogo

-- Com o motor acelerado (StarveJIT, à parte) o jogo pode desenhar centenas de quadros por segundo, e tira o processador dos
-- programas do mundo que está ligando. Com 30 quadros durante a espera, eles ligaram em 46 s em vez de 66 (31/12/2026).
local QUIET = 30
local before
local function quiet(on)
    local e = rawget(_G, "starvejit")
    if type(e) ~= "table" or type(e.set_target_fps) ~= "function" or type(e.client_fps_status) ~= "function" then
        return
    end
    pcall(function()
        if on and before == nil then
            local fps = e.client_fps_status().target_fps
            if type(fps) == "number" and (fps <= 0 or fps > QUIET) and e.set_target_fps(QUIET) == true then
                before = fps
            end
        elseif not on and before ~= nil then
            e.set_target_fps(before)
            before = nil
        end
    end)
end

-- acende (ou apaga) uma peça de carregamento do jogo. KeepAlive sem argumento: acesa, sem olhar se a tela está escura
local function lit(widget) widget:KeepAlive() end
local function light(widget, on)
    if widget == nil then
        return
    elseif on then
        widget.OnUpdate = lit
        widget:SetEnabled(true)
        widget:StartUpdating()
    elseif rawget(widget, "OnUpdate") == lit then -- o Otimizador do Cliente também a acende, ao carregar: a dele fica
        widget.OnUpdate = nil
        widget:SetEnabled(false)
    end
end

local function step() return screen ~= nil and screen.steps[screen.at] or nil end

local function can_cancel()
    local s = step()
    return s ~= nil and s.cancel == true and screen.on_cancel ~= nil
end

local function show(on)
    local g = G.get("global_loading_widget")
    -- a imagem é enfeite: um erro nela não pode parar a troca no meio
    U.safe("tela de carregamento", light, g, on)
    U.safe("aviso de cancelar", light, G.get("cancel_tip"), on and can_cancel())
    if line ~= nil then
        line:Kill()
        line = nil
    end
    local text = screen ~= nil and screen.text or nil
    if g ~= nil and on and text ~= nil then
        local at = g.loading_widget:GetPosition() -- embaixo do "Carregando..." dele
        line = K.text(g, text, at.x - 125, at.y - 20, { font = CHATFONT_OUTLINE, size = 24, w = 760, h = 32 })
    end
end

-- Fica à frente de tudo: nenhum clique ou tecla passa para o que está atrás. Se outra janela abrir por cima (um aviso do jogo, a
-- senha), o carregamento sai da frente dela e volta depois.
local Travel = Class(Screen, function(self, o)
    Screen._ctor(self, "WeaverTravel")
    self.black = self:AddChild(TEMPLATES.BackgroundTint(1))
    self.steps, self.on_cancel, self.at = o.steps, o.cancel, 0
end)

function Travel:Step(i)
    if self.steps[i] ~= nil and i > self.at then
        self.at, self.text = i, self.steps[i][1]
        quiet(self.steps[i].quiet == true)
        show(true)
    end
end

function Travel:OnBecomeActive()
    Travel._base.OnBecomeActive(self)
    if self == screen then
        show(true)
    end
end

function Travel:OnBecomeInactive()
    Travel._base.OnBecomeInactive(self)
    show(false)
end

function Travel:OnControl(control, down)
    if control == CONTROL_CANCEL and not down and self == screen and can_cancel() then
        M.cancel()
    end
    return true
end
function Travel:OnRawKey() return true end

K.protect(Travel)

------------------------------------------------------------------

function M.busy() return screen ~= nil end

-- Mantém acesa a tela com que o jogo chegou ao menu, enquanto não chega a hora do start.
function M.cover() show(true) end

-- o = { steps = { { texto, cancel = dá para desistir, quiet = só se espera }, ... }, cancel = função ou nil }
function M.start(o)
    if screen ~= nil then
        return false
    end
    trip = trip + 1
    screen = Travel(o)
    G.get("TheFrontEnd"):PushScreen(screen)
    screen:Step(1)
    return true
end

function M.step(i)
    if screen ~= nil then
        screen:Step(i)
    end
end

function M.stop()
    trip = trip + 1
    quiet(false)
    if screen ~= nil then
        local s = screen
        screen = nil
        G.get("TheFrontEnd"):PopScreen(s)
    end
    show(false)
end

function M.cancel()
    local fn = screen ~= nil and screen.on_cancel or nil
    if fn ~= nil then
        trip = trip + 1 -- o que estava marcado para depois não acontece mais
        screen.on_cancel = nil
        M.later(.1, fn)
    end
end

function M.say(text)
    if screen ~= nil then
        screen.text = text
        show(true)
    end
end

-- faz depois, se a viagem ainda for a mesma
function M.later(seconds, fn)
    local mine = trip
    G.get("staticScheduler"):ExecuteInTime(seconds, function()
        if mine == trip then
            U.safe("trocar de mundo", fn)
        end
    end)
end

return M
