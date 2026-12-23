#!/usr/bin/env node
// Teste do servidor MCP: fala JSON-RPC por stdio como uma ferramenta de IA faria.
//   node tests/node/mcp-smoke.mjs

import { spawn } from "node:child_process";
import path from "node:path";
import fs from "node:fs";
import os from "node:os";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ww-mcp-"));

const proc = spawn(process.execPath, [path.join(ROOT, "workspace", "mcp-server.mjs")], {
    env: { ...process.env, WW_STATE_DIR: tmp },
    stdio: ["pipe", "pipe", "pipe"],
});

let pass = 0, fail = 0, buf = "";
const pending = [];
proc.stdout.setEncoding("utf8");
proc.stdout.on("data", (chunk) => {
    buf += chunk;
    let idx;
    while ((idx = buf.indexOf("\n")) >= 0) {
        const line = buf.slice(0, idx).trim();
        buf = buf.slice(idx + 1);
        if (!line) continue;
        const resolve = pending.shift();
        try {
            resolve?.(JSON.parse(line));
        } catch (err) {
            resolve?.({ __bad: String(err) });
        }
    }
});
proc.stderr.on("data", (d) => { /* logs do servidor: ignorados no teste */ });

function rpc(method, params, id) {
    return new Promise((resolve) => {
        pending.push(resolve);
        proc.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
    });
}

// resposta crua (para linhas que não são um pedido nosso, ex.: erro de JSON)
function raw() {
    return new Promise((resolve) => pending.push(resolve));
}

function ok(cond, msg) {
    if (cond) pass++;
    else { fail++; console.error("FALHOU:", msg); }
}

// initialize
const init = await rpc("initialize", { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "ww-test", version: "0" } }, 1);
ok(init?.result?.serverInfo?.name === "dst_mod_bridge", "initialize devolve serverInfo");
ok(init?.result?.capabilities?.tools != null, "capacidade de tools anunciada");

// notifications não recebem resposta e não quebram o fluxo
proc.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\n");

// tools/list
const list = await rpc("tools/list", {}, 2);
const names = list?.result?.tools?.map((t) => t.name) ?? [];
ok(names.length >= 15, `${names.length} ferramentas anunciadas`);
ok(names.includes("ww_memory_append") && names.includes("ww_board_update"), "ferramentas essenciais presentes");

// um ciclo real: escreve outbox → processa → lista quadro → atualiza → memória
fs.mkdirSync(path.join(tmp, "game"), { recursive: true });
fs.writeFileSync(path.join(tmp, "game", "outbox.jsonl"), JSON.stringify({
    seq: 1, ts: Math.floor(Date.now() / 1000), ww: "0.1.0", ctx: "client",
    kind: "task.create", data: { title: "Ajustar brilho da lanterna", kind: "other", mod: "workshop-1" },
}) + "\n");

const p1raw = await rpc("tools/call", { name: "ww_process", arguments: {} }, 3);
ok(p1raw?.result?.isError === false, "ww_process ok");
const p1 = JSON.parse(p1raw?.result?.content?.[0]?.text ?? "{}");
ok(p1.processed === 1, "uma mensagem processada");

const p2 = await rpc("tools/call", { name: "ww_board_list", arguments: {} }, 4);
const boardResp = JSON.parse(p2?.result?.content?.[0]?.text ?? "{}");
ok(boardResp.total === 1 && boardResp.tasks[0]?.title === "Ajustar brilho da lanterna", "tarefa do jogo no quadro");

const p3 = await rpc("tools/call", { name: "ww_board_update", arguments: { id: "T-0001", status: "in_progress", owner: "codex", summary: "lendo o mod", agent: "codex" } }, 5);
ok(JSON.parse(p3?.result?.content?.[0]?.text ?? "{}").status === "in_progress", "tarefa assumida pelo codex");

const p4 = await rpc("tools/call", { name: "ww_memory_append", arguments: { mod: "workshop-1", kind: "howto", text: "o brilho é TUNING.LANTERN_BRIGHTNESS", refs: ["modmain.lua:8"], agent: "codex" } }, 6);
ok(JSON.parse(p4?.result?.content?.[0]?.text ?? "{}").id === "M-1", "memória registrada");

// adendo entre agentes: claude-code comenta a entrada do codex
const p5 = await rpc("tools/call", { name: "ww_memory_append", arguments: { mod: "workshop-1", kind: "fact", text: "conferido: o valor também depende da estação", addendum_for: "M-1", agent: "claude-code" } }, 7);
ok(JSON.parse(p5?.result?.content?.[0]?.text ?? "{}").id === "M-2", "adendo registrado");

const p6 = await rpc("tools/call", { name: "ww_memory_list", arguments: { mod: "workshop-1" } }, 8);
const mem = JSON.parse(p6?.result?.content?.[0]?.text ?? "{}");
ok(mem.entries?.[0]?.addenda?.[0]?.agent === "claude-code", "adendo aparece na visão da memória");

// adendos dirigidos entre agentes
await rpc("tools/call", { name: "ww_addenda_send", arguments: { to: "claude-code", file: "state/mods/workshop-1/MEMORY.md", entry: "M-1", text: "mudei o cálculo de brilho; veja modmain.lua", agent: "codex" } }, 9);
const p7 = await rpc("tools/call", { name: "ww_addenda_list", arguments: { agent: "claude-code" } }, 10);
const pend = JSON.parse(p7?.result?.content?.[0]?.text ?? "{}");
ok(pend.pending === 1, "adendo pendente para o destinatário");
const p8 = await rpc("tools/call", { name: "ww_addenda_list", arguments: { agent: "claude-code", ack: true } }, 11);
ok(JSON.parse(p8?.result?.content?.[0]?.text ?? "{}").acked === 1, "adendo confirmado");

// erro limpo para ferramenta desconhecida (vem como isError, não derruba o servidor)
const p9 = await rpc("tools/call", { name: "nao_existe", arguments: {} }, 12);
ok(p9?.result?.isError === true, "ferramenta desconhecida → erro tratado");

// método desconhecido → JSON-RPC error
const p10 = await rpc("metodo/fora", {}, 13);
ok(p10?.error?.code === -32601, "método desconhecido → -32601");

// JSON inválido não derruba o servidor: primeiro vem o erro com id null
proc.stdin.write("isto não é json\n");
const bad = await raw();
ok(bad?.error?.code === -32700 && bad.id === null, "JSON inválido → -32700 com id null");
const p11 = await rpc("ping", {}, 14);
ok(p11?.result != null, "servidor segue vivo após linha inválida");

proc.stdin.end();
await new Promise((r) => proc.on("close", r));
fs.rmSync(tmp, { recursive: true, force: true });

console.log(`\nmcp-smoke: ${pass} passaram, ${fail} falharam`);
process.exit(fail === 0 ? 0 : 1);
