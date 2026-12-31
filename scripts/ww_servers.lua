-- ww_servers: achar servidores e lembrar os que o jogador já visitou, sem sair do mundo.
--
-- A busca é a do próprio jogo, e funciona de dentro de um mundo. Medido em 31/12/2026: 11.770 servidores em 2,6 s, e ler a
-- lista inteira custa 83 ms. Por isso ela é lida uma vez por busca, e daí para a frente só se usa o resumo.
-- A entrada é pelo endereço (ww_worlds.join), que não baixa mods novos: os que faltam aparecem nos detalhes.
-- Dos visitados ficam nome e endereço, só neste PC. A senha nunca.

local G = require("ww_g")
local U = require("ww_util")
local Reconnect = require("ww_reconnect")

local M = { SHOW = 200, KEEP = 30, results = nil, searching = false }
local FILE = "ww_servers"

local function net() return G.get("TheNet") end

------------------------------------------------------------------
-- visitados: { [sessão da superfície] = { name, ip, port, net, pass, max, at } }
------------------------------------------------------------------

local visited

local function load()
    if visited ~= nil then
        return
    end
    visited = {}
    pcall(function()
        G.get("TheSim"):GetPersistentString(FILE, function(ok, text)
            local good, t = pcall(U.json_decode, ok and text or "")
            for id, a in pairs(good and type(t) == "table" and t or {}) do
                if type(a) == "table" and type(a.name) == "string" and type(a.ip) == "string" and type(a.port) == "number" then
                    visited[id] = a
                end
            end
        end)
    end)
end

local function save()
    local order = {}
    for id in pairs(visited) do
        order[#order + 1] = id
    end
    table.sort(order, function(a, b) return (visited[a].at or 0) > (visited[b].at or 0) end)
    for i = M.KEEP + 1, #order do
        visited[order[i]] = nil
    end
    pcall(function() G.get("TheSim"):SetPersistentString(FILE, U.json_encode(visited), false) end)
end

-- Chamada um pouco depois de entrar num mundo. Um mundo do próprio jogador está em Meus mundos, não aqui.
function M.note()
    if G.call("TheNet", "GetIsClient") ~= true or G.call("TheNet", "GetIsHosting") == true then
        return false
    end
    local a, id, name = Reconnect.address(), Reconnect.session(), G.call("TheNet", "GetServerName")
    if a == nil or id == nil or type(name) ~= "string" or name == "" then
        return false
    end
    load()
    visited[id] = { name = U.name(name), ip = a.ip, port = a.port, net = a.net or "", pass = a.pass == true, max = G.call("TheNet", "GetServerMaxPlayers"), at = os.time() }
    save()
    return true
end

function M.forget(id)
    load()
    visited[id] = nil
    save()
end

function M.visited()
    load()
    local out, here = {}, G.call("TheNet", "GetIsHosting") ~= true and Reconnect.session() or nil
    for id, a in pairs(visited) do
        out[#out + 1] = { id = id, name = a.name, ip = a.ip, port = a.port, net = a.net, pass = a.pass == true, max = a.max, at = a.at, visited = true, current = id == here }
    end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

------------------------------------------------------------------
-- busca
------------------------------------------------------------------

function M.search()
    if M.searching then
        return
    end
    M.searching, M.results = true, nil
    net():SetCheckVersionOnQuery(true) -- só os da mesma versão do jogo
    net():SearchServers()
end

local function open_to_me(s)
    return type(s.ip) == "string" and s.ip ~= "" and (s.port or 0) > 0 and s.allow_new_players ~= false
        and (not s.friends_only or s.friend) and (not s.clan_only or s.belongs_to_clan) and not s.lan_only
end

-- Chame de tempos em tempos. true = o resultado acabou de chegar
function M.poll()
    if not M.searching or net():IsSearchingServers() then
        return false
    end
    M.searching = false
    local out, here = {}, Reconnect.session()
    for i, s in ipairs(net():GetServerListings() or {}) do
        if open_to_me(s) then
            local name = U.name(s.name)
            out[#out + 1] = {
                name = name, low = U.lower(name), ip = s.ip, port = s.port, net = s.steamnat == true and s.steamnatstr or "", pass = s.has_password == true,
                n = s.current_players or 0, max = s.max_players or 0, ping = (s.ping or -1) >= 0 and s.ping or nil, mods = s.mods_enabled == true,
                friend = s.friend_playing == true or s.friend == true, desc = tostring(s.description or ""), index = i, row = s.row,
                current = s.session ~= nil and s.session ~= "" and s.session == here,
            }
        end
    end
    M.results = out
    return true
end

M.KINDS = { "all", "open", "friends" }

-- Os que têm todas as palavras no nome, do melhor para o pior: com amigos, com gente, perto. Devolve também quantos são ao todo
function M.pick(text, kind)
    local words, out = {}, {}
    for w in U.lower(text or ""):gmatch("%S+") do
        words[#words + 1] = w
    end
    for _, s in ipairs(M.results or {}) do
        local ok = kind == "open" and not s.pass and s.n < s.max or kind == "friends" and s.friend or kind ~= "open" and kind ~= "friends"
        for _, w in ipairs(words) do
            ok = ok and s.low:find(w, 1, true) ~= nil
        end
        if ok then
            out[#out + 1] = s
        end
    end
    local function score(s)
        return (s.friend and 1000 or 0) + (s.n > 0 and s.n < s.max and 200 or 0) - (s.ping or 400) / 2
    end
    table.sort(out, function(a, b)
        local x, y = score(a), score(b)
        if x ~= y then
            return x > y
        end
        return a.index < b.index
    end)
    local total = #out
    for i = total, M.SHOW + 1, -1 do
        out[i] = nil
    end
    return out, total
end

-- Pede ao jogo os detalhes de um achado; fn({ nomes dos mods que faltam }) quando chegarem
function M.details(s, fn)
    if s.row == nil or s.row == "" or not s.mods then
        return fn({})
    end
    net():DownloadServerDetails(s.row)
    local tries = 0
    local function look()
        tries = tries + 1
        local ok, d = pcall(function() return net():GetServerListingFromActualIndex(s.index) end)
        if ok and type(d) == "table" and d.has_details then
            local missing = {}
            for _, m in ipairs(d.mods_description or {}) do
                if m.all_clients_require_mod and G.call("KnownModIndex", "GetModInfo", m.mod_name) == nil then
                    missing[#missing + 1] = tostring(m.modinfo_name or m.mod_name)
                end
            end
            return fn(missing)
        elseif tries < 12 then
            G.get("staticScheduler"):ExecuteInTime(.5, function() U.safe("detalhes do servidor", look) end)
        else
            fn(nil) -- não respondeu
        end
    end
    look()
end

return M
