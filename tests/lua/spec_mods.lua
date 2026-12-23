-- Testes de scripts/ww_mods.lua
local Mods = require("ww_mods")

local function entry(name, extra)
    local e = {
        name = name, title = name, kind = "server", style = "server_only",
        enabled = false, source = Mods.source(name), version = "1.0",
        ws_version = "", tags = {}, groups = {}, order = 0, fav = false, hidden = false,
    }
    for k, v in pairs(extra or {}) do
        e[k] = v
    end
    return e
end

T.test("mods: origem pelo nome da pasta", function()
    T.eq(Mods.source("workshop-345692228"), "workshop")
    T.eq(Mods.source("wwb-ws345692228-meu"), "branch")
    T.eq(Mods.source("claude_bridge"), "local")
    T.eq(Mods.source("dst-workshop-weaver"), "weaver")
    T.ok(Mods.is_workshop("workshop-1") and not Mods.is_workshop("ws-1") and not Mods.is_workshop(nil))
    T.eq(Mods.workshop_id("workshop-123"), "123")
    T.eq(Mods.workshop_id("outro"), nil)
    T.ok(Mods.is_branch("wwb-x") and not Mods.is_branch("meu_mod"))
end)

T.test("mods: nome da pasta de branch é previsível e seguro", function()
    T.eq(Mods.branch_folder("workshop-345692228", "Meu Ajuste!"), "wwb-ws345692228-meu_ajuste")
    T.eq(Mods.branch_folder("claude_bridge", "v2"), "wwb-lo-claude_bridge-v2")
    T.eq(Mods.source(Mods.branch_folder("workshop-9", "x")), "branch")
end)

T.test("mods: tipo de mod e rótulo", function()
    T.eq(Mods.kind({ client_only_mod = true }), "client")
    T.eq(Mods.kind({}), "server")
    T.eq(Mods.kind(nil), "server")
    T.eq(Mods.style({ client_only_mod = true }), "client")
    T.eq(Mods.style({ all_clients_require_mod = true }), "all_clients")
    T.eq(Mods.style({}), "server_only")
    T.eq(Mods.style(nil), "server_only")
    T.eq(Mods.type_label("client"), "Cliente")
    T.eq(Mods.type_label("all_clients"), "Servidor · todos")
    T.eq(Mods.type_label("server_only"), "Servidor · host")
end)

T.test("mods: situação — falha vence download, que vence atualização", function()
    T.eq(Mods.status(entry("a", { known_bad = true, downloading = true, out_of_date = true, enabled = true })), "bad")
    T.eq(Mods.status(entry("a", { load_failed = true, downloading = true })), "bad")
    T.eq(Mods.status(entry("a", { downloading = true, out_of_date = true })), "downloading")
    T.eq(Mods.status(entry("a", { out_of_date = true, enabled = true })), "update")
    T.eq(Mods.status(entry("a", { enabled = true })), "on")
    T.eq(Mods.status(entry("a")), "off")
    T.eq(Mods.STATUS_LABEL.update, "Atualização disponível")
end)

T.test("mods: busca ignora acento e maiúsculas e exige todas as palavras", function()
    local e = entry("workshop-1", { title = "Minimap HUD", author = "Révolt", tags = { "Interface" } })
    T.ok(Mods.matches(e, "minimap hud"))
    T.ok(Mods.matches(e, "MINIMAP"))
    T.ok(Mods.matches(e, "revolt"), "sem acento também acha")
    T.ok(Mods.matches(e, "interface"))
    T.ok(Mods.matches(e, "workshop-1"))
    T.eq(Mods.matches(e, "minimap xyz"), false)
    T.ok(Mods.matches(e, ""))
    T.ok(Mods.matches(e, nil))
end)

T.test("mods: filtro por tipo, origem, grupo, etiqueta, situação, texto e ocultos", function()
    local list = {
        entry("workshop-1", { title = "Alfa", kind = "client", style = "client", enabled = true, fav = true, tags = { "hud" }, groups = { "base" } }),
        entry("workshop-2", { title = "Beta", groups = { "base" }, out_of_date = true }),
        entry("meu_mod", { title = "Gamma", hidden = true, known_bad = true }),
        entry("wwb-ws9-x", { title = "Delta", enabled = true }),
        entry("off_mod", { title = "Epsilon" }),
    }
    T.eq(#Mods.filter(list), 4, "só o oculto some")
    T.eq(#Mods.filter(list, { hidden = true }), 5)
    T.eq(#Mods.filter(list, { kind = "client" }), 1)
    T.eq(#Mods.filter(list, { kind = "all" }), 4)
    T.eq(#Mods.filter(list, { source = "branch" }), 1)
    T.eq(#Mods.filter(list, { group = "base" }), 2)
    T.eq(#Mods.filter(list, { tag = "hud" }), 1)
    T.eq(#Mods.filter(list, { status = "fav" }), 1)
    T.eq(#Mods.filter(list, { status = "active" }), 4, "ligados, atualização e falha contam como ativos")
    T.eq(#Mods.filter(list, { status = "off" }), 1, "só o Epsilon")
    T.eq(#Mods.filter(list, { status = "update" }), 1)
    T.eq(#Mods.filter(list, { q = "beta alfa" }), 0)
    T.eq(#Mods.filter(list, { q = "beta" }), 1)
    T.eq(#Mods.filter(list, { q = "epsilon" }), 1)
    T.eq(#Mods.filter(list, { group = "base", q = "alfa" }), 1)
    T.eq(#Mods.filter(list, { hidden = true, status = "bad" }), 1)
end)

T.test("mods: ordenação — favoritos, depois ordem manual, depois título", function()
    local list = {
        entry("c", { title = "Zebra" }),
        entry("d", { title = "Alfa" }),
        entry("a", { title = "Beta", fav = true }),
        entry("e", { title = "beta", order = -1 }),
        entry("b", { title = "", order = 5 }),
    }
    Mods.sort(list)
    local names = {}
    for i, e in ipairs(list) do
        names[i] = e.name
    end
    -- favorito (a); depois ordem -1 (e); depois ordem 0 por título (d, c); depois ordem 5 (b)
    T.eq(names, { "a", "e", "d", "c", "b" })
end)

T.test("mods: conflitos aponta o que mais de um mod altera", function()
    local index = { mods = {
        A = { hooks = { components = { "inventory", "health" }, prefabs = { "rabbit" } } },
        B = { hooks = { components = { "inventory" } } },
        C = { hooks = { components = { "inventory" }, classes = { "widgets/controls" }, rpc = {} } },
        D = { hooks = "formato errado" },
        E = {},
    } }
    local rows = Mods.conflicts(index)
    T.eq(#rows, 1, "só 'inventory' é alterado por mais de um")
    T.eq(rows[1].category, "components")
    T.eq(rows[1].target, "inventory")
    T.eq(rows[1].mods, { "A", "B", "C" })
    T.eq(rows[1].label, "componente inventory")
    local so_ab = Mods.conflicts(index, function(n)
        return n ~= "C"
    end)
    T.eq(so_ab[1].mods, { "A", "B" })
    T.eq(#Mods.conflicts(index, function()
        return false
    end), 0)
    T.eq(Mods.conflicts(nil), {})
    T.eq(Mods.conflicts({ mods = {} }), {})
    -- o mais compartilhado vem primeiro
    local idx2 = { mods = {
        A = { hooks = { components = { "x", "y" }, classes = { "k" } } },
        B = { hooks = { components = { "x", "y" }, classes = { "k" } } },
        C = { hooks = { components = { "x" } } },
    } }
    local r2 = Mods.conflicts(idx2)
    T.eq(#r2, 3)
    T.eq(r2[1].label, "componente x")
    T.ok(r2[2].label < r2[3].label, "empate resolve por nome")
end)

T.test("mods: count_by e by_name", function()
    local list = {
        entry("a", { kind = "client" }),
        entry("b", { kind = "server" }),
        entry("c", { kind = "client" }),
    }
    T.eq(Mods.count_by(list, function(e)
        return e.kind
    end), { client = 2, server = 1 })
    local map = Mods.by_name(list)
    T.eq(map.c.title, "c")
    T.eq(map.zz, nil)
end)
