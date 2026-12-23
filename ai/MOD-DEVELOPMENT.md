# Desenvolvimento de mods DST — o essencial para trabalhar aqui

Este guia cobre o que uma IA precisa para **ler, analisar e alterar** mods de
Don't Starve Together com segurança. Fonte primária: os scripts do próprio jogo
(`data/databundles/scripts.zip` da instalação — extraia para leitura, não
versione). O que está aqui foi conferido no código do jogo 768736.

## 1. Anatomia de um mod

```
<mod>/
├─ modinfo.lua        obrigatório: metadados (executado pelo jogo num ambiente próprio)
├─ modmain.lua        obrigatório: código (roda no menu E ao entrar num mundo)
├─ modworldgenmain.lua opcional: alterações de geração de mundo
├─ modservercreationmain.lua opcional: opções de tela de criação de servidor
├─ modfrontendmain.lua / modclientmain.lua  tratados pelo MOTOR (não pelos
│   scripts Lua); pouquíssimos mods os usam — não confie neles
├─ scripts/           módulos carregados com require ou modimport
├─ anim/ images/ sound/   assets (KTEX/ATLAS/ANIL — ver dstjs em RELATED-PROJECTS)
└─ README.md / modinfo icon (.tex + xml de atlas)
```

Campos do `modinfo` que governam comportamento:

| Campo | Efeito |
| --- | --- |
| `client_only_mod = true` | roda só no cliente; entra em qualquer servidor |
| `all_clients_require_mod = true` | todos precisam ter instalado (versão é verificada contra o workshop) |
| `priority` | maior carrega primeiro; `-2000` carrega por último (bom para wrappers/medição) |
| `configuration_options` | opções com `{name, label, hover, options: {{description, data}}, default}` |
| `api_version = 10` | versão atual da API (diferente → mod marcado como falho) |

## 2. Ambiente do `modmain.lua`

O mod roda num **sandbox**: os globais do jogo não existem como globais —
estão em `GLOBAL`. Padrões verificados:

```lua
local G = GLOBAL                  -- ambiente real do jogo
G.TheWorld, G.TheSim, G.KnownModIndex ...
local Widget = require("widgets/widget")  -- require funciona; package.path
                                          -- já inclui <mod>/scripts/
modimport("meu_arquivo.lua")      -- carrega um arquivo do próprio mod no
                                  -- MESMO ambiente do mod (não em _G)
MODROOT                           -- "mods/<pasta-do-mod>/" relativo a data/
```

Ganchos que o ambiente fornece (todos em `GLOBAL` via `env.`):
`AddClassPostConstruct("caminho/da/classe", fn)`, `AddPrefabPostInit`,
`AddComponentPostInit`, `AddGamePostInit`, `AddSimPostInit`, `AddPlayerPostInit`,
`AddRecipe*`, `AddLevelPreInit*`, `AddPrefabPostInitAny`, `GetModConfigData(nome)`
— lista completa em `scripts/modutil.lua` do jogo.

Para arquivos do lado do motor que precisam dos objetos do jogo de forma
testável, veja o padrão usado aqui: `scripts/ww_env.lua` / `ww_game.lua`
(assessor `game(k)` com `bind()` para injeção de falsos).

## 3. Como analisar um mod existente

1. `modinfo.lua` — quem é, tipo (client/server), prioridade, opções.
2. `modmain.lua` — os ganchos que ele instala (**pontos de alteração**).
3. `scripts/` — módulos; procure `AddComponent`, `AddPrefab`,
   `GLOBAL.` para saber o que ele toca.
4. Registre o que aprendeu: `ww_features_append` (o que o mod **faz**) e
   `ww_memory_append` (como ele **funciona por dentro**), sempre com `refs`
   tipo `modmain.lua:120`. Isso alimenta a consolidação e a lista de
   duplicatas — que é o que impede dois mods de fazerem a mesma coisa.

## 4. Regras para alterar código de mod

- **Comente cada função** que criar ou alterar substancialmente (o que faz e
  por quê), no idioma dos comentários do mod alvo.
- Mantenha o estilo do mod alvo (indentação, nomes). Código que parece não
  pertencer aliena o autor original.
- Não mude `all_clients_require_mod`/`client_only_mod` sem entender o impacto:
  mods `all_clients_require_mod` são verificados por versão contra o workshop.
- **Branch em vez de editar por cima**: para alterar um mod do workshop, crie
  uma branch (pasta `wwb-…`) — o original continua intacto e desligado. Isso é
  feito pelo companheiro (motor de branch/merge), não à mão.
- Depois de alterar um mod, **registre a mudança**:
  `ww_features_append` com `kind: "change"`/`"fix"` e refs.

## 5. Armadilhas já vividas aqui

- **`%c`, `%s`, `%w` do Lua no Windows** classificam bytes 0x80–0xFF de forma
  dependente do runtime e corrompem UTF-8 (nomes de mods em chinês/coreano).
  Use classes explícitas por byte ou iteração por code point (ver
  `ww_util.fold`). Já foi um defeito real deste projeto.
- **JSON do jogo**: `json.encode` nativo transforma tabela vazia em `[]`; por
  isso o Weaver usa codificador próprio (`ww_util.json_encode`) que distingue
  `{}` de `[]` e ordena chaves.
- **`os.time()` tem resolução de segundos** — nunca use como ordenador fino;
  no Lua o relógio do jogo é `GetTime()`/`os.clock()`.
- **`io.open` roda com cwd em `data/`** — caminhos para fora usam `../`
  (ex.: `../mods/<mod>/state/...`).
- **Um mod que erra no carregamento** vai para `ModManager.failedmods` e é
  desabilitado pelo jogo (`DisableBecauseBad`). Para testar sintaxe sem abrir o
  jogo: carregar com `loadstring`/Lua 5.1 (`tests/lua/spec_motor.lua` faz isso).

## 6. Testando alterações

- Lógica pura → teste em `tests/lua/spec_*.lua` (roda em Lua 5.1 e LuaJIT de
  verdade, via lupa).
- Módulo de motor → falsos com `bind()` (ver `tests/lua/spec_motor.lua`).
- Mod inteiro → sintaxe fora do jogo + entrada num mundo real para o teste
  funcional (passo a passo em `docs/TESTING.md`).
- Servidor dedicado (`bin64/dontstarve_dedicated_server_nullrenderer_x64.exe`)
  carrega modinfo de todos os mods — útil para pegar erro de modinfo, mas não
  roda mod só-cliente.
