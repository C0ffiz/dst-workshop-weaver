-- ww_workshop: a busca no Steam Workshop da página Workshop.
--
-- O motor recusa endereços de fora da Klei em TheSim:QueryServer, e nem chama a
-- função de resposta (medido na versão 768999). Por isso quem acessa a Steam é o
-- companheiro: aqui se pede (workshop.search) e se lê a resposta em
-- shared/workshop-search.json. Sem ele, sobra abrir a busca no navegador.

local tr = require("ww_lang").tr
local U = require("ww_util")

local W = {}

W.ANSWER = "shared/workshop-search.json"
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
        end
    end
    local total = tonumber(r.total) or #items
    return { items = items, total = total, page = tonumber(r.page) or 1, pages = math.max(1, math.ceil(total / W.PER_PAGE)) }
end

local waiting = nil

-- cb(resultado) ou cb(nil, erro). Uma busca nova cancela a anterior.
function W.search(app, q, cb)
    waiting = { req = ("%d-%d"):format(os.time(), math.random(1, 1e6)), cb = cb, age = 0, clock = 0 }
    app.bridge:emit("workshop.search", {
        req = waiting.req, text = U.trim(q.text or ""), kind = q.kind, sort = q.sort, page = q.page,
    })
end

-- a cada quadro, com a página aberta
function W.update(app, dt)
    local w = waiting
    if w == nil then
        return
    end
    w.age, w.clock = w.age + dt, w.clock + dt
    if w.clock < 0.25 then
        return
    end
    w.clock = 0
    -- a resposta anterior continua no arquivo: só vale a pena decodificar a nossa
    local text = app.store.fs:read(W.ANSWER)
    local r = text ~= nil and text:find(w.req, 1, true) ~= nil and app.store:read_json(W.ANSWER) or nil
    if r ~= nil and r.req == w.req then
        waiting = nil
        if r.error ~= nil then
            w.cb(nil, tostring(r.error))
        else
            w.cb(W.read(r))
        end
    elseif w.age > W.TIMEOUT then
        waiting = nil
        w.cb(nil, tr("o companheiro não respondeu. Feche-o e abra de novo"))
    end
end

function W.cancel()
    waiting = nil
end

function W.format_size(bytes)
    if bytes >= 1048576 then
        return U.fmt_num(bytes / 1048576, 1) .. " MB"
    end
    return U.fmt_num(math.max(1, bytes / 1024), 0) .. " KB"
end

return W
