-- Página Meus mundos: troca para outro mundo deste PC sem passar pelas telas do menu.

local tr = require("ww_lang").tr
local U = require("ww_util")
local G = require("ww_g")
local K = require("ww_ui")
local Worlds = require("ww_worlds")
local Reconnect = require("ww_reconnect")
local Widget = require("widgets/widget")

-- num mundo dele, há mais alguém jogando?
local function guests()
    if G.call("TheNet", "GetIsHosting") ~= true and not Reconnect.own_world() then
        return false
    end
    local n = 0
    for _, c in ipairs(G.call("TheNet", "GetClientTable") or {}) do
        n = n + (c.performance == nil and 1 or 0)
    end
    return n > 1
end

return function(app, root, screen)
    local page = {}
    local L, T = K.LEFT, K.TOP
    local in_world = app:context() == "world"
    local selected

    local list
    list = K.list(root, {
        x = L, y = T, w = 420, row_h = 64, rows = 8,
        empty = tr("Você ainda não tem mundos salvos. Crie um em Hospedar Jogo, no menu."),
        ctor = function(row, w, h)
            K.row_hit(row, w, h, function(item) selected = item.slot list:Refresh() page:ShowDetail() end)
            row.title = K.text(row, "", 16, -8, { w = w - 40, h = 26, size = 22, color = K.C.gold, max = 60 })
            row.info = K.text(row, "", 16, -34, { w = w - 160, h = 22, size = 18, color = K.C.dim, max = 60 })
            row.state = K.text(row, "", w - 144, -34, { w = 126, h = 22, size = 18, align = "right" })
        end,
        apply = function(row, w)
            K.set(row.title, w.name)
            K.set(row.info, w.day or "")
            K.set(row.state, w.current and tr("Você está aqui") or w.played ~= nil and U.ago(w.played) or "")
            row.state:SetColour(unpack(w.current and K.C.ok or K.C.dim))
            if w.slot == selected then row.hit:Select() else row.hit:Unselect() end
        end,
    })

    local DX, DW = L + 460, 410
    local detail = root:AddChild(Widget("detail"))
    local title = K.text(detail, "", DX, T, { font = HEADERFONT, size = 26, w = DW, h = 34, color = K.C.gold, max = 60 })
    local meta = K.text(detail, "", DX, T - 36, { w = DW, h = 24, size = 19, color = K.C.link, max = 90 })
    local meta2 = K.text(detail, "", DX, T - 60, { w = DW, h = 22, size = 18, color = K.C.dim, max = 90 })
    local go = K.button(detail, in_world and tr("Ir para este mundo") or tr("Abrir este mundo"), DX, T - 96, 250, 46, function() page:Go() end)
    local body = K.scroll_text(detail, DX, T - 160, DW + 4, 330, { size = 20 })

    -- por que não dá para ir; nil = dá
    local function why(w)
        if w.current then
            return tr("Este é o mundo em que você está.")
        elseif w.blocked ~= nil then
            return w.blocked
        elseif #w.missing > 0 then
            return tr("Este mundo usa mods que não estão instalados: {1}. Instale, ou abra o mundo pelo menu do jogo.", table.concat(w.missing, ", "))
        end
    end

    local function what(w)
        local parts = {}
        if in_world then
            parts[1] = tr("O lugar em que você está é salvo antes de sair.")
            if guests() then
                parts[#parts + 1] = tr("Quem está jogando com você agora é desconectado.")
            end
        end
        return table.concat(parts, " ")
    end

    function page:Select(slot)
        selected = slot
        list:Refresh()
        self:ShowDetail()
    end

    function page:Item()
        for _, w in ipairs(self.items) do
            if w.slot == selected then
                return w
            end
        end
    end

    function page:ShowDetail()
        local w = self:Item()
        if w == nil then
            return detail:Hide()
        end
        detail:Show()
        K.set(title, w.name)
        K.set(meta, (w.day or "") .. "   |   " .. (w.caves and tr("Com cavernas") or tr("Sem cavernas")))
        K.set(meta2, tr("mods: {1}", w.mods) .. "   |   " .. (w.online and "online" or "offline") .. (w.password and "   |   " .. tr("com senha") or ""))
        K.enable(go, why(w) == nil)
        body:Set(why(w) or what(w))
    end

    function page:Go()
        local w = self:Item()
        if w == nil or why(w) ~= nil then
            return
        elseif not in_world then
            screen:Close()
            return Worlds.open(w.slot)
        end
        -- o nome vai no texto: no título um nome longo é cortado, e dois mundos podem ter o mesmo, por isso o dia
        K.confirm(tr("Ir para este mundo?"), w.name .. (w.day ~= nil and w.day ~= "" and "\n" .. w.day or "") .. "\n\n" .. what(w), tr("Ir"), function()
            screen:Close()
            Worlds.open(w.slot)
        end, "big")
    end

    function page:Refresh()
        self.items = Worlds.list()
        if self:Item() == nil then
            -- o primeiro para onde dá para ir
            local first = self.items[1]
            for i = #self.items, 1, -1 do
                first = not self.items[i].current and self.items[i] or first
            end
            selected = first ~= nil and first.slot or nil
        end
        list:Set(self.items, true)
        self:ShowDetail()
    end

    page:Refresh()
    return page
end
