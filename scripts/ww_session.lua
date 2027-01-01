-- ww_session: a tela preta ao trocar de mundo.
--
-- Para entrar nas cavernas (ou voltar delas), o jogo pergunta aos servidores da Klei o endereço do outro mundo,
-- e a pergunta vai com a sessão da conta. Se ela caiu (ver ww_account), a resposta vem vazia ("migration info: |0"
-- no log) e a tela fica preta para sempre: o jogo não mostra erro nem dá saída.
--
-- Numa troca que deu certo, estes scripts nem existem mais 1 ou 2 segundos depois: o jogo os recomeça. Por isso,
-- se a tela continua preta, a troca morreu. Aí o Weaver sai do servidor, entra na conta de novo e volta ao
-- servidor, que manda o personagem para onde ele estava indo. Sem o menu. Se não der, abre uma janela com saída.

local tr = require("ww_lang").tr
local U = require("ww_util")
local G = require("ww_g")
local Account = require("ww_account")
local Reconnect = require("ww_reconnect")
local Travel = require("ww_travel")

local Session = {}
Session.__index = Session

local TICK = 1
local HOME = 60                 -- de quanto em quanto tempo anotar por onde se volta a este servidor
local RETRY = { 60, 120, 300 }  -- no menu: espera depois de cada falha; a última se repete
Session.BLACK_LOST = 4          -- o motor já sabe que não há sessão: a troca não tem como dar certo
Session.BLACK = 8               -- a pergunta à Klei falha em 2 ou 3 s, com as repetições do motor
Session.BLACK_OTHER = 45        -- a tela escureceu por outro motivo (o servidor recomeçando o mundo)

function Session.new(app)
    return setmetatable({ app = app, t = 0, tries = 0, wait = 0, black = 0, t_home = HOME - 6 }, Session)
end

local function in_world()
    return G.get("TheWorld") ~= nil
end

local function lost_text()
    return tr("A sessão da sua conta Klei expirou. Antes de ir para as cavernas ou voltar delas, saia para o menu e entre no servidor de novo.")
end

-- No menu o motor aceita entrar de novo na hora.
function Session:Renew(asked)
    if in_world() or self.trying or Account.state() == "busy" or Account.state() == "off" then
        return false
    end
    self.trying = true
    Account.login(function(ok)
        self.trying = nil
        if ok then
            self.tries, self.wait = 0, 0
            self.app.bridge:event("session.renewed", {})
        else
            self.tries = self.tries + 1
            self.wait = RETRY[math.min(self.tries, #RETRY)]
        end
        if asked then
            self.app:toast(ok and tr("Sessão da conta Klei renovada.") or tr("A Klei não respondeu. Tente de novo daqui a pouco."), ok and "ok" or "bad")
        end
    end)
    return true
end

function Session:Tick(dt)
    local state = Account.state()
    if self.trying then
        return
    elseif state == "ok" then
        self.warned, self.wait, self.tries = nil, 0, 0
    elseif state ~= "lost" then
        return
    elseif not in_world() then
        self.wait = self.wait - dt
        if self.wait <= 0 and self.app.settings:get("renew_session") then
            self:Renew()
        end
    elseif G.get("ThePlayer") ~= nil and not self.warned then
        self.warned = true
        self.app.bridge:event("session.lost", {})
        if not (self.app.settings:get("renew_session") and self.home ~= nil) then -- senão, a troca de mundo se resolve sozinha
            self.app:toast(lost_text(), "warn")
        end
    end
end

-- Tela preta: o personagem saiu do mundo, a tela apagou e nada mais aconteceu.
function Session:Watch(dt)
    local fe, world = G.get("TheFrontEnd"), G.get("TheWorld")
    if fe == nil or world == nil then
        return
    end
    if G.get("ThePlayer") ~= nil then
        self.played, self.black = true, 0
        self.t_home = self.t_home + dt
        if self.t_home >= HOME then -- depois que a conexão cai, o jogo já não sabe dizer
            self.t_home = 0
            self.home = Reconnect.home()
        end
        return
    end
    if not self.played or fe:GetActiveScreen() ~= nil or fe:GetFadeLevel() < 1 or G.get("PerformingRestart") then
        self.black = 0
        return
    end
    self.black = self.black + dt
    local lost = Account.state() == "lost"
    if self.black >= (world.isdeactivated and Session.BLACK_OTHER or lost and Session.BLACK_LOST or Session.BLACK) then
        self.black = 0
        self:Stuck(lost)
    end
end

function Session:Stuck(lost)
    self.app.bridge:event("world.stuck", { session = lost and "lost" or "ok" })
    if self.home ~= nil and not self.recovered and self.app.settings:get("renew_session") then
        self.recovered = true -- uma vez: se der certo, estes scripts acabam aqui
        return self:Recover(lost)
    end
    self:Rescue(lost)
end

function Session:Recover(lost)
    print("[WW] a troca de mundo parou no meio; entrando na conta e no servidor de novo")
    Reconnect.recover(self.home, function()
        print("[WW] não deu para voltar ao servidor sozinho")
        G.get("TheFrontEnd"):SetFadeLevel(1)
        self:Rescue(lost)
    end)
end

function Session:Rescue(lost)
    local fe = G.get("TheFrontEnd")
    local again = tr("O seu personagem continua no lugar para onde estava indo: é só entrar no servidor de novo.")
    local other = { tr("Esperar mais"), function() fe:SetFadeLevel(1) end }
    if self.home ~= nil then
        other = { tr("Reconectar"), function() self:Recover(lost) end }
    end
    require("ww_ui").popup(tr("A troca de mundo não terminou"),
        (lost and tr("A sessão da sua conta Klei expirou, e sem ela o jogo não acha o outro mundo do servidor.")
            or tr("O outro mundo do servidor não respondeu.")) .. "\n\n" .. again, {
            { tr("Voltar ao menu"), function() G.get("DoRestart")(false) end },
            other,
        }, "big")
    -- como em OnNetworkDisconnect: a janela só aparece quando a tela clareia
    fe:Fade(G.get("FADE_IN"), 0.25)
end

function Session:Frame(dt)
    self.t = self.t + dt
    if self.t >= TICK then
        local passed = self.t
        self.t = 0
        if not Travel.busy() then
            self:Tick(passed)
            self:Watch(passed)
        end
    end
end

return Session
