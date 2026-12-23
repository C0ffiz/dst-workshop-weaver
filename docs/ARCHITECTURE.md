# Arquitetura do Workshop Weaver

O Weaver tem três camadas que se comunicam por **arquivos dentro da própria pasta do mod**.
Nenhuma delas é obrigatória para as outras funcionarem: sem o companion e sem IA, o mod
continua sendo um gerenciador de mods dentro do jogo.

```
┌──────────────────────────────┐        ┌───────────────────────────────┐        ┌─────────────────────┐
│  DENTRO DO JOGO (Lua)        │        │  COMPANION (Node, fora do jogo)│        │  IAs / ferramentas  │
│  modinfo.lua + modmain.lua   │ arquivos│  workspace/ww.mjs   (CLI)     │  MCP   │  Claude Code, Codex,│
│  scripts/ww_*.lua            │◄──────►│  daemon local (HTTP)          │◄──────►│  Cursor, Gemini...  │
│  só-cliente: menu + em mundo │ state/ │  mcp-server.mjs (dst_mod_bridge)│ stdio │  qualquer editor    │
└──────────────────────────────┘        └───────────────────────────────┘        └─────────────────────┘
              │                                        │                                      │
              └──────────── mods/<pasta de cada mod>, branches em git ───────────────────────────────┘
```

## 1. O que cada camada faz

**Dentro do jogo** — interface no estilo do DST (menu principal e painel em mundo),
lista e classifica os mods, liga e desliga (mods de cliente no geral, mods de servidor
por mundo), pede atualizações ao Steam, mede desempenho e mostra mensagens e tarefas das
IA. Tudo o que é pesado fica fora.

**Companion** — sem dependências externas (só Node). Varre e analisa mods, busca no
workshop, mantém branches em git, lê logs de crash, gera relatórios de desempenho,
processa pedidos do jogo e serve as ferramentas MCP para as IAs.

**IA** — lê uma fonte canônica curta (`ai/`), grava memória e tarefas pelos caminhos
definidos em `docs/BRIDGE-PROTOCOL.md`, e usa as ferramentas MCP quando a ferramenta
delas suporta.

## 2. Por que essas decisões

| Decisão | Motivo |
| --- | --- |
| Mod **só-cliente** (`client_only_mod = true`) | Funciona em qualquer servidor sem obrigar outras pessoas a instalar. O `modmain.lua` roda no menu e em mundo; não depende de arquivos carregados pelo motor. |
| **Arquivos** como transporte principal | `io` funciona no jogo (os scripts do próprio jogo usam) e não exige nenhum runtime. HTTP local (`TheSim:QueryServer`) é um acelerador opcional. |
| **Índices em JSON** em vez de listar pastas no jogo | Não há listagem de diretório confiável dentro do jogo. Tudo que o jogo precisa listar está em `state/shared/index.json` e `state/game/inbox.json`. |
| Codificador JSON próprio no lado Lua | O `json.encode` do jogo transforma tabela vazia em `[]`. O Weaver precisa distinguir `{}` de `[]` e quer ordem de chaves estável. |
| **Git real** para branches | Merge de três vias, histórico e conflitos já resolvidos por uma ferramenta madura. Sem git instalado, o recurso é desligado com aviso claro. |
| Branch = **pasta separada** `mods/wwb-…` | O jogo identifica um mod pelo nome da pasta. Uma branch é outro mod para o jogo; o original do workshop fica intacto e desligado quando a branch está ativa. |
| Núcleo Lua **sem motor** | `ww_util`, `ww_store`, `ww_bridge`, `ww_mods`, `ww_perf` não tocam em `TheSim`/widgets e rodam em Lua 5.1 comum, com testes fora do jogo. |
| Toda callback protegida | Erro dentro do Weaver nunca derruba o carregamento do mundo: é capturado, registrado em `state/log/game-errors.log` e mostrado na aba Registros. |

## 3. Contextos de execução do `modmain.lua`

| Contexto | Como detecta | O que faz |
| --- | --- | --- |
| Menu | `IsInFrontEnd()` | Adiciona o botão no menu principal e dentro da tela de mods; abre o Weaver. |
| Cliente em mundo | `TheWorld ~= nil` e não é servidor | Tecla/painel, medição de frames e entidades, retrato do mundo, ponte com as IA. |
| Servidor | `TheNet:IsDedicated()` | Não é um mod de servidor; só faz o teste de carga (carga mínima + autoteste). |

## 4. Estrutura de pastas

```
dst-workshop-weaver/            ← a pasta é o mod; é também a raiz do repositório
├─ modinfo.lua  modmain.lua     entrada do mod
├─ scripts/                     Lua: ww_util, ww_store, ww_bridge, ww_mods, ww_perf (puros)
│                               ww_env, ww_game, ww_ui, ww_screen (motor)
├─ workspace/                   companion: ww.mjs, mcp-server.mjs, lib/*.mjs
├─ ai/                          fonte canônica das instruções para IA + skills
├─ state/                       dados de runtime (não versionados, exceto sementes)
├─ docs/                        arquitetura, protocolo, testes, pesquisa
├─ tests/                       testes Lua e Node
├─ install-uninstall.bat        setup e limpeza do que fica fora do jogo
└─ AGENTS.md CLAUDE.md …        ponteiros curtos gerados para cada ferramenta de IA
```

## 5. Fluxos principais

**Ligar/desligar** — Mod de cliente: `KnownModIndex:Enable/Disable` + `Save` (vale ao
entrar no próximo mundo; no menu, "Aplicar" reinicia o menu como a tela original faz).
Mod de servidor: altera a tabela do mundo escolhido (`ShardSaveGameIndex`) e grava; vale
na próxima vez que o mundo iniciar.

**Atualizar do workshop** — `TheSim:StartWorkshopQuery()` consulta o Steam; compara
`TheSim:GetWorkshopVersion(mod)` com a versão instalada; `TheSim:UpdateWorkshopMod(mod)`
pede a atualização. O Steam faz o download.

**Pedido à IA dentro do jogo** — o jogador escreve o pedido → o Weaver grava
`task.create` em `state/game/outbox.jsonl` → o companion (ou uma IA com acesso à pasta)
transforma em tarefa no quadro → a IA trabalha na pasta do mod → deixa mensagem em
`state/game/inbox.json` → o painel mostra "pronto, saia e entre no mundo para aplicar".

**Desempenho** — amostra de frames (via `OnUpdate(dt)` de um widget), censo de entidades
(`Ents`), tempo por callback de tarefa (embrulho do escalonador, atribuído pelo arquivo de
origem) e, quando pedido, amostragem da pilha Lua por `debug.sethook`. O relatório é um
JSON de sessão; heurísticas classificam cada número como normal, atenção ou anormal.
Comparações A/B entre sessões mostram o custo de cada conjunto de mods.

**Crash** — em jogo, falhas de carga ficam em `ModManager.failedmods` e viram tarefa.
Fora do jogo, `ww logs analyze` lê `client_log.txt` e `server_log.txt`, atribui erros a
mods pelo caminho no traceback e gera relatório em `state/reports/`.

**Branch e merge** — `ww branch create` tira uma foto do mod em um repositório git
interno e cria `mods/wwb-…`. O companion detecta mudança no original e informa "atualização
disponível". `ww branch merge` faz o merge de três vias; se houver conflito, o Weaver não
decide sozinho: cria uma tarefa com os arquivos conflitantes para uma IA resolver.

## 6. Limitações conhecidas

- A interface não foi exercitada numa sessão real de cliente durante o desenvolvimento
  (ver `docs/TESTING.md` para o que foi e o que não foi testado).
- A lista de mods usa paginação, não rolagem.
- Medição do servidor por console remoto é experimental e só tem efeito quando o servidor
  roda na mesma máquina.
- Busca de texto no workshop dentro do jogo depende de HTTP local (companion ativo).

## 7. Ideias de integração para as próximas versões

- **Ganchos de eventos**: o jogo já grava eventos em `state/game/outbox.jsonl`
  (`world.enter`, `loadfail`, `perf.session`). Um arquivo de regras pode transformar
  eventos em tarefas automáticas ("toda vez que um mod falhar ao carregar, abra uma tarefa
  de correção").
- **Canal de execução para desenvolvimento** (`state/dev/`): com o canal ligado
  explicitamente, uma IA pode executar Lua no cliente em execução e ler o resultado.
  Desligado por padrão.
- **Retrato do mundo** para a IA: estado do mundo, mods ativos e medições em um JSON
  por sessão, para a IA propor melhorias com dados reais.
- **Receitas de melhoria**: a aba Desempenho entrega o relatório à IA junto do
  `ai/PERFORMANCE-PLAYBOOK.md`, que lista os padrões conhecidos de otimização de mods.
