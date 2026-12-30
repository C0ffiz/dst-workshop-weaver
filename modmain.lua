-- Workshop Weaver: entrada do mod.
--
-- Este arquivo roda no ambiente de mods do jogo, que NÃO tem pcall, rawget,
-- os, io nem os globais do jogo (só GLOBAL). Por isso ele só entrega o que
-- precisa a scripts/ww_main.lua, que roda no ambiente normal do jogo.
--
-- O pcall é a rede de segurança: se o Weaver falhar ao iniciar, o jogo abre
-- normalmente sem ele e o motivo fica no log.

local ok, err = GLOBAL.pcall(function()
    require("ww_main").start({
        root = MODROOT,
        config = GetModConfigData,
        AddClassPostConstruct = AddClassPostConstruct,
    })
end)

if not ok then
    print("[WW] ERRO: o Weaver não iniciou, o jogo continua sem ele: " .. tostring(err))
end
