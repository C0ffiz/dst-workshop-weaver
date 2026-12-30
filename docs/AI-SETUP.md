# Ligar uma ferramenta de IA

Se a ferramenta abre esta pasta como projeto, ela já está ligada: as regras e o servidor MCP `dst_mod_bridge` estão nos arquivos que ela procura. Na primeira vez, a maioria pede para você confiar na pasta ou aprovar o servidor.

Para usar o Weaver a partir de **qualquer** pasta, rode `install-uninstall.bat` e escolha Instalar. Ele registra o servidor nas ferramentas que encontrar no seu usuário e sabe desfazer. Precisa do [Node.js](https://nodejs.org) 18 ou mais novo.

## O que cada ferramenta lê aqui

Conferido na documentação de cada uma em 2026-12-23.

| Ferramenta | Regras | MCP | Roteiros (skills) |
| --- | --- | --- | --- |
| Claude Code | `CLAUDE.md` → `AGENTS.md` | `.mcp.json` | `.claude/skills/` |
| Codex | `AGENTS.md` | `.codex/config.toml` (depois de confiar no projeto) | `.agents/skills/` |
| Cursor | `AGENTS.md` | `.cursor/mcp.json` | `.agents/skills/` |
| GitHub Copilot (VS Code e CLI) | `AGENTS.md` | `.mcp.json` | |
| Gemini CLI | `GEMINI.md` → `AGENTS.md` | `.gemini/settings.json` | `.agents/skills/` |
| Antigravity | `AGENTS.md` | `.agents/mcp_config.json` | |
| Qwen Code | `QWEN.md` → `AGENTS.md` | `.mcp.json` | |
| OpenCode | `AGENTS.md` | `opencode.json` | `.agents/skills/` |
| Windsurf (hoje Devin) | `AGENTS.md` | `.devin/mcp_config.json` | `.agents/skills/` |
| Warp | `AGENTS.md` | `.warp/.mcp.json` | `.agents/skills/` |
| Zed | `AGENTS.md` | `.zed/settings.json` ¹ | |
| Kilo Code | `AGENTS.md` | `.kilo/kilo.jsonc` | |
| Roo Code | `AGENTS.md` ¹ | `.roo/mcp.json` | |
| Kiro (sucessor do Amazon Q CLI) | `AGENTS.md` | `.kiro/settings/mcp.json` | |
| Junie | `AGENTS.md` | `.junie/mcp/mcp.json` | |
| Factory Droid | `AGENTS.md` | `.factory/mcp.json` | |
| Continue | cole o texto abaixo | `.continue/mcpServers/` | |
| Cline | `AGENTS.md` | só global | |
| Amp | `AGENTS.md` | só nas configurações dele | `.agents/skills/` |
| Augment | `AGENTS.md` | só global | |
| Aider | `.aider.conf.yml` → `AGENTS.md` | não tem | |
| Jules, Devin na nuvem | `AGENTS.md` | não tem | |

¹ Não achei confirmação na documentação atual; vem de tabelas da comunidade.

Sem MCP, todas fazem o mesmo pelo terminal: `node workspace/ww.mjs tools` lista as ferramentas e `node workspace/ww.mjs call <ferramenta> '<json>'` chama uma.

**Só o Claude Code** tem ainda o subagente `revisor-de-mod`, o fluxo `/conhecer-mods` e o estilo de resposta "Para quem joga" (`/config`, Output style).

Não há `.claude/settings.json`: ele daria permissões ao Claude, e isso é escolha de quem usa. Para não aprovar cada chamada, responda "não perguntar de novo" quando ele pedir, ou crie o arquivo com `{"permissions": {"allow": ["mcp__dst_mod_bridge"], "ask": ["mcp__dst_mod_bridge__ww_game_exec"]}}`.

## Mudar as instruções

Edite `AGENTS.md`, `ai/*.md` ou `ai/prompts/*.md` e rode `node workspace/ww.mjs agents`. Os arquivos de MCP, as skills, `GEMINI.md` e `QWEN.md` saem daí; a tabela está em `workspace/lib/adapters.mjs`. Um teste avisa quando algo ficou para trás.

## Registrar à mão

Servidor `dst_mod_bridge`, comando `node`, argumento com o caminho completo de `workspace/mcp-server.mjs`. No formato mais comum:

```json
{ "mcpServers": { "dst_mod_bridge": { "command": "node", "args": ["C:/…/mods/dst-workshop-weaver/workspace/mcp-server.mjs"] } } }
```

## IAs que só conversam pelo site

Bolt, v0, Lovable, Replit, ChatGPT, DeepSeek e parecidas não alcançam o seu computador. Elas servem para escrever ou explicar código: cole o texto abaixo, o pedido e os arquivos do mod, e traga a resposta de volta.

> Você vai me ajudar com um mod de Don't Starve Together (Lua 5.1).
> Regras: em `modmain.lua` os nomes do jogo vêm por `GLOBAL`; em arquivos carregados com `require`, `GLOBAL` não existe e ler uma variável não declarada derruba o jogo. Ao embrulhar uma função do jogo, chame a original e devolva tudo o que ela devolve. Prefira `AddPrefabPostInit`, `AddComponentPostInit` e `AddClassPostConstruct` a copiar arquivos do jogo. Mod de cliente não usa componentes do servidor, só `inst.replica`.
> Mostre cada arquivo inteiro, diga o que mudou e o que eu devo testar no jogo.
