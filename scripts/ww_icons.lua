-- ww_icons: carrega os ícones dos mods enquanto a tela do Weaver está aberta e
-- devolve a memória ao fechar (mesmo caminho que a tela de mods do jogo usa).

local G = require("ww_g")

local I = { loaded = {} }
local PREFIX = "MODSCREEN_WW_"

function I.load(entries)
    local names = {}
    for _, e in ipairs(entries) do
        if e.icon_atlas ~= nil and e.iconpath ~= nil and e.icon ~= nil and not I.loaded[e.name] then
            local ok = pcall(function()
                local prefab = Prefab(PREFIX .. e.name, nil, { Asset("ATLAS", e.icon_atlas), Asset("IMAGE", e.iconpath) }, nil)
                RegisterSinglePrefab(prefab)
                names[#names + 1] = prefab.name
            end)
            if ok then
                I.loaded[e.name] = true
            end
        end
    end
    if #names > 0 then
        G.call("TheSim", "LoadPrefabs", names)
    end
end

function I.unload()
    local names = {}
    for name in pairs(I.loaded) do
        names[#names + 1] = PREFIX .. name
    end
    I.loaded = {}
    if #names > 0 then
        G.call("TheSim", "UnloadPrefabs", names)
        G.call("TheSim", "UnregisterPrefabs", names)
    end
end

function I.apply(image, e, size)
    if e ~= nil and I.loaded[e.name] then
        image:SetTexture(e.icon_atlas, e.icon)
    else
        image:SetTexture("images/ui.xml", "portrait_bg.tex")
    end
    image:SetSize(size, size)
end

return I
