-- Workshop Weaver — mod gerenciador de mods com ponte para IAs.
-- Só-cliente: roda no menu e no seu jogo; não exige nada de quem hospeda nem
-- dos outros jogadores. Documentação: docs/ARCHITECTURE.md ·
-- Protocolo de arquivos: docs/BRIDGE-PROTOCOL.md

name = "Workshop Weaver"
description = [[Gerenciador de mods dentro do jogo, com ponte opcional para assistentes de IA.

- Liga e desliga mods de cliente e de servidor (por mundo), com etiquetas, grupos e ordenação próprias.
- Mostra quando há atualização no Workshop e pede a atualização ao Steam.
- Mede desempenho: fps, engasgos, entidades, memória e custo de cada mod, com avaliação normal/atenção/anormal.
- Mostra as mensagens das IAs e envia pedidos escritos por você (opcional).

O mod funciona sozinho; o companheiro externo (pasta workspace/) e as IAs são opcionais.]]
author = "C0FFiz"
version = "0.1.0"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
shipwrecked_compatible = false
client_only_mod = true
all_clients_require_mod = false
server_only_mod = false
-- Carrega por último: assim os ganchos de medição envolvem o que os outros
-- mods instalaram, e a atribuição de custo por mod fica correta.
priority = -2000
server_filter_tags = {}

local function keyopt(k)
    return { description = k, data = "KEY_" .. k }
end

configuration_options =
{
    {
        name = "KEY_PANEL",
        label = "Tecla do painel",
        hover = "Abre e fecha o painel do Weaver dentro do mundo.",
        options = {
            keyopt("F8"), keyopt("F11"), keyopt("PAGEUP"), keyopt("PAGEDOWN"),
            keyopt("DELETE"), keyopt("KP_0"), keyopt("KP_5"), keyopt("BACKSLASH"),
        },
        default = "KEY_F8",
    },
    {
        name = "MENU_BUTTON",
        label = "Botão no menu principal",
        hover = "Adiciona o Workshop Weaver ao menu do jogo.",
        options = { { description = "Sim", data = true }, { description = "Não", data = false } },
        default = true,
    },
    {
        name = "POLL_INTERVAL",
        label = "Verificar respostas das IAs a cada",
        hover = "Com que frequência o painel procura mensagens novas na caixa de entrada.",
        options = {
            { description = "2 s", data = 2 }, { description = "3 s", data = 3 },
            { description = "5 s", data = 5 }, { description = "10 s", data = 10 },
        },
        default = 3,
    },
    {
        name = "CENSUS_INTERVAL",
        label = "Censo de entidades durante medição a cada",
        hover = "Contagem de entidades e luzes enquanto uma sessão de desempenho está sendo gravada.",
        options = {
            { description = "5 s", data = 5 }, { description = "10 s", data = 10 }, { description = "15 s", data = 15 },
        },
        default = 5,
    },
    {
        name = "DEEP_PROFILE",
        label = "Amostragem de Lua nas medições",
        hover = "Mede quanto do tempo de Lua é gasto por cada mod. Custa um pouco durante a medição.",
        options = { { description = "Ligado", data = true }, { description = "Desligado", data = false } },
        default = false,
    },
}
