-- ww_settings: ajustes feitos dentro do jogo (settings.json).
-- Valem na hora, sem reabrir o jogo; o modinfo só guarda o essencial para o
-- primeiro uso (tecla e botão do menu). Não depende do motor.

local U = require("ww_util")

local S = {}
S.__index = S
S.FILE = "settings.json"

S.DEFAULTS = {
    key = 0,               -- 0 = usa a tecla escolhida na configuração do mod
    notify = true,         -- avisos discretos no canto da tela
    check_updates = true,  -- procurar versões novas ao abrir o menu
    auto_update = false,   -- pedir a atualização sem perguntar
    measure_seconds = 30,
    deep_profile = false,  -- amostragem da pilha nas medições
    census_radius = 30,
    lang = "auto",         -- "auto" segue o jogo; quem lê é ww_lang, ao carregar
    hide_mods = false,     -- esconder o botão "Mods" do menu principal
    renew_session = true,  -- renovar a sessão da conta Klei quando ela cai (ver ww_session)
    session_trial = 0,     -- renovações que o jogo ainda não mostrou ter aguentado
    dev_channel = false,   -- deixa IAs rodarem Lua no seu jogo (ver ww_dev)
}

S.LIMITS = { measure_seconds = { 10, 300 }, census_radius = { 10, 80 } }

local function clamp(k, v)
    local l = S.LIMITS[k]
    return l ~= nil and math.max(l[1], math.min(l[2], v)) or v
end

function S.new(fs)
    local s = setmetatable({ fs = fs, v = {} }, S)
    s:load()
    return s
end

function S:load()
    local saved = {}
    local text = self.fs:read(S.FILE)
    if text ~= nil and U.trim(text) ~= "" then
        local ok, t = pcall(U.json_decode, text)
        if ok and type(t) == "table" then
            saved = t
        end
    end
    self.v = {}
    for k, default in pairs(S.DEFAULTS) do
        -- tipo errado no arquivo (edição à mão) volta ao padrão
        if type(saved[k]) == type(default) then
            self.v[k] = clamp(k, saved[k])
        else
            self.v[k] = default
        end
    end
end

function S:get(k)
    return self.v[k]
end

function S:set(k, value)
    if S.DEFAULTS[k] == nil or type(value) ~= type(S.DEFAULTS[k]) then
        return false, "ajuste desconhecido: " .. tostring(k)
    end
    value = clamp(k, value)
    if self.v[k] == value then
        return true
    end
    self.v[k] = value
    return self.fs:write(S.FILE, U.json_encode(self.v))
end

return S
