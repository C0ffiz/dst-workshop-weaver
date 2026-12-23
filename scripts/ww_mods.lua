-- ww_mods: classificação, filtro e ordenação dos mods. Não depende do motor:
-- recebe entradas já montadas (pelo lado do motor ou pelos testes).
--
-- Entrada de mod (campo → significado):
--   name        nome da pasta (workshop-<id>, wwb-… ou nome local)
--   title       nome bonito (modinfo.name)
--   kind        "client" | "server"
--   style       "client" | "all_clients" | "server_only"
--   enabled     ligado no contexto que está sendo visto
--   source      "workshop" | "local" | "branch" | "weaver"
--   version, author, description
--   ws_version  versão mais nova no workshop ("" se desconhecida)
--   known_bad, load_failed, downloading, has_config (booleans)

local U = require("ww_util")

local Mods = {}
Mods.BRANCH_PREFIX = "wwb-"
Mods.weaver_name = "dst-workshop-weaver"

function Mods.is_workshop(name)
    return type(name) == "string" and name:sub(1, 9) == "workshop-"
end

function Mods.workshop_id(name)
    return Mods.is_workshop(name) and name:sub(10) or nil
end

function Mods.is_branch(name)
    return type(name) == "string" and name:sub(1, #Mods.BRANCH_PREFIX) == Mods.BRANCH_PREFIX
end

function Mods.source(name)
    if name == Mods.weaver_name then
        return "weaver"
    elseif Mods.is_branch(name) then
        return "branch"
    elseif Mods.is_workshop(name) then
        return "workshop"
    end
    return "local"
end

-- nome da pasta de uma branch: "wwb-" + base do original + "-" + slug da branch
-- (ws<id> para mods do workshop, lo-<nome> para mods locais)
function Mods.branch_folder(upstream, branch)
    local base
    if Mods.is_workshop(upstream) then
        base = "ws" .. Mods.workshop_id(upstream)
    else
        base = "lo-" .. upstream
    end
    return Mods.BRANCH_PREFIX .. U.safe_key(base) .. "-" .. U.slug(branch)
end

function Mods.kind(info)
    return (type(info) == "table" and info.client_only_mod) and "client" or "server"
end

function Mods.style(info)
    if type(info) ~= "table" then
        return "server_only"
    end
    if info.client_only_mod then
        return "client"
    end
    return info.all_clients_require_mod and "all_clients" or "server_only"
end

function Mods.type_label(style)
    if style == "client" then
        return "Cliente"
    elseif style == "all_clients" then
        return "Servidor · todos"
    end
    return "Servidor · host"
end

------------------------------------------------------------------
-- situação
------------------------------------------------------------------

-- bad: falhou ao carregar ou foi marcado como defeituoso pelo jogo
-- downloading: o Steam está baixando
-- update: existe versão mais nova no workshop
-- on / off: ligado ou desligado no contexto visto
function Mods.status(e)
    if e.known_bad or e.load_failed then
        return "bad"
    elseif e.downloading then
        return "downloading"
    elseif e.out_of_date then
        return "update"
    end
    return e.enabled and "on" or "off"
end

Mods.STATUS_LABEL = {
    on = "Ligado", off = "Desligado", bad = "Falhou ao carregar",
    downloading = "Baixando", update = "Atualização disponível",
}

------------------------------------------------------------------
-- busca, filtro e ordenação
------------------------------------------------------------------

local function norm(s)
    s = tostring(s or ""):lower()
    s = s:gsub("[áàâãä]", "a"):gsub("[éèêë]", "e"):gsub("[íìîï]", "i")
        :gsub("[óòôõö]", "o"):gsub("[úùûü]", "u"):gsub("ç", "c")
    return (s:gsub("%s+", " "))
end

function Mods.search_text(e)
    local parts = { e.name, e.title, e.author }
    for _, t in ipairs(e.tags or {}) do
        parts[#parts + 1] = t
    end
    return norm(table.concat(parts, " "))
end

-- todas as palavras de q precisam aparecer (sem acento, sem diferenciar maiúsculas)
function Mods.matches(e, q)
    q = norm(q)
    if q == "" then
        return true
    end
    local text = e._search or Mods.search_text(e)
    for word in q:gmatch("%S+") do
        if not text:find(word, 1, true) then
            return false
        end
    end
    return true
end

-- f = { kind, source, group, tag, status, q, hidden }
function Mods.filter(list, f)
    local out = {}
    for _, e in ipairs(list) do
        local keep = true
        if f then
            if f.kind and f.kind ~= "all" and e.kind ~= f.kind then
                keep = false
            elseif f.source and f.source ~= "all" and e.source ~= f.source then
                keep = false
            elseif f.group and f.group ~= "all" and not U.contains(e.groups or {}, f.group) then
                keep = false
            elseif f.tag and f.tag ~= "all" and not U.contains(e.tags or {}, f.tag) then
                keep = false
            elseif f.status and f.status ~= "all" then
                if f.status == "fav" then
                    keep = e.fav and true or false
                elseif f.status == "active" then
                    keep = Mods.status(e) ~= "off"
                elseif Mods.status(e) ~= f.status then
                    keep = false
                end
            elseif not f.hidden and e.hidden then
                keep = false
            elseif f.q and f.q ~= "" and not Mods.matches(e, f.q) then
                keep = false
            end
        end
        if keep then
            out[#out + 1] = e
        end
    end
    return out
end

local function title_of(e)
    return norm(e.title ~= "" and e.title or e.name)
end

-- favoritos primeiro; depois ordem manual; depois título
function Mods.sort(list)
    return U.sort(list, function(a, b)
        if (a.fav and true or false) ~= (b.fav and true or false) then
            return a.fav and true or false
        end
        local ao, bo = a.order or 0, b.order or 0
        if ao ~= bo then
            return ao < bo
        end
        return title_of(a) < title_of(b)
    end)
end

function Mods.by_name(list)
    local map = {}
    for _, e in ipairs(list) do
        map[e.name] = e
    end
    return map
end

function Mods.count_by(list, fn)
    local counts = {}
    for _, e in ipairs(list) do
        local k = fn(e)
        counts[k] = (counts[k] or 0) + 1
    end
    return counts
end

------------------------------------------------------------------
-- pontos de alteração em comum (risco de conflito)
------------------------------------------------------------------

local HOOK_LABEL = {
    components = "componente",
    classes = "tela/widget",
    prefabs = "prefab",
    recipes = "receita",
    rpc = "RPC de mod",
}

-- mods_index: state/shared/mods-index.json; is_enabled: função opcional para
-- considerar só os mods ligados no mundo atual.
-- Devolve [{category, target, mods}] do mais compartilhado para o menos.
function Mods.conflicts(mods_index, is_enabled)
    local out = {}
    if type(mods_index) ~= "table" or type(mods_index.mods) ~= "table" then
        return out
    end
    local seen = {}
    for name, info in pairs(mods_index.mods) do
        if type(info) == "table" and type(info.hooks) == "table" and (not is_enabled or is_enabled(name)) then
            for category, targets in pairs(info.hooks) do
                if type(targets) == "table" then
                    for _, target in ipairs(targets) do
                        local key = category .. "\0" .. tostring(target)
                        local row = seen[key]
                        if not row then
                            row = { category = category, target = tostring(target), mods = {} }
                            seen[key] = row
                            out[#out + 1] = row
                        end
                        if not U.contains(row.mods, name) then
                            row.mods[#row.mods + 1] = name
                        end
                    end
                end
            end
        end
    end
    local shared = {}
    for _, row in ipairs(out) do
        if #row.mods > 1 then
            row.label = (HOOK_LABEL[row.category] or row.category) .. " " .. row.target
            table.sort(row.mods)
            shared[#shared + 1] = row
        end
    end
    table.sort(shared, function(a, b)
        if #a.mods ~= #b.mods then
            return #a.mods > #b.mods
        end
        return a.label < b.label
    end)
    return shared
end

return Mods
