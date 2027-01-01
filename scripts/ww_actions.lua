-- ww_actions: o que os botões fazem de fato. Junta motor (ww_game), catálogo
-- e regras do jogo (dependências, mundo x menu), sem saber nada de tela.
-- Devolve sempre { ok, text, need?, missing? } para a tela mostrar.

local tr = require("ww_lang").tr
local U = require("ww_util")
local G = require("ww_g")
local Reconnect = require("ww_reconnect")
local Mods = require("ww_mods")
local ww_game = require("ww_game")
local ww_env = require("ww_env")

local A = {}

local function result(ok, text, extra)
    local r = extra or {}
    r.ok, r.text = ok and true or false, text
    return r
end

------------------------------------------------------------------
-- dependências declaradas no modinfo
------------------------------------------------------------------

-- Cada item de mod_dependencies é { workshop = "workshop-1", ["Nome do mod"] = false }.
-- O jogo só resolve isso para mods de servidor; aqui vale também para cliente.
local function alternatives(dep, known)
    local out = {}
    if type(dep) ~= "table" then
        return out
    end
    if type(dep.workshop) == "string" then
        out[1] = dep.workshop
    end
    for key, value in pairs(dep) do
        if key ~= "workshop" then
            for folder, data in pairs(known) do
                if data.modinfo ~= nil and (folder == key or folder == value or data.modinfo.name == key) then
                    out[#out + 1] = folder
                end
            end
        end
    end
    return out
end

-- lista de pastas de que o mod precisa: { { name, installed } }
function A.dependencies(name)
    local idx = G.get("KnownModIndex")
    local known = idx ~= nil and idx.savedata ~= nil and idx.savedata.known_mods or {}
    local out, seen = {}, { [name] = true }
    local function visit(n)
        local info = known[n] ~= nil and known[n].modinfo or nil
        local deps = {}
        for _, dep in ipairs(info ~= nil and type(info.mod_dependencies) == "table" and info.mod_dependencies or {}) do
            deps[#deps + 1] = alternatives(dep, known)
        end
        for _, alts in ipairs(deps) do
            local pick = nil
            for _, alt in ipairs(alts) do
                if known[alt] ~= nil and known[alt].modinfo ~= nil then
                    pick = pick or alt
                end
            end
            pick = pick or alts[1]
            if type(pick) == "string" and not seen[pick] then
                seen[pick] = true
                out[#out + 1] = { name = pick, installed = known[pick] ~= nil and known[pick].modinfo ~= nil }
                visit(pick)
            end
        end
    end
    visit(name)
    return out
end

-- mods ligados que declaram precisar deste
function A.dependents(name, entries)
    local out = {}
    for _, e in ipairs(entries or {}) do
        if e.enabled and e.name ~= name then
            for _, d in ipairs(A.dependencies(e.name)) do
                if d.name == name then
                    out[#out + 1] = e
                    break
                end
            end
        end
    end
    return out
end

------------------------------------------------------------------
-- ligar e desligar
------------------------------------------------------------------

function A.in_world()
    return G.get("TheWorld") ~= nil
end

-- quando a troca passa a valer, em palavras do jogador
function A.when_text()
    if not A.in_world() then
        return tr("Falta aplicar.")
    end
    return Reconnect.can() and tr("Vale quando você reconectar.") or tr("Vale quando você sair do mundo.")
end

-- mod de cliente: vale para o seu jogo inteiro
function A.set_client(entry, on)
    if entry.source == "weaver" and not on then
        return result(false, tr("Para desligar o Weaver, use a tela de Mods do jogo. Ajustes tem um botão que abre essa tela."))
    end
    if on then
        local missing = {}
        local deps = A.dependencies(entry.name)
        for _, d in ipairs(deps) do
            if not d.installed then
                missing[#missing + 1] = d.name
            end
        end
        if #missing > 0 then
            return result(false, tr("Faltam mods de que ele precisa."), { missing = missing })
        end
        for _, d in ipairs(deps) do
            ww_game.set_client_enabled(d.name, true)
        end
    end
    local ok, err = ww_game.set_client_enabled(entry.name, on)
    if not ok then
        return result(false, tr("O jogo recusou a mudança: {1}", err))
    end
    return result(true, (on and tr("Ligado: {1}.", entry.title) or tr("Desligado: {1}.", entry.title)) .. " " .. A.when_text(), { need = "apply" })
end

-- quais mods de uma lista mudariam: só os de cliente, menos o Weaver
function A.changeable(entries, on)
    local out = {}
    for _, e in ipairs(entries) do
        if e.kind == "client" and e.source ~= "weaver" and (e.enabled and true or false) ~= on then
            out[#out + 1] = e
        end
    end
    return out
end

-- liga ou desliga vários de uma vez; o que não der fica como estava
function A.set_many(entries, on)
    local n, stuck = 0, {}
    for _, e in ipairs(A.changeable(entries, on)) do
        if A.set_client(e, on).ok then
            n = n + 1
        else
            stuck[#stuck + 1] = e.title
        end
    end
    local text = (on and tr("Mods ligados: {1}.", n) or tr("Mods desligados: {1}.", n)) .. " " .. A.when_text()
    if #stuck > 0 then
        text = text .. " " .. tr("Não mudaram: {1}.", table.concat(stuck, ", "))
    end
    return result(#stuck == 0, text)
end

-- nomes dos mods de cliente ligados, para guardar num perfil
function A.current_set(entries)
    local out = {}
    for _, e in ipairs(A.changeable(entries, false)) do
        out[#out + 1] = e.name
    end
    table.sort(out)
    return out
end

-- o que mudaria ao usar o perfil: { on = {entradas}, off = {entradas}, missing = {nomes} }
function A.profile_diff(profile, entries)
    local want, found = {}, {}
    for _, name in ipairs(profile.mods) do
        want[name] = true
    end
    local diff = { on = {}, off = {}, missing = {} }
    for _, e in ipairs(entries) do
        found[e.name] = true
    end
    for _, e in ipairs(A.changeable(entries, true)) do
        if want[e.name] then
            diff.on[#diff.on + 1] = e
        end
    end
    for _, e in ipairs(A.changeable(entries, false)) do
        if not want[e.name] then
            diff.off[#diff.off + 1] = e
        end
    end
    for _, name in ipairs(profile.mods) do
        if not found[name] then
            diff.missing[#diff.missing + 1] = name
        end
    end
    return diff
end

function A.use_profile(store, id, entries)
    local p = store.cat.profiles[id]
    if p == nil then
        return result(false, tr("Este perfil não existe mais."))
    end
    local diff = A.profile_diff(p, entries)
    store:profile_save(tr("Como estava antes"), A.current_set(entries), store.PREVIOUS)
    -- desligar primeiro: ligar um mod religa sozinho aquilo de que ele precisa
    local off, on = A.set_many(diff.off, false), A.set_many(diff.on, true)
    if off.ok and on.ok then
        return result(true, tr("{1}: ligados {2}, desligados {3}.", p.name, #diff.on, #diff.off) .. " " .. A.when_text())
    end
    return result(false, (off.ok and "" or off.text .. " ") .. (on.ok and "" or on.text))
end

local function saved_config(name)
    local idx = G.get("KnownModIndex")
    local cfg = {}
    if idx == nil or type(idx.LoadModConfigurationOptions) ~= "function" then
        return cfg
    end
    local ok, options = pcall(idx.LoadModConfigurationOptions, idx, name, false)
    for _, o in ipairs(ok and type(options) == "table" and options or {}) do
        if o.name ~= nil then
            if o.saved ~= nil then
                cfg[o.name] = o.saved
            else
                cfg[o.name] = o.default
            end
        end
    end
    return cfg
end

-- mod de servidor: vale para um mundo seu (slot), só fora de um mundo
function A.set_slot(entry, slot, on)
    if A.in_world() then
        return result(false, tr("Mods de servidor só mudam no menu principal."))
    end
    -- preserva a configuração que o mundo já tinha para este mod
    local config = nil
    if on then
        config = saved_config(entry.name)
        for _, d in ipairs(A.dependencies(entry.name)) do
            if d.installed then
                ww_game.set_slot_mod(slot.slot, d.name, true, saved_config(d.name))
            else
                return result(false, tr("Faltam mods de que ele precisa."), { missing = { d.name } })
            end
        end
    end
    local ok, err = ww_game.set_slot_mod(slot.slot, entry.name, on, config)
    if not ok then
        return result(false, tr("Não consegui gravar no mundo: {1}", err))
    end
    return result(true, on and tr("{1} ligado em {2}.", entry.title, slot.label) or tr("{1} desligado de {2}.", entry.title, slot.label))
end

------------------------------------------------------------------
-- aplicar
------------------------------------------------------------------

-- mods de cliente cuja escolha difere do que está carregado
function A.pending(entries)
    local out = {}
    for _, e in ipairs(entries or {}) do
        if e.pending and not e.load_failed then
            out[#out + 1] = e
        end
    end
    return out
end

-- menu: recarrega os mods. mundo: salva e sai (o jogo recarrega ao voltar)
function A.apply()
    if A.in_world() then
        local restart = G.get("DoRestart")
        if restart == nil then
            return result(false, tr("Saia do mundo pelo menu de pausa."))
        end
        restart(true)
        return result(true, tr("Saindo do mundo…"))
    end
    local idx, reset, assets = G.get("KnownModIndex"), G.get("SimReset"), G.get("ForceAssetReset")
    if idx == nil or reset == nil then
        return result(false, tr("Reabra o jogo para aplicar."))
    end
    local fe = G.get("TheFrontEnd")
    local function go()
        if assets ~= nil then
            assets()
        end
        idx:Save(function() reset() end)
    end
    if fe ~= nil and type(fe.Fade) == "function" then
        fe:Fade(G.get("FADE_OUT") or false, G.get("SCREEN_FADE_TIME") or 0.2, go)
    else
        go()
    end
    return result(true, tr("Recarregando os mods…"))
end

-- servidor de outra pessoa: sai e volta a ele com os mods trocados, sem passar pelo menu
function A.reconnect()
    return Reconnect.start(function(go)
        local idx = G.get("KnownModIndex")
        if idx ~= nil then
            idx:Save(go)
        else
            go()
        end
    end)
end

------------------------------------------------------------------
-- workshop
------------------------------------------------------------------

function A.outdated(entries)
    local out = {}
    for _, e in ipairs(entries or {}) do
        if e.out_of_date and not e.downloading then
            out[#out + 1] = e
        end
    end
    return out
end

-- Os que a consulta do jogo não traz: ela só lista os enviados pelo programa da Klei, e os outros, como o próprio
-- Weaver, só a Steam atualiza, quando percebe. UpdateWorkshopMod pergunta por um mod direto ao servidor: baixa se
-- houver versão nova e, se não houver, não faz nada (medido na versão 770015: menos de meio segundo cada).
function A.unlisted(entries)
    local out = {}
    for _, e in ipairs(A.in_world() and {} or entries or {}) do
        if e.ws_version == "" and not e.downloading then
            out[#out + 1] = e
        end
    end
    return out
end

-- A Steam troca os arquivos com o jogo aberto. O que o Weaver ainda não leu é lido antes de pedir a versão nova dele,
-- para não misturar as duas.
function A.read_all()
    for _, page in ipairs(require("ww_screen").PAGES) do
        require("ww_pages/" .. page.id)
    end
    for _, name in ipairs({ "ww_changes", "ww_hud", "ww_profiles", "ww_workshop" }) do
        require(name)
    end
end

function A.update(list)
    local n = 0
    for _, e in ipairs(list) do
        if e.source == "weaver" and not U.safe("ler tudo", A.read_all) then
            return result(false, tr("O Steam não aceitou o pedido."))
        end
        if ww_game.update_workshop_mod(e.name) then
            n = n + 1
        end
    end
    return result(n > 0, n == 0 and tr("O Steam não aceitou o pedido.") or tr("Atualizações pedidas ao Steam: {1}.", n))
end

function A.subscribe(item)
    local ok, err = ww_game.subscribe(item.name)
    if not ok then
        return result(false, tr("O Steam não aceitou a inscrição: {1}", err))
    end
    ww_game.workshop_query()
    return result(true, tr("Inscrito em {1}. O Steam baixa em segundo plano.", item.title))
end

function A.open_page(name)
    local id = Mods.workshop_id(name)
    local visit = G.get("VisitURL")
    if id == nil or visit == nil then
        return result(false, tr("Este mod não tem página no Workshop."))
    end
    visit("https://steamcommunity.com/sharedfiles/filedetails/?id=" .. id)
    return result(true, tr("Página aberta."))
end

-- onde o mod está, para mostrar ao jogador: a parte do caminho que é igual em todo computador
function A.folder_text(name)
    local id = Mods.workshop_id(name)
    local ok, f = pcall(io.open, "../mods/" .. name .. "/modinfo.lua", "rb")
    if ok and f then
        f:close()
    end
    return (id == nil or ok and f) and "Steam\\steamapps\\common\\Don't Starve Together\\mods\\" .. name
        or "Steam\\steamapps\\workshop\\content\\322330\\" .. id
end

------------------------------------------------------------------
-- configuração do mod (a própria tela do jogo)
------------------------------------------------------------------

function A.configure(entry)
    local fe = G.get("TheFrontEnd")
    if fe == nil or not entry.has_config then
        return result(false, tr("Este mod não tem opções."))
    end
    local Screen = require("screens/redux/modconfigurationscreen")
    fe:PushScreen(Screen(entry.name, entry.kind == "client"))
    if entry.kind == "server" then
        return result(true, tr("Vale para mundos novos. Um mundo que já existe guarda as próprias opções."))
    end
    return result(true, tr("As opções novas valem no próximo carregamento do mod."))
end

A.slots = ww_env.world_slots

------------------------------------------------------------------
-- mundos: resumo do que cada um liga
------------------------------------------------------------------

function A.slot_text(entry, slots)
    local on = {}
    for _, s in ipairs(slots or {}) do
        local m = s.mods[entry.name]
        if type(m) == "table" and m.enabled then
            on[#on + 1] = s.label
        end
    end
    if #on == 0 then
        return tr("Desligado em todos os seus mundos")
    end
    return tr("Ligado em: {1}", U.truncate(table.concat(on, ", "), 60))
end

return A
