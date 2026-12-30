-- De ponta a ponta: o jogo (com os scripts reais) e o companheiro (Node de
-- verdade) conversando pelos arquivos de state/.

local app

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function entry(name)
    return require("ww_mods").by_name(app:entries())[name]
end

-- o companheiro trabalha e o jogo lê a resposta
local function companion()
    HOST.ww("serve", "--once")
    ENGINE.advance(3.5)
end

local function find(root, label)
    if root.onclick ~= nil and root.text ~= nil and root.text:GetString() == label and root:IsVisible() then return root end
    for _, c in pairs(root.children or {}) do
        local f = find(c, label)
        if f ~= nil then return f end
    end
end

local function click(root, label)
    local b = T.ok(find(root, label), "sem botão " .. label)
    T.ok(b:IsEnabled(), "botão desligado: " .. label)
    b.onclick()
end

T.test("o jogo percebe o companheiro", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true } })
    app = require("ww_main").app
    open_menu()
    app:open("versions")
    T.ok(not app:check_companion(), "ainda parado")
    companion()
    T.ok(app:check_companion(), "vivo depois do primeiro ciclo")
end)

T.test("criar uma versão pela tela: o jogo a enxerga sem reiniciar e troca o original por ela", function()
    app.bridge:emit("branch.create", { upstream = "workshop-1111", branch = "minha", title = entry("workshop-1111").title })
    T.ok(entry("wwb-ws1111-minha") == nil)
    companion()
    local e = T.ok(entry("wwb-ws1111-minha"), "a pasta de mods não foi relida")
    T.ok(e.title:find("[minha]", 1, true), e.title)
    T.eq(e.source, "branch")
    top():Open("versions")
    click(top(), "Usar esta")
    T.ok(KnownModIndex:IsModEnabled("wwb-ws1111-minha") and not KnownModIndex:IsModEnabled("workshop-1111"))
end)

T.test("o original atualiza: aviso na tela, união pedida pelo jogador", function()
    HOST.edit("workshop-1111", "novo.lua", "-- novidade do autor\n")
    companion()
    top():Open("versions")
    click(top(), "Unir atualização")
    click(top(), "Unir")
    companion()
    T.eq(HOST.read("../mods/wwb-ws1111-minha/novo.lua"), "-- novidade do autor\n")
    local b = app.store:read_json("shared/index.json").branches[1]
    T.eq(b.state, "clean")
end)

T.test("janela Mudanças: mostra, guarda um ponto e volta atrás", function()
    top():Open("versions")
    local s = top()
    T.ok(app.needs_reload, "a versão em uso foi unida: precisa recarregar")
    -- o botão aparece mesmo sem nenhum mod ligado ou desligado
    local A = require("ww_actions")
    local pending = A.pending
    A.pending = function() return {} end
    s:RefreshApply()
    T.ok(s.apply:IsVisible() and s.apply:GetText() == "Recarregar mods")
    A.pending = pending
    s:RefreshApply()
    HOST.edit("wwb-ws1111-minha", "extra.lua", "-- ideia minha\nlocal a = 1\n")
    click(s, "Ver mudanças")
    ENGINE.advance(0.6)
    shot("mudancas-espera")
    HOST.ww("serve", "--once")
    ENGINE.advance(1)
    T.ok(find(top(), "Guardar um ponto"))
    local view = app.store:read_json("shared/branch-view.json")
    T.eq(view.mine[1], "#extra.lua   +2 -0")
    shot("mudancas")
    app.bridge:emit("branch.commit", { folder = "wwb-ws1111-minha", message = "minha ideia" })
    HOST.ww("serve", "--once")
    HOST.edit("wwb-ws1111-minha", "extra.lua", "estragado")
    app.bridge:emit("branch.view", { folder = "wwb-ws1111-minha", req = "x" })
    HOST.ww("serve", "--once")
    view = app.store:read_json("shared/branch-view.json")
    T.eq(view.log[1].text, "minha ideia")
    TheFrontEnd:PopScreen()
    app.bridge:emit("branch.restore", { folder = "wwb-ws1111-minha", id = view.log[1].id })
    companion()
    T.eq(HOST.read("../mods/wwb-ws1111-minha/extra.lua"), "-- ideia minha\nlocal a = 1\n")
end)

T.test("companheiro parado: a janela Mudanças avisa em vez de esperar para sempre", function()
    local s = top()
    s:Open("versions")
    click(s, "Ver mudanças")
    ENGINE.advance(16)
    shot("mudancas-sem-resposta")
    TheFrontEnd:PopScreen()
end)

T.test("pedido do jogador vira tarefa; a IA conclui e ele é avisado", function()
    top():Open("ai")
    app:task("Mostrar a fase da lua", "no canto", "newmod")
    companion()
    T.ok(HOST.ww("board"):find("Mostrar a fase da lua", 1, true))
    HOST.ww("board", "set", "T-0001", "--status=done", "--summary=mod fase_da_lua criado", "--agent=codex")
    ENGINE.advance(3.5)
    local inbox = app.bridge:read_inbox()
    T.ok(inbox.items[#inbox.items].text:find("T-0001 pronta: mod fase_da_lua criado", 1, true))
    T.eq(app.bridge.seen.inbox, inbox.items[#inbox.items].id, "mostrado")
end)

-- carrega o modmain como o jogo faz, no ambiente de mods de verdade
local function load_mod(name)
    package.path = MODS_ROOT .. name .. "\\scripts\\?.lua;" .. package.path
    -- as opções são lidas antes do mod, como em ModWrangler:LoadMods
    if TheNet:GetIsServer() and not TheNet:IsDedicated() then
        KnownModIndex:SetTempModConfigData({ [name] = KnownModIndex:LoadModConfigurationOptions(name, false) })
        KnownModIndex:LoadModConfigurationOptions(name, true)
    else
        KnownModIndex:LoadModConfigurationOptions(name, not TheNet:GetIsServer())
    end
    local env = CreateEnvironment(name, false)
    env.modinfo = KnownModIndex:GetModInfo(name)
    ModManager.currentlyloadingmod = name
    ModManager:InitializeModMain(name, env, "modmain.lua")
    ModManager.currentlyloadingmod = nil
    for _, f in ipairs(ModManager.failedmods) do
        T.ok(f.name ~= name, tostring(f.error))
    end
    return env
end

T.test("mod de cliente criado por uma IA carrega e desenha", function()
    HOST.ww("new", "Fase da Lua", "--agent=codex")
    ENGINE.advance(3.5)
    local e = T.ok(entry("fase_da_lua"), "não apareceu na lista")
    T.eq(e.kind, "client")
    T.ok(not e.enabled, "nasce desligado")
    load_mod("fase_da_lua")
    local panel = require("widgets/fase_da_lua_panel")(nil)
    T.eq(panel.text:GetString(), "Funciona!")
    T.ok(next(TheInput.onkeyup.events[KEY_F7] or {}) ~= nil, "a tecla padrão (F7) não foi ligada")
    panel:Kill()
end)

T.test("mod de servidor criado por uma IA carrega e muda o item", function()
    local out = HOST.ww("new", "Tocha Longa", "--type=server", "--agent=codex")
    ENGINE.advance(3.5)
    T.ok(entry("tocha_longa"), out)
    local env = load_mod("tocha_longa")
    local fn = T.ok(env.postinitfns.PrefabPostInit.torch, "sem gancho na tocha")[1]
    local fuel = { maxfuel = 100 }
    function fuel:InitializeFuelLevel(v) self.maxfuel = v end
    TheWorld = { ismastersim = true }
    fn({ components = { fueled = fuel } })
    T.eq(fuel.maxfuel, 200)
    TheWorld.ismastersim = false
    fn({ components = {} })
    TheWorld = nil
end)

T.test("dentro de um mundo só as pastas novas são lidas", function()
    TheWorld = CreateEntity("world")
    TheWorld.state = { cycles = 3, season = "autumn", phase = "day" }
    TheWorld.ismastersim = false
    ThePlayer = CreateEntity("wilson")
    T.eq(app:context(), "world")
    local known = KnownModIndex.savedata.known_mods
    local before = known["workshop-3333"].modinfo
    -- o Steam atualizou um mod em uso: as opções dele não podem se perder agora
    HOST.edit("workshop-3333", "modinfo.lua", (HOST.read("../mods/workshop-3333/modinfo.lua"):gsub('version = "[^"]*"', 'version = "9.9"', 1)))
    HOST.ww("new", "Outro Mod", "--agent=codex")
    ENGINE.advance(3.5)
    T.ok(entry("outro_mod"), "mod novo não apareceu")
    T.ok(known["workshop-3333"].modinfo == before, "releu um mod em uso")
    TheWorld, ThePlayer = nil, nil
end)
