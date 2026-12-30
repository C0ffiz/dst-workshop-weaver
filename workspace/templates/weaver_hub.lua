-- Porta entre os mods do ecossistema do Workshop Weaver.
--
-- É o mesmo arquivo em todos eles (scripts/weaver_hub.lua); o primeiro que carregar
-- cria a porta e os outros usam a que já existe. A ordem dos mods não importa, e
-- ninguém depende de ninguém: sem o outro mod, o pedido só fica esperando.
--
--   local hub = require("weaver_hub")        -- no modmain: GLOBAL.require("weaver_hub")
--   hub.provide("missoes", api)              -- ofereço um serviço
--   hub.use("missoes", function(api) end)    -- uso o de outro mod, agora ou quando ele chegar
--
-- A cópia oficial está em dst-workshop-weaver/workspace/templates/. Os serviços que
-- existem estão em docs/ECOSYSTEM.md do Weaver.

local hub = rawget(_G, "WeaverHub")
if hub ~= nil then
    return hub
end

hub = { v = 1, services = {}, waiting = {} }
rawset(_G, "WeaverHub", hub)

-- o erro de um mod não pode derrubar o outro
local function call(name, fn, api)
    local ok, err = pcall(fn, api)
    if not ok then
        print("[WeaverHub] ERRO em quem usa '" .. tostring(name) .. "': " .. tostring(err))
    end
end

function hub.provide(name, api)
    hub.services[name] = api
    -- quem já pediu recebe de novo se o serviço for trocado
    for _, fn in ipairs(hub.waiting[name] or {}) do
        call(name, fn, api)
    end
end

function hub.use(name, fn)
    hub.waiting[name] = hub.waiting[name] or {}
    table.insert(hub.waiting[name], fn)
    if hub.services[name] ~= nil then
        call(name, fn, hub.services[name])
    end
end

return hub
