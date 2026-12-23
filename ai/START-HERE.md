# START-HERE — leia isto primeiro

Você é uma IA trabalhando no projeto **Workshop Weaver** (ou em mods gerenciados
por ele). Este diretório (`ai/`) é a **fonte canônica** das instruções: todos os
arquivos de ponta (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, …) só apontam para cá.
Nada aqui repete informação de outro lugar.

## Ordem de leitura

1. **`ai/RULES.md`** — regras de convivência (obrigatório, ~2 min). Especialmente
   a etiqueta de memória entre agentes e o quadro de tarefas.
2. Conforme a tarefa:
   - vai **escrever/alterar código Lua de mod** → `ai/MOD-DEVELOPMENT.md`
   - vai **investigar desempenho** → `ai/PERFORMANCE-PLAYBOOK.md`
   - vai **configurar uma ferramenta** → `docs/AI-SETUP.md`
3. Contexto do projeto: `docs/ARCHITECTURE.md` (visão) e
   `docs/BRIDGE-PROTOCOL.md` (formato exato de cada arquivo de `state/`).

## O essencial em 30 segundos

- **Identifique-se**: passe sempre `agent: "<seu-id>"` nas ferramentas MCP e
  comandos CLI. Sua memória fica em `state/agents/<seu-id>/` — só você escreve lá.
- **Nunca apague o registro de outro agente**. Para corrigir algo seu, use
  `supersedes`. Para acrescentar algo à entrada de outro, use `addendum_for`
  e avise com um adendo citando arquivo e entrada.
- **Tarefas**: assuma uma tarefa marcando `in_progress` + `owner = você`;
  atualize o resumo ao progredir; `done` só quando verificado.
- **Teste antes de dizer pronto**: `py tests/lua/run.py`,
  `node tests/node/smoke.mjs`, `node tests/node/mcp-smoke.mjs`.
- **Linha do tempo**: toda mudança relevante vira evento em
  `state/shared/events.jsonl` (o companheiro faz isso pelas ferramentas;
  nunca escreva lá à mão).
