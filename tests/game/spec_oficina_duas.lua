-- A cópia da Steam e a da pasta mods ligadas juntas: só a da pasta mods trabalha, porque faz mais.

T.test("a da Steam fica de fora", function()
    boot_game({ enabled = { ["workshop-9990001"] = true, ["dst-workshop-weaver"] = true } })
    local app = require("ww_main").app
    T.ok(app ~= nil, "nenhuma abriu")
    T.ok(not app.steam, "ficou a da Steam")
    T.ok(tostring(app.root):find("dst-workshop-weaver", 1, true), app.root)
end)

T.test("um botão só no menu, e a tela completa", function()
    local menu = open_menu()
    local n = 0
    local function walk(w)
        if w.onclick ~= nil and w.text ~= nil and w.text:GetString() == "Workshop Weaver" then n = n + 1 end
        for _, c in pairs(w.children) do walk(c) end
    end
    walk(menu)
    T.eq(n, 1, "botões")
    require("ww_main").app:open("mods")
    T.ok(TheFrontEnd:GetActiveScreen().tabs.versions ~= nil)
end)
