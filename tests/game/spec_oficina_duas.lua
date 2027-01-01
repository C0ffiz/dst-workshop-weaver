-- A cópia da Steam e a da pasta mods ligadas juntas. São o mesmo mod: só a da pasta mods trabalha, e quem joga fica
-- sabendo, uma vez, que tem duas.

T.test("a da Steam fica de fora", function()
    boot_game({ enabled = { ["workshop-9990001"] = true, ["dst-workshop-weaver"] = true } })
    local app = require("ww_main").app
    T.ok(app ~= nil, "nenhuma abriu")
    T.ok(tostring(app.root):find("dst-workshop-weaver", 1, true), app.root)
end)

T.test("um botão só no menu, e um aviso", function()
    local menu = open_menu()
    local n = 0
    local function walk(w)
        if w.onclick ~= nil and w.text ~= nil and w.text:GetString() == "Workshop Weaver" then n = n + 1 end
        for _, c in pairs(w.children) do walk(c) end
    end
    walk(menu)
    T.eq(n, 1, "botões")
    ENGINE.advance(1.5)
    local s = TheFrontEnd:GetActiveScreen()
    T.eq(s.name, "PopupDialogScreen", "não avisou")
    shot("duas-copias")
    local url
    local visit = VisitURL
    VisitURL = function(u) url = u end
    s.dialog.actions.items[1].onclick()
    VisitURL = visit
    T.ok(url ~= nil and url:find("#companion", 1, true), tostring(url))
    T.eq(ENGINE.storage.ww_twice, "dst-workshop-weaver", "para não repetir")
end)

T.test("a tela abre completa", function()
    require("ww_main").app:open("mods")
    T.ok(TheFrontEnd:GetActiveScreen().tabs.versions ~= nil)
end)
