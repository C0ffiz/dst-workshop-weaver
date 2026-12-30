-- ww_store: organização feita pelo jogador (catalog.json) e leitura do
-- estado compartilhado (quadro, índices). Não depende do motor do jogo.

local U = require("ww_util")
local tr = require("ww_lang").tr

local Store = {}
Store.__index = Store
Store.CATALOG = "catalog.json"
Store.BACKUP = "catalog.bak.json"

function Store.default_catalog()
    return { version = 1, rev = 0, updated = 0, mods = {}, groups = {}, tags = {}, profiles = {} }
end

function Store.default_entry()
    return { fav = false, tags = {}, groups = {}, order = 0, note = "", hidden = false }
end

function Store.new(fs)
    local s = setmetatable({}, Store)
    s.fs = fs
    s.cat = Store.default_catalog()
    s.errors = {}
    s.disk_rev = 0
    s:load_catalog()
    s.disk_rev = s.cat.rev or 0
    return s
end

function Store:fail(msg)
    local e = tostring(msg)
    self.errors[#self.errors + 1] = e
    if #self.errors > 20 then
        table.remove(self.errors, 1)
    end
    return false, e
end

------------------------------------------------------------------
-- catalog.json
------------------------------------------------------------------

local function fix_table(t, k, empty)
    if type(t[k]) ~= "table" then
        t[k] = empty
    end
end

function Store:load_catalog()
    local text = self.fs:read(Store.CATALOG)
    if not text then
        self.cat = Store.default_catalog()
        return true
    end
    local ok, t = pcall(U.json_decode, text)
    if not ok or type(t) ~= "table" then
        -- o jogo caiu no meio de uma gravação: vale a cópia feita antes dela
        self:fail("catalog.json ilegível: " .. tostring(t))
        ok, t = pcall(U.json_decode, self.fs:read(Store.BACKUP) or "")
        if not ok or type(t) ~= "table" then
            self.cat = Store.default_catalog()
            return false
        end
    end
    U.strip_null(t)
    fix_table(t, "mods", {})
    fix_table(t, "groups", {})
    fix_table(t, "tags", {})
    fix_table(t, "profiles", {})
    for id, p in pairs(t.profiles) do
        if type(p) ~= "table" or type(p.name) ~= "string" or type(p.mods) ~= "table" then
            t.profiles[id] = nil
        end
    end
    t.version = t.version or 1
    t.rev = t.rev or 0
    t.updated = t.updated or 0
    for name, e in pairs(t.mods) do
        if type(e) == "table" then
            fix_table(e, "tags", {})
            fix_table(e, "groups", {})
            e.fav = e.fav and true or false
            e.hidden = e.hidden and true or false
            e.order = e.order or 0
            e.note = e.note or ""
        else
            t.mods[name] = nil
        end
    end
    self.cat = t
    return true
end

-- Relê o catálogo se outra ponta (companion/IA) mudou depois do nosso carregamento.
function Store:sync()
    local text = self.fs:read(Store.CATALOG)
    local ok, t = pcall(U.json_decode, text or "")
    if ok and type(t) == "table" and type(t.rev) == "number" and t.rev ~= (self.cat.rev or 0) then
        self:load_catalog()
    end
    self.disk_rev = self.cat.rev or 0
end

function Store:save_catalog()
    self.cat.rev = (self.cat.rev or 0) + 1
    self.cat.updated = os.time()
    local text = U.json_encode(self.cat)
    self.fs:write(Store.BACKUP, text)
    local ok, err = self.fs:write(Store.CATALOG, text)
    if not ok then
        self.cat.rev = self.cat.rev - 1
        self:fail("não gravei catalog.json: " .. tostring(err))
        return false, err
    end
    self.disk_rev = self.cat.rev
    return true, self.cat.rev
end

------------------------------------------------------------------
-- entradas por mod
------------------------------------------------------------------

function Store:entry(name, create)
    local e = self.cat.mods[name]
    if not e and create then
        e = Store.default_entry()
        self.cat.mods[name] = e
    end
    return e
end

function Store:set(name, field, value)
    local e = self:entry(name, true)
    e[field] = value
    return self:save_catalog()
end

function Store:toggle(name, field)
    local e = self:entry(name, true)
    e[field] = not e[field]
    local ok, r = self:save_catalog()
    return ok, r, e[field]
end

-- acrescenta ou remove um valor de uma lista da entrada (tags, groups)
function Store:toggle_in(name, field, value)
    local e = self:entry(name, true)
    local list = e[field]
    for i, v in ipairs(list) do
        if v == value then
            table.remove(list, i)
            local ok, r = self:save_catalog()
            return ok, r, false
        end
    end
    list[#list + 1] = value
    local ok, r = self:save_catalog()
    return ok, r, true
end

-- move um mod uma posição para cima (-1) ou para baixo (+1) na lista vista.
-- Renumera a lista inteira: com todos em 0 (o começo), trocar só dois números
-- jogaria o mod para uma das pontas.
function Store:move(name, sorted_names, dir)
    local pos
    for i, n in ipairs(sorted_names) do
        if n == name then
            pos = i
        end
    end
    if not pos then
        return false, "mod fora da lista"
    end
    if sorted_names[pos + dir] == nil then
        return true, self.cat.rev
    end
    local names = U.copy(sorted_names)
    names[pos], names[pos + dir] = names[pos + dir], names[pos]
    return self:set_order(names)
end

function Store:set_order(names)
    for i, n in ipairs(names) do
        self:entry(n, true).order = i
    end
    return self:save_catalog()
end

------------------------------------------------------------------
-- grupos e etiquetas
------------------------------------------------------------------

function Store:group_add(name)
    name = U.trim(name)
    if name == "" then
        return nil, tr("escreva um nome")
    end
    local base, id, n = U.slug(name), nil, 2
    id = base
    while self.cat.groups[id] do
        id = base .. "_" .. n
        n = n + 1
    end
    local order = 1
    for _, g in pairs(self.cat.groups) do
        order = math.max(order, (g.order or 0) + 1)
    end
    self.cat.groups[id] = { name = name, order = order }
    local ok = self:save_catalog()
    if not ok then
        return nil, tr("o jogo não deixou gravar")
    end
    return id
end

function Store:group_rename(id, name)
    local g = self.cat.groups[id]
    if not g then
        return false, "grupo inexistente"
    end
    g.name = U.trim(name)
    return self:save_catalog()
end

function Store:group_delete(id)
    if not self.cat.groups[id] then
        return false, "grupo inexistente"
    end
    self.cat.groups[id] = nil
    for _, e in pairs(self.cat.mods) do
        for i = #e.groups, 1, -1 do
            if e.groups[i] == id then
                table.remove(e.groups, i)
            end
        end
    end
    return self:save_catalog()
end

function Store:groups_sorted()
    return U.sort(U.to_array(self.cat.groups, "id"), function(a, b)
        return (a.value.order or 0) < (b.value.order or 0)
    end)
end

------------------------------------------------------------------
-- perfis: conjuntos de mods de cliente ligados
------------------------------------------------------------------

Store.PREVIOUS = "_antes"

function Store:profile_named(name)
    for id, p in pairs(self.cat.profiles) do
        if U.lower(p.name) == U.lower(U.trim(name)) then
            return id
        end
    end
end

-- sem id, cria um novo
function Store:profile_save(name, mods, id)
    name = U.trim(name)
    if name == "" then
        return nil, tr("escreva um nome")
    end
    if id == nil then
        local base, n = U.slug(name), 2
        id = base
        while self.cat.profiles[id] do
            id = base .. "_" .. n
            n = n + 1
        end
    end
    self.cat.profiles[id] = { name = name, mods = mods, by = "player", updated = os.time() }
    if not self:save_catalog() then
        return nil, tr("o jogo não deixou gravar")
    end
    return id
end

function Store:profile_delete(id)
    self.cat.profiles[id] = nil
    return self:save_catalog()
end

-- por nome; o conjunto anterior fica no fim
function Store:profiles_sorted()
    return U.sort(U.to_array(self.cat.profiles, "id"), function(a, b)
        if (a.id == Store.PREVIOUS) ~= (b.id == Store.PREVIOUS) then
            return b.id == Store.PREVIOUS
        end
        return U.lower(a.value.name) < U.lower(b.value.name)
    end)
end

-- todas as etiquetas em uso: [{tag=, n=}]
function Store:all_tags()
    local counts = {}
    for _, e in pairs(self.cat.mods) do
        for _, t in ipairs(e.tags) do
            counts[t] = (counts[t] or 0) + 1
        end
    end
    local out = {}
    for tag, n in pairs(counts) do
        out[#out + 1] = { tag = tag, n = n }
    end
    table.sort(out, function(a, b)
        return a.tag < b.tag
    end)
    return out
end

------------------------------------------------------------------
-- estado compartilhado (só leitura)
------------------------------------------------------------------

function Store:read_json(rel)
    local text = self.fs:read(rel)
    if not text or U.trim(text) == "" then
        return nil
    end
    local ok, t = pcall(U.json_decode, text)
    if not ok or type(t) ~= "table" then
        return nil, tostring(t)
    end
    return U.strip_null(t)
end

function Store:write_json(rel, t)
    return self.fs:write(rel, U.json_encode(t))
end

function Store:read_board()
    return self:read_json("shared/board.json")
end

function Store:read_index()
    return self:read_json("shared/index.json")
end

function Store:read_mods_index()
    return self:read_json("shared/mods-index.json")
end

Store.STATUS_ORDER = { bad = 1, planned = 2, in_progress = 3, blocked = 4, done = 5, cancelled = 6 }

-- tarefas do quadro em array ordenado: primeiro por situação, depois mais recentes
function Store.tasks_array(board, status_filter)
    local out = {}
    if not board or type(board.tasks) ~= "table" then
        return out
    end
    for id, t in pairs(board.tasks) do
        if type(t) == "table" and (not status_filter or t.status == status_filter) then
            t.id = t.id or id
            out[#out + 1] = t
        end
    end
    table.sort(out, function(a, b)
        local sa, sb = Store.STATUS_ORDER[a.status] or 9, Store.STATUS_ORDER[b.status] or 9
        if sa ~= sb then
            return sa < sb
        end
        return (a.updated or 0) > (b.updated or 0)
    end)
    return out
end

function Store.task_counts(board)
    local c = { total = 0, planned = 0, in_progress = 0, blocked = 0, done = 0, cancelled = 0 }
    for _, t in ipairs(Store.tasks_array(board)) do
        c.total = c.total + 1
        c[t.status] = (c[t.status] or 0) + 1
    end
    return c
end

return Store
