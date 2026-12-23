# Roadmap e estado do trabalho

Este é o **ponto de retomada** do projeto. Quem continuar o trabalho (pessoa ou IA) deve
ler este arquivo primeiro, depois `docs/ARCHITECTURE.md` e `AGENTS.md`.
"Próximo passo" é sempre o item marcado como **em andamento**.

Última atualização: 2026-12-22.

## Estado atual

| Parte | Situação | Onde |
| --- | --- | --- |
| P0 — Pesquisa e notas | concluída | `docs/RESEARCH-NOTES.md` |
| P1 — Arquitetura e contratos | concluída | `docs/ARCHITECTURE.md`, `docs/BRIDGE-PROTOCOL.md` |
| P2 — Núcleo Lua puro (testável fora do jogo) | concluída (56 testes verdes em Lua 5.1 e LuaJIT) | `scripts/ww_*.lua`, `tests/lua/` |
| P3 — Lado do jogo (motor + interface) | concluída (código; interface sem teste visual) | `modinfo.lua`, `modmain.lua`, `scripts/ww_env.lua`, `ww_game.lua`, `ww_ui.lua`, `ww_screen.lua` |
| P4 — Companion (CLI + daemon + MCP) | concluída (32 + 17 verificações em Node) | `workspace/ww.mjs`, `workspace/lib/`, `workspace/mcp-server.mjs` |
| P5 — Instruções e adaptadores de IA | concluída | `ai/`, `AGENTS.md`, `CLAUDE.md`, `.mcp.json`, `docs/AI-SETUP.md` |
| P6 — Instalador e desinstalador | concluída (modo `check` exercitado; `install` mexe em config global e espera o usuário rodar) | `install-uninstall.bat` |
| P7 — Testes e verificação | contínua (70 Lua + 32 Node + 17 MCP verdes; falta teste visual no jogo) | `tests/`, `docs/TESTING.md` |

Cada parte é commitada e enviada assim que fica coerente. A tabela acima é a fonte da
verdade sobre o que existe: o que não está marcado como concluída **não existe ainda**.

## Ordem de trabalho

1. **P1** — `docs/ARCHITECTURE.md` (visão geral) e `docs/BRIDGE-PROTOCOL.md` (contratos de arquivos).
2. **P2** — módulos Lua sem dependência do motor: `ww_util`, `ww_store`, `ww_bridge`, `ww_mods`,
   `ww_perf`; testes rodando em Lua 5.1 fora do jogo.
3. **P3** — `modinfo.lua`, `modmain.lua` e os módulos ligados ao motor (`ww_env`, `ww_game`,
   `ww_ui`, `ww_screen`).
4. **P4** — `workspace/`: CLI `ww`, processamento da ponte, servidor MCP `dst_mod_bridge`.
5. **P5** — documentos canônicos em `ai/` e arquivos gerados para cada ferramenta de IA.
6. ~~**P6** — `install-uninstall.bat`~~ concluída.
7. Teste visual da interface no cliente e ajustes (ver `docs/TESTING.md`).

## O que está verificado de verdade

- Os 5 módulos do núcleo + `ww_env`/`ww_game` passam em 70 testes automatizados nas
  duas máquinas Lua usadas pelo jogo (`py tests/lua/run.py`, ver `docs/TESTING.md`).
- `modinfo.lua` compila e executa num ambiente limpo; os arquivos só-de-jogo compilam.
- Pesquisa verificada em código do jogo: ver `docs/RESEARCH-NOTES.md`.

## O que não foi verificado

- Tudo o que for construído, até que apareça em "verificado" aqui e em `docs/TESTING.md`.
