# Claude Code — Workshop Weaver

Arquivo de instruções da ferramenta Claude Code. A fonte canônica está na pasta `ai/`;
este arquivo só aponta para lá.

## Leia primeiro

**`ai/START-HERE.md`** — e depois **`ai/RULES.md`** (obrigatório). Conforme
a tarefa: `ai/MOD-DEVELOPMENT.md` (código Lua de mod),
`ai/PERFORMANCE-PLAYBOOK.md` (desempenho), `docs/AI-SETUP.md` (configuração).

## O essencial (caso você não leia mais nada)

1. **Identifique-se**: `agent: "<seu-id>"` em toda chamada de ferramenta MCP
   (`ww_*` de `dst_mod_bridge`) e comando CLI (`node workspace/ww.mjs …`).
2. **Memória é só-crescente**: não apague o registro de ninguém. Corrija o seu
   com `supersedes`; comente o dos outros com `addendum_for` +
   `ww_addenda_send`.
3. **Tarefas**: assuma com `status: in_progress` + `owner`; conclua com
   `done` só depois de verificar (testes: `py tests/lua/run.py`,
   `node tests/node/smoke.mjs`, `node tests/node/mcp-smoke.mjs`).
4. **Desempenho**: só relate números de `state/perf/sessions/*.json`; playbook
   em `ai/PERFORMANCE-PLAYBOOK.md`.
5. **Código Lua de mod**: guia em `ai/MOD-DEVELOPMENT.md`. Comente tudo que
   escrever; Lua 5.1; cuidado com classes de byte no Windows (corrompem UTF-8).

## Ferramentas MCP deste projeto

Servidor `dst_mod_bridge` (`node workspace/mcp-server.mjs`). Configuração
por ferramenta: `docs/AI-SETUP.md`.
