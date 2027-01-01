-- Página Workshop: busca, inscrição e atualizações sem sair do jogo.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Mods = require("ww_mods")
local Workshop = require("ww_workshop")
local Companion = require("ww_companion")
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
    local mine -- a resposta da Steam sobre as inscrições, com "Só inscritos" ligado

    local function go(first)
        if first then
            q.page = 1
        end
        if app.ws_mine then
            page:ShowMine()
        else
            page:Search()
        end
    end

    local field = K.field(root, tr("Buscar no Workshop"), L, T, 220, 36, {
        value = q.text, on_enter = function(s) q.text = s go(true) end,
    })
    K.button(root, tr("Buscar"), L + 226, T, 90, 36, function() q.text = field:Get() go(true) end)
    local only = K.button(root, tr("Só inscritos"), L + 322, T, 140, 36, function() page:Mine(not app.ws_mine) end)
    local kinds = K.spinner(root, Workshop.KINDS, q.kind, L + 468, T, 190, 36, function(v)
        if not page.still then q.kind = v go(true) end
    end)
    local sorts = K.spinner(root, Workshop.SORTS, q.sort, L + 660, T, 210, 36, function(v) q.sort = v go(true) end)
    local how_many = K.text(root, "", L + 660, T - 6, { w = 210, h = 26, size = 20, align = "right", color = K.C.dim })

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
            K.set(row.info, kind .. (it.subs ~= nil and it.subs > 0 and "  |  " .. tr("inscritos: {1}", U.fmt_big(it.subs)) or ""))
            local e, out = page.installed[it.name], app.unsubscribed[it.name]
            K.set(row.state, out and tr("Desinscrito") or app.subscribed[it.name] and tr("Baixando") or not app.ws_mine and page:Have(it) and tr("Inscrito") or e == nil and ""
                or e.enabled and tr("Ligado") or tr("Desligado"))
            row.state:SetColour(unpack((out or e ~= nil and not e.enabled and (app.ws_mine or not page:Have(it))) and K.C.dim or K.C.ok))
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
    local get = Companion.button(root, L + 45, T - 282)

    ------------------------------------------------------------ detalhe
    local DX, DW = L + 460, 410
    local detail = root:AddChild(Widget("detail"))
    local title = K.text(detail, "", DX, T - 46, { font = HEADERFONT, size = 26, w = DW, h = 34, color = K.C.gold, max = 60 })
    local meta = K.text(detail, "", DX, T - 80, { w = DW, h = 24, size = 19, color = K.C.link, max = 90 })
    local meta2 = K.text(detail, "", DX, T - 104, { w = DW, h = 22, size = 18, color = K.C.dim, max = 90 })
    local subscribe = K.button(detail, tr("Instalar"), DX, T - 136, 170, 42, function()
        if page:Have(selected) then
            page:Unsubscribe()
        else
            page:Subscribe()
        end
    end)
    K.button(detail, tr("Ver no navegador"), DX + 180, T - 136, 190, 42, function()
        app.browsed = Actions.open_page(selected.name).ok or app.browsed
    end)
    local body = K.scroll_text(detail, DX, T - 190, DW + 4, 160, { size = 20 })

    ------------------------------------------------------------ atualizações
    K.line(root, DX, T - 362, DW)
    K.heading(root, tr("Atualizações"), DX, T - 370, 220)
    local up_all = K.button(root, tr("Atualizar tudo"), DX + 240, T - 370, 170, 36, function()
        local all = Actions.outdated(app:entries())
        for _, e in ipairs(Actions.unlisted(app:entries())) do
            all[#all + 1] = e
        end
        app:do_update(all)
    end)
    local updates = K.text(root, "", DX, T - 412, { w = DW, h = 76, size = 19, wrap = true, valign = "top" })
    K.check(root, tr("Atualizar sozinho ao abrir o jogo"), DX, T - 492, app.settings:get("auto_update"), function(v)
        app.settings:set("auto_update", v)
        app:toast(v and tr("Os mods passam a ser atualizados ao abrir o menu.") or tr("Atualização automática desligada."), "info")
    end, { size = 19, w = DW })

    function page:Installed()
        self.installed = Mods.by_name(app:entries())
    end

    -- inscrito, pelo que se sabe: o que a Steam disse ou, sem ela, ter os arquivos (que também podem ter vindo de um servidor)
    function page:Have(it)
        if app.unsubscribed[it.name] then
            return false
        end
        if it.mine ~= nil then
            return it.mine
        end
        local e = self.installed[it.name]
        return e ~= nil and e.source == "workshop"
    end

    -- o que a Steam acabou de dizer vale mais do que o que lembrávamos: a pessoa pode ter mexido no navegador
    function page:Heard(items)
        for _, it in ipairs(items) do
            if it.mine then
                app.unsubscribed[it.name] = nil
            end
        end
    end

    function page:ShowDetail()
        if selected == nil then
            detail:Hide()
            return
        end
        detail:Show()
        local it = selected
        K.set(title, it.title)
        local known = it.subs ~= nil and it.updated > 0 -- sem o companheiro, dos inscritos só se sabe o que o jogo sabe
        local votes = known and it.votes > 0 and tr("votos: {1}", U.fmt_big(it.votes)) .. "   |   " or ""
        K.set(meta, known and tr("inscritos: {1}", U.fmt_big(it.subs)) .. "   |   " .. votes .. Workshop.format_size(it.size) or "")
        local more = {}
        if it.version ~= nil then more[#more + 1] = tr("versão {1}", it.version) end
        if known then more[#more + 1] = tr("atualizado {1}", U.ago(it.updated)) end
        if #it.tags > 0 then more[#more + 1] = table.concat(it.tags, ", ") end
        K.set(meta2, table.concat(more, "   |   "))
        local busy = self.leaving == it.name
        subscribe:SetText(busy and tr("Aguarde…") or self:Have(it) and tr("Desinscrever") or app.subscribed[it.name] and tr("Baixando…") or tr("Instalar"))
        K.enable(subscribe, not busy and (self:Have(it) or not app.subscribed[it.name]))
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

    -- "Só inscritos": a lista do jogo na hora e, com o companheiro, os números da Steam logo depois
    function page:Mine(on)
        if on and not app.ws_mine then
            q.search_kind, q.kind = q.kind, "all" -- das inscrições, primeiro todas
        elseif not on then
            q.kind = q.search_kind or q.kind
        end
        app.ws_mine = on or nil
        self.still = true -- o seletor do jogo avisa também quando somos nós que mudamos
        kinds:SetSelected(q.kind)
        self.still = nil
        only:SetText(on and tr("Ver todos") or tr("Só inscritos"))
        if on then
            sorts:Hide()
        else
            sorts:Show()
            K.set(how_many, "")
            return go(true)
        end
        Workshop.cancel()
        mine, selected, self.offline = nil, nil, false
        outside:Hide()
        get:Hide()
        K.set(pages, "")
        prev:Hide()
        nxt:Hide()
        self:ShowMine()
        if app:check_companion() then
            Workshop.mine(app, function(r, err)
                if r == nil then
                    app:toast(tr("A Steam não contou as inscrições: {1}.", err), "warn")
                    return
                end
                mine = r
                self:Heard(r.items)
                self:ShowMine()
            end)
        end
    end

    function page:ShowMine()
        local words, items = U.fold(U.trim(q.text or "")), {}
        for _, it in ipairs(Workshop.join(Workshop.here(app:entries()), mine)) do
            local style = it.style == "server_only" and "server" or it.style
            if (words == "" or U.fold(it.title):find(words, 1, true) ~= nil) and (q.kind == "all" or style == q.kind) then
                items[#items + 1] = it
            end
        end
        table.sort(items, function(a, b)
            local x, y = U.fold(a.title), U.fold(b.title)
            if x ~= y then return x < y end
            return a.id < b.id
        end)
        local before = selected ~= nil and selected.id or nil
        selected = items[1]
        for _, it in ipairs(items) do
            if it.id == before then selected = it end
        end
        K.set(how_many, tr("Inscrições: {1}", #items))
        list:Set(items, true)
        list:Empty(tr("Nenhum mod inscrito com este filtro."))
        self:ShowDetail()
    end

    -- para os testes: o que a lista mostra, e escolher uma linha
    function page:Listed() return list.items or {} end
    function page:Pick(id)
        for _, it in ipairs(self:Listed()) do
            if it.id == id then selected = it end
        end
        list:Refresh()
        self:ShowDetail()
    end

    function page:Search()
        prev:Show()
        nxt:Show()
        list:Set({})
        list:Empty(tr("Buscando no Workshop…"))
        outside:Hide()
        get:Hide()
        K.set(pages, "")
        K.enable(prev, false)
        K.enable(nxt, false)
        selected = nil
        self:ShowDetail()
        self.offline = not app:check_companion()
        if self.offline then
            Workshop.cancel()
            list:Empty(Companion.why(get:For(app)) .. " " .. tr("No navegador também dá: o que você assinar lá aparece em Mods."))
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
            self:Heard(r.items)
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
                    -- desistiu de sair: os arquivos ainda estão aqui, não há o que baixar
                    app.subscribed[it.name] = self.installed[it.name] == nil and it.title or nil
                    app.unsubscribed[it.name] = nil
                    it.mine = true
                end
                app:toast(r.text, r.ok and "ok" or "bad")
                list:Refresh()
                self:ShowDetail()
            end)
    end

    function page:Unsubscribe()
        local it = selected
        if Companion.missing(app, it.title, tr("O jogo só sabe cancelar todas as inscrições de uma vez. Uma só, quem pede à Steam é o companheiro. Pelo navegador também dá, na página do mod.")) then
            return
        end
        local e = self.installed[it.name]
        local on = e ~= nil and e.enabled and e.kind ~= "server"
        K.confirm(tr("Desinscrever de {1}?", U.truncate(it.title, 30)), tr("A sua conta Steam deixa de seguir o mod, e os arquivos saem do PC quando você fechar o jogo. As configurações dele ficam guardadas.")
            .. (on and "\n\n" .. tr("Ele está ligado: vai ser desligado também.") or ""), tr("Desinscrever"), function()
                self.leaving = it.name
                self:ShowDetail()
                Workshop.unsubscribe(app, it.id, function(ok, err)
                    self.leaving = nil
                    if not ok then
                        app:toast(tr("Não deu para desinscrever: {1}.", err), "bad")
                    else
                        app.unsubscribed[it.name], app.subscribed[it.name] = true, nil
                        if on then
                            Actions.set_client(e, false)
                        end
                        app:toast(tr("Desinscrito de {1}.", it.title) .. (on and " " .. Actions.when_text() or ""), "ok")
                    end
                    screen:Changed()
                    list:Refresh()
                    self:ShowDetail()
                end)
            end, "big")
    end

    function page:Refresh()
        self:Installed()
        local out, more = Actions.outdated(app:entries()), Actions.unlisted(app:entries())
        if #out == 0 then
            K.set(updates, #more == 0 and tr("Tudo em dia, pelo que o Steam informou.")
                or tr("Nenhuma versão nova que o jogo conheça. Ele não acompanha alguns mods ({1}): Atualizar tudo pergunta ao Steam por eles.", #more))
        else
            local names = {}
            for _, e in ipairs(out) do
                names[#names + 1] = e.title
            end
            K.set(updates, tr("Versões novas ({1}): {2}", #out, U.truncate(table.concat(names, ", "), 170)))
        end
        K.enable(up_all, #out + #more > 0)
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
    if app.ws_mine then
        page:Mine(true)
    elseif results ~= nil then
        page:ShowResults()
    else
        page:Search()
    end
    return page
end
