-- Página Mods: lista com busca e filtros à esquerda, detalhes e ações à direita.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Mods = require("ww_mods")
local Icons = require("ww_icons")
local Actions = require("ww_actions")
local Image = require("widgets/image")

local STATUS = {
    { text = tr("Todos"), data = "all" }, { text = tr("Ligados"), data = "on" }, { text = tr("Desligados"), data = "off" },
    { text = tr("Com atualização"), data = "update" }, { text = tr("Com problema"), data = "bad" },
    { text = tr("Favoritos"), data = "fav" }, { text = tr("Escondidos"), data = "hidden" },
}
local KINDS = {
    { text = tr("Cliente e servidor"), data = "all" }, { text = tr("Só de cliente"), data = "client" }, { text = tr("Só de servidor"), data = "server" },
}

local function status_line(e)
    if e.load_failed or e.known_bad then
        return tr("Travou ou falhou ao carregar"), K.C.bad
    elseif e.downloading then
        return tr("Baixando…"), K.C.info
    elseif e.pending then
        return e.enabled and tr("Ligado ao aplicar") or tr("Desligado ao aplicar"), K.C.warn
    elseif e.out_of_date then
        return e.enabled and tr("Ligado, tem versão nova") or tr("Desligado, tem versão nova"), K.C.warn
    elseif e.enabled then
        return e.kind == "server" and tr("Ligado em algum mundo") or tr("Ligado"), K.C.ok
    end
    return tr("Desligado"), K.C.off
end

return function(app, root, screen)
    local page = {}
    local f = app.mods_filter or { kind = "all", status = "all", group = "all", q = "" }
    app.mods_filter = f
    local selected = app.page_arg or app.mods_selected
    app.page_arg = nil
    local L, T = K.LEFT, K.TOP

    ------------------------------------------------------------ filtros
    local search = K.field(root, tr("Buscar"), L, T, 180, 36, {
        value = f.q, on_change = function(s) f.q = s page:RefreshList() end,
    })
    K.spinner(root, KINDS, f.kind, L + 186, T, 210, 36, function(v) f.kind = v page:RefreshList() end)
    K.spinner(root, STATUS, f.status, L + 402, T, 200, 36, function(v) f.status = v page:RefreshList() end)

    local places = { { text = tr("Todas as etiquetas"), data = "all" } }
    for _, g in ipairs(app.store:groups_sorted()) do
        places[#places + 1] = { text = tr("Grupo: {1}", U.truncate(g.value.name or g.id, 14)), data = "g:" .. g.id }
    end
    for _, t in ipairs(app.store:all_tags()) do
        places[#places + 1] = { text = tr("Etiqueta: {1}", U.truncate(t.tag, 12)), data = "t:" .. t.tag }
    end
    local known = false
    for _, p in ipairs(places) do
        known = known or p.data == f.group
    end
    if not known then
        f.group = "all"
    end
    K.spinner(root, places, f.group, L + 608, T, 262, 36, function(v) f.group = v page:RefreshList() end)

    ------------------------------------------------------------ lista
    local list = K.list(root, {
        x = L, y = T - 46, w = 400, row_h = 58, rows = 8,
        empty = tr("Nenhum mod combina com estes filtros."),
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(item) page:Select(item.name) end)
            row.icon = row:AddChild(Image("images/ui.xml", "portrait_bg.tex"))
            row.icon:SetPosition(34, -h / 2)
            row.icon:SetClickable(false)
            row.title = K.text(row, "", 64, -7, { w = w - 150, h = 26, size = 23, color = K.C.gold, max = 48 })
            row.status = K.text(row, "", 64, -32, { w = w - 150, h = 22, size = 18, max = 60 })
            row.star = row:AddChild(Image("images/global_redux.xml", "star_checked.tex"))
            row.star:SetSize(28, 28)
            row.star:SetPosition(w - 70, -h / 2)
            row.star:SetClickable(false)
            row.check = row:AddChild(require("widgets/redux/templates").StandardCheckbox(function()
                return page:Toggle(row.item)
            end, 32, false))
            row.check:SetPosition(w - 32, -h / 2)
        end,
        apply = function(row, e)
            Icons.apply(row.icon, e, 44)
            K.set(row.title, e.title)
            local text, color = status_line(e)
            K.set(row.status, (e.kind == "client" and tr("Cliente") or tr("Servidor")) .. "  |  " .. text)
            row.status:SetColour(unpack(color))
            if e.fav then row.star:Show() else row.star:Hide() end
            local tex = e.enabled and "checkbox_normal_check.tex" or "checkbox_normal.tex"
            local hot = e.enabled and "checkbox_focus_check.tex" or "checkbox_focus.tex"
            row.check:SetTextures("images/global_redux.xml", tex, hot, tex, nil, nil, { 1, 1 }, { 0, 0 })
            if e.name == selected then row.hit:Select() else row.hit:Unselect() end
        end,
    })
    local count = K.text(root, "", L + 6, T - 512, { w = 400, h = 22, size = 18, color = K.C.dim })
    local profiles = K.button(root, tr("Perfis"), L + 284, T - 510, 116, 34, function() require("ww_profiles")(app, screen) end)
    -- aparecem com um grupo ou etiqueta escolhidos
    local all_on = K.button(root, tr("Ligar todos"), L + 170, T - 510, 112, 34, function() page:SetAll(true) end)
    local all_off = K.button(root, tr("Desligar todos"), L + 284, T - 510, 116, 34, function() page:SetAll(false) end)

    ------------------------------------------------------------ detalhes
    local DX, DW = L + 440, 430
    local detail = root:AddChild(require("widgets/widget")("detail"))
    local icon = detail:AddChild(Image("images/ui.xml", "portrait_bg.tex"))
    icon:SetPosition(DX + 38, T - 86)
    local title = K.text(detail, "", DX + 86, T - 48, { font = HEADERFONT, size = 26, w = DW - 86, h = 32, color = K.C.gold, max = 60 })
    local by = K.text(detail, "", DX + 86, T - 80, { w = DW - 86, h = 24, size = 19, color = K.C.link, max = 80 })
    local kind = K.text(detail, "", DX + 86, T - 103, { w = DW - 86, h = 22, size = 18, color = K.C.dim, max = 90 })
    local labels = K.text(detail, "", DX, T - 132, { w = DW, h = 22, size = 18, color = K.C.title, max = 90 })

    local toggle = K.button(detail, tr("Ligar"), DX, T - 160, 138, 42, function() page:Toggle(page.entry) end)
    local config = K.button(detail, tr("Configurar"), DX + 146, T - 160, 138, 42, function()
        local r = Actions.configure(page.entry)
        app:toast(r.text, r.ok and "info" or "warn")
    end)
    local mine = K.button(detail, tr("Criar versão"), DX + 292, T - 160, 138, 42, function() app:new_branch(page.entry) end)
    if app.steam then
        mine:Hide()
    end

    local bx, by2, step = DX, T - 210, 42
    local function tool(i, tex, hint, fn, atlas)
        return K.icon(detail, tex, hint, bx + (i - 1) * step, by2, fn, 40, atlas)
    end
    local fav = tool(1, "star_checked.tex", tr("Favorito"), function() page:Set("fav") end, "images/global_redux.xml")
    tool(2, "tags.tex", tr("Etiquetas"), function() page:EditTags() end)
    tool(3, "clan.tex", tr("Grupos"), function() page:EditGroups() end)
    tool(4, "info.tex", tr("Anotação"), function() page:EditNote() end)
    tool(5, "folder.tex", tr("Abrir a pasta"), function() app:open_folder(page.entry) end)
    local update = tool(6, "update.tex", tr("Atualizar"), function() app:do_update({ page.entry }) end)
    local link = tool(7, "goto_url.tex", tr("Página no Workshop"), function() Actions.open_page(page.entry.name) end)
    local hide = tool(8, "delete.tex", tr("Esconder da lista"), function() page:Set("hidden") end)
    K.arrow(detail, true, tr("Subir na lista"), DX + DW - 90, by2, function() page:Move(-1) end, 42)
    K.arrow(detail, false, tr("Descer na lista"), DX + DW - 44, by2, function() page:Move(1) end, 42)
    local body = K.scroll_text(detail, DX, T - 264, DW + 4, 262, { size = 20 })

    ------------------------------------------------------------ lógica
    function page:Entries()
        return app:entries()
    end

    function page:Visible()
        local g = f.group
        return Mods.filter(self:Entries(), {
            kind = f.kind, q = f.q,
            status = f.status ~= "hidden" and f.status or nil,
            only_hidden = f.status == "hidden",
            group = g:sub(1, 2) == "g:" and g:sub(3) or nil,
            tag = g:sub(1, 2) == "t:" and g:sub(3) or nil,
        })
    end

    function page:RefreshList(keep)
        local items = self:Visible()
        self.items = items
        list:Set(items, keep)
        local picked = f.group ~= "all"
        local on = 0
        for _, e in ipairs(picked and items or self:Entries()) do
            on = on + (e.enabled and 1 or 0)
        end
        K.set(count, picked and tr("Mods: {1}, ligados: {2}", #items, on) or tr("Mods na lista: {1} de {2}, ligados: {3}", #items, #self:Entries(), on))
        if picked then profiles:Hide() else profiles:Show() end
        for b, state in pairs({ [all_on] = true, [all_off] = false }) do
            if picked then b:Show() else b:Hide() end
            K.enable(b, #Actions.changeable(items, state) > 0)
        end
        local found = false
        for _, e in ipairs(items) do
            found = found or e.name == selected
        end
        if not found then
            selected = items[1] ~= nil and items[1].name or nil
        end
        self:ShowDetail()
    end

    function page:Select(name)
        selected = name
        app.mods_selected = name
        list:Refresh()
        self:ShowDetail()
    end

    function page:ShowDetail()
        local e = Mods.by_name(self:Entries())[selected or ""]
        self.entry = e
        if e == nil then
            detail:Hide()
            return
        end
        detail:Show()
        Icons.apply(icon, e, 72)
        K.set(title, e.title)
        K.set(by, (e.author ~= "" and tr("por {1}", e.author) or tr("autor não informado")) .. "   " .. tr("versão {1}", e.version ~= "" and e.version or "?")
            .. (e.out_of_date and "  " .. tr("(nova: {1})", e.ws_version) or ""))
        local source = { workshop = "Workshop", ["local"] = tr("pasta local"), branch = tr("versão sua"), weaver = tr("este mod") }
        K.set(kind, Mods.type_label(e.style) .. "  |  " .. (source[e.source] or e.source) .. "  |  " .. e.name)
        local names = {}
        for _, id in ipairs(e.groups) do
            local g = app.store.cat.groups[id]
            names[#names + 1] = g ~= nil and g.name or id
        end
        for _, t in ipairs(e.tags) do
            names[#names + 1] = "#" .. t
        end
        K.set(labels, table.concat(names, "   "))

        local world = app:context() == "world"
        if e.kind == "server" then
            toggle:SetText(tr("Meus mundos"))
            K.enable(toggle, not world)
        else
            toggle:SetText(e.enabled and tr("Desligar") or tr("Ligar"))
            K.enable(toggle, e.source ~= "weaver")
        end
        K.enable(config, e.has_config)
        K.enable(mine, e.source ~= "weaver" and e.source ~= "branch" and not app:excluded(e.name))
        K.enable(update, e.out_of_date and not e.downloading)
        K.enable(link, e.source == "workshop")
        K.enable(hide, e.source ~= "weaver")
        hide:SetHoverText(e.hidden and tr("Voltar a mostrar") or tr("Esconder da lista"), { offset_y = 40, font = NEWFONT_OUTLINE })
        fav:SetHoverText(e.fav and tr("Tirar dos favoritos") or tr("Favorito"), { offset_y = 40, font = NEWFONT_OUTLINE })

        local parts = {}
        if e.note ~= "" then
            parts[#parts + 1] = tr("Sua anotação: {1}", e.note)
        end
        if e.kind == "server" then
            parts[#parts + 1] = world and tr("Quem hospeda o servidor decide se este mod está ligado.")
                or Actions.slot_text(e, Actions.slots())
        end
        if e.load_failed or e.known_bad then
            parts[#parts + 1] = tr("O jogo desligou este mod depois de um erro. Veja a página Diagnóstico. Ligar de novo tenta outra vez.")
        end
        local deps = Actions.dependencies(e.name)
        if #deps > 0 then
            local d = {}
            local map = Mods.by_name(self:Entries())
            for _, x in ipairs(deps) do
                d[#d + 1] = (map[x.name] ~= nil and map[x.name].title or x.name) .. (x.installed and "" or " " .. tr("(falta instalar)"))
            end
            parts[#parts + 1] = tr("Precisa de: {1}", table.concat(d, ", "))
        end
        parts[#parts + 1] = e.description ~= "" and e.description or tr("Sem descrição.")
        body:Set(table.concat(parts, "\n\n"))
    end

    function page:Refresh()
        self:RefreshList(true)
    end

    function page:SetAll(on)
        local items = Actions.changeable(self.items, on)
        local names = {}
        for i, e in ipairs(items) do
            names[i] = e.title
        end
        K.confirm(on and tr("Ligar mods: {1}", #items) or tr("Desligar mods: {1}", #items),
            U.truncate(table.concat(names, ", "), 400) .. ".\n\n" .. tr("Mods de servidor não mudam: eles são ligados por mundo."), on and tr("Ligar") or tr("Desligar"), function()
                local r = Actions.set_many(items, on)
                app:toast(r.text, r.ok and "ok" or "warn")
                screen:Changed()
            end)
    end

    -- devolve o novo estado, para a caixinha da lista se desenhar
    function page:Toggle(e)
        if e == nil then
            return false
        end
        if e.kind == "server" then
            if app:context() == "world" then
                app:toast(tr("Mods de servidor só mudam no menu principal, por quem hospeda."), "warn")
            else
                self:EditSlots(e)
            end
            return e.enabled
        end
        local on = not e.enabled
        local function go()
            local r = Actions.set_client(e, on)
            if r.missing ~= nil then
                app:missing_mods(e, r.missing)
            else
                app:toast(r.text, r.ok and "ok" or "bad")
            end
            screen:Changed()
            return r.ok
        end
        if not on then
            local users = Actions.dependents(e.name, self:Entries())
            if #users > 0 then
                local names = {}
                for _, d in ipairs(users) do
                    names[#names + 1] = d.title
                end
                K.confirm(tr("Outros mods precisam deste"), tr("Sem {1}, estes podem falhar: {2}.", e.title, table.concat(names, ", ")), tr("Desligar assim mesmo"), go)
                return e.enabled
            end
        end
        return go() and on or e.enabled
    end

    function page:EditSlots(e)
        local slots = Actions.slots()
        local items = {}
        for _, s in ipairs(slots) do
            local m = s.mods[e.name]
            items[#items + 1] = {
                label = s.label, on = type(m) == "table" and m.enabled and true or false,
                fn = function(on)
                    local r = Actions.set_slot(e, s, on)
                    if r.missing ~= nil then
                        app:missing_mods(e, r.missing)
                    else
                        app:toast(r.text, r.ok and "ok" or "bad")
                    end
                    screen:Changed()
                end,
            }
        end
        if #items == 0 then
            K.popup(tr("Nenhum mundo seu"), tr("Mods de servidor são ligados por mundo. Crie um mundo em Hospedar Jogo e volte aqui, ou ligue o mod na própria tela de criação."))
            return
        end
        K.checklist(tr("Ligar em quais mundos?"), items)
    end

    function page:Set(field)
        app.store:toggle(self.entry.name, field)
        screen:Changed()
    end

    function page:EditNote()
        local e = self.entry
        K.ask(tr("Anotação sobre {1}", U.truncate(e.title, 24)), tr("O que você quer lembrar"), e.note, function(text)
            app.store:set(e.name, "note", text)
            screen:Changed()
        end, 200)
    end

    function page:EditTags()
        local e = self.entry
        local items = {}
        for _, t in ipairs(app.store:all_tags()) do
            items[#items + 1] = { label = t.tag, on = U.contains(e.tags, t.tag), fn = function()
                app.store:toggle_in(e.name, "tags", t.tag)
                screen:Changed()
            end }
        end
        local function new()
            K.ask(tr("Nova etiqueta"), tr("Ex.: hud, base, combate"), "", function(text)
                if not U.contains(e.tags, text) then
                    app.store:toggle_in(e.name, "tags", text)
                end
                screen:Open("mods")
            end, 24)
        end
        if #items == 0 then
            return new()
        end
        K.checklist(tr("Etiquetas"), items, { tr("Nova etiqueta"), new })
    end

    function page:EditGroups()
        local e = self.entry
        local items = {}
        for _, g in ipairs(app.store:groups_sorted()) do
            items[#items + 1] = { label = g.value.name, on = U.contains(e.groups, g.id), fn = function()
                app.store:toggle_in(e.name, "groups", g.id)
                screen:Changed()
            end }
        end
        local function new()
            K.ask(tr("Novo grupo"), tr("Ex.: Jogar com amigos"), "", function(text)
                local id = app.store:group_add(text)
                if id ~= nil then
                    app.store:toggle_in(e.name, "groups", id)
                end
                screen:Open("mods")
            end, 30)
        end
        if #items == 0 then
            return new()
        end
        K.checklist(tr("Grupos"), items, { tr("Novo grupo"), new })
    end

    -- anda uma posição na lista VISTA; a ordem gravada é a da lista inteira
    function page:Move(dir)
        local target = nil
        for i, e in ipairs(self.items) do
            if e.name == self.entry.name then
                target = self.items[i + dir]
            end
        end
        if target == nil then
            return
        end
        local names = {}
        for _, e in ipairs(self:Entries()) do
            if e.name == target.name then
                names[#names + 1] = dir < 0 and self.entry.name or target.name
                names[#names + 1] = dir < 0 and target.name or self.entry.name
            elseif e.name ~= self.entry.name then
                names[#names + 1] = e.name
            end
        end
        app.store:set_order(names)
        screen:Changed()
    end

    function page:Tick()
        if app:poll_downloads() then
            screen:Changed()
        end
    end

    page.search = search
    page:RefreshList()
    return page
end
