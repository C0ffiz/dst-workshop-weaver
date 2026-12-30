-- ww_bridge: ponte por arquivos entre o jogo e o que está fora dele.
-- Contrato: docs/BRIDGE-PROTOCOL.md. Não depende do motor do jogo.

local U = require("ww_util")
local tr = require("ww_lang").tr
local Store = require("ww_store")

local Bridge = {}
Bridge.__index = Bridge

Bridge.OUTBOX = "game/outbox.jsonl"
Bridge.INBOX = "game/inbox.json"
Bridge.SEEN = "game/seen.json"
Bridge.ERRORS = "log/game-errors.log"
Bridge.MAX_WAITING = 200
Bridge.HB_MAX_AGE = 90 -- segundos até o heartbeat do companion ser considerado velho

function Bridge.new(fs, ctx)
    local b = setmetatable({}, Bridge)
    b.fs = fs
    b.store = Store.new(fs)
    b.ctx = ctx or "client"
    b.seen = { inbox = 0 }
    b.hello_sent = false
    b.failed = 0
    b:load_seen()
    b:load_outbox()
    return b
end

------------------------------------------------------------------
-- saída (jogo → fora)
------------------------------------------------------------------

-- A caixa de saída é regravada inteira a cada pedido (o motor não acrescenta). A
-- 1ª linha dá o nome da caixa; o companheiro responde em inbox.json, em `ack`, até
-- que seq já leu, e o que ele leu sai daqui.
function Bridge:load_outbox()
    self.box, self.seq, self.waiting = nil, 0, {}
    for _, m in ipairs(U.jsonl(self.fs:read(Bridge.OUTBOX) or "")) do
        if m.box ~= nil then
            self.box = tostring(m.box)
        elseif type(m.seq) == "number" and type(m.kind) == "string" then
            self.waiting[#self.waiting + 1] = { seq = m.seq, kind = m.kind, line = U.json_encode(m) }
            self.seq = math.max(self.seq, m.seq)
        end
    end
    if self.box == nil then
        self.box = ("%x-%x"):format(os.time(), math.random(0, 0xffffff))
        self.waiting = {}
    end
    self:drop_read(self:read_inbox())
end

function Bridge:drop_read(inbox)
    local ack = inbox ~= nil and inbox.ack or nil
    if type(ack) ~= "table" or ack.box ~= self.box or type(ack.seq) ~= "number" then
        return
    end
    self.seq = math.max(self.seq, ack.seq)
    local left = {}
    for _, m in ipairs(self.waiting) do
        if m.seq > ack.seq then
            left[#left + 1] = m
        end
    end
    self.waiting = left
end

-- destes só o último interessa: a lista de mods é grande, e a busca anterior já não vale
local ONLY_LAST = { ["mods.snapshot"] = true, ["workshop.search"] = true }

function Bridge:emit(kind, data, ctx)
    self.seq = self.seq + 1
    if ONLY_LAST[kind] then
        for i = #self.waiting, 1, -1 do
            if self.waiting[i].kind == kind then
                table.remove(self.waiting, i)
            end
        end
    end
    self.waiting[#self.waiting + 1] = { seq = self.seq, kind = kind, line = U.json_encode({
        seq = self.seq,
        ts = os.time(),
        ww = U.VERSION,
        ctx = ctx or self.ctx,
        kind = kind,
        data = data or {},
    }) }
    -- sem companheiro ninguém lê: não deixa crescer para sempre
    while #self.waiting > Bridge.MAX_WAITING do
        table.remove(self.waiting, 1)
    end
    local lines = { U.json_encode({ box = self.box }) }
    for i, m in ipairs(self.waiting) do
        lines[i + 1] = m.line
    end
    local ok = self.fs:write(Bridge.OUTBOX, table.concat(lines, "\n") .. "\n")
    if not ok then
        self.failed = self.failed + 1
    end
    return ok, self.seq
end

function Bridge:hello(extra)
    if self.hello_sent then
        return true
    end
    self.hello_sent = true
    local ok = self:emit("hello", extra or {})
    self:event("weaver.load", { version = U.VERSION })
    return ok
end

function Bridge:event(name, data)
    return self:emit("event", { name = name, data = data or {} })
end

-- pedido escrito pelo jogador dentro do jogo
function Bridge:task(title, body, kind, mod)
    title = U.one_line(title, 120)
    if title == "" then
        return false, tr("escreva um nome")
    end
    return self:emit("task.create", {
        title = title,
        body = U.one_line(body, 4000),
        kind = kind or "other",
        mod = mod,
    })
end

function Bridge:snapshot(mods, world)
    local list = U.mark_array(mods or {})
    return self:emit("mods.snapshot", { mods = list, world = world or {} })
end

-- grava uma sessão de desempenho e avisa que ela existe
function Bridge:save_perf(report, id)
    id = id or (U.stamp(os.time()) .. "_" .. (report.ctx or self.ctx))
    local rel = "perf/sessions/" .. U.safe_key(id) .. ".json"
    local ok, err = self.fs:write(rel, U.json_encode(report))
    if not ok then
        return nil, err
    end
    self.fs:write("perf/latest.json", U.json_encode(report))
    local f = report.frame or {}
    self:emit("perf.session", {
        id = id,
        file = rel,
        summary = { fps_avg = U.fmt_num(f.fps_avg, 1), findings = #report.findings },
    })
    return rel
end

-- erros capturados dentro do jogo ficam em arquivo para a IA poder ler
function Bridge:log_error(msg)
    return self.fs:append(Bridge.ERRORS, U.json_encode({ ts = os.time(), msg = tostring(msg) }), 200)
end

------------------------------------------------------------------
-- entrada (fora → jogo)
------------------------------------------------------------------

function Bridge:load_seen()
    local t = self.store:read_json(Bridge.SEEN)
    if t and type(t.inbox) == "number" then
        self.seen.inbox = t.inbox
    end
end

function Bridge:save_seen()
    return self.fs:write(Bridge.SEEN, U.json_encode(self.seen))
end

function Bridge:read_inbox()
    local inbox = self.store:read_json(Bridge.INBOX)
    if not inbox or type(inbox.items) ~= "table" then
        return nil
    end
    return inbox
end

-- itens ainda não mostrados ao jogador (não marca como vistos)
function Bridge:unread(inbox)
    local out = {}
    if inbox then
        for _, it in ipairs(inbox.items) do
            if type(it) == "table" and type(it.id) == "number" and it.id > self.seen.inbox then
                out[#out + 1] = it
            end
        end
    end
    return out
end

function Bridge:mark_seen(inbox)
    local top = self.seen.inbox
    if inbox then
        for _, it in ipairs(inbox.items or {}) do
            if type(it) == "table" and type(it.id) == "number" and it.id > top then
                top = it.id
            end
        end
    end
    if top ~= self.seen.inbox then
        self.seen.inbox = top
        self:save_seen()
    end
    return top
end

-- o companion está rodando? (heartbeat recente)
function Bridge:companion_alive(inbox, now)
    if not inbox or type(inbox.hb) ~= "number" then
        return false, 0
    end
    local age = (now or os.time()) - inbox.hb
    return age >= 0 and age <= Bridge.HB_MAX_AGE, age
end

function Bridge:io_ok()
    return self.failed == 0
end

return Bridge
