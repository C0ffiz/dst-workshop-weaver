-- Controle: o jogo sem mods. Se isto falha, o problema é da bancada ou de uma
-- versão nova do jogo, não do Weaver.

T.test("main.lua do jogo roda sem mods", function()
    boot_game({ enabled = {} })
end)
T.test("menu principal abre", function()
    open_menu()
    shot("jogo-menu")
end)
T.test("tela de mods do jogo abre", function()
    TheFrontEnd:PushScreen(require("screens/redux/modsscreen")())
    shot("jogo-mods")
end)

-- Queda real de 23/12/2026: o ícone do Weaver tinha a plataforma errada no
-- cabeçalho, e abrir a tela de Mods fechava o jogo, mesmo com ele desligado.
T.test("a bancada percebe um ícone que fecharia o jogo", function()
    TheFrontEnd:PopScreen()
    local tex = HOST.read("../mods/dst-workshop-weaver/modicon.tex")
    HOST.edit("mod_local", "modicon.xml", HOST.read("../mods/dst-workshop-weaver/modicon.xml"))
    HOST.edit("mod_local", "modicon.tex", tex:sub(1, 4) .. string.char(tex:byte(5) + 12) .. tex:sub(6))
    HOST.edit("mod_local", "modinfo.lua", (HOST.read("../mods/mod_local/modinfo.lua"):gsub('version = "[^"]*"', 'version = "7.7"', 1)) .. '\nicon_atlas = "modicon.xml"\nicon = "modicon.tex"\n')
    local ok, err = pcall(function() TheFrontEnd:PushScreen(require("screens/redux/modsscreen")()) end)
    T.ok(not ok and tostring(err):find("PLATFORM_OPENGL", 1, true) ~= nil, "abriu sem reclamar: " .. tostring(err))
end)
