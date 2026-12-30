#!/usr/bin/env node
// mcp-server.mjs — servidor MCP "dst_mod_bridge": JSON-RPC 2.0 por stdio, uma
// mensagem por linha, sem dependências. As ferramentas estão em lib/tools.mjs.
//
// Enquanto uma IA mantém este servidor aberto, ele também faz o papel do
// companheiro (lê os pedidos do jogo), se nenhum outro processo já estiver.
// Registro em cada ferramenta de IA: docs/AI-SETUP.md.

import { createInterface } from "node:readline";
import * as S from "./lib/store.mjs";
import { startLoop } from "./lib/bridge.mjs";
import { TOOLS, callTool, readPrompts } from "./lib/tools.mjs";

const VERSIONS = ["2025-06-18", "2025-03-26", "2024-11-05"];
const INSTRUCTIONS = "Ponte com o jogo Don't Starve Together e os mods do jogador. Comece por ww_status. "
    + "Antes de mexer num mod: ww_memory_list e ww_mod_structure. Edite só versões (wwb-…) ou mods locais, nunca a pasta de um mod do Workshop. "
    + "Rode ww_mod_check antes de concluir. Regras completas: ai/RULES.md na pasta do projeto.";

const log = (text) => process.stderr.write(`[dst_mod_bridge] ${text}\n`);
const send = (msg) => process.stdout.write(JSON.stringify(msg) + "\n");
const session = {};

async function handle(method, params) {
    switch (method) {
        case "initialize":
            return {
                protocolVersion: VERSIONS.includes(params?.protocolVersion) ? params.protocolVersion : VERSIONS[0],
                capabilities: { tools: {}, prompts: {} },
                serverInfo: { name: "dst_mod_bridge", version: S.WW_VERSION },
                instructions: INSTRUCTIONS,
            };
        case "ping":
            return {};
        case "tools/list":
            return { tools: TOOLS.map(({ name, description, inputSchema }) => ({ name, description, inputSchema })) };
        case "tools/call":
            try {
                const r = await callTool(params?.name, params?.arguments ?? {}, session);
                return { content: [{ type: "text", text: typeof r === "string" ? r : JSON.stringify(r) }], isError: false };
            } catch (err) {
                return { content: [{ type: "text", text: String(err?.message ?? err) }], isError: true };
            }
        case "prompts/list":
            return { prompts: readPrompts().map((p) => ({ name: p.name, description: p.description, arguments: p.args.map((name) => ({ name, required: true })) })) };
        case "prompts/get": {
            const p = readPrompts().find((x) => x.name === params?.name);
            if (!p) throw Object.assign(new Error(`pedido desconhecido: ${params?.name}`), { rpc: -32602 });
            const text = p.text.replace(/\{\{(\w+)\}\}/g, (_, k) => params?.arguments?.[k] ?? `(${k}: pergunte ao jogador)`);
            return { description: p.description, messages: [{ role: "user", content: { type: "text", text } }] };
        }
        default:
            throw Object.assign(new Error(`método desconhecido: ${method}`), { rpc: -32601 });
    }
}

const loop = startLoop({ log });
let last = Promise.resolve(); // uma chamada por vez, na ordem em que chegaram

createInterface({ input: process.stdin, terminal: false })
    .on("line", (line) => {
        if (!line.trim()) return;
        let req;
        try {
            req = JSON.parse(line);
        } catch {
            send({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "JSON inválido" } });
            return;
        }
        if (req?.id === undefined) return; // notificação
        last = last.then(async () => {
            try {
                send({ jsonrpc: "2.0", id: req.id, result: await handle(req.method, req.params) });
            } catch (err) {
                send({ jsonrpc: "2.0", id: req.id, error: { code: err?.rpc ?? -32603, message: String(err?.message ?? err) } });
            }
        });
    })
    .on("close", () => last.finally(() => { loop.stop(); process.exit(0); }));

for (const s of ["SIGINT", "SIGTERM"]) process.on(s, () => { loop.stop(); process.exit(0); });
log(`v${S.WW_VERSION} pronto (${S.STATE})`);
