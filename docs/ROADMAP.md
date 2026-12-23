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
| P2 — Núcleo Lua puro (testável fora do jogo) | **em andamento (próximo passo)** | `scripts/ww_*.lua`, `tests/lua/` |
| P3 — Lado do jogo (motor + interface) | planejada | `modinfo.lua`, `modmain.lua` |
| P4 — Companion (CLI + daemon + MCP) | planejada | `workspace/` |
| P5 — Instruções e adaptadores de IA | planejada | `ai/`, `AGENTS.md`, `CLAUDE.md` |
| P6 — Instalador e desinstalador | planejada | `install-uninstall.bat` |
| P7 — Testes e verificação | planejada | `tests/`, `docs/TESTING.md` |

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
6. **P6** — `install-uninstall.bat` (com modo de simulação).
7. **P7** — testes automatizados e carga do mod num servidor dedicado real.

## O que está verificado de verdade

- Nada além da pesquisa (ver `docs/RESEARCH-NOTES.md`).

## O que não foi verificado

- Tudo o que for construído, até que apareça em "verificado" aqui e em `docs/TESTING.md`.
