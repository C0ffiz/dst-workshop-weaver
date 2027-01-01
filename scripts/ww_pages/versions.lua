-- Página Versões suas: cópias editáveis de mods, separadas do original que o
-- Workshop atualiza, e a união das mudanças quando sai versão nova.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Mods = require("ww_mods")
local Actions = require("ww_actions")
local Companion = require("ww_companion")
local Widget = require("widgets/widget")

local STATE = {
    clean = { tr("Em dia com o original"), "ok" },
    ready = { tr("Atualização pronta para unir"), "warn" },
    conflict = { tr("A união precisa de decisão"), "bad" },
    merging = { tr("Unindo…"), "info" },
    missing = { tr("O original não está instalado"), "off" },
}

return function(app, root, screen)
    local page = {}
    local L, T = K.LEFT, K.TOP
    local selected = app.page_arg
    app.page_arg = nil

    K.text(root, tr("Uma versão sua é uma cópia do mod que você ou uma IA pode editar. O original continua intacto e recebe as atualizações do Workshop; quando sai uma nova, você decide se une as duas."),
        L, T, { w = K.W, h = 50, size = 20, wrap = true, valign = "top", color = K.C.dim })

    local list
    list = K.list(root, {
        x = L, y = T - 60, w = 400, row_h = 60, rows = 6,
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(item) selected = item.id list:Refresh() page:ShowDetail() end)
            row.title = K.text(row, "", 16, -7, { w = w - 40, h = 26, size = 22, color = K.C.gold, max = 60 })
            row.state = K.text(row, "", 16, -32, { w = w - 40, h = 22, size = 18, max = 60 })
        end,
        apply = function(row, b)
            K.set(row.title, (b.title or b.upstream) .. ": " .. (b.branch or ""))
            local s = STATE[b.state] or STATE.clean
            K.set(row.state, s[1] .. (b.enabled and "  |  " .. tr("em uso") or ""))
            row.state:SetColour(unpack(K.C[s[2]]))
            if b.id == selected then row.hit:Select() else row.hit:Unselect() end
        end,
    })
    local create = K.button(root, tr("Criar versão de um mod"), L, T - 432, 240, 40, function() page:PickMod() end)
    local import = K.button(root, tr("Importar pasta ou zip"), L + 250, T - 432, 200, 40, function() page:Import() end)
    local get = Companion.button(root, L + 35, T - 220)
    local helper = K.text(root, "", L, T - 482, { w = 430, h = 44, size = 18, wrap = true, valign = "top", color = K.C.warn })

    local DX, DW = L + 470, 400
    local detail = root:AddChild(Widget("detail"))
    local title = K.text(detail, "", DX, T - 60, { font = HEADERFONT, size = 26, w = DW, h = 34, color = K.C.gold, max = 60 })
    local info = K.text(detail, "", DX, T - 96, { w = DW, h = 24, size = 19, color = K.C.link, max = 90 })
    local use = K.button(detail, tr("Usar esta"), DX, T - 130, 190, 42, function() page:Use() end)
    local merge = K.button(detail, tr("Unir atualização"), DX + 200, T - 130, 190, 42, function() page:Merge(false) end)
    local ask = K.button(detail, tr("Pedir a uma IA"), DX, T - 178, 190, 42, function() page:Ask() end)
    local drop = K.button(detail, tr("Apagar versão"), DX + 200, T - 178, 190, 42, function() page:Drop() end)
    local changes = K.button(detail, tr("Ver mudanças"), DX, T - 226, 190, 42, function() require("ww_changes")(app, screen, page.item) end)
    local body = K.scroll_text(detail, DX, T - 282, DW + 4, 232, { size = 20 })

    function page:Items()
        local index = app.store:read_index() or {}
        local entries = Mods.by_name(app:entries())
        local out = {}
        for _, b in ipairs(type(index.branches) == "table" and index.branches or {}) do
            local e, up = entries[b.folder], entries[b.upstream]
            b.id = b.folder
            b.title = b.title or (up ~= nil and up.title) or b.upstream
            b.installed = e ~= nil
            b.enabled = e ~= nil and e.enabled
            out[#out + 1] = b
        end
        return out
    end

    function page:ShowDetail()
        local b = nil
        for _, x in ipairs(self.items) do
            if x.id == selected then
                b = x
            end
        end
        self.item = b
        if b == nil then
            detail:Hide()
            return
        end
        detail:Show()
        K.set(title, b.title .. ": " .. b.branch)
        K.set(info, tr("base {1}", b.base_version or "?") .. (b.new_version ~= nil and b.new_version ~= b.base_version and "   |   " .. tr("original agora na {1}", b.new_version) or ""))
        use:SetText(b.enabled and tr("Voltar ao original") or tr("Usar esta"))
        K.enable(use, b.installed)
        K.enable(merge, b.state == "ready" and app.companion)
        K.enable(ask, b.state == "ready" or b.state == "conflict" or b.state == "clean")
        K.enable(drop, app.companion)
        K.enable(changes, app.companion and b.state ~= "missing")
        local parts = { (STATE[b.state] or STATE.clean)[1] .. "." }
        if b.state == "ready" then
            parts[#parts + 1] = tr("Arquivos que a atualização muda: {1}. Arquivos que você mudou: {2}.", b.upstream_changed or "?", b.mine_changed or "?")
        elseif b.state == "conflict" then
            parts[#parts + 1] = tr("Você e o autor mudaram os mesmos trechos. Uma IA pode resolver com o contexto do que você queria.")
        end
        if type(b.conflicts) == "table" and #b.conflicts > 0 then
            parts[#parts + 1] = tr("Arquivos em disputa:") .. "\n" .. table.concat(b.conflicts, "\n")
        end
        if type(b.files) == "table" and #b.files > 0 then
            parts[#parts + 1] = tr("Arquivos que você mudou:") .. "\n" .. table.concat(b.files, "\n")
        end
        parts[#parts + 1] = tr("Pasta para editar: {1}", "mods/" .. b.folder)
        body:Set(table.concat(parts, "\n\n"))
    end

    function page:Refresh()
        app:check_companion()
        self.items = self:Items()
        if selected == nil and self.items[1] ~= nil then
            selected = self.items[1].id
        end
        list:Set(self.items, true)
        local state = get:For(app)
        list:Empty(state == "none" and Companion.why(state) or tr("Você ainda não tem versões suas. Escolha um mod e crie uma para editar sem perder o original."))
        self:ShowDetail()
        K.set(helper, state == "off" and Companion.why(state) or "")
    end

    function page:PickMod()
        if Companion.missing(app) then
            return
        end
        local items = {}
        for _, e in ipairs(app:entries()) do
            if e.source ~= "weaver" and e.source ~= "branch" and not app:excluded(e.name) then
                items[#items + 1] = { label = e.title, on = false, entry = e }
            end
        end
        local d
        for _, it in ipairs(items) do
            it.fn = function() d:Close() app:new_branch(it.entry) end
        end
        d = K.checklist(tr("Criar versão de qual mod?"), items)
    end

    function page:Import()
        if Companion.missing(app) then
            return
        end
        K.ask(tr("Importar mod de fora do Workshop"), tr("Caminho da pasta ou do .zip"), "", function(path)
            app.bridge:emit("import", { path = path })
            app:toast(tr("Importação pedida. O resultado aparece nas mensagens."), "info")
        end, 250)
    end

    -- liga a versão e desliga o original (ou o contrário)
    function page:Use()
        local b = self.item
        local map = Mods.by_name(app:entries())
        local mine, orig = map[b.folder], map[b.upstream]
        if mine == nil then
            return
        end
        if mine.kind == "server" then
            app:toast(tr("Mod de servidor: escolha a versão na página Mods, em Meus mundos."), "warn")
            return
        end
        local on = not b.enabled
        if on and orig ~= nil and orig.enabled then
            Actions.set_client(orig, false)
        end
        local r = Actions.set_client(mine, on)
        if not on and orig ~= nil then
            r = Actions.set_client(orig, true)
        end
        app:toast(r.text, r.ok and "ok" or "bad")
        screen:Changed()
    end

    function page:Merge()
        local b = self.item
        K.confirm(tr("Unir a atualização"), tr("As mudanças do autor entram na sua versão. Se os dois mexeram no mesmo trecho, nada é alterado e você recebe a lista dos arquivos. Antes de unir, um ponto de retorno é guardado."),
            tr("Unir"), function()
                app.bridge:emit("branch.merge", { folder = b.folder })
                app:toast(tr("União pedida."), "info")
            end)
    end

    function page:Ask()
        local b = self.item
        local title2 = b.state == "clean" and tr("Editar {1} ({2})", b.title, b.branch) or tr("Unir a atualização em {1} ({2})", b.title, b.branch)
        K.ask(tr("O que a IA deve fazer?"), tr("Descreva a mudança"), b.state ~= "clean" and tr("Unir a atualização mantendo o que eu mudei") or "", function(text)
            app:task(title2, text .. "\n" .. tr("Pasta: {1}", "mods/" .. b.folder), "merge", b.upstream)
        end, 250)
    end

    function page:Drop()
        local b = self.item
        K.confirm(tr("Apagar esta versão?"), tr("A pasta {1} vai para {2}, de onde dá para recuperar. O mod original não é tocado.", "mods/" .. b.folder, "state/trash"), tr("Apagar"), function()
            local map = Mods.by_name(app:entries())
            if map[b.folder] ~= nil and map[b.folder].enabled and map[b.folder].kind == "client" then
                Actions.set_client(map[b.folder], false)
            end
            app.bridge:emit("branch.delete", { folder = b.folder })
            selected = nil
            app:toast(tr("Pedido enviado."), "info")
        end)
    end

    function page:Tick()
        self.n = (self.n or 0) + 1
        if self.n % 3 == 0 then
            self:Refresh()
        end
    end

    page:Refresh()
    return page
end
