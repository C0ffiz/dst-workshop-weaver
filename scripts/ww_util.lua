-- ww_util: utilidades do Workshop Weaver que não dependem do motor do jogo.
-- Lua 5.1. Carregado por require("ww_util") dentro do mod e pelos testes fora do jogo.

local M = {}
M.VERSION = "0.6.3"
M.GITHUB = "github.com/C0ffiz/dst-workshop-weaver"

M.last_error = nil      -- { label, err, ts } do último erro capturado por safe()
M.on_error = nil        -- function(msg) opcional, chamada a cada erro capturado

local ARRAY_MT = { __ww_array = true }

------------------------------------------------------------------
-- texto
------------------------------------------------------------------

-- Faixas de bytes escritas por extenso de propósito: no Windows, classes como
-- %c e %s do Lua 5.1 classificam bytes altos (0x80..0xFF) de forma dependente
-- do runtime, e isso corromperia nomes de mods em chinês, coreano etc.
function M.trim(s)
    s = tostring(s or "")
    return (s:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", ""))
end

-- tamanho em caracteres (code points), não em bytes
function M.utf8len(s)
    local n = 0
    for _ in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1
    end
    return n
end

-- corta por caracteres e acrescenta "..." quando corta
function M.truncate(s, n)
    s = tostring(s or "")
    local out, len = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        len = len + 1
        if len > n then
            out[#out + 1] = "..."
            break
        end
        out[#out + 1] = ch
    end
    return table.concat(out)
end

-- minúsculas só no ASCII. string.lower depende do idioma do Windows e estraga
-- letras acentuadas em UTF-8 ("atenção" vira lixo)
function M.lower(s)
    return (tostring(s or ""):gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
end

-- Nome de mundo, servidor ou pessoa: tira as marcas invisíveis de direção do texto, que as letras do jogo mostram como "?"
function M.name(s)
    s = tostring(s or ""):gsub("\226\128[\139-\143\170-\174]", ""):gsub("\226\129[\160-\169]", ""):gsub("%s+", " ")
    return M.trim(s)
end

-- deixa o texto em uma linha só, para listas e títulos
function M.one_line(s, max)
    s = tostring(s or "")
    s = s:gsub("\r", ""):gsub("\t", " "):gsub("[\n]+", " "):gsub(" +", " ")
    s = M.trim(s)
    if max then
        s = M.truncate(s, max)
    end
    return s
end

-- tira acentos de letras latinas e põe o ASCII em minúsculas; o resto fica como está
local FOLD = {}
do
    local groups = {
        { "áàâãäå", "a" }, { "ÁÀÂÃÄÅ", "a" }, { "éèêë", "e" }, { "ÉÈÊË", "e" },
        { "íìîï", "i" }, { "ÍÌÎÏ", "i" }, { "óòôõöø", "o" }, { "ÓÒÔÕÖØ", "o" },
        { "úùûü", "u" }, { "ÚÙÛÜ", "u" }, { "ýÿ", "y" }, { "Ý", "y" },
        { "ç", "c" }, { "Ç", "c" }, { "ñ", "n" }, { "Ñ", "n" },
        { "š", "s" }, { "Š", "s" }, { "ž", "z" }, { "Ž", "z" },
        { "đ", "d" }, { "Đ", "d" }, { "ł", "l" }, { "Ł", "l" },
        { "æ", "ae" }, { "Æ", "ae" }, { "ß", "ss" },
    }
    for _, g in ipairs(groups) do
        for ch in g[1]:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            FOLD[ch] = g[2]
        end
    end
end

local function ascii_lower(ch)
    local b = ch:byte()
    if b >= 65 and b <= 90 then
        return string.char(b + 32)
    end
    return ch
end

function M.fold(s)
    local out = {}
    for ch in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        out[#out + 1] = FOLD[ch] or ascii_lower(ch)
    end
    return table.concat(out)
end

local function two(n)
    return string.format("%02d", n)
end

function M.stamp(ts)
    local t = os.date("*t", ts or os.time())
    return string.format("%04d-%02d-%02d_%02d-%02d-%02d", t.year, t.month, t.day, t.hour, t.min, t.sec)
end

function M.strftime(ts)
    if not ts or ts <= 0 then
        return "--"
    end
    local t = os.date("*t", ts)
    -- {1} dia, {2} mês: a ordem muda com o idioma
    return require("ww_lang").tr("{1}/{2} {3}", two(t.day), two(t.month), two(t.hour) .. ":" .. two(t.min))
end

-- "agora", "há 5 min", "há 2 h" ou a data
function M.ago(ts, now)
    local tr = require("ww_lang").tr
    if not ts or ts <= 0 then
        return tr("nunca")
    end
    local d = (now or os.time()) - ts
    if d < 45 then
        return tr("agora")
    elseif d < 3600 then
        return tr("há {1} min", math.floor(d / 60 + 0.5))
    elseif d < 86400 then
        return tr("há {1} h", math.floor(d / 3600 + 0.5))
    end
    return M.strftime(ts)
end

function M.fmt_num(v, dec)
    dec = dec or 0
    if type(v) ~= "number" or v ~= v then
        return "--"
    end
    local s = string.format("%." .. dec .. "f", v)
    -- 1.0 -> 1 (só quando não pediram casas decimais)
    if dec == 0 then
        s = s:gsub("%.0$", "")
    end
    return s
end

-- 1234567 -> "1 234 567": o espaço se lê igual em qualquer idioma
function M.fmt_big(n)
    local s = string.format("%.0f", tonumber(n) or 0)
    local lead = (#s - 1) % 3 + 1
    return s:sub(1, lead) .. (s:sub(lead + 1):gsub("(...)", " %1"))
end

------------------------------------------------------------------
-- tabelas
------------------------------------------------------------------

function M.count(t)
    local n = 0
    for _ in pairs(t) do
        n = n + 1
    end
    return n
end

function M.keys(t)
    local out = {}
    for k in pairs(t) do
        out[#out + 1] = k
    end
    table.sort(out, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return out
end

function M.copy(t)
    local out = {}
    for k, v in pairs(t) do
        out[k] = v
    end
    return out
end

function M.deep_copy(t)
    if type(t) ~= "table" then
        return t
    end
    local out = {}
    for k, v in pairs(t) do
        out[k] = type(v) == "table" and M.deep_copy(v) or v
    end
    return out
end

-- tabela {chave=valor} -> array {{key=, value=}} ordenado por chave
function M.to_array(t, key_field)
    local out = {}
    for k, v in pairs(t) do
        local row = { value = v }
        row[key_field or "key"] = k
        out[#out + 1] = row
    end
    table.sort(out, function(a, b)
        return tostring(a[key_field or "key"]) < tostring(b[key_field or "key"])
    end)
    return out
end

-- ordenação estável: desempata pela posição original
function M.sort(t, less)
    local idx = {}
    for i, v in ipairs(t) do
        idx[v] = i
    end
    table.sort(t, function(a, b)
        if less(a, b) then
            return true
        end
        if less(b, a) then
            return false
        end
        return idx[a] < idx[b]
    end)
    return t
end

function M.contains(t, v)
    for _, x in ipairs(t) do
        if x == v then
            return true
        end
    end
    return false
end

function M.push(list, v)
    list[#list + 1] = v
    return list
end

------------------------------------------------------------------
-- identificadores e hash
------------------------------------------------------------------

local uid_counter = 0

function M.uid(prefix)
    uid_counter = uid_counter + 1
    return string.format("%s%s-%d", prefix or "", M.stamp(os.time()), uid_counter)
end

-- djb2 módulo 2^32, para detectar mudança de conteúdo.
-- Só aritmética: funciona em Lua 5.1 e em LuaJIT sem biblioteca de bits.
function M.hash32(s)
    local h = 5381
    for i = 1, #s do
        h = (h * 33 + s:byte(i)) % 4294967296
    end
    return h
end

function M.hex32(n)
    return string.format("%08x", n % 4294967296)
end

-- só nomes seguros para caminhos: [A-Za-z0-9._-]; o resto vira _xNN.
-- Pontos no começo e no fim são removidos (esconder arquivo, "..", fim inválido no Windows).
function M.safe_key(s)
    s = tostring(s or "")
    s = s:gsub("[^0-9A-Za-z._%-]", function(c)
        return string.format("_x%02X", c:byte())
    end)
    s = s:gsub("^%.*", ""):gsub("%.*$", "")
    if s == "" then
        s = "_"
    end
    return s
end

function M.slug(s)
    s = M.fold(s)
    s = s:gsub("[^0-9A-Za-z]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    return s ~= "" and s or "item"
end

------------------------------------------------------------------
-- arquivos
------------------------------------------------------------------

-- O que o motor deixa um mod fazer (medido no jogo, versão 768999):
--   ler       qualquer arquivo
--   gravar    só "unsafedata/nome", modo "w" exato, sem subpasta e terminando em
--             .json, .txt ou .xml; o motor guarda em
--             Documentos/Klei/DoNotStarveTogether/<id>/client_save/unsafedata
--   o resto   acrescentar, renomear e apagar não existem, e seek DERRUBA o jogo
-- Uma gravação recusada volta como "arquivo não existe", sem aviso no log.
--
-- Por isso tudo que o jogo grava ou lê mora em unsafedata, também o que o companheiro
-- responde: ele fica em outra pasta, e num mod que veio pela Steam o jogo não enxerga
-- arquivos que aparecem depois. O caminho (rel) é o mesmo nos dois lados;
-- workspace/lib/store.mjs tem as mesmas duas tabelas.
local OWNED = { "catalog.json", "catalog.bak.json", "settings.json", "game/outbox.jsonl", "game/seen.json", "perf/", "log/crashes.jsonl", "log/game-errors.log", "dev/response.json",
    -- do companheiro para o jogo
    "game/inbox.json", "shared/board.json", "shared/index.json", "shared/mods-index.json", "shared/branch-view.json", "shared/workshop-search.json", "shared/workshop-action.json", "dev/request.json" }

function M.game_file(rel)
    for _, o in ipairs(OWNED) do
        if rel == o or (o:sub(-1) == "/" and rel:sub(1, #o) == o) then
            return "weaver." .. rel:gsub("/", ".") .. (rel:sub(-5) == ".json" and "" or ".txt")
        end
    end
end

-- root: para o resto, que só existe nos testes e em ai/. own: a pasta da troca ("unsafedata/")
function M.fs(root, own)
    local fs = { root = root, own = own or root, last_error = nil }

    function fs:path(rel)
        local mine = M.game_file(rel)
        return mine ~= nil and self.own .. mine or self.root .. rel
    end

    -- nome recusado pelo motor vem como erro de Lua, não como nil
    local function open(path, mode)
        local ok, f, e = pcall(io.open, path, mode)
        if ok and f then
            return f
        end
        fs.last_error = tostring(ok and e or f)
        return nil, fs.last_error
    end

    function fs:read(rel)
        local f, e = open(self:path(rel), "rb")
        if not f then
            return nil, e
        end
        local data = f:read("*a")
        f:close()
        return data
    end

    -- não é atômico: quem lê do outro lado tenta de novo se vier pela metade
    function fs:write(rel, data)
        local f, e = open(self:path(rel), "w")
        if not f then
            return false, e
        end
        local ok, e2 = f:write(data)
        f:close()
        if not ok then
            self.last_error = tostring(e2)
            return false, self.last_error
        end
        return true
    end

    -- acrescenta uma linha, guardando só as últimas max
    function fs:append(rel, line, max)
        local lines = {}
        for l in (self:read(rel) or ""):gmatch("[^\n]+") do
            lines[#lines + 1] = l
        end
        lines[#lines + 1] = line
        while #lines > max do
            table.remove(lines, 1)
        end
        return self:write(rel, table.concat(lines, "\n") .. "\n")
    end

    -- o companheiro apaga os vazios
    function fs:clear(rel)
        return self:write(rel, "")
    end

    return fs
end

------------------------------------------------------------------
-- JSON: codificador próprio (o do jogo transforma {} em [])
------------------------------------------------------------------

local ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
              ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

-- só bytes de controle ASCII precisam de escape em JSON
-- bytes 0..31, aspas e barra invertida. Montado por código: um NUL dentro de uma
-- classe de padrão Lua é lido como fim do padrão (por isso %z para o byte 0).
local ESCAPE_PATTERN = "[%z" .. string.char(1) .. "-" .. string.char(31) .. string.char(34)
    .. string.char(92, 92) .. "]"
local function esc_string(s)
    return (s:gsub(ESCAPE_PATTERN, function(c)
        return ESC[c] or string.format("\\u%04x", c:byte())
    end))
end

local function is_array(t)
    if getmetatable(t) == ARRAY_MT then
        return true
    end
    local n = #t
    if n == 0 then
        return false
    end
    local seen = 0
    for k in pairs(t) do
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            return false
        end
        seen = seen + 1
    end
    return seen == n
end

-- marca uma tabela para ser sempre gravada como array (mesmo vazia)
function M.mark_array(t)
    return setmetatable(t, ARRAY_MT)
end

local function enc_number(n)
    if n ~= n or n == math.huge or n == -math.huge then
        return "null"
    end
    if n == math.floor(n) and math.abs(n) < 1e15 then
        return string.format("%.0f", n)
    end
    return string.format("%.14g", n)
end

local function encode(v, depth)
    local tv = type(v)
    if v == nil or M.is_null(v) then
        return "null"
    elseif tv == "boolean" then
        return v and "true" or "false"
    elseif tv == "number" then
        return enc_number(v)
    elseif tv == "string" then
        return '"' .. esc_string(v) .. '"'
    elseif tv ~= "table" then
        error("ww_util.json_encode: tipo não suportado: " .. tv, 0)
    end
    if depth > 64 then
        error("ww_util.json_encode: profundidade máxima excedida", 0)
    end
    local out = {}
    if is_array(v) then
        for i = 1, #v do
            out[i] = encode(v[i], depth + 1)
        end
        return "[" .. table.concat(out, ",") .. "]"
    end
    for _, k in ipairs(M.keys(v)) do
        if v[k] ~= nil then
            out[#out + 1] = '"' .. esc_string(tostring(k)) .. '":' .. encode(v[k], depth + 1)
        end
    end
    return "{" .. table.concat(out, ",") .. "}"
end

function M.json_encode(v)
    return encode(v, 0)
end

------------------------------------------------------------------
-- JSON: decodificador reserva (o do jogo é usado quando existir)
------------------------------------------------------------------

M.null = setmetatable({}, { __tostring = function() return "json.null" end })

local Parse = {}
Parse.__index = Parse

function Parse:new(s)
    return setmetatable({ s = s, i = 1, len = #s }, self)
end

function Parse:err(msg)
    return nil, ("json posição %d: %s"):format(self.i, msg)
end

function Parse:skip()
    local s, n = self.s, self.len
    while self.i <= n do
        local c = s:sub(self.i, self.i)
        if c == " " or c == "\t" or c == "\n" or c == "\r" then
            self.i = self.i + 1
        elseif s:sub(self.i, self.i + 1) == "//" then
            local p = s:find("\n", self.i, true)
            self.i = p and p + 1 or n + 1
        elseif s:sub(self.i, self.i + 1) == "/*" then
            local p = s:find("*/", self.i, true)
            if not p then
                self.i = n + 1
            else
                self.i = p + 2
            end
        else
            break
        end
    end
end

local function unicode_to_utf8(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
    elseif cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end
    return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
        0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

function Parse:string()
    local s, out = self.s, {}
    self.i = self.i + 1
    while true do
        local j = self.i
        while j <= self.len do
            local c = s:byte(j)
            if c == 34 or c == 92 then
                break
            end
            j = j + 1
        end
        if j > self.len then
            return self:err("string sem fechamento")
        end
        out[#out + 1] = s:sub(self.i, j - 1)
        local c = s:sub(j, j)
        self.i = j + 1
        if c == '"' then
            break
        end
        local e = s:sub(self.i, self.i)
        self.i = self.i + 1
        local simple = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
        if simple[e] then
            out[#out + 1] = simple[e]
        elseif e == "u" then
            local hex = s:sub(self.i, self.i + 3)
            if not hex:match("^%x%x%x%x$") then
                return self:err("\\u inválido")
            end
            self.i = self.i + 4
            local cp = tonumber(hex, 16)
            -- par substituto (U+10000..U+10FFFF)
            if cp >= 0xD800 and cp <= 0xDBFF and s:sub(self.i, self.i + 1) == "\\u" then
                local hex2 = s:sub(self.i + 2, self.i + 5)
                local low = tonumber(hex2, 16)
                if low and low >= 0xDC00 and low <= 0xDFFF then
                    cp = 0x10000 + (cp - 0xD800) * 0x400 + (low - 0xDC00)
                    self.i = self.i + 6
                end
            end
            out[#out + 1] = unicode_to_utf8(cp)
        else
            out[#out + 1] = e
        end
    end
    return table.concat(out)
end

function Parse:value()
    self:skip()
    local c = self.s:sub(self.i, self.i)
    if c == '"' then
        return self:string()
    elseif c == "{" then
        self.i = self.i + 1
        local obj = {}
        self:skip()
        if self.s:sub(self.i, self.i) == "}" then
            self.i = self.i + 1
            return obj
        end
        while true do
            self:skip()
            local k, kerr = self:string()
            if k == nil then
                return nil, kerr
            end
            self:skip()
            if self.s:sub(self.i, self.i) ~= ":" then
                return self:err("esperado ':'")
            end
            self.i = self.i + 1
            local v, e = self:value()
            if v == nil then
                return nil, e
            end
            obj[k] = v
            self:skip()
            local d = self.s:sub(self.i, self.i)
            self.i = self.i + 1
            if d == "}" then
                return obj
            elseif d ~= "," then
                return self:err("esperado ',' ou '}'")
            end
        end
    elseif c == "[" then
        self.i = self.i + 1
        local arr = {}
        self:skip()
        if self.s:sub(self.i, self.i) == "]" then
            self.i = self.i + 1
            return arr
        end
        while true do
            local v, e = self:value()
            if v == nil then
                return nil, e
            end
            arr[#arr + 1] = v
            self:skip()
            local d = self.s:sub(self.i, self.i)
            self.i = self.i + 1
            if d == "]" then
                return arr
            elseif d ~= "," then
                return self:err("esperado ',' ou ']'")
            end
        end
    elseif self.s:sub(self.i, self.i + 3) == "true" then
        self.i = self.i + 4
        return true
    elseif self.s:sub(self.i, self.i + 4) == "false" then
        self.i = self.i + 5
        return false
    elseif self.s:sub(self.i, self.i + 3) == "null" then
        self.i = self.i + 4
        return M.null
    else
        local num = self.s:match("^%-?%d+%.?%d*[eE]?[-+]?%d*", self.i)
        if not num or num == "" then
            return self:err("valor inesperado '" .. self.s:sub(self.i, self.i + 10) .. "'")
        end
        self.i = self.i + #num
        return tonumber(num)
    end
end

function M.json_parse(s)
    if type(s) ~= "string" then
        return nil, "json: esperada string"
    end
    local p = Parse:new(s)
    local v, e = p:value()
    if v == nil then
        return nil, e
    end
    p:skip()
    if p.i <= p.len then
        return nil, ("json: lixo após o valor na posição %d"):format(p.i)
    end
    return v
end

-- decodificador ativo; o lado do motor troca pelo json.decode do jogo
M.use_decoder = nil
-- o json.decode do jogo devolve json.null (uma função) para "null";
-- o lado do motor informa esse valor aqui para strip_null conhecê-lo.
M.game_null = nil

function M.is_null(v)
    return v == M.null or (M.game_null ~= nil and v == M.game_null)
end

function M.json_decode(s)
    if M.use_decoder then
        local ok, v = pcall(M.use_decoder, s)
        if ok and v ~= nil then
            return v
        end
    end
    return M.json_parse(s)
end

-- troca null por nil, para o resto do código não precisar saber de sentinelas
function M.strip_null(t)
    for k, v in pairs(t) do
        if M.is_null(v) then
            t[k] = nil
        elseif type(v) == "table" then
            M.strip_null(v)
        end
    end
    return t
end

------------------------------------------------------------------
-- leitura de .jsonl
------------------------------------------------------------------

-- converte texto jsonl em lista de tabelas; linhas inválidas são ignoradas
-- e contadas em `bad`. `from_seq` (opcional) pula linhas com seq <= from_seq.
function M.jsonl(text, from_seq)
    local out, bad = { bad = 0 }, 0
    for line in tostring(text or ""):gmatch("[^\n]*") do
        line = M.trim(line)
        if line ~= "" then
            local ok, v = pcall(M.json_decode, line)
            if ok and type(v) == "table" and (not from_seq or type(v.seq) ~= "number" or v.seq > from_seq) then
                out[#out + 1] = v
            elseif not ok or type(v) ~= "table" then
                bad = bad + 1
            end
        end
    end
    out.bad = bad
    return out
end

------------------------------------------------------------------
-- erros
------------------------------------------------------------------

function M.traceback(err)
    if debug and debug.traceback then
        return debug.traceback(tostring(err), 2)
    end
    return tostring(err)
end

-- Executa fn protegida. Nunca propaga erro: retorna false + traceback.
-- Até 5 argumentos e 3 resultados.
function M.safe(label, fn, a, b, c, d, e)
    local ok, r1, r2, r3 = xpcall(function() return fn(a, b, c, d, e) end, M.traceback)
    if ok then
        return true, r1, r2, r3
    end
    M.last_error = { label = tostring(label), err = tostring(r1), ts = os.time() }
    local msg = "[WW] ERRO em '" .. tostring(label) .. "':\n" .. tostring(r1)
    print(msg)
    if M.on_error then
        pcall(M.on_error, msg)
    end
    return false, r1
end

return M
