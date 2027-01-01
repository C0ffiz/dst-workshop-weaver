-- Versões novas. A consulta do jogo só traz os mods enviados pelo programa da Klei; dos outros, GetWorkshopVersion
-- devolve "" para sempre. Aqui o 1111 é um desses, e o 2222 é um comum que já tem versão nova.

local app, said

local function top() return TheFrontEnd:GetActiveScreen() end
local function heard(text)
    for _, s in ipairs(said) do if s:find(text, 1, true) then return true end end
    return false
end
local function asked(name)
    local n = 0
    for _, x in ipairs(ENGINE.updated) do if x == name then n = n + 1 end end
    return n
end
-- o que a Steam faz: troca os arquivos por baixo do jogo
local function steam_writes(mod, from, to)
    HOST.edit(mod, "modinfo.lua", (HOST.read("../mods/" .. mod .. "/modinfo.lua"):gsub('version = "' .. from .. '"', 'version = "' .. to .. '"', 1)))
end
local function version(mod) return KnownModIndex:GetModInfo(mod).version end

local function menu(auto)
    app.settings:set("auto_update", auto)
    ENGINE.updated, said, app.asked, app.t_menu = {}, {}, {}, 0
    if TheFrontEnd == nil then open_menu() else app.menu_check = 4 end -- de volta ao menu
end

T.test("com \"atualizar sozinho\", pergunta à Steam pelos que o jogo não lista, e só por eles", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true } })
    app = require("ww_main").app
    said = {}
    local toast = app.toast
    app.toast = function(self, text, kind) said[#said + 1] = tostring(text) return toast(self, text, kind) end
    menu(true)
    ENGINE.advance(6)
    T.eq(#ENGINE.updated, 0, "a consulta do jogo ainda não respondeu: não dá para saber quem falta")
    ENGINE.ws_versions["workshop-2222"], ENGINE.ws_versions["workshop-3333"] = "2.2", "3.0"
    ENGINE.advance(2)
    T.eq(asked("workshop-1111") .. asked("workshop-2222") .. asked("workshop-3333"), "110", "o que já está em dia fica quieto")
    T.ok(heard("pedidas ao Steam: 1"), "o aviso conta só o que tem versão nova: " .. table.concat(said, " | "))
end)

T.test("a versão nova chega: lê só aquele mod, e avisa uma vez", function()
    said = {}
    local reread, all = {}, 0
    local one, every = KnownModIndex.UpdateSingleModInfo, KnownModIndex.UpdateModInfo
    KnownModIndex.UpdateSingleModInfo = function(self, name) reread[#reread + 1] = name return one(self, name) end
    KnownModIndex.UpdateModInfo = function(...) all = all + 1 return every(...) end
    steam_writes("workshop-1111", "1.0.0", "1.0.1")
    ENGINE.advance(2.1)
    T.eq(#said, 0, "espera ter certeza de que a Steam acabou de gravar")
    ENGINE.advance(2.1)
    T.ok(heard("foi atualizado para a versão 1.0.1"), table.concat(said, " | "))
    T.eq(version("workshop-1111"), "1.0.1")
    T.eq(table.concat(reread, " ") .. " " .. all, "workshop-1111 0", "reler todos os mods daria uma travadinha")
    ENGINE.advance(70)
    T.eq(#said, 1, "mais avisos: " .. table.concat(said, " | "))
    T.eq(next(app.asked), nil, "não fica de olho para sempre")
    KnownModIndex.UpdateSingleModInfo, KnownModIndex.UpdateModInfo = one, every
end)

T.test("modinfo pela metade não desliga o mod", function()
    menu(true)
    ENGINE.advance(6)
    local good = HOST.read("../mods/workshop-1111/modinfo.lua")
    HOST.edit("workshop-1111", "modinfo.lua", good:sub(1, math.floor(#good / 2)) .. "\n= {")
    T.ok(app.asked["workshop-1111"] ~= nil, "não está de olho nele")
    ENGINE.advance(5)
    T.ok(KnownModIndex:IsModEnabled("workshop-1111") and not KnownModIndex:IsModKnownBad("workshop-1111"), "desligou")
    T.ok(not heard("foi atualizado"), table.concat(said, " | "))
    HOST.edit("workshop-1111", "modinfo.lua", good)
end)

T.test("desligado: não pede nada sozinho, e os botões pedem", function()
    menu(false)
    ENGINE.advance(8)
    T.eq(#ENGINE.updated, 0)
    T.ok(heard("tem versão nova"), "continua avisando do que o jogo conhece")
    app:open("workshop")
    shot("atualizar-oficina")
    ENGINE.ws_versions["workshop-2222"] = "2.1"
    app:entries(true)
    top():Changed()
    shot("atualizar-oficina-em-dia")
    app:open("mods")
    top().page:Select("workshop-1111")
    shot("atualizar-mod")
    said = {}
    app:do_update({ top().page.entry })
    T.eq(asked("workshop-1111"), 1)
    ENGINE.advance(25)
    T.ok(heard("não trouxe versão nova"), "quem pediu precisa saber: " .. table.concat(said, " | "))
end)

T.test("sem resposta da consulta, pergunta assim mesmo depois de um tempo", function()
    ENGINE.ws_versions = {}
    menu(true)
    ENGINE.advance(18)
    T.eq(#ENGINE.updated, 0)
    ENGINE.advance(4)
    T.eq(#ENGINE.updated, 3, "quem só tem mods assim nunca veria a consulta responder")
end)

T.test("o próprio Weaver: lê tudo o que falta antes de pedir a versão nova dele", function()
    local Mods = require("ww_mods")
    local name, known, folder = Mods.weaver_name, KnownModIndex.GetModInfo, "workshop-3866393074"
    Mods.weaver_name = folder
    local dirs = getmetatable(TheSim).__index.GetModDirectoryNames
    getmetatable(TheSim).__index.GetModDirectoryNames = function(...) local r = dirs(...) r[#r + 1] = folder return r end
    KnownModIndex.GetModInfo = function(self, n) return known(self, n == folder and name or n) end
    ENGINE.updated = {}
    for m in pairs(package.loaded) do
        if tostring(m):find("^ww_pages/") or m == "ww_changes" or m == "ww_profiles" then package.loaded[m] = nil end
    end
    local list = require("ww_actions").unlisted(app:entries(true))
    require("ww_actions").update(list)
    T.ok(asked(folder) == 1, "não perguntou por ele mesmo")
    local read, late = require, {}
    require = function(m) if package.loaded[m] == nil and m:find("^ww_") then late[#late + 1] = m end return read(m) end
    app:open("mods")
    for _, p in ipairs(read("ww_screen").PAGES) do top():Open(p.id) end
    require = read
    T.eq(table.concat(late, " "), "", "misturaria duas versões")
    Mods.weaver_name, KnownModIndex.GetModInfo, getmetatable(TheSim).__index.GetModDirectoryNames = name, known, dirs
    app:entries(true)
end)

T.test("dentro de um mundo não pergunta: os arquivos do mod estão em uso", function()
    local G = require("ww_g")
    local get = G.get
    G.get = function(n) if n == "TheWorld" then return {} end return get(n) end
    T.eq(#require("ww_actions").unlisted(app:entries()), 0)
    app.asked = { ["workshop-1111"] = { title = "x", from = "0" } }
    app.asked_age = 0
    app:check_asked()
    G.get = get
    T.eq(next(app.asked), nil)
    T.eq(T.logged("[WW] ERRO"), nil)
end)
