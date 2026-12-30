-- Testes de scripts/ww_bridge.lua
local U = require("ww_util")
local Bridge = require("ww_bridge")

local function fresh(sub, ctx)
    for _, d in ipairs({ "game", "perf/sessions", "reports", "log", "shared" }) do
        T.tmpdir(sub .. "/" .. d)
    end
    local fs = U.fs(WW_TEST_TMP .. "/" .. sub .. "/")
    return Bridge.new(fs, ctx or "client"), fs
end

local function outbox(fs)
    local rows = U.jsonl(fs:read(Bridge.OUTBOX))
    assert(type(table.remove(rows, 1).box) == "string", "a 1ª linha dá o nome da caixa")
    return rows
end

T.test("bridge: o que foi lido sai da caixa; o resto e a numeração sobrevivem à próxima sessão", function()
    local b, fs = fresh("bridge_ack")
    for i = 1, 4 do b:emit("event", { n = i }) end
    fs:write(Bridge.INBOX, U.json_encode({ hb = 1, seq = 0, items = U.mark_array({}), ack = { box = "outra", seq = 99 } }))
    b:drop_read(b:read_inbox())
    T.eq(#b.waiting, 4, "resposta para outra caixa não conta")
    fs:write(Bridge.INBOX, U.json_encode({ hb = 1, seq = 0, items = U.mark_array({}), ack = { box = b.box, seq = 3 } }))
    local b2 = Bridge.new(fs)
    T.eq(b2.box, b.box)
    b2:emit("event", { n = 5 })
    local rows = outbox(fs)
    T.eq({ rows[1].seq, rows[2].seq, #rows }, { 4, 5, 2 })
    -- tudo lido e arquivo perdido: a numeração não volta para trás na mesma caixa
    fs:write(Bridge.INBOX, U.json_encode({ hb = 1, seq = 0, items = U.mark_array({}), ack = { box = b.box, seq = 5 } }))
    local b3 = Bridge.new(fs)
    T.eq(#b3.waiting, 0)
    b3:emit("event", {})
    T.eq(outbox(fs)[1].seq, 6)
end)

T.test("bridge: sem companheiro a caixa não cresce para sempre, e só a última lista de mods fica", function()
    local b, fs = fresh("bridge_max")
    for i = 1, 5 do b:snapshot({ { name = "m" .. i } }, {}) end
    T.eq(#outbox(fs), 1)
    T.eq(outbox(fs)[1].data.mods[1].name, "m5")
    for i = 1, Bridge.MAX_WAITING + 10 do b:emit("event", { n = i }) end
    local rows = outbox(fs)
    T.eq(#rows, Bridge.MAX_WAITING)
    T.eq(rows[#rows].data.n, Bridge.MAX_WAITING + 10)
end)

T.test("bridge: emit grava uma linha json por mensagem, com seq crescente", function()
    local b, fs = fresh("bridge_emit")
    T.ok(b:emit("task.create", { title = 'Olá "mundo"' }))
    T.ok(b:emit("event", { name = "x" }))
    local rows = outbox(fs)
    T.eq(#rows, 2)
    T.eq(rows[1].seq, 1)
    T.eq(rows[2].seq, 2)
    T.eq(rows[1].kind, "task.create")
    T.eq(rows[1].ctx, "client")
    T.eq(rows[1].data.title, 'Olá "mundo"')
    T.eq(rows[1].ww, U.VERSION)
    T.ok(type(rows[1].ts) == "number")
    T.eq(rows[2].data.name, "x")
    T.ok(b:io_ok())
end)

T.test("bridge: hello é enviado uma vez e registra o carregamento", function()
    local b, fs = fresh("bridge_hello", "frontend")
    T.ok(b:hello({ game_version = "768736" }))
    T.ok(b:hello({}))
    local rows = outbox(fs)
    T.eq(#rows, 2)
    T.eq(rows[1].kind, "hello")
    T.eq(rows[1].data.game_version, "768736")
    T.eq(rows[1].ctx, "frontend")
    T.eq(rows[2].kind, "event")
    T.eq(rows[2].data.name, "weaver.load")
end)

T.test("bridge: task exige título e deixa o texto em uma linha", function()
    local b = fresh("bridge_task")
    local ok, err = b:task("", "corpo")
    T.eq(ok, false)
    T.ok(type(err) == "string")
    T.ok(b:task("  Corrigir\n crash ", "linha 1\nlinha 2", "crash", "workshop-1"))
    local rows = outbox(b.fs)
    T.eq(#rows, 1)
    T.eq(rows[1].data, { title = "Corrigir crash", body = "linha 1 linha 2", kind = "crash", mod = "workshop-1" })
    b:task("Sem extras")
    T.eq(outbox(b.fs)[2].data.kind, "other")
end)

-- confere no texto bruto que uma lista vazia foi gravada como [] e não como {}
local function nth_line_has(fs, n, literal)
    local line
    for l in fs:read(Bridge.OUTBOX):gmatch("[^\n]+") do
        if n == 1 then
            line = l
        end
        n = n - 1
    end
    return line ~= nil and line:find(literal, 1, true) ~= nil
end

T.test("bridge: snapshot grava a lista mesmo quando vazia", function()
    local b = fresh("bridge_snap")
    b:snapshot({}, { name = "Mundo" })
    T.eq(outbox(b.fs)[1].data.mods, {})
    T.eq(outbox(b.fs)[1].data.world.name, "Mundo")
    T.ok(nth_line_has(b.fs, 2, '"mods":[]'), "lista vazia deve ser [] e não {}")
    b:snapshot({ { name = "a", kind = "client", enabled = true } }, {})
    T.eq(#outbox(b.fs)[1].data.mods, 1)
    T.ok(nth_line_has(b.fs, 2, '"world":{}'), "objeto vazio deve ser {} e não []")
end)

T.test("bridge: inbox — não lidas, marcar visto e lembrar na próxima sessão", function()
    local b, fs = fresh("bridge_inbox")
    T.eq(b:read_inbox(), nil)
    T.eq(#b:unread(nil), 0)
    local inbox = { hb = os.time(), seq = 3, items = {
        { id = 1, kind = "message", text = "a" },
        { id = 2, kind = "notice", text = "b" },
        { id = "x", kind = "notice", text = "ignorada" },
        { id = 3, kind = "message", text = "c" },
    } }
    fs:write(Bridge.INBOX, U.json_encode(inbox))
    local loaded = b:read_inbox()
    T.eq(#b:unread(loaded), 3)
    T.eq(b.seen.inbox, 0, "consultar não pode marcar como visto")
    T.eq(b:mark_seen(loaded), 3)
    T.eq(#b:unread(loaded), 0)
    local b2 = Bridge.new(fs)
    T.eq(b2.seen.inbox, 3)
    T.eq(#b2:unread(b2:read_inbox()), 0)
    -- chega uma nova
    inbox.items[#inbox.items + 1] = { id = 4, kind = "message", text = "d" }
    inbox.seq = 4
    fs:write(Bridge.INBOX, U.json_encode(inbox))
    local nova = b2:unread(b2:read_inbox())
    T.eq(#nova, 1)
    T.eq(nova[1].id, 4)
    fs:write(Bridge.INBOX, "{quebrado")
    T.eq(b2:read_inbox(), nil)
end)

T.test("bridge: companion_alive olha a idade do heartbeat", function()
    local b = fresh("bridge_hb")
    local now = os.time()
    local alive, age = b:companion_alive({ hb = now - 10 }, now)
    T.eq(alive, true)
    T.eq(age, 10)
    T.eq(b:companion_alive({ hb = now - 200 }, now), false)
    T.eq(b:companion_alive(nil, now), false)
    T.eq(b:companion_alive({}, now), false)
    T.eq(b:companion_alive({ hb = now + 500 }, now), false, "relógio no futuro não conta")
end)

T.test("bridge: save_perf grava a sessão, o latest.json e avisa", function()
    local b, fs = fresh("bridge_perf")
    local report = { ctx = "client", frame = { fps_avg = 60 }, findings = { { level = "ok" } } }
    local rel = b:save_perf(report)
    T.ok(rel:match("^perf/sessions/.-_client%.json$") ~= nil, rel)
    T.ok(fs:read(rel) ~= nil)
    T.ok(fs:read("perf/latest.json") ~= nil)
    local row = outbox(fs)[1]
    T.eq(row.kind, "perf.session")
    T.eq(row.data.file, rel)
    T.eq(row.data.summary.fps_avg, "60.0")
    T.eq(row.data.summary.findings, 1)
    local rel2 = b:save_perf({ ctx = "client", findings = {} }, "2026-01-01_00-00-00_client")
    T.eq(rel2, "perf/sessions/2026-01-01_00-00-00_client.json")
end)

T.test("bridge: log_error grava arquivo legível", function()
    local b, fs = fresh("bridge_erros")
    T.ok(b:log_error("erro 1"))
    T.ok(b:log_error("erro 2"))
    local rows = U.jsonl(fs:read(Bridge.ERRORS))
    T.eq(#rows, 2)
    T.eq(rows[2].msg, "erro 2")
end)

T.test("bridge: io_ok fica falso quando não consegue gravar", function()
    local base = T.tmpdir("bridge_sem") .. "/"
    local b = Bridge.new(U.fs(base, base .. "nao/existe/"))
    local ok = b:emit("task.create", { title = "x" })
    T.eq(ok, false)
    T.eq(b.seq, 1, "seq conta mesmo quando falha")
    T.eq(b.failed, 1)
    T.eq(b:io_ok(), false)
end)
