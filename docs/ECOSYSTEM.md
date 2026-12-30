# Ecossistema: mods que se ajudam

Decisão do jogador (26/12/2026): em vez de um mod isolado para cada coisa, os mods feitos aqui formam um conjunto. Cada um funciona sozinho e fica melhor quando os outros estão ligados. O Weaver é onde eles nascem; no jogo, eles conversam pela porta descrita abaixo.

Ao criar ou melhorar um mod:

1. **Veja o que já existe** na tabela de serviços e em `ww_features_list`. Use o serviço de outro mod antes de refazer o que ele faz.
2. **Ofereça o seu.** O que o mod descobre ou calcula e pode servir a outro vira um serviço, com uma linha nesta página.
3. **Aproveite os mods do Workshop.** Eles não conhecem a porta. Leia o que eles já guardam (um widget, um arquivo em `client_save`) num mod nosso, e ofereça como serviço. Nunca edite a pasta deles; para mudar o código, crie uma versão.
4. **Nada é obrigatório.** Sem o outro mod, o seu continua funcionando.

## A porta

`workspace/templates/weaver_hub.lua`, copiado sem mudanças para `scripts/weaver_hub.lua` de cada mod. O primeiro que carregar cria a porta. A ordem dos mods não importa e o erro de um não derruba o outro.

```lua
local hub = GLOBAL.require("weaver_hub")   -- num arquivo de require: require("weaver_hub")
hub.provide("nome", api)                   -- ofereço; api é uma tabela com v = 1
hub.use("nome", function(api) end)         -- uso, agora ou quando o outro chegar
```

- Ofereça só quando já dá para usar. `missoes`, por exemplo, só chega dentro de um mundo.
- Mudou o que uma função recebe ou devolve? Suba `v` e mantenha a antiga. Função nova não precisa.
- O jogo recomeça o Lua ao entrar e sair de um mundo: nada fica guardado na porta.
- A porta liga mods **na mesma máquina**. Entre jogadores é preciso um mod de servidor com `AddModRPCHandler`, que no cliente vira mais um serviço.

## Serviços que existem

| Serviço | Quem oferece | Para quê |
| --- | --- | --- |
| `missoes` | `weaver_missoes` | a campanha do personagem, objetivos do jogador e recursos somados de várias fontes |

Quem já usa: `claude_bridge` acrescenta a `missoes` a fonte "baús da base", com o que viu em cada baú na última vez que ele foi aberto.

### `missoes`, versão 1

| Função | O que faz |
| --- | --- |
| `add(spec)` | cria um objetivo e devolve o número dele, ou `nil` se já existe. `spec`: `{ text = "…" }`, `{ recipe = "heatrock" }`, `{ item = "log", n = 40 }` ou `{ kill = "spider", n = 5 }`, mais `by` (seu mod). Entra em "Seus objetivos" |
| `done(id)`, `remove(id)` | cumpre ou tira |
| `list()` | cópia dos objetivos do jogador: `{ id, text, recipe, item, kill, n, by, done }` |
| `campaign()` | as fases do personagem em jogo: `{ id, path, route, current, optional, steps = { { id, done, optional } } }`. `path` é `sobrevivencia`, `base` ou `bosses`; `route`, nos bosses, é `estacoes`, `sombras` ou `lunar`. A primeira fase, comum a todos, não tem nenhum dos dois |
| `step(id)` | marca um passo da campanha que o seu mod sabe que foi feito |
| `source(id, nome, count)` | acrescenta uma fonte de recursos. `count(prefab)` devolve quantos há nela. Sem `count`, a fonte sai |
| `changed()` | avisa que os números da sua fonte mudaram |
| `on(evento, fn)` | `added`, `done`: `fn` recebe `{ objective }`. `step_done`, `step_undone`: `{ step }`, o id do passo |

De fora do jogo (IA, script), as missões chegam por um arquivo: veja `mods/weaver_missoes/README.md`.

## Próximos passos combinados

- **Outros jogadores:** um mod de servidor que conta o que cada um carrega e entrega como fonte de `missoes`. Só vale em mundos em que o anfitrião instalar.
- **Missões da situação:** além da campanha geral, tarefas escolhidas pelo dia, pelo estado do personagem e pela base. Combinado com o jogador para depois; não começar sem ele pedir.
- **Baús sem o Claude Bridge:** ler o que o Buscador de Baús (`workshop-3848991291`) já lembra.
- **Outros mods da tela do jogador** que duplicam função ou ocupam espaço demais: trocar um por vez, sempre trazendo os dados do antigo.
