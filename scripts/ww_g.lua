-- ww_g: único lugar por onde o Weaver toca nos globais do jogo.
--
-- Por que existe: modmain.lua roda num ambiente próprio (com GLOBAL, sem pcall),
-- mas tudo que vem de require() roda no _G real, onde NÃO existe GLOBAL e o
-- strict.lua do jogo transforma "ler um global que não foi declarado" em erro
-- fatal. Ler `GLOBAL` aqui dentro foi o que derrubava o jogo na v0.1.
-- rawget/rawset passam por fora do strict: global ausente vira nil.

local M = { overrides = nil }

-- G.get("TheNet") → valor ou nil, nunca erro
function M.get(name)
    local o = M.overrides
    if o ~= nil and o[name] ~= nil then
        return o[name]
    end
    return rawget(_G, name)
end

function M.set(name, value)
    rawset(_G, name, value)
end

-- só para os testes: troca objetos do motor por falsos
function M.bind(t)
    M.overrides = t
end

-- chama obj:metodo(...) se existir; devolve nil em qualquer falha
function M.call(obj, method, ...)
    if type(obj) == "string" then
        obj = M.get(obj)
    end
    if obj == nil then
        return nil
    end
    local ok, fn = pcall(function() return obj[method] end)
    if not ok or type(fn) ~= "function" then
        return nil
    end
    local r = { pcall(fn, obj, ...) }
    if not r[1] then
        return nil
    end
    return unpack(r, 2, 6)
end

function M.in_world()
    return M.get("TheWorld") ~= nil and M.get("ThePlayer") ~= nil
end

function M.app_version()
    return tostring(M.get("APP_VERSION") or "")
end

-- relógio em segundos com a melhor resolução disponível: `walltime` é o relógio
-- do executável (o scripts/profiler.lua do jogo usa o mesmo).
function M.clock()
    local w = rawget(_G, "walltime")
    if type(w) == "function" then
        return w
    end
    return os.clock
end

-- texto dito ao jogador no chat local (só ele vê)
function M.say(text)
    local player = M.get("ThePlayer")
    local hud = player ~= nil and player.HUD or nil
    local chat = M.get("ChatHistory")
    if hud ~= nil and chat ~= nil and type(chat.AddToHistory) == "function" then
        local types = M.get("ChatTypes")
        if types ~= nil and types.Message ~= nil then
            return pcall(chat.AddToHistory, chat, types.Message, nil, nil, "Weaver", tostring(text), { 0.9, 0.75, 0.4, 1 })
        end
    end
    return false
end

return M
