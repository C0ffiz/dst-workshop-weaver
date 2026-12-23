-- Testes de scripts/ww_util.lua
local U = require("ww_util")

T.test("util.json: objeto vazio é {} e array marcado vazio é []", function()
    T.eq(U.json_encode({}), "{}")
    T.eq(U.json_encode(U.mark_array({})), "[]")
    T.eq(U.json_encode({ 1, 2, 3 }), "[1,2,3]")
    T.eq(U.json_encode({ a = {}, b = U.mark_array({}), c = { "x" } }), '{"a":{},"b":[],"c":["x"]}')
end)

T.test("util.json: chaves em ordem estável, acentos preservados, escapes corretos", function()
    T.eq(U.json_encode({ zeta = 1, alfa = 2, beta = "éação 中文" }), '{"alfa":2,"beta":"éação 中文","zeta":1}')
    T.eq(U.json_encode('a"b\\c\nd\te'), '"a\\"b\\\\c\\nd\\te"')
    T.eq(U.json_encode("linha1\nlinha2"), '"linha1\\nlinha2"')
end)

T.test("util.json: números", function()
    T.eq(U.json_encode({ 0, -5, 1797984000, 1.5, 2 / 3 }), "[0,-5,1797984000,1.5,0.66666666666667]")
    T.eq(U.json_encode({ a = 0 / 0 }), '{"a":null}')
    T.eq(U.json_encode({ a = math.huge }), '{"a":null}')
    T.eq(U.json_encode({ a = true, b = false }), '{"a":true,"b":false}')
end)

T.test("util.json: null e sentinelas de null viram null", function()
    T.eq(U.json_encode({ a = U.null }), '{"a":null}')
    local fake = function() end
    U.game_null = fake
    T.eq(U.json_encode({ a = fake, b = 1 }), '{"a":null,"b":1}')
    U.game_null = nil
end)

T.test("util.json: erro claro em tipo não suportado", function()
    local ok, err = pcall(U.json_encode, { f = function() end })
    T.ok(not ok and tostring(err):find("tipo não suportado", 1, true), tostring(err))
    local cyc = {}
    cyc.self = cyc
    local ok2, err2 = pcall(U.json_encode, cyc)
    T.ok(not ok and tostring(err2):find("profundidade", 1, true), tostring(err2))
end)

T.test("util.json: codifica e decodifica de volta (estrutura aninhada)", function()
    local src = {
        tasks = {
            { id = "T-0001", title = "Corrigir crash do mod 中文", done = false, refs = { "a.lua", "b.lua" } },
            { id = "T-0002", title = "atualização", done = true, refs = U.mark_array({}) },
        },
        count = 2, ratio = 0.25, nothing = nil,
    }
    local text = U.json_encode(src)
    T.ok(text:find("mod 中文", 1, true) ~= nil, "UTF-8 vai inteiro: " .. text)
    T.eq(U.json_decode(text), src)
end)

T.test("util.json: sequência de escapes não vira metade de um caractere", function()
    -- bytes altos (0x80..0xFF) nunca são escapados, em nenhuma máquina
    for byte = 128, 255 do
        local s = "a" .. string.char(byte) .. "b"
        T.eq(U.json_encode(s), '"a' .. string.char(byte) .. 'b"', "byte " .. byte)
    end
    T.eq(U.json_encode("a\0b\31c\127"), '"a\\u0000b\\u001fc\127"', "0x7F não precisa de escape em JSON")
end)

T.test("util.json_parse: escapes unicode, pares substitutos e comentários", function()
    local v = U.json_parse('{"a":"\\u00e9\\u00e7","b":"\\ud83d\\ude00","c":1}')
    T.eq(v.a, "éç")
    T.eq(v.b, "\240\159\152\128")
    T.eq(v.c, 1)
    local w = U.json_parse('{ /* comentário */ "x": [1, 2, // outra linha\n 3], "y": null }')
    T.eq(w.x, { 1, 2, 3 })
    T.ok(U.is_null(w.y), "null deve virar sentinela")
end)

T.test("util.json_parse: recusa entradas inválidas", function()
    local bad = { "", "{", "{\"a\":}", "{\"a\":1,}", "[1,2", "\"sem fim", "{\"a\":1} lixo", "nope" }
    for _, s in ipairs(bad) do
        local v, err = U.json_parse(s)
        T.ok(v == nil and type(err) == "string", "deveria recusar: " .. s)
    end
    T.eq(U.json_parse(nil), nil)
end)

T.test("util.jsonl: separa linhas, conta inválidas e filtra por seq", function()
    local text = table.concat({
        U.json_encode({ seq = 1, v = "a" }),
        "",
        "{isso não é json",
        U.json_encode({ seq = 2, v = "b" }),
        U.json_encode({ seq = 3, v = "c" }),
    }, "\n") .. "\n"
    local all = U.jsonl(text)
    T.eq(#all, 3)
    T.eq(all.bad, 1)
    local after1 = U.jsonl(text, 1)
    T.eq(#after1, 2)
    T.eq(after1[1].v, "b")
    T.eq(U.jsonl(nil).bad, 0)
end)

T.test("util.strip_null: remove nulls em qualquer profundidade", function()
    local t = { a = U.null, b = { c = U.null, d = 1 }, e = { 1, U.null, 3 } }
    U.strip_null(t)
    T.eq(t.a, nil)
    T.eq(t.b.c, nil)
    T.eq(t.b.d, 1)
    T.eq(t.e[2], nil)
    T.eq(t.e[3], 3)
end)

T.test("util.fs: grava, lê, substitui, anexa e remove", function()
    local dir = T.tmpdir("util_fs") .. "/"
    local fs = U.fs(dir)
    T.eq(fs:read("naoexiste.json"), nil)
    T.eq(fs:exists("a.txt"), false)
    T.ok(fs:write("sub/a.txt", "primeiro"), "criar")
    T.eq(fs:read("sub/a.txt"), "primeiro")
    T.ok(fs:write("sub/a.txt", "segundo mais longo"), "substituir")
    T.eq(fs:read("sub/a.txt"), "segundo mais longo")
    T.eq(fs:exists("sub/a.txt"), true)
    T.eq(fs:exists("sub/a.txt.tmp"), false)
    T.ok(fs:append("sub/b.jsonl", '{"n":1}'))
    T.ok(fs:append("sub/b.jsonl", '{"n":2}'))
    T.eq(fs:read("sub/b.jsonl"), '{"n":1}\n{"n":2}\n')
    T.ok(fs:remove("sub/a.txt"))
    T.eq(fs:exists("sub/a.txt"), false)
    -- pasta que não existe é criada
    T.ok(fs:write("novo/sub/mais/arq.txt", "ok"), "criar pastas")
    T.eq(fs:read("novo/sub/mais/arq.txt"), "ok")
    -- mas um arquivo não vira pasta
    fs:write("arq.txt", "x")
    local okw, errw = fs:write("arq.txt/dentro.txt", "x")
    T.eq(okw, false)
    T.ok(type(errw) == "string")
end)

T.test("util.fs: read_tail devolve só linhas inteiras do fim", function()
    local dir = T.tmpdir("util_tail") .. "/"
    local fs = U.fs(dir)
    local lines = {}
    for i = 1, 40 do
        lines[#lines + 1] = string.format('{"linha":%02d,"texto":"xxxxxxxxxxxxxxxxxxxx"}', i)
    end
    fs:write("log.jsonl", table.concat(lines, "\n") .. "\n")
    local tail = fs:read_tail("log.jsonl", 150)
    T.ok(#tail < 300, "tail deve ser curto: " .. #tail)
    local rows = U.jsonl(tail)
    T.ok(#rows >= 2 and #rows <= 3, "devolve 2 ou 3 linhas inteiras, veio " .. #rows)
    T.eq(rows.bad, 0)
    T.eq(rows[#rows].linha, 40)
    T.eq(rows[1].linha, 41 - #rows)
    T.eq(fs:read_tail("log.jsonl", 100000), table.concat(lines, "\n") .. "\n")
    T.eq(fs:read_tail("nada.jsonl", 100), "")
end)

T.test("util.texto: trim, utf8len, truncate, one_line", function()
    T.eq(U.trim("  abc \n"), "abc")
    T.eq(U.utf8len("ação 中文"), 7)
    T.eq(U.truncate("abcdef", 3), "abc...")
    T.eq(U.truncate("abcdef", 6), "abcdef")
    T.eq(U.truncate("ação", 3), "açã...")
    T.eq(U.truncate("ação", 4), "ação")
    T.eq(U.truncate("伍迪变身皮肤美化", 5), "伍迪变身皮...")
    T.eq(U.truncate("伍迪变身皮肤美化", 8), "伍迪变身皮肤美化")
    T.eq(U.one_line("  linha 1\n\tlinha 2  \n"), "linha 1 linha 2")
    T.eq(U.one_line("abc", 2), "ab...")
    T.eq(U.one_line(nil), "")
end)

T.test("util.texto: fmt_num, ago, slug, safe_key", function()
    T.eq(U.fmt_num(58.26, 1), "58.3")
    T.eq(U.fmt_num(12.0, 0), "12")
    T.eq(U.fmt_num(nil), "--")
    T.eq(U.fmt_num(0 / 0), "--")
    local now = 1797984000
    T.eq(U.ago(now - 10, now), "agora")
    T.eq(U.ago(now - 300, now), "há 5 min")
    T.eq(U.ago(now - 7200, now), "há 2 h")
    T.eq(U.ago(nil), "nunca")
    T.eq(U.slug("  Meu Mundo: Base principal! "), "meu_mundo_base_principal")
    T.eq(U.slug("açãoção ção"), "acaocao_cao")
    T.eq(U.slug(""), "item")
    T.eq(U.slug("扫描地图"), "item", "só caracteres não latinos")
    T.eq(U.slug("伍迪变身皮肤美化 v2"), "v2")
    -- nomes reais de mods instalados: nada pode ser corrompido
    T.eq(U.fold("Révolt AÇÃO 中文 Škoda"), "revolt acao 中文 skoda")
    T.eq(U.fold("伍迪变身皮肤美化"), "伍迪变身皮肤美化")
    T.eq(U.fold("아이템 자리 지킴이 (Item Slot Keeper)"), "아이템 자리 지킴이 (item slot keeper)")
    T.eq(U.utf8len("中文"), 2)
    T.eq(U.utf8len("é"), 1)
    T.eq(U.trim(" \t\r\nmeio \n"), "meio")
    T.eq(U.safe_key("workshop-123"), "workshop-123")
    T.eq(U.safe_key("a b/c"), "a_x20b_x2Fc")
    T.eq(U.safe_key("../x"), "_x2Fx")
    T.eq(U.safe_key("nome..."), "nome")
    T.eq(U.safe_key("***"), "_x2A_x2A_x2A")
    T.eq(U.hash32("a"), 177670)
    T.eq(U.hash32("abc"), 193485963)
    T.eq(U.hex32(U.hash32("abc")), "0b885c8b")
end)

T.test("util.tabelas: sort estável, to_array, copy", function()
    local list = { { k = "b", i = 1 }, { k = "a", i = 2 }, { k = "b", i = 3 }, { k = "a", i = 4 } }
    U.sort(list, function(x, y)
        return x.k < y.k
    end)
    T.eq(list[1].i, 2)
    T.eq(list[2].i, 4)
    T.eq(list[3].i, 1)
    T.eq(list[4].i, 3)
    local arr = U.to_array({ b = 2, a = 1 })
    T.eq(arr[1].key, "a")
    T.eq(arr[2].value, 2)
    T.eq(U.count({ a = 1, b = 2 }), 2)
    T.ok(U.contains({ "x", "y" }, "y") and not U.contains({ "x" }, "y"))
    local orig = { x = 1, sub = { y = 2 } }
    local cp = U.deep_copy(orig)
    cp.sub.y = 3
    T.eq(orig.sub.y, 2)
end)

T.test("util.safe: captura erro sem propagar e devolve traceback", function()
    U.last_error = nil
    local seen = {}
    U.on_error = function(msg)
        seen[#seen + 1] = msg
    end
    local ok, err = U.safe("teste", function()
        error("boom", 0)
    end)
    T.eq(ok, false)
    T.ok(tostring(err):find("boom", 1, true) ~= nil, tostring(err))
    T.eq(U.last_error.label, "teste")
    T.eq(#seen, 1)
    U.on_error = nil
    local ok2, a, b = U.safe("soma", function(x, y)
        return x + y, x * y
    end, 3, 4)
    T.eq(ok2, true)
    T.eq(a, 7)
    T.eq(b, 12)
end)
