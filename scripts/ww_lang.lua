-- ww_lang: idioma da interface.
--
--   local tr = require("ww_lang").tr
--   tr("Ligar")                              texto simples
--   tr("{1} de {2} mods", 3, 10)             com valores; a ordem pode mudar na tradução
--
-- A chave é o próprio texto em português, sempre escrito por extenso dentro de tr("…"):
-- é assim que `ww.mjs lang` acha o que falta traduzir. As traduções ficam em
-- ww_lang/<código>.lua. Sem tradução vale o inglês; sem inglês, o português.
--
-- Carregue antes de tudo: muitos textos são montados quando o arquivo é lido, então o
-- idioma não muda no meio da sessão. Não depende de nenhum outro módulo do Weaver.

local L = {}

-- código, nome no próprio idioma; a ordem é a do seletor em Ajustes
L.LIST = {
    { "pt", "Português" }, { "en", "English" }, { "es", "Español" }, { "fr", "Français" }, { "de", "Deutsch" },
    { "it", "Italiano" }, { "pl", "Polski" }, { "ru", "Русский" }, { "ko", "한국어" }, { "zh", "简体中文" }, { "zht", "繁體中文" },
}
L.SOURCE = "pt"

local KNOWN = {}
for _, l in ipairs(L.LIST) do
    KNOWN[l[1]] = true
end

-- códigos do jogo e os que mods de tradução costumam usar
local ALIAS = {
    mex = "es", zhr = "zh", br = "pt", cn = "zh", chs = "zh", sc = "zh", tw = "zht", hk = "zht", cht = "zht", tc = "zht",
    kr = "ko", sp = "es", ger = "de", ["zh_tw"] = "zht", ["zh_hk"] = "zht", ["zh_hant"] = "zht",
}

function L.normalize(code)
    if type(code) ~= "string" then
        return nil
    end
    code = code:gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end):gsub("%-", "_")
    local short = code:match("^[a-z]+") or ""
    code = ALIAS[code] or (KNOWN[code] and code) or ALIAS[short] or short
    return KNOWN[code] and code or nil
end

-- escolha feita em Ajustes. Lido direto: ww_settings também precisa do idioma
local function chosen()
    local ok, text = pcall(function()
        local f = io.open("unsafedata/weaver.settings.json", "rb")
        local s = f:read("*a")
        f:close()
        return s
    end)
    return ok and type(text) == "string" and L.normalize(text:match('"lang":"([%a_]+)"')) or nil
end

-- idioma do jogo; se ele está em inglês, o do mod de tradução, quando há um
local function from_game()
    local loc = rawget(_G, "LOC")
    if type(loc) ~= "table" or type(loc.GetLocaleCode) ~= "function" then
        return nil
    end
    local ok, code = pcall(loc.GetLocaleCode)
    code = ok and code or nil
    if code == nil or code == "en" then
        local translator = rawget(_G, "LanguageTranslator")
        code = type(translator) == "table" and translator.defaultlang or code
    end
    return L.normalize(code) or "en"
end

local function load(code)
    if code == L.SOURCE then
        return {}
    end
    local ok, t = pcall(require, "ww_lang/" .. code)
    return ok and type(t) == "table" and t or {}
end

local texts, english = {}, {}

function L.use(code)
    L.code = code
    texts = load(code)
    english = (code == L.SOURCE or code == "en") and {} or load("en")
end

function L.tr(key, ...)
    local s = texts[key]
    if s == nil or s == "" then
        s = english[key]
        if s == nil or s == "" then
            s = key
        end
    end
    if select("#", ...) == 0 then
        return s
    end
    local args = { ... }
    return (s:gsub("{(%d)}", function(n)
        return tostring(args[tonumber(n)])
    end))
end

L.use(chosen() or from_game() or L.SOURCE)

return L
