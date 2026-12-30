-- ww_nav: andar pela tela com as setas ou o controle.
--
-- O jogo pede que cada botão diga quem está à esquerda, à direita, acima e
-- abaixo. Aqui isso sai da posição na tela: quando ninguém dentro da tela sabe
-- para onde ir, o foco vai ao clicável mais próximo naquela direção. Assim uma
-- página nova já nasce navegável. tests/game/spec_foco.lua confere todas.

local Nav = {}

local function size_of(w)
    if w.size_x ~= nil then
        return w.size_x, w.size_y -- ImageButton com ForceImageSize
    elseif w.width ~= nil then
        return w.width, w.height -- Spinner
    elseif w.GetRegionSize ~= nil then
        return w:GetRegionSize() -- TextEdit
    elseif w.image ~= nil then
        return w.image:GetSize()
    end
    return 40, 40
end

local function rect(w)
    local p, s = w:GetWorldPosition(), w:GetScale()
    local sx, sy = size_of(w)
    return p.x, p.y, (sx or 40) * s.x / 2, (sy or 40) * s.y / 2
end

local function is_target(w)
    return w.onclick ~= nil -- botão
        or w.SetEditing ~= nil -- campo de texto
        or (w.changing ~= nil and w.Prev ~= nil) -- seletor com setas
        or (w.context_root ~= nil and w:CanScroll()) -- texto com rolagem
end

-- clicáveis visíveis dentro de w
function Nav.targets(w, out)
    out = out or {}
    if not w.shown or not w.enabled or (w.IsFullyInView ~= nil and not w:IsFullyInView()) then
        return out
    end
    if is_target(w) then
        out[#out + 1] = w
    elseif w.context_root == nil then
        for _, c in pairs(w.children) do
            if c ~= w.scroll_bar_container then
                Nav.targets(c, out)
            end
        end
    end
    return out
end

-- o mais próximo de `from` na direção; sair do alinhamento custa mais que andar
function Nav.find(root, from, dir)
    local x, y, hw, hh = rect(from)
    local side = dir == MOVE_LEFT or dir == MOVE_RIGHT
    local sign = (dir == MOVE_RIGHT or dir == MOVE_UP) and 1 or -1
    local best, cost
    for _, w in ipairs(Nav.targets(root)) do
        if w ~= from then
            local wx, wy, whw, whh = rect(w)
            local dx, dy = wx - x, wy - y
            local along, across = side and dx or dy, side and dy or dx
            if along * sign > 1 then
                local gap = math.abs(along) - (side and hw + whw or hh + whh)
                local off = math.abs(across) - (side and hh + whh or hw + whw)
                local c = math.max(0, gap) + 3 * math.max(0, off) + 0.2 * math.abs(across) + 0.01 * math.abs(along)
                if cost == nil or c < cost then
                    best, cost = w, c
                end
            end
        end
    end
    return best
end

-- liga a navegação numa tela já criada
function Nav.attach(screen)
    local inner = screen.OnFocusMove
    function screen:OnFocusMove(dir, down)
        if inner(self, dir, down) then
            return true
        elseif not down then
            return false
        end
        local from = self:GetDeepestFocus()
        if from == nil or from == self then
            return self:SetDefaultFocus() or false -- a página foi refeita e levou o foco
        end
        local to = Nav.find(self, from, dir)
        if to == nil then
            return false
        end
        to:SetFocus()
        return true
    end
end

return Nav
