#!/usr/bin/env node
// Fala JSON-RPC por stdio com o servidor MCP, como uma ferramenta de IA faria.

import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { gameBox, ROOT, STATE, MODS, fakeMod, test, ok, eq, done } from "./util.mjs";

fakeMod(path.join(MODS, "meu_mod"), { files: { "modmain.lua": "GLOBAL.print(1)\n" } });
fs.mkdirSync(path.join(STATE, "game"), { recursive: true });
const proc = spawn(process.execPath, [path.join(ROOT, "workspace", "mcp-server.mjs")], { stdio: ["pipe", "pipe", "ignore"] });
const waiting = new Map();
let stray = null;
createInterface({ input: proc.stdout }).on("line", (l) => {
    const m = JSON.parse(l); // qualquer coisa que não seja JSON no stdout quebra o protocolo
    (waiting.get(m.id) ?? ((x) => { stray = x; }))(m);
});
let id = 0;
const rpc = (method, params) => new Promise((r) => { waiting.set(++id, r); proc.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n"); });
const call = async (name, args) => { const r = (await rpc("tools/call", { name, arguments: args })).result; return { err: r.isError, text: r.content[0].text, data: r.isError ? null : JSON.parse(r.content[0].text) }; };

await test("apresentação e versão do protocolo", async () => {
    const r = (await rpc("initialize", { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "t", version: "0" } })).result;
    eq([r.serverInfo.name, r.protocolVersion], ["dst_mod_bridge", "2025-03-26"]);
    ok(r.instructions.includes("ww_status"));
    proc.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n');
    eq((await rpc("ping")).result, {});
});

await test("lista de ferramentas válida e enxuta", async () => {
    const { tools } = (await rpc("tools/list")).result;
    for (const t of tools) {
        ok(/^[a-z_]{3,40}$/.test(t.name) && t.description.length > 20, t.name);
        eq(t.inputSchema.type, "object");
        for (const k of t.inputSchema.required) ok(t.inputSchema.properties[k], `${t.name}.${k}`);
    }
    const size = JSON.stringify(tools).length;
    ok(size < 20000, `a lista custa ${size} letras a cada conversa`);
});

await test("ferramentas: resposta, erro tratado e atributo faltando", async () => {
    eq((await call("ww_mod_check", { mod: "meu_mod" })).data.ok, true);
    const t = await call("ww_board_create", { title: "Ajustar brilho", agent: "codex" });
    eq(t.data.id, "T-0001");
    ok((await call("ww_board_update", { id: "T-9", agent: "codex" })).text.includes("não existe"));
    ok((await call("nao_existe", {})).err);
    ok((await call("ww_mod_check", {})).text.includes('falta "mod"'));
});

await test("pedidos prontos aparecem e recebem o argumento", async () => {
    const { prompts } = (await rpc("prompts/list")).result;
    ok(prompts.length >= 4, "ai/prompts");
    const p = prompts.find((x) => x.arguments.some((a) => a.name === "mod"));
    const r = (await rpc("prompts/get", { name: p.name, arguments: { mod: "workshop-1" } })).result;
    ok(r.messages[0].content.text.includes("workshop-1") && !r.messages[0].content.text.includes("{{"));
    eq((await rpc("prompts/get", { name: "x" })).error.code, -32602);
});

await test("com o MCP aberto o jogo tem companheiro", async () => {
    gameBox(path.join(STATE, "unsafedata", "weaver.game.outbox.jsonl.txt")).send("task.create", { title: "do jogo" });
    const board = path.join(STATE, "shared", "BOARD.md");
    for (let i = 0; i < 80 && !(fs.existsSync(board) && fs.readFileSync(board, "utf8").includes("do jogo")); i++) await new Promise((r) => setTimeout(r, 100));
    ok(fs.readFileSync(board, "utf8").includes("do jogo"));
    ok(JSON.parse(fs.readFileSync(path.join(STATE, "game", "inbox.json"), "utf8")).hb > 0);
});

await test("lixo na entrada não derruba o servidor; fechar limpa a posse", async () => {
    proc.stdin.write("isto não é json\n");
    eq((await rpc("ping")).result, {});
    eq(stray?.error?.code, -32700);
    eq((await rpc("metodo/fora")).error.code, -32601);
    proc.stdin.end();
    eq(await new Promise((r) => proc.on("close", r)), 0);
    ok(!fs.existsSync(path.join(STATE, "game", "daemon.json")));
    eq(JSON.parse(fs.readFileSync(path.join(STATE, "game", "inbox.json"), "utf8")).hb, 0, "o jogo vê na hora que desligou");
});

done("mcp");
