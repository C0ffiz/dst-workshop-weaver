-- ww_crash: quando um mod derruba o jogo, guarda o que aconteceu, aponta o
-- culpado e oferece desligar SÓ ele (o jogo, sozinho, desliga todos).
--
-- O motor chama a função global DisplayError(texto) em qualquer erro fatal de
-- Lua. A nossa versão anota, chama a original e acrescenta um botão.

local tr = require("ww_lang").tr
local U = require("ww_util")
local G = require("ww_g")

local C = {}
C.FILE = "log/crashes.jsonl"
C.SELF = "dst-workshop-weaver"

-- pastas de mod citadas no traceback, da mais perto do erro para a mais longe
function C.mods_in(text)
    local out, seen = {}, {}
    for line in (tostring(text) .. "\n"):gmatch("(.-)\n") do
        local mod = line:match("mods[/\\]([^/\\:\"%]]+)[/\\]")
        if mod ~= nil and not seen[mod] then
            seen[mod] = true
            out[#out + 1] = mod
        end
    end
    return out
end

-- primeira linha útil: "[string "..."]:12: mensagem" → arquivo, linha, mensagem
function C.headline(text)
    local first = tostring(text):match("^%s*([^\n]*)") or ""
    local file, line, msg = first:match('%[string "([^"]*)"%]:(%d+):%s*(.*)$')
    if file == nil then
        file, line, msg = first:match("^(.-%.lua):(%d+):%s*(.*)$")
    end
    return { file = file, line = tonumber(line or ""), message = msg or first }
end

function C.record(text, ctx)
    local h = C.headline(text)
    local mods = C.mods_in(text)
    -- durante uma medição o Weaver embrulha as funções dos outros e aparece no
    -- caminho; só é culpado quando o erro foi numa linha dele ou não há outro
    local culprit = mods[1]
    if culprit == C.SELF and mods[2] ~= nil and not tostring(h.file):find(C.SELF, 1, true) then
        culprit = mods[2]
    end
    return {
        ts = os.time(), ctx = ctx, culprit = culprit, mods = U.mark_array(mods),
        file = h.file, line = h.line, message = U.one_line(h.message, 300),
        trace = tostring(text):sub(1, 6000), game_version = G.app_version(),
    }
end

-- app: o objeto de ww_main (bridge, fs, title_of, excluded, context)
function C.install(app)
    local original = G.get("DisplayError")
    if type(original) ~= "function" or C.installed then
        return false
    end
    C.installed = true
    G.set("DisplayError", function(err, ...)
        if G.get("global_error_widget") ~= nil then
            return original(err, ...)
        end
        local ok, rec = pcall(C.record, err, app:context())
        if ok then
            U.safe("registro de queda", function()
                local saved = rec
                if rec.culprit ~= nil and app:excluded(rec.culprit) then
                    saved = { ts = rec.ts, ctx = rec.ctx, excluded = true, message = tr("mod fora do alcance das IAs") }
                end
                app.fs:append(C.FILE, U.json_encode(saved), 60)
                app.bridge:emit("crash", { culprit = saved.culprit, message = saved.message, file = saved.file, line = saved.line })
            end)
        end
        local show = G.get("SetGlobalErrorWidget")
        if ok and rec.culprit ~= nil and type(show) == "function" then
            G.set("SetGlobalErrorWidget", function(title, text, buttons, halign, extra, ...)
                U.safe("botão da queda", C.add_button, app, rec, buttons)
                extra = tr("Causa provável: {1}", app:title_of(rec.culprit)) .. "\n" .. tostring(extra or "")
                return show(title, text, buttons, halign, extra, ...)
            end)
            local r = original(err, ...)
            G.set("SetGlobalErrorWidget", show)
            return r
        end
        return original(err, ...)
    end)
    return true
end

function C.add_button(app, rec, buttons)
    if type(buttons) ~= "table" or #buttons == 0 then
        return
    end
    local mod = rec.culprit
    table.insert(buttons, 1, {
        text = tr("Desligar só ele"), -- o nome vai no texto: o botão do jogo é estreito
        cb = function()
            local idx = G.get("KnownModIndex")
            idx:Disable(mod)
            G.get("ForceAssetReset")()
            idx:Save(function()
                G.get("TheSim"):ResetError()
                G.get("SimReset")()
            end)
        end,
    })
end

-- registros mais recentes primeiro
function C.list(fs, max)
    local all = U.jsonl(fs:read(C.FILE) or "")
    local out = {}
    for i = #all, math.max(1, #all - (max or 30) + 1), -1 do
        out[#out + 1] = U.strip_null(all[i])
    end
    return out
end

return C
