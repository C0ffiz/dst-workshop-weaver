-- Busca no Workshop, ajustes e registro de quedas: regras puras, sem o jogo.

local U = require("ww_util")
local Workshop = require("ww_workshop")
local Settings = require("ww_settings")
local Crash = require("ww_crash")

T.test("workshop: resposta estragada ou incompleta não quebra a lista", function()
    local r = Workshop.read({ total = 61, page = 2, items = {
        { id = "77", title = "A\nB", desc = "x", tags = { "tool", 5 }, style = "client", version = "1.2", subs = 1500 },
        { title = "sem id" }, "lixo", { id = "78", title = 5, subs = "x" },
    } })
    T.eq(#r.items, 2)
    T.eq(r.pages, 3)
    T.eq(r.items[1].title, "A B")
    T.eq(r.items[1].name, "workshop-77")
    T.eq(r.items[1].subs, 1500)
    T.eq(r.items[2].title, "Mod 78")
    T.eq(r.items[2].subs, 0)
    T.eq(#Workshop.read({}).items, 0)
end)

T.test("workshop: endereço do navegador escapa a busca e filtra o tipo", function()
    local url = Workshop.browser_url({ text = "chão & baú=1", kind = "client", sort = "trend" })
    T.ok(url:find("appid=322330", 1, true))
    T.ok(url:find("ch%C3%A3o", 1, true), url)
    T.ok(not url:find("& ba", 1, true) and url:find("%26", 1, true), url)
    T.ok(url:find("client_only_mod", 1, true) and url:find("browsesort=textsearch", 1, true), url)
    T.ok(not Workshop.browser_url({ kind = "all", sort = "trend" }):find("requiredtags", 1, true))
end)

T.test("números grandes: separados de três em três", function()
    T.eq(U.fmt_big(0), "0")
    T.eq(U.fmt_big(999), "999")
    T.eq(U.fmt_big(1000), "1 000")
    T.eq(U.fmt_big(1234567), "1 234 567")
end)

T.test("ajustes: valor inválido no arquivo volta ao padrão", function()
    local dir = T.tmpdir("ajustes") .. "/"
    local fs = U.fs(dir)
    fs:write("settings.json", '{"notify":"talvez","measure_seconds":99999,"key":"x"}')
    local s = Settings.new(fs, {})
    T.eq(type(s:get("notify")), "boolean")
    T.ok(s:get("measure_seconds") <= 300)
    s:set("notify", false)
    T.eq(Settings.new(fs, {}):get("notify"), false)
end)

T.test("quedas: acha o mod culpado no rastro, não o Weaver que só estava no caminho", function()
    local rec = Crash.record('[string "scripts/widgets/widget.lua"]:10: attempt to call a nil value\nLUA ERROR stack traceback:\n    scripts/widgets/widget.lua:10 in (method) X\n    ../mods/dst-workshop-weaver/scripts/ww_profiler.lua:5 in (upvalue) fn\n    ../mods/workshop-9/scripts/hud.lua:33 in (field) OnUpdate', "world")
    T.eq(rec.culprit, "workshop-9")
    T.eq(Crash.record('[string "../mods/dst-workshop-weaver/scripts/ww_ui.lua"]:3: x\n ../mods/workshop-9/modmain.lua:1', "world").culprit, "dst-workshop-weaver", "assume a própria culpa")
    T.eq(Crash.record('[string "scripts/x.lua"]:1: erro do jogo', "world").culprit, nil)
end)
