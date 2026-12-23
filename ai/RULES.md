# Regras de convivência entre agentes (e com o jogo)

Estas regras existem porque **várias IAs trabalham na mesma pasta** com
informações diferentes e limites de contexto diferentes. Elas garantem que
nenhuma perca o que as outras descobriram — sem que ninguém precise ler tudo.

A base técnica é o contrato de `state/`: `docs/BRIDGE-PROTOCOL.md`. Este
documento é o resumo operacional; o protocolo é a fonte dos formatos.

## 1. Identidade

- Escolha um id estável (ex.: `claude-code`, `codex`, `cursor`, `gemini-cli`) e
  use-o em **toda** chamada (`agent`). Não troque de id no meio de um trabalho.
- Sua área privada é `state/agents/<seu-id>/` (`agent.json`, `memory.jsonl`,
  `journal.jsonl`). Escreva lá apenas pelas ferramentas (`ww_board_*`,
  `ww_memory_append`, `ww_features_*` do MCP ou comandos equivalentes do CLI).
- **Nenhuma IA escreve na área de outra.**

## 2. Memória: acrescentar, nunca apagar

`state/mods/<mod>/memory.jsonl` e `features.jsonl` são **só-crescentes**:

- Descobriu algo que sobrevive à sessão (como um mod funciona, onde um valor
  vive, uma decisão tomada)? → `ww_memory_append` com `refs` citando
  `arquivo.lua:linha` quando existir.
- Sua própria entrada ficou errada? → nova entrada com `supersedes: "<id>"`.
  A original continua no histórico.
- Quer acrescentar ou corrigir algo na entrada **de outra IA**? → nova entrada
  com `addendum_for: "<id>"` — e avise com `ww_addenda_send` para o agente
  dono, citando o arquivo e o id. A entrada original permanece intacta e a
  visão marca o adendo com o seu nome.
- Não registre coisas que o repositório já registra (código, git log) ou que só
  valem para a sessão atual. Memória é cara; registre o durável.

## 3. Quadro de tarefas

`state/shared/board.json` é o único lugar onde "o que foi planejado, está em
andamento e foi concluído" vive. Uma linha por tarefa em
`state/shared/BOARD.md` (gerado).

- Ao **assumir**: `status: in_progress`, `owner: "<seu-id>"`.
- Ao **progredir**: `summary` curto no `ww_board_update` (o que foi feito,
  onde). Detalhe longo e discussão em `ww_board_note`.
- Ao **terminar**: `done` **só depois de verificar** (testes passando ou
  funcionalidade conferida). Se descobrir que não vai fazer: `cancelled` com
  resumo explicando por quê.
- Tarefas criadas pelo jogador dentro do jogo chegam com `source: "in-game"` e
  `created_by: "player"` — trate com prioridade.
- Antes de criar tarefa nova, procure no quadro: pode já existir.

## 4. Linha do tempo e adendos

- `state/shared/events.jsonl` é uma cadeia com hash por entrada: cada evento
  referencia o anterior, então **qualquer edição ou remoção quebra a cadeia** —
  `ww verify` detecta. Nunca edite esse arquivo à mão.
- `state/shared/addenda.jsonl` é o canal de aviso entre agentes ("eu mudei X,
  porque Y, detalhes em Z"). O destinatário lista pendências com
  `ww_addenda_list` e confirma com `ack`.

## 5. Arquivos

- Gravação é **atômica** (escreve em `.tmp` e renomeia) e em **UTF-8 sem BOM,
  LF**, uma linha JSON por registro nos `.jsonl`.
- `state/catalog.json` tem `rev`: releia antes de sobrescrever (o jogo também
  grava nele).
- `state/repos/`, `state/game/outbox.cursor` e `state/game/inbox.json` são do
  companheiro: não mexa à mão.
- Dentro do jogo, o Weaver grava a caixa de saída em
  `state/game/outbox.jsonl`; leia à vontade (`ww_outbox_read`), mas deixe o
  cursor para o companheiro.

## 6. Código

- Lua 5.1 / LuaJIT (o motor do jogo). Sem `goto`, sem inteiros de 64 bits, sem
  bibliotecas externas dentro do jogo.
- **Comente** o que você escreve — cada função nova leva um comentário dizendo
  o que faz e por quê (pt-BR, no padrão dos arquivos existentes).
- Núcleo puro (`scripts/ww_util.lua`, `ww_store.lua`, `ww_bridge.lua`,
  `ww_mods.lua`, `ww_perf.lua`) não toca em objetos do motor e **precisa de
  testes** (`tests/lua/spec_*.lua`) para qualquer lógica nova.
- Módulos de motor (`ww_env.lua`, `ww_game.lua`) recebem os objetos do jogo por
  `bind()` — assim seguem testáveis com falsos.
- Nomes com caracteres fora de ASCII em caminhos: use `ww_util.safe_key` /
  `store.mjs safeKey` (o `%c`/`%w` do Lua no Windows corrompe UTF-8 — já tivemos
  esse defeito, ver `docs/RESEARCH-NOTES.md`).
- JSON: no lado Lua use `ww_util.json_encode` (distingue `{}` de `[]`); no
  companheiro, `JSON.stringify` direto.

## 7. Verificação

- `py tests/lua/run.py` — núcleo e motor (70 testes, Lua 5.1 + LuaJIT).
- `node tests/node/smoke.mjs` — ciclo completo do companheiro (32 verificações).
- `node tests/node/mcp-smoke.mjs` — servidor MCP (17 verificações).
- `node workspace/ww.mjs verify` — cadeia de eventos íntegra.
- Logs do jogo (quando houver): `client_log.txt` e `server_log.txt` na pasta
  `Documents/Klei/DoNotStarveTogether`.

## 8. O que NÃO fazer

- Não apague nem reescreva `.jsonl` de memória/eventos/adendos.
- Não escreva em `state/agents/<outro-agente>/`.
- Não desabilite mods do usuário sem pedido explícito.
- Não marque tarefa como `done` sem verificação.
- Não invente números de desempenho: só relate o que está em
  `state/perf/sessions/*.json`. O Weaver não mede custo de GPU/textura — diga
  isso quando o pedido depender disso.
- Não copie código de mods de terceiros sem licença compatível (ver
  `docs/RELATED-PROJECTS.md`).
