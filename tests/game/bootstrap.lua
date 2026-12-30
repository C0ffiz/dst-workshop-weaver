-- Ambiente dos testes: io redirecionado para uma pasta temporária, prints
-- guardados, e funções para ligar o jogo de verdade (main.lua) com o Weaver.

local real_open, real_print = io.open, HOST.print
local STATE = HOST.state_dir

-- O que o motor permite, medido no servidor dedicado do jogo (versão 768999). Não
-- afrouxe: foi por aceitar mais do que o jogo aceita que a bancada deixou passar um
-- Weaver que não salvava nada. O laboratório está descrito em docs/TESTING.md.
local function crash(what)
    error("O JOGO FECHARIA: " .. what, 0)
end

local function handle(read, write)
    local at = 1
    return {
        read = function(_, what)
            if type(what) == "number" then
                local s = read:sub(at, at + what - 1)
                at = at + what
                return s
            end
            local s = read:sub(at)
            at = #read + 1
            return s
        end,
        write = function(_, s) if write == nil then return nil end write(s) return true end,
        close = function() return true end,
        seek = function() crash("file:seek()") end,
    }
end

io.open = function(p, mode)
    p, mode = tostring(p), mode or "r"
    local own = p:match("^unsafedata/(.+)$")
    local none = p .. ": No such file or directory"
    if mode:find("[wa+]") then
        if own == nil and p:find("unsafedata", 1, true) or own ~= nil and (own:find("/", 1, true) or not (own:find("%.json$") or own:find("%.txt$") or own:find("%.xml$"))) then
            error("invalid filepath", 2)
        elseif own == nil or own:sub(1, 1) == "." then
            return nil, none
        elseif mode == "a" and HOST.read(p) ~= nil then
            return handle("") -- abre, mas não escreve
        elseif mode ~= "w" then
            return nil, none
        end
        local f = assert(real_open(STATE .. p, "wb"))
        f:close()
        return handle("", function(s)
            local g = real_open(STATE .. p, "ab")
            g:write(s)
            g:close()
        end)
    end
    local text = HOST.read(p)
    if text == nil then
        return nil, none
    end
    return handle(text)
end
io.lines = function(p)
    return (assert(HOST.read(tostring(p)), tostring(p) .. ": No such file or directory") .. "\n"):gmatch("(.-)\r?\n")
end
for _, name in ipairs({ "execute", "rename", "remove", "getenv", "exit", "tmpname" }) do
    os[name] = nil
end
io.popen = nil

T = { ran = 0, failed = 0, log = {} }

print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    local line = table.concat(parts, "\t")
    T.log[#T.log + 1] = line
    if VERBOSE then real_print("  | " .. line) end
end
VERBOSE = false
-- debugprint.lua troca o print; daí em diante tudo passa pelo LuaPrint do motor
ENGINE.on_print = print

function T.logged(pattern)
    for _, l in ipairs(T.log) do
        if l:find(pattern, 1, true) then return l end
    end
    return nil
end

-- rel como no Weaver: o que é do jogo está em unsafedata
local function state_path(rel)
    local mine = require("ww_util").game_file(rel)
    return STATE .. (mine ~= nil and "unsafedata/" .. mine or rel)
end

function T.state_read(rel)
    local f = real_open(state_path(rel), "rb")
    if f == nil then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

function T.state_write(rel, text)
    local f = assert(real_open(state_path(rel), "wb"))
    f:write(text)
    f:close()
end

-- arquivo de tests/game/fixtures/
function T.fixture(name)
    return assert(HOST.fixture(name), "fixture não encontrada: " .. name)
end

function T.test(name, fn)
    T.ran = T.ran + 1
    local before = #T.log
    local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2) end)
    -- erro engolido por U.safe também é falha: o jogo não cai, mas algo quebrou
    local swallowed = nil
    for i = before + 1, #T.log do
        if T.log[i]:find("[WW] ERRO", 1, true) and not T.expect_error then
            swallowed = T.log[i]
            break
        end
    end
    T.expect_error = nil
    if ok and swallowed == nil then
        real_print("  ok      " .. name)
    else
        T.failed = T.failed + 1
        real_print("  FALHOU  " .. name)
        real_print("          " .. (tostring(err or "") .. (swallowed and "\n" .. swallowed or "")):sub(1, 1800):gsub("\n", "\n          "))
    end
end

function T.eq(got, want, msg)
    if got ~= want then
        error((msg or "valor") .. ": esperado " .. tostring(want) .. ", veio " .. tostring(got), 2)
    end
end

function T.ok(v, msg)
    if not v then error(msg or "esperava verdadeiro", 2) end
    return v
end

function T.finish()
    return T.ran, T.failed
end

------------------------------------------------------------------
-- jogo
------------------------------------------------------------------

-- opts.enabled: { [pasta] = true } mods ligados no modindex
function boot_game(opts)
    opts = opts or {}
    local enabled = opts.enabled or { ["dst-workshop-weaver"] = true }
    local known = {}
    for name in HOST.list_mods():gmatch("[^\n]+") do
        known[#known + 1] = ("[%q]={enabled=%s}"):format(name, tostring(enabled[name] == true))
    end
    ENGINE.storage["modindex"] = "return {known_mods={" .. table.concat(known, ",") .. "},known_api_version=10}"
    ENGINE.storage["profile"] = ([[{"language_id":%d}]]):format(opts.lang or HOST.lang)
    local fn = kleiloadlua("scripts/main.lua")
    if type(fn) ~= "function" then error(fn) end
    fn()
end

-- abre o menu principal real (com os AddClassPostConstruct dos mods)
function open_menu()
    local G = _G
    -- vêm de gamelogic.lua, que abriria o jogo inteiro (saves, perfil, rede)
    rawset(_G, "GetTimePlaying", function() return 0 end)
    GlobalInit()
    TheFrontEnd = FrontEnd()
    LoadFonts()
    TheFrontEnd:SetFadeLevel(0)
    local MainScreen = require("screens/redux/multiplayermainscreen")
    local s = MainScreen(nil, nil, { offline = false }, nil)
    TheFrontEnd:PushScreen(s)
    return s
end
