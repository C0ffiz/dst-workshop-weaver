-- ww_profiles: a janela Perfis. Um perfil é a lista dos mods de cliente ligados;
-- escolher um mostra o que muda antes de mudar. O conjunto que estava em uso
-- fica guardado sozinho, então toda troca tem volta.

local tr = require("ww_lang").tr
local U = require("ww_util")
local K = require("ww_ui")
local Actions = require("ww_actions")

local W = 640

local function titles(list)
    local out = {}
    for i, e in ipairs(list) do
        out[i] = e.title
    end
    return U.truncate(table.concat(out, ", "), 260)
end

local function summary(diff)
    local parts = {}
    if #diff.on > 0 then
        parts[#parts + 1] = tr("liga {1}", #diff.on)
    end
    if #diff.off > 0 then
        parts[#parts + 1] = tr("desliga {1}", #diff.off)
    end
    if #diff.missing > 0 then
        parts[#parts + 1] = tr("não instalados: {1}", #diff.missing)
    end
    return parts
end

return function(app, screen)
    local store = app.store
    local list, dialog

    local function refresh()
        local items = store:profiles_sorted()
        for _, p in ipairs(items) do
            p.diff = Actions.profile_diff(p.value, app:entries())
        end
        list:Set(items, true)
    end

    local function save(name, id)
        local new_id, err = store:profile_save(name, Actions.current_set(app:entries()), id)
        app:toast(new_id ~= nil and tr("Perfil guardado: {1}", name) or tostring(err), new_id ~= nil and "ok" or "bad")
        refresh()
    end

    local function ask_name()
        K.ask(tr("Guardar o conjunto atual"), tr("Ex.: Completo, Leve, Só o essencial"), "", function(name)
            local old = store:profile_named(name)
            if old == nil then
                return save(name)
            end
            K.confirm(tr("Já existe um perfil com este nome"), tr("Trocar o conteúdo de {1} pelos mods ligados agora?", name), tr("Trocar"), function() save(name, old) end)
        end, 28)
    end

    local function use(p)
        if #p.diff.on + #p.diff.off == 0 then
            app:toast(#p.diff.missing > 0 and tr("Os mods que faltam não estão instalados.") or tr("Este conjunto já está em uso."), "info")
            return
        end
        local parts = {}
        if #p.diff.on > 0 then
            parts[#parts + 1] = tr("Liga: {1}.", titles(p.diff.on))
        end
        if #p.diff.off > 0 then
            parts[#parts + 1] = tr("Desliga: {1}.", titles(p.diff.off))
        end
        if #p.diff.missing > 0 then
            parts[#parts + 1] = tr("Não instalados: {1}.", U.truncate(table.concat(p.diff.missing, ", "), 120))
        end
        K.popup(tr("Usar {1}?", p.value.name), table.concat(parts, "\n"), {
            { tr("Usar"), function()
                local r = Actions.use_profile(store, p.id, app:entries())
                dialog:Close()
                app:toast(r.text, r.ok and "ok" or "warn")
                screen:Changed()
            end }, { tr("Cancelar") },
        }, "big")
    end

    dialog = K.dialog(W, 400, tr("Perfis"), function(body)
        K.text(body, tr("Um perfil guarda quais mods de cliente estão ligados. Os de servidor não entram: eles são ligados por mundo."),
            -W / 2 + 30, 150, { w = W - 60, h = 46, size = 19, wrap = true, valign = "top", color = K.C.dim })
        list = K.list(body, {
            x = -W / 2 + 30, y = 100, w = W - 70, row_h = 54, rows = 5,
            empty = tr("Nenhum perfil ainda. Guarde o conjunto atual e, quando quiser um jogo mais leve, desligue o que pesa e guarde outro."),
            ctor = function(row, w, h)
                K.row_hit(row, w, h, use)
                row.name = K.text(row, "", 16, -6, { w = w - 130, h = 26, size = 22, color = K.C.gold, max = 50 })
                row.info = K.text(row, "", 16, -29, { w = w - 130, h = 20, size = 17, max = 80 })
                row.save = K.icon(row, "save.tex", tr("Guardar os mods ligados agora neste perfil"), w - 96, -h / 2 + 18, function()
                    local p = row.item
                    K.confirm(tr("Trocar o conteúdo?"), tr("{1} passa a ter os mods ligados agora.", p.value.name), tr("Trocar"), function() save(p.value.name, p.id) end)
                end, 36)
                row.drop = K.icon(row, "delete.tex", tr("Apagar perfil"), w - 52, -h / 2 + 18, function()
                    local p = row.item
                    K.confirm(tr("Apagar {1}?", p.value.name), tr("Só o perfil some. Nenhum mod muda."), tr("Apagar"), function()
                        store:profile_delete(p.id)
                        refresh()
                    end)
                end, 36)
            end,
            apply = function(row, p)
                K.set(row.name, p.value.name)
                local parts = summary(p.diff)
                local n = #p.value.mods
                table.insert(parts, 1, tr("mods: {1}", n))
                local in_use = #parts == 1
                if in_use then
                    parts[2] = tr("em uso")
                end
                if p.value.by ~= nil and p.value.by ~= "player" then
                    parts[#parts + 1] = tr("sugerido por {1}", p.value.by)
                end
                K.set(row.info, table.concat(parts, "  |  "))
                row.info:SetColour(unpack(in_use and K.C.ok or K.C.dim))
                -- o conjunto anterior é guardado sozinho; não faz sentido trocá-lo à mão
                if p.id == store.PREVIOUS then row.save:Hide() else row.save:Show() end
            end,
        })
        body.focus_forward = nil
        refresh()
    end, { { tr("Guardar o conjunto atual"), function() ask_name() return false end }, { tr("Fechar") } })
    dialog.Refresh = refresh
    return dialog
end
