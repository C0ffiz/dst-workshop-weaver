-- Navegar sem mouse: tudo o que se clica precisa ser alcançado pelas setas ou
-- pelo controle, em cada página e nas janelas.

local app

local function top()
    return TheFrontEnd:GetActiveScreen()
end

local function name_of(w)
    local text = w.text ~= nil and w.text.GetString ~= nil and w.text:GetString() or ""
    return text ~= "" and text or (w.hovertext ~= nil and w.hovertext:GetString()) or tostring(w)
end

-- o que o mouse alcança, sem passar pelo código de navegação do Weaver
local function clickable(w, out)
    if not w.shown or (w.IsFullyInView ~= nil and not w:IsFullyInView()) then
        return out
    end
    if w.changing ~= nil and w.Prev ~= nil then
        out[w] = true
    elseif w.onclick ~= nil or w.SetEditing ~= nil then
        out[w] = w.enabled or nil
    else
        for _, c in pairs(w.children) do
            if c ~= w.scroll_bar_container then
                clickable(c, out)
            end
        end
    end
    return out
end

-- anda para os quatro lados a partir de cada lugar alcançado
local function reach(screen)
    screen:SetDefaultFocus()
    local first = screen:GetDeepestFocus()
    local seen, queue = { [first] = true }, { first }
    while #queue > 0 do
        local from = table.remove(queue, 1)
        for _, dir in ipairs({ MOVE_UP, MOVE_DOWN, MOVE_LEFT, MOVE_RIGHT }) do
            from:SetFocus()
            TheFrontEnd:OnFocusMove(dir, true)
            local to = screen:GetDeepestFocus()
            if to ~= nil and not seen[to] then
                seen[to] = true
                queue[#queue + 1] = to
            end
        end
    end
    return seen
end

local function check(screen, where)
    local seen, lost, n = reach(screen), {}, 0
    for w in pairs(clickable(screen, {})) do
        n = n + 1
        if not seen[w] then
            lost[#lost + 1] = name_of(w)
        end
    end
    table.sort(lost)
    T.ok(n > 0, where .. ": nada clicável")
    T.ok(#lost == 0, ("%s: %d de %d fora de alcance: %s"):format(where, #lost, n, table.concat(lost, ", ")))
end

T.test("prepara o jogo", function()
    boot_game({ enabled = { ["dst-workshop-weaver"] = true, ["workshop-1111"] = true, ["workshop-3333"] = true } })
    app = require("ww_main").app
    open_menu()
    app.store:toggle_in("workshop-1111", "tags", "hud")
    app:open("mods")
end)

for _, p in ipairs(require("ww_screen").PAGES) do
    T.test("página " .. p.title, function()
        top():Open(p.id)
        ENGINE.advance(0.2)
        check(top(), p.title)
    end)
end

T.test("janelas: lista de marcar e pergunta", function()
    local s = top()
    s:Open("mods")
    s.page:Select("workshop-1111")
    s.page:EditTags()
    check(top(), "etiquetas")
    TheFrontEnd:PopScreen()
    s.page:EditNote()
    top():GetDeepestFocus():SetEditing(false)
    check(top(), "anotação")
    TheFrontEnd:PopScreen()
end)

T.test("digitar na busca não move o foco", function()
    local s = top()
    s:Open("mods")
    for w in pairs(clickable(s, {})) do
        if w.SetEditing ~= nil then
            w:SetFocus()
            w:SetEditing(true)
            TheFrontEnd:OnFocusMove(MOVE_RIGHT, true)
            T.eq(s:GetDeepestFocus(), w)
            w:SetEditing(false)
        end
    end
end)

T.test("página refeita não deixa o foco perdido", function()
    local s = top()
    s:Open("mods")
    s:Open("mods")
    TheFrontEnd:OnFocusMove(MOVE_DOWN, true)
    T.ok(s:GetDeepestFocus() ~= nil and s:GetDeepestFocus() ~= s, "sem foco")
end)
