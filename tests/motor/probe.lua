-- Roda dentro do motor (como customcommands.lua) com o Weaver já carregado.

local function check(name, fn)
    local ok, r = pcall(fn)
    print("PROBE " .. (ok and r and "ok " or "FALHOU ") .. name .. ((ok and r) and "" or ": " .. tostring(r)))
end

local app = require("ww_main").app
if app ~= nil then
    local U, Store, Settings = require("ww_util"), require("ww_store"), require("ww_settings")
    check("lê o que vem de fora em state/", function()
        return app.fs:read("README.md") ~= nil and io.open("../mods/dst-workshop-weaver/modinfo.lua", "rb") ~= nil
    end)
    check("etiqueta gravada volta numa sessão nova", function()
        app.store:toggle_in("workshop-1", "tags", "ação")
        return U.contains(Store.new(app.fs):entry("workshop-1").tags, "ação")
    end)
    check("perfil gravado volta", function()
        local id = app.store:profile_save("Leve", { "workshop-1" })
        return Store.new(app.fs).cat.profiles[id].mods[1] == "workshop-1"
    end)
    check("ajuste gravado volta", function()
        app.settings:set("measure_seconds", 45)
        return Settings.new(app.fs):get("measure_seconds") == 45
    end)
    check("pedido vai para a caixa de saída", function()
        return app.bridge:task("Teste", "corpo") and app.fs:read("game/outbox.jsonl"):find("Teste", 1, true) ~= nil
    end)
    check("quedas: grava várias e lê de volta", function()
        local Crash = require("ww_crash")
        for i = 1, 3 do app.fs:append(Crash.FILE, U.json_encode({ ts = i, message = "m" .. i }), 60) end
        return Crash.list(app.fs, 10)[1].message == "m3"
    end)
    check("erro do Weaver vai para o arquivo", function() return app.bridge:log_error("teste") end)
    check("medição gravada volta", function()
        app.bridge:save_perf({ ctx = "teste", frame = { fps_avg = 60 }, findings = {} }, "t1")
        return app:load_report("t1").frame.fps_avg == 60 and app.store:read_json("perf/latest.json") ~= nil
    end)
    check("lista de mods do jogo", function() return #app:entries(true) > 0 end)
    check("reler a pasta de mods", function() return require("ww_game").refresh_mod_info() end)
    check("amostrador da medição funciona", function()
        local n = 0
        debug.sethook(function() n = n + 1 end, "", 1000)
        for i = 1, 1e5 do local _ = i * 2 end
        debug.sethook()
        return n > 0
    end)
    check("medição separa quem embrulha de quem é embrulhado, e desfaz", function()
        local Profiler = require("ww_profiler")
        local cls = { _ctor = function() end }
        cls.__index = cls
        assert(loadstring("local C = ... function C:OnUpdate() for i = 1, 2e5 do local _ = i * 2 end end", "@../mods/dono/scripts/p.lua"))(cls)
        assert(loadstring("local C = ... local old = C.OnUpdate C.OnUpdate = function(...) return old(...) end", "@../mods/embrulho/modmain.lua"))(cls)
        local outer = cls.OnUpdate
        local w = setmetatable({ name = "P" }, cls)
        TheFrontEnd.updating_widgets[w] = true
        assert(Profiler.start({}))
        for _ = 1, 20 do w:OnUpdate() end
        local r = Profiler.report(Profiler.stop())
        TheFrontEnd.updating_widgets[w] = nil
        local ms = {}
        for _, m in ipairs(r.mods_cpu) do ms[m.id] = m.ms_per_s end
        return ms.dono ~= nil and ms.dono > 10 * (ms.embrulho or 0) and cls.OnUpdate == outer
    end)
    check("nada falhou ao gravar", function() return app.bridge:io_ok() end)
else
    print("PROBE FALHOU ww_main não iniciou")
end

-- as regras que a bancada (tests/game/bootstrap.lua) imita; mudou aqui, mude lá
local function opens(p, m)
    local ok, f = pcall(io.open, p, m)
    if ok and f then f:close() return true end
    return false
end
check("regra: grava em unsafedata com w", function() return opens("unsafedata/ww_regra.txt", "w") end)
check("regra: outros modos e lugares são recusados", function()
    return not opens("unsafedata/ww_regra2.txt", "wb") and not opens("unsafedata/ww_regra.jsonl", "w") and not opens("unsafedata/ww_regra3.txt", "a") and not opens("unsafedata/pasta/a.txt", "w")
        and not opens("../mods/dst-workshop-weaver/state/dev/ww_regra.txt", "w") and not opens("unsafedata/.ww", "w")
end)
check("regra: os.rename e os.remove não existem", function() return os.rename == nil and os.remove == nil end)
-- o companheiro é outro programa, em outra pasta: o que ele troca com o jogo aberto precisa aparecer aqui (run.mjs escreve)
if app ~= nil then
    for vez = 1, 2 do
        check("vê o que outro programa escreveu agora em unsafedata, vez " .. vez, function()
            print("PROBE escreva " .. vez)
            local limit = os.clock() + 8
            repeat
                local inbox = app.bridge:read_inbox()
                if inbox ~= nil and inbox.hb == vez * 111 then return true end
            until os.clock() > limit
            return false
        end)
    end
end
print("PROBE fim")
