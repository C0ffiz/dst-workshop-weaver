-- ww_session: a sessão da conta Klei e a tela preta ao trocar de mundo.
--
-- Para entrar nas cavernas (ou voltar delas), o jogo pergunta aos servidores da Klei o
-- endereço do outro mundo, e a pergunta vai com a sessão da conta. O motor confere a
-- sessão de 30 em 30 minutos; se ela caiu ("Account Failed (6): E_INVALID_TOKEN" no
-- log), ele a joga fora e não entra de novo sozinho. Dentro do mundo tudo segue normal,
-- mas a próxima troca recebe um endereço vazio ("migration info: |0") e a tela fica
-- preta para sempre: o jogo não mostra erro nem dá saída.
--
-- Aqui: (1) se a sessão caiu, chama a mesma função que o menu do jogo chama ao abrir;
-- (2) se a tela travar preta numa troca de mundo, abre uma janela com saída.
-- Nunca lemos a sessão em si (GetToken): só se ela existe.

local tr = require("ww_lang").tr
local U = require("ww_util")
local G = require("ww_g")

local Session = {}
Session.__index = Session

local TICK = 1
local RETRY = { 60, 120, 300 }  -- espera depois de cada falha; a última se repete
local ANSWER = 30               -- quanto esperar a Klei responder
local SETTLE = 15               -- jogo normal depois da tentativa = ela não fez mal
local MAX_TRIALS = 2            -- tentativas seguidas que o jogo não sobreviveu
Session.BLACK_LOST = 12         -- uma troca normal leva de 10 a 20 s, mas sem sessão ela não acontece
Session.BLACK = 45

function Session.new(app)
    return setmetatable({ app = app, t = 0, tries = 0, wait = 0, black = 0 }, Session)
end

local function account()
    return G.call("TheFrontEnd", "GetAccountManager")
end

local function in_world()
    return G.get("TheWorld") ~= nil
end

-- "ok", "lost" (caiu), "busy" (falando com a Klei) ou "off" (jogo offline, nada a vigiar)
function Session:State()
    local am = account()
    if am == nil or G.call("TheFrontEnd", "GetIsOfflineMode") == true then
        return "off"
    elseif G.call(am, "IsWaitingForResponse") == true then
        return "busy"
    end
    local has = G.call(am, "HasAuthToken")
    if has == true and not self.refused then
        self.seen = true
        return "ok"
    elseif has == nil then
        return "off"
    end
    return (self.seen or self.refused or in_world() and G.call("TheNet", "IsOnlineMode") == true) and "lost" or "off"
end

-- O motor avisa aqui cada resposta da conta. Serve para o caso em que a Klei recusou a
-- sessão (ao entrar num servidor, por exemplo) e o jogo ainda não a jogou fora.
function Session:OnAccountEvent(success, code, message)
    if success == true then
        self.refused = nil
    elseif success == false and tostring(message):find("_TOKEN", 1, true) then
        self.refused = true
    end
end

function Session:Listen()
    local register = G.get("RegisterOnAccountEventListener")
    if type(register) == "function" then
        register({ OnAccountEvent = function(_, ...)
            U.safe("conta", self.OnAccountEvent, self, ...)
        end })
    end
end

-- duas tentativas seguidas em que o jogo não chegou vivo ao fim: só avisa
function Session:Blocked()
    return self.app.settings:get("session_trial") >= MAX_TRIALS
end

-- asked: o jogador apertou o botão, então ouve a resposta de qualquer jeito
function Session:Renew(asked)
    local am = account()
    local state = self:State()
    if am == nil or self.trying ~= nil or state == "busy" or state == "off" then
        return false
    end
    local s = self.app.settings
    s:set("session_trial", asked and 1 or s:get("session_trial") + 1)
    self.trying = { t = 0, asked = asked, lost = state == "lost" }
    self.settle = nil
    -- o mesmo pedido de screens/redux/mainscreen.lua
    G.call(am, "Login", "Client Login")
    return true
end

local function lost_text()
    return tr("A sessão da sua conta Klei expirou. Antes de ir para as cavernas ou voltar delas, saia para o menu e entre no servidor de novo.")
end

function Session:Finish(ok)
    local was = self.trying
    self.trying = nil
    self.settle = SETTLE
    if ok then
        self.tries, self.wait, self.warned = 0, 0, nil
        if was.lost then
            self.app.bridge:event("session.renewed", {})
        end
        if was.asked or in_world() and was.lost then
            self.app:toast(tr("Sessão da conta Klei renovada."), "ok")
        end
        return
    end
    self.tries = self.tries + 1
    self.wait = RETRY[math.min(self.tries, #RETRY)]
    if was.asked then
        self.app:toast(tr("A Klei não respondeu. Tente de novo daqui a pouco."), "bad")
    else
        self:Warn()
    end
end

function Session:Warn()
    if not self.warned and in_world() then
        self.warned = true
        self.app.bridge:event("session.lost", {})
        self.app:toast(lost_text(), "warn")
    end
end

function Session:Tick(dt)
    local state = self:State()
    if self.trying ~= nil then
        self.trying.t = self.trying.t + dt
        if state == "ok" and self.trying.t >= 2 then
            self:Finish(true)
        elseif state ~= "busy" and self.trying.t >= 5 or self.trying.t >= ANSWER then
            self:Finish(false)
        end
        return
    end
    if self.settle ~= nil then
        self.settle = self.settle - dt
        if self.settle <= 0 then
            self.settle = nil
            self.app.settings:set("session_trial", 0)
        end
    end
    if state == "ok" then
        self.warned, self.wait, self.tries = nil, 0, 0
    elseif state == "lost" and (G.get("ThePlayer") ~= nil or not in_world()) then
        self.wait = self.wait - dt
        if self.wait > 0 then
            return
        end
        if self.app.settings:get("renew_session") and not self:Blocked() then
            self:Renew()
        else
            self:Warn()
        end
    end
end

-- Tela preta: o personagem saiu do mundo, a tela apagou e nada mais aconteceu.
function Session:Watch(dt)
    local fe = G.get("TheFrontEnd")
    if fe == nil or not in_world() then
        return
    end
    if G.get("ThePlayer") ~= nil then
        self.played, self.black = true, 0
        return
    end
    if not self.played or fe:GetActiveScreen() ~= nil or fe:GetFadeLevel() < 1 or G.get("PerformingRestart") then
        self.black = 0
        return
    end
    self.black = self.black + dt
    local lost = self:State() == "lost"
    if self.black >= (lost and Session.BLACK_LOST or Session.BLACK) then
        self.black = 0
        self:Rescue(lost)
    end
end

function Session:Rescue(lost)
    self.app.bridge:event("world.stuck", { session = lost and "lost" or "ok" })
    local fe = G.get("TheFrontEnd")
    local again = tr("Volte ao menu e entre no servidor de novo: o seu personagem continua no lugar para onde estava indo.")
    require("ww_ui").popup(tr("A troca de mundo não terminou"),
        (lost and tr("A sessão da sua conta Klei expirou, e sem ela o jogo não acha o outro mundo do servidor.")
            or tr("O outro mundo do servidor ainda não respondeu. Você pode esperar mais um pouco.")) .. "\n\n" .. again, {
            { tr("Voltar ao menu"), function() G.get("DoRestart")(false) end },
            { tr("Esperar mais"), function() fe:SetFadeLevel(1) end },
        }, "big")
    -- como em OnNetworkDisconnect: a janela só aparece quando a tela clareia
    fe:Fade(G.get("FADE_IN"), 0.25)
end

function Session:Frame(dt)
    self.t = self.t + dt
    if self.t >= TICK then
        local passed = self.t
        self.t = 0
        self:Tick(passed)
        self:Watch(passed)
    end
end

return Session
