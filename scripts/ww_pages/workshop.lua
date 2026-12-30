-- Página Workshop: busca, inscrição e atualizações sem sair do jogo.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Mods = require("ww_mods")
local Workshop = require("ww_workshop")
local Actions = require("ww_actions")
local G = require("ww_g")
local Widget = require("widgets/widget")

return function(app, root, screen)
    local page = {}
    local L, T = K.LEFT, K.TOP
    -- "Só cliente" primeiro: funciona em qualquer servidor, sem depender do host
    local q = app.ws_query or { text = "", kind = "client", sort = "totaluniquesubscribers", page = 1 }
    app.ws_query = q
    local selected, results = nil, app.ws_results

    local function go(first)
        if first then
            q.page = 1
        end
        page:Search()
    end

    local field = K.field(root, tr("Buscar no Workshop"), L, T, 250, 36, {
        value = q.text, on_enter = function(s) q.text = s go(true) end,
    })
    K.button(root, tr("Buscar"), L + 256, T, 100, 36, function() q.text = field:Get() go(true) end)
    K.spinner(root, Workshop.KINDS, q.kind, L + 366, T, 220, 36, function(v) q.kind = v go(true) end)
    K.spinner(root, Workshop.SORTS, q.sort, L + 592, T, 278, 36, function(v) q.sort = v go(true) end)

    ------------------------------------------------------------ resultados
    local list -- antes: o clique da linha usa a própria lista
    list = K.list(root, {
        x = L, y = T - 46, w = 420, row_h = 60, rows = 7,
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(item) selected = item list:Refresh() page:ShowDetail() end)
            row.title = K.text(row, "", 16, -7, { w = w - 40, h = 26, size = 22, color = K.C.gold, max = 60 })
            row.info = K.text(row, "", 16, -32, { w = w - 150, h = 22, size = 18, color = K.C.dim, max = 60 })
            row.state = K.text(row, "", w - 134, -32, { w = 116, h = 22, size = 18, align = "right", color = K.C.ok })
        end,
        apply = function(row, it)
            K.set(row.title, it.title)
            local kind = it.style == "client" and tr("Cliente") or it.style == "all_clients" and tr("Servidor e todos") or it.style == "server_only" and tr("Só servidor") or tr("Tipo não informado")
            K.set(row.info, kind .. "  |  " .. tr("inscritos: {1}", U.fmt_big(it.subs)))
            K.set(row.state, page.installed[it.name] and tr("Instalado") or app.subscribed[it.name] and tr("Baixando") or "")
            if selected ~= nil and it.id == selected.id then row.hit:Select() else row.hit:Unselect() end
        end,
    })
    local prev = K.button(root, tr("Anterior"), L, T - 478, 110, 36, function() q.page = q.page - 1 go() end)
    local pages = K.text(root, "", L + 116, T - 482, { w = 188, h = 28, size = 19, align = "center", color = K.C.dim })
    local nxt = K.button(root, tr("Próxima"), L + 310, T - 478, 110, 36, function() q.page = q.page + 1 go() end)

    -- a busca não saiu: a mesma, no navegador
    local outside = K.button(root, tr("Buscar no navegador"), L + 90, T - 230, 240, 42, function()
        q.text = field:Get()
        app.browsed = true
        G.get("VisitURL")(Workshop.browser_url(q))
    end)
    outside:Hide()

    ------------------------------------------------------------ detalhe
    local DX, DW = L + 460, 410
    local detail = root:AddChild(Widget("detail"))
    local title = K.text(detail, "", DX, T - 46, { font = HEADERFONT, size = 26, w = DW, h = 34, color = K.C.gold, max = 60 })
    local meta = K.text(detail, "", DX, T - 80, { w = DW, h = 24, size = 19, color = K.C.link, max = 90 })
    local meta2 = K.text(detail, "", DX, T - 104, { w = DW, h = 22, size = 18, color = K.C.dim, max = 90 })
    local subscribe = K.button(detail, tr("Instalar"), DX, T - 136, 170, 42, function() page:Subscribe() end)
    K.button(detail, tr("Ver no navegador"), DX + 180, T - 136, 190, 42, function()
        app.browsed = Actions.open_page(selected.name).ok or app.browsed
    end)
    local body = K.scroll_text(detail, DX, T - 190, DW + 4, 160, { size = 20 })

    ------------------------------------------------------------ atualizações
    K.line(root, DX, T - 362, DW)
    K.heading(root, tr("Atualizações"), DX, T - 370, 220)
    local up_all = K.button(root, tr("Atualizar tudo"), DX + 240, T - 370, 170, 36, function()
        app:do_update(Actions.outdated(app:entries()))
    end)
    local updates = K.text(root, "", DX, T - 412, { w = DW, h = 76, size = 19, wrap = true, valign = "top" })
    K.check(root, tr("Atualizar sozinho ao abrir o jogo"), DX, T - 492, app.settings:get("auto_update"), function(v)
        app.settings:set("auto_update", v)
        app:toast(v and tr("Os mods passam a ser atualizados ao abrir o menu.") or tr("Atualização automática desligada."), "info")
    end, { size = 19, w = DW })

    function page:Installed()
        self.installed = Mods.by_name(app:entries())
    end

    function page:ShowDetail()
        if selected == nil then
            detail:Hide()
            return
        end
        detail:Show()
        local it = selected
        K.set(title, it.title)
        K.set(meta, tr("inscritos: {1}", U.fmt_big(it.subs)) .. "   |   " .. tr("votos: {1}", U.fmt_big(it.votes)) .. "   |   " .. Workshop.format_size(it.size))
        K.set(meta2, (it.version ~= nil and tr("versão {1}", it.version) .. "   |   " or "") .. tr("atualizado {1}", U.ago(it.updated))
            .. (#it.tags > 0 and "   |   " .. table.concat(it.tags, ", ") or ""))
        local have = self.installed[it.name] ~= nil
        subscribe:SetText(have and tr("Já instalado") or app.subscribed[it.name] and tr("Baixando…") or tr("Instalar"))
        K.enable(subscribe, not have and not app.subscribed[it.name])
        local warn = ""
        if it.style ~= "client" and app:context() == "world" then
            warn = tr("Este mod é de servidor: só funciona se quem hospeda ligar.") .. "\n\n"
        end
        body:Set(warn .. (it.desc ~= "" and it.desc or tr("Sem descrição curta. Veja a página no navegador.")))
    end

    function page:ShowResults()
        if results == nil then
            return
        end
        list:Set(results.items)
        list:Empty(tr("Nada encontrado. Tente outra palavra ou outro tipo."))
        K.set(pages, tr("Página {1} de {2}", results.page, U.fmt_num(results.pages)))
        K.enable(prev, results.page > 1)
        K.enable(nxt, results.page < results.pages)
        selected = results.items[1]
        list:Refresh()
        self:ShowDetail()
    end

    function page:Search()
        list:Set({})
        list:Empty(tr("Buscando no Workshop…"))
        outside:Hide()
        K.set(pages, "")
        K.enable(prev, false)
        K.enable(nxt, false)
        selected = nil
        self:ShowDetail()
        self.offline = not app:check_companion()
        if self.offline then
            Workshop.cancel()
            list:Empty(app.steam and tr("Procure no navegador: o que você assinar lá aparece aqui na lista de mods. A busca dentro do jogo vem na versão do GitHub.")
                or tr("A busca usa o companheiro, que está desligado. Para ligar, abra {1}, na pasta do Weaver, e escolha: {2}.", "install-uninstall.bat", tr("Abrir o companheiro agora")))
            outside:Show()
            return
        end
        Workshop.search(app, q, function(r, err)
            if r == nil then
                list:Empty(tr("A busca não funcionou: {1}.", err))
                outside:Show()
                return
            end
            results = r
            app.ws_results = r
            self:ShowResults()
        end)
    end

    function page:Frame(dt)
        Workshop.update(app, dt)
    end

    function page:Subscribe()
        local it = selected
        K.confirm(tr("Instalar {1}?", U.truncate(it.title, 30)), tr("Isto inscreve a sua conta Steam no mod. O Steam baixa os arquivos em segundo plano, e o mod chega desligado."),
            tr("Instalar"), function()
                local r = Actions.subscribe(it)
                if r.ok then
                    app.subscribed[it.name] = it.title
                end
                app:toast(r.text, r.ok and "ok" or "bad")
                list:Refresh()
                self:ShowDetail()
            end)
    end

    function page:Refresh()
        self:Installed()
        local out = Actions.outdated(app:entries())
        if #out == 0 then
            K.set(updates, tr("Tudo em dia, pelo que o Steam informou."))
        else
            local names = {}
            for _, e in ipairs(out) do
                names[#names + 1] = e.title
            end
            K.set(updates, tr("Versões novas ({1}): {2}", #out, U.truncate(table.concat(names, ", "), 170)))
        end
        K.enable(up_all, #out > 0)
        list:Refresh()
        self:ShowDetail()
    end

    function page:Tick()
        if app:poll_downloads() then
            screen:Changed()
        end
        -- o jogador ligou o companheiro com a página aberta
        if self.offline and app:check_companion() then
            self:Search()
        end
    end

    page:Installed()
    root.inst:ListenForEvent("onremove", Workshop.cancel)
    page:Refresh()
    if results ~= nil then
        page:ShowResults()
    else
        page:Search()
    end
    return page
end
