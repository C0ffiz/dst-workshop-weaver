-- ww_workshop: a busca no Steam Workshop da página Workshop.
--
-- O motor recusa endereços de fora da Klei em TheSim:QueryServer, e nem chama a
-- função de resposta (medido na versão 768999). Por isso quem acessa a Steam é o
-- companheiro: aqui se pede (workshop.search) e se lê a resposta em
-- shared/workshop-search.json. Sem ele, sobra abrir a busca no navegador.

local tr = require("ww_lang").tr
local U = require("ww_util")
local Mods = require("ww_mods")

local W = {}

W.ANSWER = "shared/workshop-search.json"
W.ACTION = "shared/workshop-action.json"
W.PER_PAGE = 30
W.TIMEOUT = 20 -- o companheiro desiste da Steam em 12

-- os ids são os de workspace/lib/workshop.mjs
W.SORTS = {
    { text = tr("Mais relevantes"), data = "textsearch" },
    { text = tr("Em alta na semana"), data = "trend" },
    { text = tr("Mais inscritos"), data = "totaluniquesubscribers" },
    { text = tr("Atualizados agora"), data = "lastupdated" },
    { text = tr("Novos"), data = "mostrecent" },
}
W.KINDS = {
    { text = tr("Só cliente"), data = "client" },
    { text = tr("Servidor e todos"), data = "all_clients" },
    { text = tr("Só servidor"), data = "server" },
    { text = tr("Todos os tipos"), data = "all" },
}
local TAGS = { client = "client_only_mod", all_clients = "all_clients_require_mod", server = "server_only_mod" }

function W.url_encode(s)
    -- %w segue o idioma do Windows e deixaria passar bytes de letras acentuadas
    return (tostring(s or ""):gsub("[^A-Za-z0-9%-_%.~]", function(c)
        return ("%%%02X"):format(c:byte())
    end))
end

-- a mesma busca, para abrir no navegador
function W.browser_url(q)
    local text = U.trim(q.text or "")
    local sort = q.sort or "textsearch"
    if sort == "trend" then
        sort = text ~= "" and "textsearch" or "trend&days=7" -- "em alta" ignora o texto da busca
    end
    local url = "https://steamcommunity.com/workshop/browse/?appid=322330&searchtext=" .. W.url_encode(text) .. "&browsesort=" .. sort
    if TAGS[q.kind] ~= nil then
        url = url .. "&requiredtags%5B%5D=" .. TAGS[q.kind]
    end
    return url
end

local function str(v, default)
    return type(v) == "string" and v or default
end

-- resposta do companheiro → { total, page, pages, items }
function W.read(r)
    local items = {}
    for _, it in ipairs(type(r.items) == "table" and r.items or {}) do
        local id = type(it) == "table" and str(it.id) or nil
        if id ~= nil then
            local tags = {}
            for _, t in ipairs(type(it.tags) == "table" and it.tags or {}) do
                tags[#tags + 1] = str(t)
            end
            items[#items + 1] = {
                id = id, name = "workshop-" .. id, title = U.one_line(str(it.title, "Mod " .. id), 90),
                desc = str(it.desc, ""), tags = tags, style = str(it.style), version = str(it.version),
                subs = tonumber(it.subs) or 0, updated = tonumber(it.updated) or 0,
                size = tonumber(it.size) or 0, votes = tonumber(it.votes) or 0,
            }
            if type(it.mine) == "boolean" then -- sem isto: a Steam não disse
                items[#items].mine = it.mine
            end
        end
    end
    local total = tonumber(r.total) or #items
    return { items = items, total = total, page = tonumber(r.page) or 1, pages = math.max(1, math.ceil(total / W.PER_PAGE)) }
end

-- os pedidos que esperam resposta, um por arquivo: uma busca nova cancela a anterior, mas não um "desinscrever"
local waiting = {}

-- cb(resultado) ou cb(nil, erro)
local function ask(app, file, kind, data, cb)
    data.req = ("%d-%d"):format(os.time(), math.random(1, 1e6))
    waiting[file] = { req = data.req, cb = cb, age = 0, clock = 0 }
    app.bridge:emit(kind, data)
end

function W.search(app, q, cb)
    ask(app, W.ANSWER, "workshop.search", { text = U.trim(q.text or ""), kind = q.kind, sort = q.sort, page = q.page }, function(r, err)
        cb(r ~= nil and W.read(r) or nil, err)
    end)
end

-- as inscrições da conta, pela Steam: também as que ainda não baixaram, e sem as que só vieram de um servidor
function W.mine(app, cb)
    ask(app, W.ANSWER, "workshop.mine", {}, function(r, err)
        cb(r ~= nil and W.read(r) or nil, err)
    end)
end

-- o jogo só sabe cancelar todas as inscrições de uma vez; uma só, quem pede à Steam é o companheiro
function W.unsubscribe(app, id, cb)
    ask(app, W.ACTION, "workshop.unsubscribe", { id = id }, function(r, err)
        cb(r ~= nil, err)
    end)
end

-- o que o jogo já sabe dos mods que vieram da Oficina: aparece na hora, com ou sem companheiro
function W.here(entries)
    local items = {}
    for _, e in ipairs(entries) do
        local id = e.source == "workshop" and Mods.workshop_id(e.name) or nil
        if id ~= nil then
            items[#items + 1] = { id = id, name = e.name, title = e.title, style = e.style, version = e.version ~= "" and e.version or nil, desc = e.description, tags = {}, here = true }
        end
    end
    return items
end

-- junta os dois: o título e o texto do jogo estão no idioma do jogador; números e datas, só a Steam sabe
function W.join(here, mine)
    if mine == nil then
        return here
    end
    local mods, items = {}, {}
    for _, it in ipairs(here) do
        mods[it.id] = it
    end
    for _, it in ipairs(mine.items) do
        local h = mods[it.id]
        if h ~= nil then
            it.title, it.here = h.title, true
            it.version, it.style = h.version or it.version, h.style or it.style
            if h.desc ~= "" then
                it.desc = h.desc
            end
        end
        items[#items + 1] = it
    end
    return items
end

-- a cada quadro, com a página aberta
function W.update(app, dt)
    for file, w in pairs(waiting) do
        w.age, w.clock = w.age + dt, w.clock + dt
        if w.clock >= 0.25 then
            w.clock = 0
            -- a resposta anterior continua no arquivo: só vale a pena decodificar a nossa
            local text = app.store.fs:read(file)
            local r = text ~= nil and text:find(w.req, 1, true) ~= nil and app.store:read_json(file) or nil
            if r ~= nil and r.req == w.req then
                waiting[file] = nil
                if r.error ~= nil then
                    w.cb(nil, tostring(r.error))
                else
                    w.cb(r)
                end
                return -- a resposta pode ter feito outro pedido: a tabela mudou
            elseif w.age > W.TIMEOUT then
                waiting[file] = nil
                w.cb(nil, tr("o companheiro não respondeu. Feche-o e abra de novo"))
                return
            end
        end
    end
end

function W.cancel()
    waiting = {}
end

function W.format_size(bytes)
    if bytes >= 1048576 then
        return U.fmt_num(bytes / 1048576, 1) .. " MB"
    end
    return U.fmt_num(math.max(1, bytes / 1024), 0) .. " KB"
end

return W
