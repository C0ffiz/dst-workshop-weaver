-- ww_bridge: ponte por arquivos entre o jogo e o que está fora dele.
-- Contrato: docs/BRIDGE-PROTOCOL.md. Não depende do motor do jogo.

local U = require("ww_util")
local Store = require("ww_store")

local Bridge = {}
Bridge.__index = Bridge

Bridge.OUTBOX = "game/outbox.jsonl"
Bridge.INBOX = "game/inbox.json"
Bridge.SEEN = "game/seen.json"
Bridge.ERRORS = "log/game-errors.log"
Bridge.HB_MAX_AGE = 90 -- segundos até o heartbeat do companion ser considerado velho

function Bridge.new(fs, ctx)
    local b = setmetatable({}, Bridge)
    b.fs = fs
    b.store = Store.new(fs)
    b.ctx = ctx or "client"
    b.seq = 0
    b.seen = { inbox = 0 }
    b.hello_sent = false
    b.failed = 0
    b:load_seen()
    return b
end

------------------------------------------------------------------
-- saída (jogo → fora)
------------------------------------------------------------------

function Bridge:emit(kind, data, ctx)
    self.seq = self.seq + 1
    local msg = {
        seq = self.seq,
        ts = os.time(),
        ww = U.VERSION,
        ctx = ctx or self.ctx,
        kind = kind,
        data = data or {},
    }
    local ok = self.fs:append(Bridge.OUTBOX, U.json_encode(msg))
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
        return false, "título vazio"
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
        file = "state/" .. rel,
        summary = { fps_avg = U.fmt_num(f.fps_avg, 1), findings = #report.findings },
    })
    return rel
end

function Bridge:save_report(kind, id, report)
    local rel = "reports/" .. U.safe_key(kind .. "-" .. id) .. ".json"
    local ok, err = self.fs:write(rel, U.json_encode(report))
    if ok then
        return "state/" .. rel
    end
    return nil, err
end

-- erros capturados dentro do jogo ficam em arquivo para a IA poder ler
function Bridge:log_error(msg)
    return self.fs:append(Bridge.ERRORS, U.json_encode({ ts = os.time(), msg = tostring(msg) }))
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
    return self.fs.io_ok and self.failed == 0
end

return Bridge
