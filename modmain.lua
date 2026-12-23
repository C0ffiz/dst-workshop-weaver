-- Workshop Weaver — entrada do mod.
-- roda no menu e no mundo (mod só-cliente). Cola: ponte de arquivos, tela
-- completa, botão no menu principal, painel no mundo e sessões de medição.
-- Tudo protegido por U.safe: um erro do Weaver não pode derrubar o jogo.

local U = require("ww_util")
local Bridge = require("ww_bridge")
local ww_env = require("ww_env")
local ww_game = require("ww_game")

local G = GLOBAL

-- o json.decode do jogo é o decodificador preferido (com o seu json.null)
if G.json ~= nil and type(G.json.decode) == "function" then
    U.use_decoder = G.json.decode
    U.game_null = G.json.null
end

------------------------------------------------------------------
-- contexto e E/S
------------------------------------------------------------------

local root = (type(MODROOT) == "string" and MODROOT) or "../mods/dst-workshop-weaver/"
local fs = U.fs(root .. "state/")
local bridge = Bridge.new(fs, G.IsInFrontEnd ~= nil and G.IsInFrontEnd() and "frontend" or "client")

U.on_error = function(msg)
    pcall(function()
        bridge:log_error(msg)
    end)
end

local function cfg(name, default)
    local v = GetModConfigData(name)
    if v == nil then
        return default
    end
    return v
end

------------------------------------------------------------------
-- ações compartilhadas (tela e painel usam as mesmas)
------------------------------------------------------------------

local weaver = {}

function weaver.start_session(seconds)
    ww_game.perf_begin("client", {
        deep = cfg("DEEP_PROFILE", false) and true or false,
        duration = seconds or 30,
        driver = (G.ThePlayer ~= nil) and "panel" or "screen",
    })
    print("[WW] medição iniciada (" .. tostring(seconds or 30) .. " s)")
end

function weaver.stop_session()
    local entries = ww_env.entries(bridge.store, "world")
    local rows = {}
    for _, e in ipairs(entries) do
        rows[#rows + 1] = {
            name = e.name, title = e.title, kind = e.kind, style = e.style,
            enabled = e.enabled and true or false, source = e.source, version = e.version,
        }
    end
    local rep, err = ww_game.perf_end({
        mods = rows,
        game_version = tostring(G.APP_VERSION or ""),
    })
    if rep ~= nil then
        local path = bridge:save_perf(rep)
        bridge:event("perf.done", { id = rep.id, findings = #(rep.findings or {}), file = path })
        print("[WW] relatório salvo: " .. tostring(path))
        return rep
    end
    print("[WW] medição não gerou relatório: " .. tostring(err))
    return nil, err
end

function weaver.snapshot()
    local ctx = (G.TheWorld ~= nil) and "world" or "frontend"
    local entries = ww_env.entries(bridge.store, ctx)
    local rows = {}
    for _, e in ipairs(entries) do
        rows[#rows + 1] = {
            name = e.name, title = e.title, kind = e.kind, style = e.style,
            enabled = e.enabled and true or false, source = e.source, version = e.version,
            out_of_date = e.out_of_date and true or nil,
            downloading = e.downloading and true or nil,
            known_bad = e.known_bad and true or nil,
            load_failed = e.load_failed and true or nil,
        }
    end
    bridge:snapshot(rows, ww_game.world_state())
    return entries
end

local function show_screen()
    local ok, W = pcall(require, "ww_screen")
    if ok and W ~= nil and W.WeaverScreen ~= nil then
        G.TheFrontEnd:PushScreen(W.WeaverScreen({ bridge = bridge, ctx = weaver }))
    else
        print("[WW] tela indisponível: " .. tostring(W))
    end
end
weaver.show_screen = show_screen

-- atalhos de console (c_… style): ww_open(), ww_measure(), ww_status()
G.ww_open = show_screen
G.ww_measure = function(seconds)
    if ww_game.perf_recording() then
        return weaver.stop_session()
    end
    weaver.start_session(seconds or 30)
end
G.ww_status = function()
    print("[WW] v" .. U.VERSION .. " · io " .. tostring(bridge:io_ok()) ..
        " · medindo " .. tostring(ww_game.perf_recording()) ..
        " · " .. tostring(#ww_env.entries(bridge.store, (G.TheWorld ~= nil) and "world" or "frontend")) .. " mods")
end

------------------------------------------------------------------
-- boot
------------------------------------------------------------------

U.safe("boot", function()
    bridge:hello({
        game_version = tostring(G.APP_VERSION or ""),
        menu = G.IsInFrontEnd ~= nil and G.IsInFrontEnd() or false,
    })
end)

------------------------------------------------------------------
-- botão no menu principal
------------------------------------------------------------------

if cfg("MENU_BUTTON", true) then
    AddClassPostConstruct("screens/redux/multiplayermainscreen", function(self)
        U.safe("menu_postconstruct", function()
            local TEMPLATES = require("widgets/redux/templates")
            local function inject()
                if self.menu ~= nil and rawget(self.menu, "ww_button") == nil
                    and type(self.menu.AddCustomItem) == "function" then
                    local b = TEMPLATES.MenuButton("Workshop Weaver", show_screen, "Gerenciar mods, medições e IAs")
                    self.menu:AddCustomItem(b)
                    rawset(self.menu, "ww_button", b)
                end
            end
            if self.menu ~= nil then
                inject()
            else
                local old = self.MakeMainMenu
                if type(old) == "function" then
                    self.MakeMainMenu = function(s, ...)
                        U.safe("menu_original", old, s, ...)
                        inject()
                    end
                end
            end
        end)
    end)
end

------------------------------------------------------------------
-- painel dentro do mundo
------------------------------------------------------------------

AddClassPostConstruct("widgets/controls", function(controls)
    U.safe("controls_postconstruct", function()
        local owner = controls.owner
        if owner == nil then
            return
        end
        local UI = require("ww_ui")

        local key = G[cfg("KEY_PANEL", "KEY_F8")]
        local poll_i = cfg("POLL_INTERVAL", 3)
        local census_i = cfg("CENSUS_INTERVAL", 5)
        local panel = nil

        local function lines_for_panel()
            local L = {}
            local w = ww_game.world_state()
            if w.day ~= nil then
                L[#L + 1] = ("Dia %s · %s · %s%s"):format(tostring(w.day), tostring(w.season or "?"),
                    tostring(w.phase or ""), (w.name ~= nil and w.name ~= "") and ("  ·  " .. w.name) or "")
            end
            local live = ww_game.perf_live()
            if live ~= nil then
                L[#L + 1] = ("FPS %s · p95 %s ms · engasgos %s"):format(
                    U.fmt_num(live.fps_avg), U.fmt_num(live.ms_p95, 1), tostring(live.hitches))
            end
            local inbox = bridge:read_inbox()
            local unread = bridge:unread(inbox)
            if #unread > 0 then
                L[#L + 1] = ""
                L[#L + 1] = "— mensagens novas —"
                for _, it in ipairs(unread) do
                    L[#L + 1] = U.truncate(("[%s] %s"):format(it.kind or "?", it.text or ""), 66)
                end
                bridge:mark_seen(inbox)
            end
            local board = bridge.store:read_board()
            local c = require("ww_store").task_counts(board)
            if c.total > 0 then
                L[#L + 1] = ""
                L[#L + 1] = ("Tarefas: %d planejadas · %d em andamento · %d concluídas"):format(
                    c.planned or 0, c.in_progress or 0, c.done or 0)
            end
            return L
        end

        panel = controls.left_root:AddChild(UI.make_panel(owner, {
            title = "WORKSHOP WEAVER",
            get_lines = lines_for_panel,
            on_open = show_screen,
            on_measure = function()
                if ww_game.perf_recording() then
                    weaver.stop_session()
                else
                    weaver.start_session(30)
                end
                if panel ~= nil then
                    panel:Refresh()
                end
            end,
            measuring = function()
                return ww_game.perf_recording()
            end,
            on_frame = function(dt)
                local info = ww_game.perf_info()
                if info ~= nil and info.driver == "panel" and panel ~= nil then
                    ww_game.perf_frame(dt)
                    panel.perf_acc = (panel.perf_acc or 0) + dt
                    if panel.perf_acc >= census_i then
                        panel.perf_acc = 0
                        ww_game.perf_census(30)
                        ww_game.perf_mem()
                    end
                    if os.time() - info.started >= info.duration then
                        U.safe("auto_stop", weaver.stop_session)
                        if panel:IsVisible() then
                            panel:Refresh()
                        end
                    end
                end
            end,
        }))
        panel:SetPosition(320, 40)

        if key ~= nil and rawget(G.TheInput, "ww_key") ~= true then
            rawset(G.TheInput, "ww_key", true)
            G.TheInput:AddKeyDownHandler(key, function()
                U.safe("toggle_panel", function()
                    if panel:IsVisible() then
                        panel:Hide()
                    else
                        panel:SetMinimized(false)
                        panel:Show()
                        panel:Refresh()
                        panel:MoveToFront()
                    end
                end)
            end)
        end

        -- verificação de mensagens novas
        owner:DoPeriodicTask(poll_i, function()
            U.safe("poll_inbox", function()
                local inbox = bridge:read_inbox()
                local unread = bridge:unread(inbox)
                if #unread > 0 and panel ~= nil then
                    panel:Notify()
                    if panel:IsVisible() and not panel.minimized then
                        panel:Refresh()
                    end
                end
            end)
        end, poll_i)

        -- entrada no mundo
        owner:DoTaskInTime(1, function()
            U.safe("world_enter", function()
                bridge:hello({ game_version = tostring(G.APP_VERSION or "") })
                bridge:event("world.enter", ww_game.world_state())
                local fl = ww_game.failed_loads()
                if #fl > 0 then
                    bridge:emit("loadfail", { mods = U.mark_array(fl) })
                end
                weaver.snapshot()
            end)
            if panel ~= nil then
                panel:SetMinimized(true)
                panel:Show()
            end
        end)

        -- saída do mundo
        owner:ListenForEvent("onremove", function()
            U.safe("world_leave", function()
                bridge:event("world.leave", {})
                weaver.snapshot()
            end)
        end)
    end)
end)

print("[WW] Workshop Weaver v" .. U.VERSION .. " carregado (ctx " .. bridge.ctx .. ")")
