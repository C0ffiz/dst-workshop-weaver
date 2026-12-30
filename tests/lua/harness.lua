-- Mini arcabouço de testes do Workshop Weaver.
-- Roda em Lua 5.1 comum, em LuaJIT e dentro do servidor dedicado do jogo.

T = T or { tests = {}, pass = 0, fail = 0, errors = {} }

local H = T

function H.test(name, fn)
    H.tests[#H.tests + 1] = { name = name, fn = fn }
end

local function same(a, b)
    if type(a) == "number" and type(b) == "number" then
        return math.abs(a - b) < 1e-9
    end
    if type(a) ~= type(b) then
        return false
    end
    if type(a) ~= "table" then
        return a == b
    end
    local ka, kb = 0, 0
    for k in pairs(a) do
        ka = ka + 1
        if not same(a[k], b[k]) then
            return false
        end
    end
    for k in pairs(b) do
        kb = kb + 1
    end
    return ka == kb
end

local function show(v)
    if type(v) == "table" then
        local out = {}
        for k, x in pairs(v) do
            out[#out + 1] = tostring(k) .. "=" .. tostring(x)
        end
        return "{" .. table.concat(out, ", ") .. "}"
    end
    return tostring(v)
end

function H.eq(actual, expected, msg)
    if not same(actual, expected) then
        H.fail((msg or "valores diferentes") .. "\n      esperado: " .. show(expected) .. "\n      obtido:   " .. show(actual))
    end
end

function H.near(actual, expected, eps, msg)
    eps = eps or 1e-6
    if type(actual) ~= "number" or math.abs(actual - expected) > eps then
        H.fail((msg or "números diferentes") .. ": esperado " .. tostring(expected) .. " ±" .. tostring(eps) .. ", obtido " .. tostring(actual))
    end
end

function H.ok(cond, msg)
    if not cond then
        H.fail(msg or "esperado verdadeiro")
    end
end

function H.fail(msg)
    error(msg, 2)
end

-- o motor do jogo grava os bytes como vêm; o Lua do Windows trocaria \n por \r\n
local open = io.open
io.open = function(path, mode)
    return open(path, mode == "w" and "wb" or mode)
end

-- pasta temporária própria desta execução (criada pelo run.py; aqui só subpastas)
function H.tmpdir(sub)
    local base = WW_TEST_TMP or "."
    if sub then
        base = base .. "/" .. sub
    end
    if package.config:sub(1, 1) == "\\" then
        os.execute('mkdir "' .. base .. '" 2> NUL')
    else
        os.execute('mkdir -p "' .. base .. '" 2> /dev/null')
    end
    return base
end

local function traceback(err)
    if debug and debug.traceback then
        return debug.traceback(tostring(err), 2)
    end
    return tostring(err)
end

-- usado pelo runner quando um spec nem carrega
function H.load_error(name, msg)
    H.fail_count = (H.fail_count or 0) + 1
    H.errors[#H.errors + 1] = "carregar " .. tostring(name) .. "\n   " .. tostring(msg)
end

function H.run(prefix)
    local ran = 0
    for _, t in ipairs(H.tests) do
        if not prefix or t.name:sub(1, #prefix) == prefix then
            ran = ran + 1
            local ok, err = xpcall(t.fn, traceback)
            if ok then
                H.pass = H.pass + 1
            else
                H.fail_count = (H.fail_count or 0) + 1
                H.errors[#H.errors + 1] = t.name .. "\n   " .. tostring(err)
            end
        end
    end
    return ran
end

function H.report()
    local fails = H.fail_count or 0
    print(string.format("tests: %d passaram, %d falharam (%d rodados)", H.pass, fails, H.pass + fails))
    for _, e in ipairs(H.errors) do
        print("FALHOU: " .. e)
    end
    return fails == 0
end
