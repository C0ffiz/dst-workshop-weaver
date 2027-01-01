-- Página Ajustes.

local tr = require("ww_lang").tr
local K = require("ww_ui")
local U = require("ww_util")
local Lang = require("ww_lang")
local Companion = require("ww_companion")
local Reconnect = require("ww_reconnect")
local G = require("ww_g")

return function(app, root, screen)
    local page = {}
    local s = app.settings
    local L, T, C2 = K.LEFT, K.TOP, K.LEFT + 450

    local function check(label, key, x, y, note, before)
        K.check(root, label, x, y, s:get(key), function(v, box)
            if before ~= nil and v then
                return before(box)
            end
            s:set(key, v)
        end, { w = 410 })
        if note ~= nil then
            K.text(root, note, x + 38, y - 28, { w = 380, h = 66, size = 18, wrap = true, valign = "top", color = K.C.dim })
        end
    end

    K.heading(root, tr("Abrir o Weaver no jogo"), L, T, 400)
    local key_text = K.text(root, "", L, T - 34, { w = 260, h = 30, size = 21 })
    local change
    change = K.button(root, tr("Trocar tecla"), L + 262, T - 32, 140, 36, function()
        K.set(key_text, tr("Aperte a nova tecla…"))
        app:capture_key(function(key)
            page.waiting = nil
            if key ~= nil then
                s:set("key", key)
            end
            page:Refresh()
        end)
        page.waiting = true
    end)
    K.text(root, tr("O menu de pausa (Esc) também tem o botão Workshop Weaver."), L, T - 70, { w = 410, h = 24, size = 18, color = K.C.dim })

    local open_mods = app:GameMods()
    K.check(root, tr("Esconder o botão {1} do menu do jogo", STRINGS.UI.MAINSCREEN.MODS), L, T - 98, s:get("hide_mods"), function(v)
        s:set("hide_mods", v)
        app:LayoutMain()
    end, { w = 410 })
    K.text(root, tr("O Weaver já faz o que ele faz. Se o Weaver falhar ou for desligado, o botão volta sozinho."),
        L + 38, T - 126, { w = 380, h = 40, size = 18, wrap = true, valign = "top", color = K.C.dim })
    if open_mods ~= nil then
        K.button(root, tr("Abrir a tela de Mods do jogo"), L + 38, T - 168, 300, 34, open_mods)
    end

    K.heading(root, tr("Avisos e atualizações"), L, T - 212, 400)
    check(tr("Avisos no canto da tela"), "notify", L, T - 244, tr("Mensagens das IAs, fim de medição e versões novas."))
    check(tr("Procurar versões novas ao abrir o menu"), "check_updates", L, T - 306)
    check(tr("Atualizar os mods sozinho"), "auto_update", L, T - 340, tr("Pede ao Steam a versão nova de cada mod ao abrir o menu. Suas versões editadas não mudam."))

    K.heading(root, tr("Medições"), C2, T, 400)
    K.text(root, tr("Duração"), C2, T - 36, { w = 120, h = 30, size = 21 })
    K.spinner(root, { { text = tr("{1} segundos", 15), data = 15 }, { text = tr("{1} segundos", 30), data = 30 }, { text = tr("{1} segundos", 60), data = 60 }, { text = tr("{1} minutos", 2), data = 120 } },
        s:get("measure_seconds"), C2 + 130, T - 34, 240, 36, function(v) s:set("measure_seconds", v) end)
    check(tr("Amostrar o código dos mods"), "deep_profile", C2, T - 78, tr("Mostra o tempo próprio de cada mod, sem contar o que ele chama no jogo. Deixa o jogo um pouco mais lento durante a medição."))

    K.heading(root, tr("Para quem desenvolve com IA"), C2, T - 168, 400)
    check(tr("Deixar a IA rodar código no jogo"), "dev_channel", C2, T - 202,
        tr("A IA conectada testa mudanças com o mundo aberto. É o mesmo poder do console: ligue só enquanto usa."), function(box)
            K.popup(tr("Deixar a IA rodar código?"), tr("Qualquer programa que escreva em {1} poderá rodar Lua no seu jogo, com o poder do console. Ligue só enquanto trabalha com uma IA em que você confia.", "client_save/unsafedata"),
                { { tr("Ligar"), function() s:set("dev_channel", true) app:toast(tr("Canal de desenvolvimento ligado."), "warn") end },
                  { tr("Cancelar"), function() app.screen:Open("settings") end } })
        end)

    K.heading(root, tr("Idioma"), C2, T - 292, 400)
    local langs = { { text = tr("O mesmo do jogo"), data = "auto" } }
    for _, l in ipairs(Lang.LIST) do
        langs[#langs + 1] = { text = l[2], data = l[1] }
    end
    K.spinner(root, langs, s:get("lang"), C2, T - 324, 280, 36, function(v)
        s:set("lang", v)
        app.needs_reload = tr("O idioma mudou")
        screen:RefreshApply()
    end)

    K.heading(root, tr("Conta Klei"), C2, T - 370, 260)
    K.button(root, tr("Renovar agora"), C2 + 262, T - 368, 160, 36, function()
        if G.get("TheWorld") == nil then
            if not app.session:Renew(true) then
                app:toast(tr("O jogo está offline ou já está falando com a Klei."), "info")
            end
        elseif Reconnect.home() == nil then
            app:toast(tr("Daqui não dá para renovar. Volte ao menu."), "info")
        else -- com um mundo aberto o jogo não aceita uma sessão nova (ver ww_account)
            K.confirm(tr("Renovar agora"), tr("O Weaver sai do servidor, entra na sua conta Klei de novo e volta para o mesmo lugar, sem passar pelo menu."),
                tr("Reconectar"), function() Reconnect.start(nil, true) end)
        end
    end)
    check(tr("Renovar a sessão sozinho"), "renew_session", C2, T - 404, tr("Se a troca de mundo falhar porque a sessão caiu, o Weaver entra na conta de novo e volta ao servidor sozinho."))

    K.line(root, L, T - 474, K.W)
    local about = K.text(root, "", L, T - 482, { w = K.W - 350, h = 48, size = 19, wrap = true, valign = "top", color = K.C.dim })
    local get = Companion.button(root, L + K.W - 330, T - 482)

    function page:Refresh()
        K.set(key_text, tr("Tecla: {1}", app:key_name()))
        local state = get:For(app)
        local files = app.bridge:io_ok() and tr("gravando normalmente.") or tr("o jogo NÃO está deixando gravar. O motivo está no log, em {1}.", "[WW] ERRO")
        local old = Companion.old(app)
        if old ~= nil then
            get:Show()
        end
        K.set(about, tr("Workshop Weaver {1}, jogo {2}. Companheiro: {3}. Arquivos do Weaver: {4}",
            U.VERSION, app.game_version, state == "none" and tr("não instalado") or old ~= nil and tr("versão {1}, atualize", old) or state == "on" and tr("ligado") or tr("desligado"), files))
    end

    page:Refresh()
    return page
end
