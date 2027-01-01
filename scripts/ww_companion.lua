-- ww_companion: o que o jogo sabe do companheiro, o programa que roda fora dele. É ele que busca na Oficina, abre
-- pastas, cuida das versões de mods e fala com as IAs.
--
-- O Weaver é um mod só, o da Oficina. O companheiro cada um instala com um comando, porque um mod não pode instalar
-- programas: o jogo não deixa, e é isso que impede um mod de pôr um vírus no PC de alguém. Daqui só se abre a página.

local tr = require("ww_lang").tr
local G = require("ww_g")
local U = require("ww_util")

local C = {}

C.URL = "https://" .. U.GITHUB .. "#companion"

-- "on": rodando. "off": já rodou neste PC, mas está fechado. "none": nunca foi instalado
function C.state(app)
    local alive, _, inbox = app:check_companion()
    return alive and "on" or inbox ~= nil and "off" or "none"
end

-- A versão do companheiro, se ele ficou para trás: o mod a Steam atualiza sozinha, e ele não.
function C.old(app)
    local _, _, inbox = app:check_companion()
    local his = inbox ~= nil and type(inbox.ww) == "string" and inbox.ww or nil
    if his == nil then
        return nil
    end
    local a, b = {}, {}
    for n in his:gmatch("%d+") do a[#a + 1] = tonumber(n) end
    for n in U.VERSION:gmatch("%d+") do b[#b + 1] = tonumber(n) end
    for i = 1, 2 do -- a última parte é só conserto: as duas pontas continuam se entendendo
        if (a[i] or 0) ~= (b[i] or 0) then
            return (a[i] or 0) < (b[i] or 0) and his or nil
        end
    end
    return nil
end

function C.why(state)
    if state == "none" then
        return tr("Isto usa o companheiro, um programa à parte, nosso e gratuito. Um mod não pode instalar programas: você mesmo instala, com um comando.")
    elseif tostring(G.get("PLATFORM")):find("WIN32", 1, true) then
        return tr("O companheiro está fechado. Para ligar, abra {1} no menu Iniciar do Windows.", "Workshop Weaver")
    end
    return tr("O companheiro está fechado. Abra-o de novo para usar isto.")
end

function C.go()
    G.get("VisitURL")(C.URL)
end

-- Para um botão que precisa dele. Devolve true quando ele falta, e já explicou por quê e onde conseguir.
function C.missing(app, title, before)
    local state = C.state(app)
    if state == "on" then
        return false
    end
    require("ww_ui").popup(title or (state == "none" and tr("Falta o companheiro") or tr("O companheiro está fechado")),
        (before ~= nil and before .. "\n\n" or "") .. C.why(state),
        state == "none" and { { tr("Abrir o GitHub"), C.go }, { tr("Agora não") } } or nil, "big")
    return true
end

-- O botão das páginas que dependem dele: só aparece para quem ainda não o tem. b:For(app) decide e devolve o estado.
function C.button(parent, x, y, w)
    local b = require("ww_ui").button(parent, tr("Baixar o companheiro no GitHub"), x, y, w or 330, 40, C.go)
    b:Hide()
    function b:For(app)
        local state = C.state(app)
        if state == "none" then self:Show() else self:Hide() end
        return state
    end
    return b
end

return C
