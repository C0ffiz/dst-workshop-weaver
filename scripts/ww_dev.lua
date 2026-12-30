-- ww_dev: canal de desenvolvimento. Com ele ligado, a IA que você usa pode
-- mandar um trecho de Lua para rodar no SEU jogo e receber a resposta, o que
-- permite testar uma mudança com o mundo aberto.
--
-- Vem DESLIGADO e só liga em Ajustes, por você. É código com o mesmo poder do
-- console do jogo: ligue só enquanto trabalha com uma IA em que confia.
--
--   state/dev/request.json   { "id": 7, "code": "return ThePlayer.prefab" }
--   dev/response.json        { "id": 7, "ok": true, "result": "wilson", "log": [] }

local U = require("ww_util")

local Dev = {}
Dev.REQUEST = "dev/request.json"
Dev.RESPONSE = "dev/response.json"

local last_id = nil

local function describe(v, depth)
    if type(v) ~= "table" or depth >= 3 then
        return tostring(v)
    end
    local parts, n = {}, 0
    for k, x in pairs(v) do
        n = n + 1
        if n > 40 then
            parts[#parts + 1] = "…"
            break
        end
        parts[#parts + 1] = tostring(k) .. "=" .. (x == v and "<self>" or describe(x, depth + 1))
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

function Dev.run(code)
    local fn, err = loadstring(code, "=weaver_dev")
    if fn == nil then
        return { ok = false, error = tostring(err), log = {} }
    end
    local log = {}
    local env = setmetatable({
        print = function(...)
            local parts = {}
            for i = 1, select("#", ...) do
                parts[i] = tostring((select(i, ...)))
            end
            if #log < 200 then
                log[#log + 1] = table.concat(parts, "\t")
            end
        end,
    }, { __index = function(_, k) return rawget(_G, k) end, __newindex = function(_, k, v) rawset(_G, k, v) end })
    setfenv(fn, env)
    local r = { xpcall(fn, U.traceback) }
    if not r[1] then
        return { ok = false, error = tostring(r[2]), log = log }
    end
    return { ok = true, result = describe(r[2], 0):sub(1, 8000), log = log }
end

-- chamado de tempos em tempos; enabled vem de Ajustes
function Dev.poll(fs, store, enabled)
    if not enabled then
        last_id = nil
        return
    end
    local req = store:read_json(Dev.REQUEST)
    if type(req) ~= "table" or type(req.code) ~= "string" or req.id == nil then
        return
    end
    if last_id == nil then
        -- pedido que já estava lá antes de ligar o canal não roda
        local resp = store:read_json(Dev.RESPONSE)
        last_id = resp ~= nil and resp.id or false
        if type(req.ts) ~= "number" or os.time() - req.ts > 60 then
            last_id = req.id
        end
    end
    if req.id == last_id then
        return
    end
    last_id = req.id
    local res = Dev.run(req.code)
    res.id, res.ts = req.id, os.time()
    res.log = U.mark_array(res.log)
    fs:write(Dev.RESPONSE, U.json_encode(res))
    return req, res
end

return Dev
