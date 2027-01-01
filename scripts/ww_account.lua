-- ww_account: a sessão da conta Klei. Sem ela o jogo não entra em servidor nenhum nem troca de mundo.
--
-- A Klei aceita uma sessão por conta: outro programa que entre na mesma conta derruba a do jogo. O motor só
-- percebe na conferência de 30 em 30 minutos, e dentro de um mundo não entra de novo sozinho.
--
-- Entrar de novo só funciona no menu ou depois de sair do servidor (TheNet:Disconnect). Com um mundo aberto o
-- motor joga fora a resposta da Klei, mesmo boa: "Ignored: [200] Account Communication Success (3)" no log.
-- Visto em 01/01/2027, no jogo 770015: 11 tentativas seguidas ignoradas numa partida.
-- Nunca lemos a sessão em si (GetToken): só se ela existe.

local U = require("ww_util")
local G = require("ww_g")

local M = {}

local STEP = .25
M.ANSWER = 15 -- quanto esperar a Klei responder

local seen, refused, answered

local function account()
    return G.call("TheFrontEnd", "GetAccountManager")
end

-- "ok", "lost" (caiu), "busy" (falando com a Klei) ou "off" (jogo offline, nada a vigiar).
-- "ok" não é garantia: a sessão pode ter caído depois da última conferência do motor.
function M.state()
    local am = account()
    if am == nil or G.call("TheFrontEnd", "GetIsOfflineMode") == true then
        return "off"
    elseif G.call(am, "IsWaitingForResponse") == true then
        return "busy"
    end
    local has = G.call(am, "HasAuthToken")
    if has == true and not refused then
        seen = true
        return "ok"
    elseif has == nil then
        return "off"
    end
    return (seen or refused or G.get("TheWorld") ~= nil and G.call("TheNet", "IsOnlineMode") == true) and "lost" or "off"
end

-- O motor avisa aqui cada resposta da conta. Serve para o caso em que a Klei recusou a
-- sessão (ao entrar num servidor, por exemplo) e o jogo ainda não a jogou fora.
local function heard(success, _, message)
    answered = true
    if success == true then
        refused = nil
    elseif success == false and tostring(message):find("_TOKEN", 1, true) then
        refused = true
    end
end

function M.listen()
    local register = G.get("RegisterOnAccountEventListener")
    if type(register) == "function" then
        register({ OnAccountEvent = function(_, ...) U.safe("conta", heard, ...) end })
    end
end

-- Entra de novo na conta, com o mesmo pedido de screens/redux/mainscreen.lua, e chama done(deu certo).
-- Só no menu ou já fora do servidor (ver acima). Se o motor ainda guarda uma sessão, o pedido só a confere (resposta
-- 6): recusada, ele a joga fora, e é o pedido seguinte que entra de verdade (resposta 3).
function M.login(done)
    local am = account()
    if am == nil or M.state() == "off" then
        return done(false)
    end
    local t, old = 0, false
    local function ask()
        t, answered, old = 0, false, not old and G.call(am, "HasAuthToken") == true
        if G.call(am, "IsWaitingForResponse") ~= true then
            G.call(am, "Login", "Client Login")
        end
    end
    local function check()
        t = t + STEP
        local busy = G.call(am, "IsWaitingForResponse") == true
        if t < M.ANSWER and (busy or not answered and t < 2) then
            return G.get("staticScheduler"):ExecuteInTime(STEP, function() U.safe("conta", check) end)
        end
        local ok = not busy and G.call(am, "HasAuthToken") == true and not refused
        if not ok and not busy and old then -- era só a conferência da velha
            ask()
            return G.get("staticScheduler"):ExecuteInTime(STEP, function() U.safe("conta", check) end)
        end
        done(ok)
    end
    ask()
    G.get("staticScheduler"):ExecuteInTime(STEP, function() U.safe("conta", check) end)
end

return M
