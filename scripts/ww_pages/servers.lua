-- Página Servidores: a busca do próprio jogo e os servidores já visitados, para entrar sem voltar ao menu.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Worlds = require("ww_worlds")
local Servers = require("ww_servers")
local Reconnect = require("ww_reconnect")
local Widget = require("widgets/widget")

return function(app, root, screen)
    local page = { items = {} }
    local L, T = K.LEFT, K.TOP
    local in_world = app:context() == "world"
    local q = app.server_query or { text = "", kind = "all" } -- volta como estava
    app.server_query = q
    local selected, missing

    local function search()
        Servers.search()
        page:Refresh()
    end

    local field = K.field(root, tr("Nome do servidor"), L, T, 300, 36, {
        value = q.text, limit = 60, on_enter = function(s) q.text = s search() end,
    })
    local find = K.button(root, tr("Buscar"), L + 308, T, 110, 36, function() q.text = field:Get() search() end)
    K.spinner(root, { { text = tr("Todos"), data = "all" }, { text = tr("Com vaga e sem senha"), data = "open" }, { text = tr("Com amigos jogando"), data = "friends" } },
        q.kind, L + 428, T, 270, 36, function(v) q.kind = v page:Refresh() end)
    local back = K.button(root, tr("Já visitados"), L + 708, T, 162, 36, function() Servers.results = nil page:Refresh() end)
    local count = K.text(root, "", L + 4, T - 44, { w = 414, h = 24, size = 19, color = K.C.dim })

    local list
    list = K.list(root, {
        x = L, y = T - 72, w = 420, row_h = 58, rows = 7,
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(item) selected, missing = item, nil list:Refresh() page:ShowDetail(true) end)
            row.title = K.text(row, "", 16, -6, { w = w - 40, h = 26, size = 22, color = K.C.gold, max = 60 })
            row.info = K.text(row, "", 16, -31, { w = w - 160, h = 22, size = 18, color = K.C.dim, max = 60 })
            row.state = K.text(row, "", w - 144, -31, { w = 126, h = 22, size = 18, align = "right" })
        end,
        apply = function(row, s)
            K.set(row.title, s.name)
            K.set(row.info, page:Info(s))
            K.set(row.state, s.current and tr("Você está aqui") or s.pass and tr("com senha") or "")
            row.state:SetColour(unpack(s.current and K.C.ok or K.C.dim))
            if s == selected then row.hit:Select() else row.hit:Unselect() end
        end,
    })

    local DX, DW = L + 460, 410
    local detail = root:AddChild(Widget("detail"))
    local title = K.text(detail, "", DX, T - 44, { font = HEADERFONT, size = 26, w = DW, h = 34, color = K.C.gold, max = 60 })
    local meta = K.text(detail, "", DX, T - 80, { w = DW, h = 24, size = 19, color = K.C.link, max = 90 })
    local go = K.button(detail, tr("Entrar neste servidor"), DX, T - 116, 250, 46, function() page:Go() end)
    local forget = K.button(detail, tr("Esquecer"), DX + 260, T - 116, 150, 46, function()
        Servers.forget(selected.id)
        selected = nil
        page:Refresh()
    end)
    local body = K.scroll_text(detail, DX, T - 178, DW + 4, 310, { size = 20 })

    -- pred(s) diz qual
    function page:Select(pred)
        for _, s in ipairs(self.items) do
            if pred(s) then
                selected, missing = s, nil
                list:Refresh()
                return self:ShowDetail(true)
            end
        end
    end

    function page:Info(s)
        if s.visited then
            return tr("visto {1}", U.ago(s.at))
        end
        return tr("jogadores: {1} de {2}", s.n, s.max) .. (s.ping ~= nil and "   |   " .. s.ping .. " ms" or "")
    end

    -- por que não dá para entrar; nil = dá
    local function why(s)
        if s.current then
            return tr("Você já está neste servidor.")
        elseif not s.visited and s.max > 0 and s.n >= s.max then
            return tr("Este servidor está cheio.")
        elseif missing ~= nil and #missing > 0 then
            return tr("Ele usa mods que você não tem: {1}. Na primeira vez, entre pelo menu do jogo, que baixa esses mods.", table.concat(missing, ", "))
        end
    end

    local function what(s)
        local parts = {}
        if in_world then
            parts[1] = tr("O lugar em que você está é salvo antes de sair.")
            if Reconnect.own_world() or Reconnect.hosting() then
                parts[#parts + 1] = tr("O seu mundo fecha, também para quem estiver nele.")
            end
        end
        if s.pass then
            parts[#parts + 1] = tr("A senha é pedida antes de sair.")
        end
        return table.concat(parts, " ")
    end

    function page:ShowDetail(ask)
        local s = selected
        if s == nil then
            return detail:Hide()
        end
        detail:Show()
        K.set(title, s.name)
        K.set(meta, self:Info(s) .. (s.pass and "   |   " .. tr("com senha") or "") .. (s.mods and "   |   " .. tr("com mods") or ""))
        if s.visited then forget:Show() else forget:Hide() end
        K.enable(go, why(s) == nil)
        local text = { why(s) or what(s) }
        if s.desc ~= nil and s.desc ~= "" then
            text[#text + 1] = s.desc
        end
        body:Set(table.concat(text, "\n\n"))
        if ask and not s.visited and s.mods then
            Servers.details(s, function(names)
                if selected == s and page.alive ~= false and root.inst:IsValid() then
                    missing = names or {}
                    page:ShowDetail()
                end
            end)
        end
    end

    function page:Go()
        local s = selected
        if s == nil or why(s) ~= nil then
            return
        end
        local function join()
            screen:Close()
            Worlds.join(s)
        end
        if in_world then
            K.confirm(tr("Entrar neste servidor?"), s.name .. "\n\n" .. what(s), tr("Entrar"), join, "big")
        else
            join()
        end
    end

    function page:Refresh()
        local total
        if Servers.searching then
            self.items = {}
            K.set(count, tr("Buscando servidores…"))
            list:Empty("")
        elseif Servers.results ~= nil then
            self.items, total = Servers.pick(q.text, q.kind)
            K.set(count, total > #self.items and tr("Encontrados: {1}. Mostrando os {2} melhores.", U.fmt_num(total), #self.items) or tr("Encontrados: {1}.", total))
            list:Empty(tr("Nenhum servidor com esse nome. Só aparecem os da mesma versão do seu jogo."))
        else
            self.items = Servers.visited()
            K.set(count, tr("Já visitados"))
            list:Empty(tr("Os servidores em que você entrar aparecem aqui. Para achar um novo, escreva o nome e busque."))
        end
        K.enable(find, not Servers.searching)
        K.enable(back, Servers.results ~= nil)
        local keep = nil
        for _, s in ipairs(self.items) do
            keep = keep or selected ~= nil and s.ip == selected.ip and s.port == selected.port and s.name == selected.name and s or nil
        end
        if keep == nil then
            missing = nil
        end
        selected = keep or self.items[1]
        list:Set(self.items)
        self:ShowDetail(true)
    end

    function page:Frame()
        if Servers.poll() then
            self:Refresh()
        end
    end

    page:Refresh()
    return page
end
