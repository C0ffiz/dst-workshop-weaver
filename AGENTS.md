# AGENTS.md — Workshop Weaver

Projeto de mod para *Don't Starve Together* com três camadas: o **mod** (Lua,
dentro do jogo), o **companheiro** (Node, fora do jogo) e as **IAs** (você).
Você provavelmente está aqui para trabalhar em mods gerenciados por este
sistema, ou no próprio Weaver.

## Leia primeiro

**`ai/START-HERE.md`** — e depois **`ai/RULES.md`** (obrigatório). Tudo o que
você precisa está na pasta `ai/` (fonte canônica) e em `docs/`. Não existe
instrução útil que esteja só neste arquivo.

## O essencial (caso você não leia mais nada)

1. **Identifique-se**: `agent: "<seu-id>"` em toda chamada de ferramenta MCP
   (`ww_*` de `dst_mod_bridge`) e comando CLI (`node workspace/ww.mjs …`).
2. **Memória é só-crescente**: não apague o registro de ninguém. Corrija o seu
   com `supersedes`; comente o dos outros com `addendum_for` + `ww_addenda_send`.
3. **Tarefas**: assuma com `status: in_progress` + `owner`; conclua com
   `done` só depois de verificar (testes: `py tests/lua/run.py`,
   `node tests/node/smoke.mjs`, `node tests/node/mcp-smoke.mjs`).
4. **Desempenho**: só relate números de `state/perf/sessions/*.json`; playbook
   em `ai/PERFORMANCE-PLAYBOOK.md`.
5. **Código Lua de mod**: guia em `ai/MOD-DEVELOPMENT.md`. Comente tudo que
   escrever; Lua 5.1; cuidado com classes de byte no Windows (corrompem UTF-8).

## Ferramentas MCP deste projeto

`.mcp.json` na raiz registra o servidor `dst_mod_bridge`
(`node workspace/mcp-server.mjs`). Configuração por ferramenta:
`docs/AI-SETUP.md`.
