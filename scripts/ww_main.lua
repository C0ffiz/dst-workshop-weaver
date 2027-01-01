-- ww_main: liga as peças do Weaver ao jogo. Tudo que o jogo chama passa por
-- U.safe: um erro nosso vira linha de log, nunca queda do jogo.
--
-- Nada aqui roda no mundo do servidor. O relógio do mod é o OnUpdate do HUD.

local Lang = require("ww_lang")
local tr = Lang.tr
local U = require("ww_util")
local G = require("ww_g")
local Bridge = require("ww_bridge")
local Settings = require("ww_settings")
local Mods = require("ww_mods")
local Actions = require("ww_actions")
local Crash = require("ww_crash")
local Perf = require("ww_perf")
local Dev = require("ww_dev")
local DrawTest = require("ww_drawtest")
local Session = require("ww_session")
local Reconnect = require("ww_reconnect")
local Worlds = require("ww_worlds")
local Servers = require("ww_servers")
local Travel = require("ww_travel")
local Companion = require("ww_companion")
local ww_env = require("ww_env")
local ww_game = require("ww_game")

local Main = {}

------------------------------------------------------------------
-- app: o que as telas enxergam
------------------------------------------------------------------

local App = {}
App.__index = App

function App.new(ctx)
    local app = setmetatable({}, App)
    app.root = ctx.root
    app.default_key = ctx.default_key
    app.fs = U.fs(ctx.root .. "state/", ctx.own or "unsafedata/")
    app.game_version = G.app_version()
    app.settings = Settings.new(app.fs)
    app.bridge = Bridge.new(app.fs, G.get("TheWorld") ~= nil and "client" or "frontend")
    app.store = app.bridge.store
    app.subscribed = {}   -- inscrições feitas nesta sessão: pasta → título
    app.unsubscribed = {} -- e as canceladas: os arquivos só saem quando o jogo fecha
    app.asked = {}        -- mods pedidos à Steam: pasta → a versão de antes
    app.sent = {}         -- pedidos ainda não vistos no quadro
    app.excluded_set = App.read_excluded(ctx.root)
    app.session = Session.new(app)
    Reconnect.install()
    app.t_poll, app.t_dev, app.t_census, app.t_menu, app.t_asked = 0, 0, 0, 0, 0
    return app
end

-- mods que o dono não permite que IAs leiam (ai/excluded-mods.json)
function App.read_excluded(root)
    local set = {}
    local text = U.fs(root .. "ai/"):read("excluded-mods.json")
    local ok, t = pcall(U.json_decode, text or "")
    for _, name in ipairs(ok and type(t) == "table" and type(t.mods) == "table" and t.mods or {}) do
        set[name] = true
    end
    return set
end

function App:excluded(name)
    return self.excluded_set[name] == true
end

function App:context()
    return G.get("TheWorld") ~= nil and "world" or "frontend"
end

function App:entries(force)
    if force or self.cache == nil then
        self.store:sync()
        self.cache = ww_env.entries(self.store, self:context())
    end
    return self.cache
end

function App:title_of(name)
    local idx = G.get("KnownModIndex")
    local info = ww_env.info_of(idx, name)
    return info ~= nil and info.name ~= nil and info.name ~= "" and info.name or tostring(name)
end

function App:toast(text, level)
    if self.hud ~= nil and (self.settings:get("notify") or self.screen ~= nil) then
        self.hud:Toast(text, level)
    end
end

function App:open(page)
    local fe = G.get("TheFrontEnd")
    if fe == nil or Travel.busy() then
        return
    end
    if self.screen ~= nil then
        self.screen:Open(page)
        return
    end
    self:reload_mods_folder()
    require("ww_ui").on_fail = function()
        self:toast(tr("Esta página falhou") .. ". " .. tr("O erro foi anotado para uma IA poder ler. As outras páginas continuam funcionando."), "bad")
    end
    self.screen = require("ww_screen").WeaverScreen(self, page)
    fe:PushScreen(self.screen)
end

------------------------------------------------------------------
-- pedidos para fora do jogo
------------------------------------------------------------------

function App:task(title, body, kind, mod)
    if mod ~= nil and self:excluded(mod) then
        self:toast(tr("O autor deste mod não permite que IAs leiam o código dele."), "warn")
        return false
    end
    local ok, err = self.bridge:task(title, body, kind, mod)
    if ok then
        table.insert(self.sent, 1, { title = U.one_line(title, 120), body = body, ts = os.time() })
        if Companion.state(self) == "none" then
            Companion.missing(self, tr("Pedido guardado"), tr("Quem o lê são as IAs, pelo companheiro."))
        else
            self:toast(self.companion and tr("Pedido enviado.") or tr("Pedido guardado. Será lido quando o companheiro abrir."), "ok")
        end
    else
        self:toast(tr("Não consegui gravar o pedido: {1}", err), "bad")
    end
    return ok
end

function App:new_branch(entry)
    if Companion.missing(self, nil, tr("Uma versão sua guarda o histórico e recebe as atualizações do original.")) then
        return
    end
    require("ww_ui").ask(tr("Nome da sua versão"), "Ex.: sem-barulho", "minha", function(name)
        self.bridge:emit("branch.create", { upstream = entry.name, branch = name, title = entry.title })
        self:toast(tr("Criando a versão {1} de {2}.", name, entry.title), "info")
        self:open("versions")
    end, 24)
end

-- o motor não abre pastas nem programas: quem abre é o companheiro
function App:open_folder(entry)
    if Companion.missing(self, entry.title, tr("Este mod está em: {1}", Actions.folder_text(entry.name))) then
        return
    end
    self.bridge:emit("folder.open", { mod = entry.name })
    self:toast(tr("Abrindo a pasta. Se a janela não aparecer, use Alt+Tab."), "info")
end

-- o jogador foi ao Workshop pelo navegador e pode ter se inscrito em algo
function App:look_for_new()
    if self.browsed then
        ww_game.workshop_query()
        ww_game.refresh_mod_info(true)
        self:entries(true)
    end
end

function App:missing_mods(entry, missing)
    local ids = {}
    for _, name in ipairs(missing) do
        if Mods.is_workshop(name) then
            ids[#ids + 1] = name
        end
    end
    local ui = require("ww_ui")
    if #ids == 0 then
        ui.popup(tr("Faltam mods"), tr("{1} precisa de: {2}. Eles não estão no Workshop; procure com o autor.", entry.title, table.concat(missing, ", ")))
        return
    end
    ui.confirm(tr("Faltam mods"), tr("{1} precisa de outros mods do Workshop ({2}). Instalar inscreve a sua conta Steam neles.", entry.title, #ids), tr("Instalar"), function()
        for _, name in ipairs(ids) do
            local r = Actions.subscribe({ name = name, title = name })
            if r.ok then
                self.subscribed[name] = name
            end
        end
        self:toast(tr("Instalação pedida. Ligue o mod quando o Steam terminar."), "info")
    end)
end

function App:do_update(list)
    local r = Actions.update(list)
    self:toast(r.text, r.ok and "ok" or "bad")
    local known = #Actions.outdated(list) > 0
    self.downloading = r.ok and known
    if r.ok then
        self:watch(list, not known)
    end
    return r
end

-- Fica de olho no que foi pedido à Steam e avisa quando a versão nova chega ao disco.
-- answer: o jogador pediu e ninguém sabe se há versão nova; se nada vier, ele também fica sabendo.
function App:watch(list, answer)
    for _, e in ipairs(list) do
        self.asked[e.name] = { title = e.title, from = string.lower(e.version) }
    end
    self.asked_age, self.asked_answer = 0, answer
end

function App:check_asked()
    if next(self.asked) == nil then
        return
    end
    if self:context() == "world" then
        self.asked = {}
        return
    end
    self.asked_age = self.asked_age + 2
    local done = {}
    for name, a in pairs(self.asked) do
        local now = ww_game.version_on_disk(name)
        if now ~= nil and now ~= a.from then
            if a.seen == now then -- igual em duas leituras: a Steam já acabou de gravar
                self.asked[name] = nil
                ww_game.reread_mod(name)
                done[#done + 1] = { title = a.title, version = now }
            end
            a.seen = now
        end
    end
    if #done > 0 then
        self.asked_answer = false
        self:entries(true)
        self:toast(#done == 1 and tr("{1} foi atualizado para a versão {2}. Recarregue os mods para valer.", done[1].title, done[1].version)
            or tr("Mods atualizados: {1}. Recarregue os mods para valer.", #done), "ok")
        if self.screen ~= nil then
            self.screen:Changed()
        end
    elseif self.asked_answer and self.asked_age >= 20 then
        self.asked_answer = false
        self:toast(tr("O Steam não trouxe versão nova."), "info")
    end
    if self.asked_age >= 60 then
        self.asked = {}
    end
end

-- no menu, relê a pasta de mods enquanto há algo baixando. true = mudou algo
function App:poll_downloads()
    if self:context() == "world" or (not self.downloading and next(self.subscribed) == nil) then
        return false
    end
    self.dl_wait = (self.dl_wait or 0) + 1
    if self.dl_wait < 3 then
        return false
    end
    self.dl_wait = 0
    local before = {}
    for _, e in ipairs(self:entries()) do
        before[e.name] = e.version .. (e.downloading and "*" or "")
    end
    ww_game.refresh_mod_info()
    local changed, busy = false, false
    for _, e in ipairs(self:entries(true)) do
        busy = busy or e.downloading
        if before[e.name] ~= e.version .. (e.downloading and "*" or "") then
            changed = true
        end
        if self.subscribed[e.name] ~= nil and not e.downloading then
            self.subscribed[e.name] = nil
            self:toast(tr("{1} foi instalado. Ele está desligado na página Mods.", e.title), "ok")
            changed = true
        end
    end
    if not busy and #Actions.outdated(self:entries()) == 0 then
        self.downloading = false
    end
    return changed
end

-- versão criada, mod importado: o jogo só enxerga depois de reler a pasta
function App:reload_mods_folder()
    if self.mods_changed then
        self.mods_changed = false
        U.safe("reler a pasta de mods", function()
            assert(ww_game.refresh_mod_info(self:context() == "world"))
        end)
        self:entries(true)
    end
end

function App:check_companion()
    local inbox = self.bridge:read_inbox()
    self.bridge:drop_read(inbox)
    local alive, age = self.bridge:companion_alive(inbox)
    self.companion = alive
    return alive, age, inbox
end

-- Único lugar que marca mensagens como vistas: elas também trazem o aviso de que
-- a pasta de mods mudou, e quem marcasse por fora o perderia.
function App:take_inbox(inbox)
    local unread = self.bridge:unread(inbox)
    for _, it in ipairs(unread) do
        if it.mods then
            self.mods_changed = true
            -- mudou um mod que já está rodando: só vale depois de recarregar
            local e = type(it.mods) == "string" and Mods.by_name(self:entries())[it.mods] or nil
            if e ~= nil and e.enabled then
                self.needs_reload = tr("Um mod em uso foi editado")
            end
        end
    end
    self.bridge:mark_seen(inbox)
    return unread
end

function App:poll_inbox()
    local _, _, inbox = self:check_companion()
    local unread = self:take_inbox(inbox)
    for i = math.max(1, #unread - 2), #unread do
        self:toast(tostring(unread[i].text or ""), "info")
    end
    -- com a tela fechada, espera ela abrir: reler todos os mods dá uma travadinha
    if self.screen ~= nil and (self.mods_changed or #unread > 0) then
        self:reload_mods_folder()
        self.screen:Changed()
    end
end

------------------------------------------------------------------
-- medições
------------------------------------------------------------------

local HISTORY = "perf/history.json"

function App:perf_history()
    local t = self.store:read_json(HISTORY)
    return type(t) == "table" and type(t.items) == "table" and t.items or {}
end

function App:load_report(id)
    return self.store:read_json("perf/sessions/" .. U.safe_key(id) .. ".json")
end

function App:previous_report(rep)
    if rep == nil then
        return nil
    end
    local older = nil
    for _, h in ipairs(self:perf_history()) do
        if h.ts < rep.ts and (older == nil or h.ts > older.ts) and h.ctx == rep.ctx then
            older = h
        end
    end
    return older ~= nil and self:load_report(older.id) or nil
end

function App:start_measure(seconds)
    ww_game.perf_begin(self:context() == "world" and "client" or "frontend", {
        deep = self.settings:get("deep_profile"),
        duration = seconds or self.settings:get("measure_seconds"),
    })
    self.t_census = 99 -- primeiro censo já no primeiro quadro
    self.last_clock = nil
end

-- mods.snapshot e relatórios são lidos por IAs: os excluídos ficam de fora
function App:rows(entries)
    local rows = {}
    for _, e in ipairs(entries) do
        if not self:excluded(e.name) then
            rows[#rows + 1] = {
                name = e.name, title = e.title, kind = e.kind, style = e.style, enabled = e.enabled and true or false,
                loaded = e.loaded and true or false, source = e.source, version = e.version,
                new_version = e.out_of_date and e.ws_version or nil, downloading = e.downloading and true or nil,
                known_bad = e.known_bad and true or nil, load_failed = e.load_failed and true or nil,
            }
        end
    end
    return rows
end

function App:save_report(rep)
    self.bridge:save_perf(rep, rep.id)
    self.last_report = rep
    local items = {}
    for _, h in ipairs(self:perf_history()) do
        if h.id ~= rep.id then
            items[#items + 1] = h
        end
    end
    table.insert(items, 1, { id = rep.id, ts = rep.ts, ctx = rep.ctx, fps = rep.frame.fps_avg, level = Perf.worst_level(rep.findings) })
    for i = #items, 21, -1 do
        self.fs:clear("perf/sessions/" .. U.safe_key(items[i].id) .. ".json")
        items[i] = nil
    end
    self.store:write_json(HISTORY, { items = U.mark_array(items) })
end

function App:stop_measure()
    local entries = self:entries(true)
    local titles = {}
    for _, e in ipairs(entries) do
        titles[e.name] = e.title
    end
    local rep, err = ww_game.perf_end({
        mods = U.mark_array(self:rows(entries)), titles = titles, skip = self.excluded_set, game_version = self.game_version,
    })
    if rep == nil then
        self:toast(tr("A medição não gerou resultado: {1}", err), "warn")
        return nil
    end
    self:save_report(rep)
    local level = Perf.worst_level(rep.findings)
    self:toast(tr("Medição pronta: {1} fps em média.", U.fmt_num(rep.frame.fps_avg)) .. " " .. (rep.findings[1] ~= nil and rep.findings[1].text or ""), level)
    return rep
end

function App:start_drawtest()
    self.last_clock = nil -- senão o tempo parado desde a última medição entra na conta como um quadro
    local ok, err = DrawTest.start(function(r)
        if r.error ~= nil then
            self:toast(tr("Teste de desenho interrompido: {1}.", r.error), "warn")
            return
        end
        self.last_draw = r
        local rep = self.last_report
        if rep ~= nil and os.time() - rep.ts < 1800 then
            rep.draw = r
            self:save_report(rep)
        end
        local top = r.rows[1]
        self:toast(top == nil and tr("Não havia objetos por perto para testar.")
            or r.capped and top.pct < 3 and tr("O fps está no limite do monitor: o desenho não está pesando.")
            or tr("O que mais pesa na tela: {1}, {2}% de cada quadro.", U.lower(top.label), U.fmt_num(top.pct)), "ok")
    end)
    if not ok then
        self:toast(tr("Não deu para começar: {1}.", err), "warn")
    end
end

function App:ask_perf(rep)
    local lines = {}
    for _, f in ipairs(rep.findings or {}) do
        lines[#lines + 1] = f.text
    end
    self:task(tr("Melhorar o desempenho ({1} fps)", U.fmt_num(rep.frame.fps_avg)),
        rep.id .. " (ww_perf, ai/PERFORMANCE-PLAYBOOK.md). " .. table.concat(lines, " "), "perf")
end

function App:pill_text()
    local info = ww_game.perf_info()
    if info ~= nil then
        return tr("Medindo, faltam {1} s", math.ceil(info.left))
    elseif DrawTest.running() then
        return tr("Teste de desenho: {1}%", math.floor(DrawTest.progress() * 100))
    end
    return nil
end

------------------------------------------------------------------
-- tecla
------------------------------------------------------------------

function App:key()
    local k = self.settings:get("key")
    return k ~= 0 and k or self.default_key
end

function App:key_name()
    local k = self:key()
    if k == nil or k == -1 then
        return tr("nenhuma")
    end
    local strings = G.get("STRINGS")
    local ok, name = pcall(function() return strings.UI.CONTROLSSCREEN.INPUTS[1][k] end)
    return ok and name ~= nil and tostring(name) or tr("código {1}", k)
end

function App:capture_key(fn)
    self.capturing = fn
end

local ESCAPE = 27
local MODIFIERS = { [303] = true, [304] = true, [305] = true, [306] = true, [307] = true, [308] = true, [400] = true, [401] = true, [402] = true }
local OPENS_FROM = { HUD = true, MultiplayerMainScreen = true, WeaverScreen = true }

function App:OnKey(key, down)
    if self.capturing ~= nil then
        if down and not MODIFIERS[key] then
            local fn = self.capturing
            self.capturing = nil
            self.skip_key = key
            fn(key ~= ESCAPE and key or nil)
        end
        return
    end
    if not down then
        if key == self.skip_key then
            self.skip_key = nil
        end
        return
    end
    if key ~= self:key() or key == self.skip_key then
        return
    end
    local fe = G.get("TheFrontEnd")
    local top = fe ~= nil and fe:GetActiveScreen() or nil
    -- não abre enquanto se digita num campo de texto
    if top == nil or not OPENS_FROM[top.name] or fe.textProcessorWidget ~= nil then
        return
    end
    if self.screen ~= nil then
        self.screen:Close()
    else
        self:open()
    end
end

-- A medição acabou: abre o resultado, como foi prometido. Espera se houver outra tela aberta, texto sendo digitado ou uma luta.
function App:ShowReport()
    local fe = G.get("TheFrontEnd")
    local top = fe ~= nil and fe:GetActiveScreen() or nil
    if self.screen ~= nil then
        self.show_report = nil
        return
    end
    if fe == nil or (top ~= nil and top.name ~= "HUD") or fe.textProcessorWidget ~= nil then
        return
    end
    local p = G.get("ThePlayer")
    local combat = p ~= nil and p.replica ~= nil and p.replica.combat or nil
    if combat ~= nil and combat.GetTarget ~= nil and combat:GetTarget() ~= nil then
        return
    end
    self.show_report = nil
    self:open("perf")
end

------------------------------------------------------------------
-- relógio (chamado pelo HUD a cada quadro)
------------------------------------------------------------------

function App:Frame(dt)
    -- o dt do jogo é limitado; o relógio de verdade enxerga a travada inteira
    if ww_game.perf_recording() or DrawTest.running() then
        local now = G.clock()()
        local real = self.last_clock ~= nil and now - self.last_clock or dt
        self.last_clock = now
        U.safe("medição", function()
            DrawTest.frame(real)
            if ww_game.perf_recording() then
                ww_game.perf_frame(real)
                self.t_census = self.t_census + real
                if self.t_census >= 5 then
                    self.t_census = 0
                    ww_game.perf_census(self.settings:get("census_radius"))
                    ww_game.perf_mem()
                    self.last_clock = G.clock()() -- o censo não conta como quadro
                end
                if ww_game.perf_info().left <= 0 then
                    self:stop_measure()
                    if self:context() == "world" and self.screen == nil then
                        self.show_report = true
                    end
                end
            end
        end)
    end
    if self.show_report then
        U.safe("resultado", self.ShowReport, self)
    end
    U.safe("sessão", self.session.Frame, self.session, dt)
    self.t_poll = self.t_poll + dt
    if self.t_poll >= 3 then
        self.t_poll = 0
        U.safe("mensagens", self.poll_inbox, self)
    end
    self.t_dev = self.t_dev + dt
    if self.t_dev >= 1 then
        self.t_dev = 0
        U.safe("canal de desenvolvimento", function()
            local req = Dev.poll(self.fs, self.store, self.settings:get("dev_channel"))
            if req ~= nil then
                self:toast(tr("A IA rodou um teste no jogo.") .. (req.note ~= nil and " " .. tostring(req.note) or ""), "warn")
            end
        end)
    end
    if self.menu_check then
        self.t_menu = self.t_menu + dt
        if self.t_menu >= self.menu_check then
            if self.menu_check == 4 then
                U.safe("retrato", self.Snapshot, self)
            end
            self.menu_check = self.menu_check + 1
            if self.t_menu >= 20 or ww_env.workshop_answered() then
                self.menu_check = nil
                U.safe("atualizações", self.CheckUpdates, self)
            end
        end
    end
    self.t_asked = self.t_asked + dt
    if self.t_asked >= 2 then
        self.t_asked = 0
        U.safe("mods pedidos", self.check_asked, self)
    end
    if self.world_enter ~= nil then
        self.world_enter = self.world_enter - dt
        if self.world_enter <= 0 then
            self.world_enter = nil
            U.safe("entrada no mundo", self.OnWorld, self)
        end
    end
end

function App:CheckUpdates()
    if not self.settings:get("check_updates") then
        return
    end
    local entries = self:entries(true)
    local out, auto = Actions.outdated(entries), self.settings:get("auto_update")
    if auto then
        local more = Actions.unlisted(entries) -- em silêncio: só se fala deles se algum mudar
        if #out > 0 then
            self:do_update(out)
        end
        if #more > 0 and Actions.update(more).ok then
            self:watch(more)
        end
    elseif #out > 0 then
        self:toast(#out == 1 and tr("{1} tem versão nova. Veja no Workshop Weaver.", out[1].title) or tr("Mods com versão nova: {1}. Veja no Workshop Weaver.", #out), "warn")
    end
end

function App:Snapshot()
    local world = ww_game.world_state()
    self.bridge:emit("mods.snapshot", {
        lang = Lang.code,
        mods = U.mark_array(self:rows(self:entries(true))), world = world, game_version = self.game_version,
    }, self:context() == "world" and "client" or "frontend")
end

function App:OnWorld()
    self.bridge.ctx = "client"
    self.bridge:event("world.enter", ww_game.world_state())
    local failed = {}
    for _, f in ipairs(ww_game.failed_loads()) do
        if not self:excluded(f.name) then
            failed[#failed + 1] = f
        end
    end
    if #failed > 0 then
        self.bridge:emit("loadfail", { mods = U.mark_array(failed) })
    end
    self:Snapshot()
end

------------------------------------------------------------------
-- ganchos no jogo
------------------------------------------------------------------

function App:EnsureHud()
    local fe = G.get("TheFrontEnd")
    if fe == nil or fe.overlayroot == nil or self.hud ~= nil then
        return
    end
    self.hud = fe.overlayroot:AddChild(require("ww_hud")(self))
    self.hud:StartUpdating()
    local input = G.get("TheInput")
    if input ~= nil then
        input:AddKeyHandler(function(key, down) U.safe("tecla", self.OnKey, self, key, down) end)
    end
end

-- posição de um botão do jogo no menu, pelo texto: vale em qualquer idioma e
-- continua certo se a Klei mudar a ordem. nil se ele não existe.
local function item_named(menu, text)
    for i, it in ipairs(menu.items) do
        if text ~= nil and it.text ~= nil and it.text.GetString ~= nil and it.text:GetString() == text then
            return i
        end
    end
end

local function ui_string(group, name)
    local s = G.get("STRINGS")
    s = s ~= nil and s.UI ~= nil and s.UI[group] or nil
    return s ~= nil and s[name] or nil
end

function App:MenuButton(main)
    local menu = main.menu
    if menu == nil or menu.ww_button ~= nil then
        return
    end
    local TEMPLATES = require("widgets/redux/templates")
    local b = TEMPLATES.MenuButton("Workshop Weaver", function() self:OpenFromMenu() end, tr("Mods, medições e assistentes"), main.tooltip)
    menu:AddCustomItem(b)
    menu.ww_button = b
    menu.ww_mods = menu.items[item_named(menu, ui_string("MAINSCREEN", "MODS")) or 0]
    self.main = main
    self:LayoutMain()
end

-- Põe o Weaver logo acima de "Mods" e, se o jogador pediu em Ajustes, tira "Mods"
-- da vista. Nada é apagado: sem o Weaver, o menu do jogo volta como era.
function App:LayoutMain()
    local menu = self.main ~= nil and self.main.menu or nil
    if menu == nil or menu.ww_mods == nil or not menu.inst:IsValid() then
        return
    end
    local b, mods, items = menu.ww_button, menu.ww_mods, menu.items
    local at = #items
    for i = #items, 1, -1 do
        if items[i] == b or items[i] == mods then
            table.remove(items, i)
            at = i
        end
    end
    -- items vai de baixo para cima
    table.insert(items, at, b)
    if self.settings:get("hide_mods") and not self.broken then
        mods:Hide()
    else
        mods:Show()
        table.insert(items, at, mods)
    end
    for i, it in ipairs(items) do
        it:SetPosition(0, (i - 1) * menu.offset)
    end
    menu:DoFocusHookups()
end

-- Se a tela do Weaver falhar, o botão "Mods" volta: é por lá que se desliga o Weaver.
function App:OpenFromMenu()
    if U.safe("abrir", self.open, self) then
        return
    end
    self.broken = true
    self:LayoutMain()
    if self.screen ~= nil then
        pcall(self.screen.Close, self.screen)
        self.screen = nil
    end
end

-- A tela Mods do próprio jogo, pelo botão dele (mesmo escondido). nil dentro de um mundo.
function App:GameMods()
    local menu = self.main ~= nil and self.main.menu or nil
    if menu == nil or menu.ww_mods == nil or not menu.inst:IsValid() then
        return nil
    end
    return function()
        if self.screen ~= nil then
            self.screen:Close()
        end
        menu.ww_mods.onclick()
    end
end

-- Arruma o menu de pausa inteiro. Outros mods também põem botões aqui, cada um com
-- a sua conta de posição e em qualquer ordem; por isso nada parte de onde os itens
-- estavam: tudo é refeito a partir de quantos são.
function App:LayoutPause(pause)
    local menu, bg = pause.menu, pause.bg
    local b = menu ~= nil and menu.ww_button or nil
    if b == nil or bg == nil or not menu.inst:IsValid() then
        return
    end
    local items = menu.items
    for i = #items, 1, -1 do
        if items[i] == b then
            table.remove(items, i)
        end
    end
    -- "Desconectar" e "Fechar" sempre por último, com o Weaver logo antes
    local tail = { b }
    for _, name in ipairs({ "DISCONNECT", "CLOSE" }) do
        local at = item_named(menu, ui_string("PAUSEMENU", name))
        if at ~= nil then
            tail[#tail + 1] = table.remove(items, at)
        end
    end
    for _, it in ipairs(tail) do
        items[#items + 1] = it
    end

    -- medidas da tela do jogo: 50 por botão e 30 de sobra. Com muitos mods, aperta
    -- para a moldura caber na tela (720 de altura, com os enfeites).
    local n = #items
    local step = math.min(50, 550 / n)
    local height = step * n + 30
    local x = menu:GetPosition().x
    menu:SetPosition(x, step * (n - 1) / 2)
    for i, it in ipairs(items) do
        it:SetPosition(0, -(i - 1) * step)
        it:SetScale(0.7 * math.min(1, step / 42))
    end
    menu:DoFocusHookups()
    local w = bg:GetSize()
    bg:SetSize(w, height)
    if bg.body ~= nil then
        -- o texto do topo mora numa caixa da altura da moldura
        local bw = bg.body:GetRegionSize()
        bg.body:SetRegionSize(bw, height)
    end
end

function App:PauseButton(pause)
    local menu = pause.menu
    if menu == nil or menu.ww_button ~= nil then
        return
    end
    menu.ww_button = menu:AddItem("Workshop Weaver", function()
        pause:unpause()
        self:open()
    end)
    self:LayoutPause(pause)
    -- e de novo no próximo quadro, quando os mods que carregam depois já mexeram
    pause.inst:DoStaticTaskInTime(0, function()
        U.safe("menu de pausa", self.LayoutPause, self, pause)
    end)
end

------------------------------------------------------------------
-- entrada
------------------------------------------------------------------

-- outra cópia do Weaver entre os mods que o jogo está carregando. As duas são o mesmo mod: vale a da
-- pasta mods, que é onde ele é desenvolvido, e quem joga fica sabendo que tem dois
function Main.other_copy(mine)
    local manager, index = G.get("ModManager"), G.get("KnownModIndex")
    for _, name in ipairs(manager ~= nil and manager.modnames or {}) do
        local info = name ~= mine and index:GetModInfo(name) or nil
        if info ~= nil and info.name == "Workshop Weaver" then
            return name
        end
    end
    return nil
end

-- Uma vez só. Quem chama já vai sair de cena, e com ele os nossos arquivos: nada aqui pode depender deles depois.
function Main.tell_twice(ctx, other)
    local title = tr("Você tem o Weaver duas vezes")
    local body = tr("Ele veio da Oficina e também está na pasta mods do jogo ({1}). São o mesmo mod, e agora basta o da Oficina. O comando da página do GitHub tira a cópia da pasta mods e traz suas tarefas e versões.", other)
    local yes, no, visit = tr("Abrir o GitHub"), tr("Entendi"), Companion.go
    local told = false
    ctx.AddClassPostConstruct("screens/redux/multiplayermainscreen", function()
        if told then
            return
        end
        told = true
        pcall(function()
            local sim, fe = G.get("TheSim"), G.get("TheFrontEnd")
            sim:GetPersistentString("ww_twice", function(ok, before)
                if ok and before == other then
                    return
                end
                sim:SetPersistentString("ww_twice", other, false)
                G.get("staticScheduler"):ExecuteInTime(1, function()
                    fe:PushScreen(G.get("require")("screens/redux/popupdialog")(title, body, {
                        { text = yes, cb = function() fe:PopScreen() visit() end },
                        { text = no, cb = function() fe:PopScreen() end },
                    }, nil, "big", "dark"))
                end)
            end)
        end)
    end)
end

-- ctx = { root, config(nome), AddClassPostConstruct }
function Main.start(ctx)
    local json = G.get("json")
    if json ~= nil and type(json.decode) == "function" then
        U.use_decoder = json.decode
        U.game_null = json.null
    end

    local key_name = ctx.config("KEY_PANEL")
    -- quem baixa o zip do GitHub fica com "dst-workshop-weaver-main"
    local folder = tostring(ctx.root):match("([^/\\]+)[/\\]*$")
    local steam = folder ~= nil and folder:find("^workshop%-") ~= nil
    local other = steam and Main.other_copy(folder) or nil
    if other ~= nil then
        print("[WW] há outra cópia do Weaver ligada na pasta mods, " .. other .. ": a da Steam fica de fora")
        U.safe("duas cópias", Main.tell_twice, ctx, other)
        if Main.app == nil then
            -- a outra ainda vai abrir: que carregue os arquivos dela, e não os nossos
            for name in pairs(package.loaded) do
                if name:find("^ww_") then
                    package.loaded[name] = nil
                end
            end
        end
        return
    end
    if folder ~= nil then
        Mods.weaver_name, Crash.SELF = folder, folder
    end
    local app = App.new({ root = ctx.root, default_key = type(key_name) == "string" and G.get(key_name) or nil })
    Main.app = app
    U.on_error = function(msg)
        app.bridge:log_error(msg)
    end

    U.safe("início", function()
        if not app.bridge:hello({ game_version = app.game_version, lang = Lang.code, menu = G.get("TheWorld") == nil }) then
            -- o motor recusa calado; sem esta linha ninguém percebe que nada é salvo
            print("[WW] ERRO: não consigo gravar (" .. tostring(app.fs.last_error) .. "). Ajustes, medições e pedidos não serão salvos.")
        end
        Crash.install(app)
        require("ww_account").listen()
    end)

    -- comandos de console: ww_open(), ww_measure(30), ww_status()
    G.set("ww_open", function(page) app:open(page) end)
    G.set("ww_measure", function(seconds)
        if ww_game.perf_recording() then
            return app:stop_measure()
        end
        app:start_measure(seconds)
    end)
    G.set("ww_status", function()
        print(("[WW] v%s, gravação %s, companheiro %s, %d mods"):format(U.VERSION, app.bridge:io_ok() and "ok" or "FALHOU",
            app:check_companion() and "ligado" or "desligado", #app:entries(true)))
    end)

    ctx.AddClassPostConstruct("screens/redux/multiplayermainscreen", function(main)
        U.safe("menu principal", function()
            app:EnsureHud()
            app.menu_check = 4 -- em segundos de menu
            ww_game.workshop_query()
            if ctx.config("MENU_BUTTON") ~= false then
                app:MenuButton(main)
            end
            if Worlds.noted() ~= nil then
                Travel.cover() -- de passagem: o menu nem aparece
            end
            -- a tela ainda não está à frente: espera um instante
            G.get("staticScheduler"):ExecuteInTime(.5, function() U.safe("abrir o mundo anotado", Worlds.resume) end)
        end)
    end)

    ctx.AddClassPostConstruct("widgets/controls", function(controls)
        U.safe("mundo", function()
            app:EnsureHud()
            app.world_enter = 2
            G.get("staticScheduler"):ExecuteInTime(6, function() U.safe("anotar o servidor", Servers.note) end)
            local owner = controls.owner
            if owner ~= nil and owner.ListenForEvent ~= nil then
                owner:ListenForEvent("onremove", function()
                    U.safe("saída do mundo", function()
                        DrawTest.stop(tr("você saiu do mundo"))
                        if ww_game.perf_recording() then
                            app:stop_measure()
                        end
                        app.bridge:event("world.leave", {})
                    end)
                end)
            end
        end)
    end)

    ctx.AddClassPostConstruct("screens/redux/pausescreen", function(pause)
        U.safe("menu de pausa", function()
            app:PauseButton(pause)
            -- a tela remonta o menu ao pausar/retomar o servidor
            local build = pause.BuildMenu
            pause.BuildMenu = function(s, ...)
                local r = build(s, ...)
                U.safe("menu de pausa", app.PauseButton, app, s)
                return r
            end
        end)
    end)

    print("[WW] Workshop Weaver v" .. U.VERSION .. " pronto (" .. app:context() .. ")")
    return app
end

return Main
