# Configuração por ferramenta de IA

Como apontar cada ferramenta para este projeto: regras (arquivo de ponta) e o
servidor MCP `dst_mod_bridge`. O `install-uninstall.bat` automatiza as partes
globais (com backup); aqui está o manual. Fontes dos caminhos e data da
verificação: `docs/RESEARCH-NOTES.md` §6 — convenções de ferramenta mudam,
confirme antes de confiar.

## O que este projeto já gera (nível de projeto)

| Arquivo | Para quem |
| --- | --- |
| `AGENTS.md` | padrão universal (Codex, Jules, Amp, Zed, Factory, OpenCode, Roo, Kilo, Windsurf, Copilot, Gemini…) |
| `CLAUDE.md` · `.mcp.json` | Claude Code |
| `GEMINI.md` · `.gemini/settings.json` | Gemini CLI |
| `QWEN.md` · `.qwen/settings.json` *(criar ao usar)* | Qwen Code |
| `WARP.md` | Warp |
| `.cursor/mcp.json` + regras em `.cursor/rules/` *(ao usar)* | Cursor |
| `.windsurf/mcp_config.json` | Windsurf |
| `.roo/mcp.json` · `.kilocode/mcp.json` | Roo Code / Kilo Code |
| `.junie/mcp.json` | JetBrains Junie |
| `.kiro/settings/mcp.json` | Kiro |
| `ai/START-HERE.md` + `ai/RULES.md` | **todas** (fonte canônica) |

Os arquivos de ponta são intencionalmente pequenos: só apontam para `ai/`.
Nunca duplique conteúdo entre eles — mude em `ai/` e todos enxergam.

## Registro do servidor MCP (projeto)

Arquivos criados com:

```json
{ "mcpServers": { "dst_mod_bridge": { "command": "node", "args": ["workspace/mcp-server.mjs"] } } }
```

em `.mcp.json`, `.cursor/mcp.json`, `.windsurf/mcp_config.json`, `.roo/mcp.json`,
`.kilocode/mcp.json`, `.junie/mcp.json`, `.gemini/settings.json`,
`.kiro/settings/mcp.json`. Ferramentas que leem mais de um destes arquivos
funcionam com qualquer um — sem conflito, o conteúdo é idêntico.

## Registro global (quando a ferramenta não lê projeto)

**Claude Code** — `claude mcp add dst_mod_bridge -- node <caminho-completo>/workspace/mcp-server.mjs`
ou o mesmo bloco em `~/.claude.json` (o instalador faz isso com backup).

**Codex CLI** — só lê config global. Em `~/.codex/config.toml`:

```toml
[mcp_servers.dst_mod_bridge]
command = "node"
args = ["<caminho-completo>/workspace/mcp-server.mjs"]
```

**Cursor / Windsurf / Roo / Kilo** — também aceitam global via suas pastas de
usuário; o de projeto já basta para trabalho neste diretório.

**Gemini CLI** — `.gemini/settings.json` de projeto já registrado; global em
`~/.gemini/settings.json` (mesclar a chave `mcpServers`).

**Zed** — `~/.config/zed/settings.json` → `"context_servers"` com
`{"dst_mod_bridge": {"source": "custom", "command": {"path": "node", "args": ["…mcp-server.mjs"]}}}`.

**Warp** — regras via `WARP.md` (feito); MCP global só pela interface.

**Amazon Q CLI** — `.amazonq/mcp.json` de projeto com o mesmo bloco
(criar ao usar).

**Ferramentas hospedadas sem arquivo de projeto** (Devin, Jules web, Bolt, v0,
Lovable, Replit Agent, Copilot web) — cole isto no primeiro prompt:

> Trabalhe no projeto Workshop Weaver (mod DST + companheiro Node). Leia
> `ai/START-HERE.md` e `ai/RULES.md` antes de qualquer mudança. Siga as regras
> de memória (só-crescente, `supersedes`/`addendum_for`) e o quadro de tarefas
> em `state/shared/board.json`. Sem as ferramentas MCP, faça as mesmas
> operações editando os arquivos de `state/` seguindo
> `docs/BRIDGE-PROTOCOL.md` e rode `node tests/node/smoke.mjs` antes de
> concluir.

## Regras globais (opcional)

Para as IAs seguirem o Weaver em **qualquer** projeto de mod da sua máquina, o
`install-uninstall.bat` (com confirmação e backup prévio) copia um ponteiro
para: `~/.claude/CLAUDE.md` (seção extra, sem substituir o arquivo),
`~/.codex/AGENTS.md` e `~/.windsurf/memories/global_rules.md`. O
desinstalador restaura os backups. Sem o instalador, nada global é criado.
