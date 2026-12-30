// adapters.mjs — onde cada ferramenta de IA procura regras, MCP e skills.
//
// Uma tabela só. Dela saem os arquivos deste projeto (`ww.mjs agents`) e o
// registro na pasta do usuário (setup.mjs). Caminhos conferidos na documentação
// de cada ferramenta em 2026-12-23: docs/AI-SETUP.md diz o que cada uma lê.

import fs from "node:fs";
import path from "node:path";
import { ROOT } from "./store.mjs";
import { readPrompts } from "./tools.mjs";

export const SERVER = "dst_mod_bridge";
const REL = "workspace/mcp-server.mjs";

// formas de descrever o mesmo servidor
const std = (script) => ({ command: "node", args: [script] });
export const FORMATS = {
    std: { key: ["mcpServers"], value: std },
    copilot: { key: ["mcpServers"], value: (s) => ({ type: "local", ...std(s), tools: ["*"] }) },
    factory: { key: ["mcpServers"], value: (s) => ({ type: "stdio", ...std(s) }) },
    // Kilo e OpenCode. O OpenCode V2 prefere mcp.servers, mas aceita esta forma,
    // que é a única que a V1 entende.
    opencode: { key: ["mcp"], value: (s) => ({ type: "local", command: ["node", s], enabled: true }) },
    zed: { key: ["context_servers"], value: std },
};

// MCP dentro deste projeto. O caminho é relativo: vale em qualquer computador.
export const PROJECT_MCP = [
    { file: ".mcp.json", format: "std" }, // Claude Code, Copilot, Qwen Code
    { file: ".cursor/mcp.json", format: "std", script: "${workspaceFolder}/" + REL },
    { file: ".gemini/settings.json", format: "std" },
    { file: ".agents/mcp_config.json", format: "std" }, // Antigravity
    { file: ".devin/mcp_config.json", format: "std" }, // Windsurf, hoje Devin
    { file: ".roo/mcp.json", format: "std" },
    { file: ".kiro/settings/mcp.json", format: "std" },
    { file: ".junie/mcp/mcp.json", format: "std" },
    { file: ".factory/mcp.json", format: "factory" },
    { file: ".warp/.mcp.json", format: "std" },
    { file: ".continue/mcpServers/dst_mod_bridge.json", format: "std" },
    { file: ".kilo/kilo.jsonc", format: "opencode" },
    { file: ".zed/settings.json", format: "zed" },
    { file: "opencode.json", format: "opencode", extra: { $schema: "https://opencode.ai/config.json" } },
];

// MCP na pasta do usuário. home: pasta que mostra que a ferramenta existe aqui;
// or: o outro nome que o mesmo arquivo pode ter.
export const USER_MCP = [
    { name: "Codex", home: ".codex", file: ".codex/config.toml", format: "toml" },
    { name: "Cursor", home: ".cursor", file: ".cursor/mcp.json", format: "std" },
    { name: "Gemini CLI", home: ".gemini", file: ".gemini/settings.json", format: "std" },
    { name: "Antigravity", home: ".gemini/config", file: ".gemini/config/mcp_config.json", format: "std" },
    { name: "Qwen Code", home: ".qwen", file: ".qwen/settings.json", format: "std" },
    { name: "Copilot CLI", home: ".copilot", file: ".copilot/mcp-config.json", format: "copilot" },
    { name: "Windsurf / Devin", home: ".config/devin", file: ".config/devin/mcp_config.json", format: "std" },
    { name: "Kiro", home: ".kiro", file: ".kiro/settings/mcp.json", format: "std" },
    { name: "Junie", home: ".junie", file: ".junie/mcp/mcp.json", format: "std" },
    { name: "Factory Droid", home: ".factory", file: ".factory/mcp.json", format: "factory" },
    { name: "Warp", home: ".warp", file: ".warp/.mcp.json", format: "std" },
    { name: "Cline CLI", home: ".cline", file: ".cline/data/settings/cline_mcp_settings.json", format: "std" },
    { name: "Kilo Code", home: ".config/kilo", file: ".config/kilo/kilo.jsonc", or: ".config/kilo/kilo.json", format: "opencode" },
    { name: "OpenCode", home: ".config/opencode", file: ".config/opencode/opencode.json", or: ".config/opencode/opencode.jsonc", format: "opencode" },
];

// instruções na pasta do usuário (opcional no instalador)
export const USER_RULES = [
    { name: "Claude Code", home: ".claude", file: ".claude/CLAUDE.md" },
    { name: "Codex", home: ".codex", file: ".codex/AGENTS.md" },
    { name: "Gemini CLI", home: ".gemini", file: ".gemini/GEMINI.md" },
    { name: "OpenCode", home: ".config/opencode", file: ".config/opencode/AGENTS.md" },
];

export function tomlBlock(script) {
    // aspas duplas e barras normais: o caminho do jogo tem apóstrofo
    return `[mcp_servers.${SERVER}]\ncommand = "node"\nargs = ["${script.replace(/\\/g, "/")}"]\n`;
}

const NOTE = "Gerado por `node workspace/ww.mjs agents`. Mude a origem, não este arquivo.";
const json = (v) => JSON.stringify(v, null, 2) + "\n";

// conteúdo de todos os arquivos gerados: caminho → texto
export function projectFiles() {
    const out = {};
    for (const t of PROJECT_MCP) {
        const f = FORMATS[t.format];
        out[t.file] = json({ ...t.extra, ...f.key.reduceRight((v, k) => ({ [k]: v }), { [SERVER]: f.value(t.script ?? REL) }) });
    }
    out[".codex/config.toml"] = `# ${NOTE}\n${tomlBlock(REL)}`;
    // estas ferramentas não abrem AGENTS.md sozinhas
    out["GEMINI.md"] = `<!-- ${NOTE} -->\n@./AGENTS.md\n`;
    out["QWEN.md"] = `<!-- ${NOTE} -->\n@./AGENTS.md\n`;
    out[".aider.conf.yml"] = `# ${NOTE}\nread: [AGENTS.md, ai/RULES.md, ai/MOD-DEVELOPMENT.md]\n`;
    // cada pedido pronto vira uma skill; .agents/skills vale para quase todas,
    // o Claude Code só lê .claude/skills
    for (const p of readPrompts()) {
        const text = p.text.replace(/\{\{(\w+)\}\}/g, (_, k) => `(${k} indicado pelo jogador)`);
        const skill = `---\nname: ${p.name}\ndescription: ${p.description}. Use para mods de Don't Starve Together neste projeto.\n---\n<!-- Origem: ai/prompts/${p.name}.md. ${NOTE} -->\n\n${text}\n`;
        for (const dir of [".agents", ".claude"]) out[`${dir}/skills/${p.name}/SKILL.md`] = skill;
    }
    return out;
}

// grava o que mudou; check: só diz o que está diferente
export function syncProject({ check = false } = {}) {
    const changed = [];
    for (const [rel, text] of Object.entries(projectFiles())) {
        const p = path.join(ROOT, rel);
        let old = null;
        try { old = fs.readFileSync(p, "utf8").replace(/\r\n/g, "\n"); } catch { /* ainda não existe */ }
        if (old === text) continue;
        changed.push(rel);
        if (check) continue;
        fs.mkdirSync(path.dirname(p), { recursive: true });
        fs.writeFileSync(p, text);
    }
    return changed;
}
