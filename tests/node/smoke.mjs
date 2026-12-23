#!/usr/bin/env node
// Teste de fumaça do companheiro: ciclo completo com state temporário.
//   node tests/node/smoke.mjs
// Cria uma caixa de saída como o jogo escreveria, processa um ciclo e confere
// que o quadro, a caixa de entrada, a cadeia de eventos e o índice saíram certos.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ww-smoke-"));
process.env.WW_STATE_DIR = tmp;
// store.mjs lê WW_STATE_DIR no carregamento: importar depois de definir
const storeUrl = pathToFileURL(path.join(ROOT, "workspace", "lib", "store.mjs")).href;
const bridgeUrl = pathToFileURL(path.join(ROOT, "workspace", "lib", "bridge.mjs")).href;
const S = await import(storeUrl);
const { processOutbox, serve } = await import(bridgeUrl);

let pass = 0, fail = 0;
function ok(cond, msg) {
    if (cond) { pass++; }
    else { fail++; console.error("FALHOU:", msg); }
}
function eq(a, b, msg) {
    ok(JSON.stringify(a) === JSON.stringify(b), msg + `\n   esperado: ${JSON.stringify(a)}\n   obtido:   ${JSON.stringify(b)}`);
}

// --- 1. o jogo escreve a caixa de saída (formato do protocolo) --------------
const outbox = [
    { seq: 1, ts: S.now(), ww: "0.1.0", ctx: "frontend", kind: "hello", data: { game_version: "768736" } },
    { seq: 2, ts: S.now(), ww: "0.1.0", ctx: "client", kind: "mods.snapshot", data: { mods: [
        { name: "workshop-1", title: "Um", kind: "client", style: "client", enabled: true, source: "workshop", version: "1.0" },
        { name: "workshop-2", title: "Dois", kind: "server", style: "server_only", enabled: false, source: "workshop", version: "2.0" },
    ], world: { day: 12 } } },
    { seq: 3, ts: S.now(), ww: "0.1.0", ctx: "client", kind: "task.create", data: { title: "Reduzir custo do minimapa", body: "suspeito: atualização por frame", kind: "perf", mod: "workshop-1" } },
    { seq: 4, ts: S.now(), ww: "0.1.0", ctx: "client", kind: "loadfail", data: { mods: [{ name: "workshop-9", error: "syntax error perto de 'end'" }] } },
];
// a última linha é propositalmente quebrada (o jogo/companheiro ignoram)
fs.mkdirSync(S.statePath("game"), { recursive: true });
fs.writeFileSync(S.statePath("game", "outbox.jsonl"),
    outbox.map((m) => JSON.stringify(m)).join("\n") + "\n{quebrado\n");

// --- 2. um ciclo do companheiro ---------------------------------------------
const r = processOutbox();
eq(r.processed, 4, "quatro linhas válidas lidas (a quebrada é descartada pelo leitor)");
eq(r.applied, 4, "quatro aplicadas");

// quadro: tarefa do jogador + tarefa de loadfail (busca por id: o empate de
// timestamps não pode decidir a ordem)
const board = S.readBoard();
const byId = (id) => S.tasksArray(board).find((t) => t.id === id);
const tMin = byId("T-0001");
const tCrash = byId("T-0002");
ok(tMin != null && tCrash != null, "duas tarefas no quadro");
eq(tCrash.kind, "crash");
eq(tCrash.created_by, "player");
eq(tMin.title, "Reduzir custo do minimapa");
eq(tMin.source, "in-game");

// caixa de entrada: hello → notice, task → resposta, loadfail → notice
const inbox = S.readInbox();
const kinds = inbox.items.map((i) => i.kind);
eq(kinds, ["notice", "task", "notice"], "três itens na caixa de entrada");
ok(inbox.items[1].task === "T-0001", "resposta da tarefa referencia o id");
ok(inbox.hb > 0, "heartbeat preenchido");

// cadeia de eventos íntegra (snapshot + 2 task.create)
const chain = S.verifyChain();
ok(chain.ok, "cadeia de eventos íntegra: " + JSON.stringify(chain.breaks));
ok(chain.total >= 3, "eventos registrados: " + chain.total);

// --- 3. idempotência: novo ciclo não reprocessa ------------------------------
const r2 = processOutbox();
eq(r2.processed, 0, "cursor avançou: nada reprocessado");
eq(S.tasksArray(S.readBoard()).length, 2, "quadro permanece com 2 tarefas");

// --- 4. atualização de tarefa e verificação ----------------------------------
S.taskUpdate("T-0001", { status: "in_progress", owner: "claude-code", summary: "medindo" }, "claude-code");
S.taskUpdate("T-0001", { status: "done" }, "claude-code");
const t1 = S.readBoard().tasks["T-0001"];
eq(t1.status, "done");
eq(t1.owner, "claude-code");
ok(S.verifyChain().ok, "cadeia segue íntegra após atualizações");

// nota de tarefa
S.taskNote("T-0001", "codex", "vi que o custo é da camada de zoom, não do minimapa");
ok(S.readText("shared/tasks/T-0001.md").includes("codex"), "nota no arquivo da tarefa");

// --- 5. memória e funcionalidades por mod ------------------------------------
S.modMemoryAppend("workshop-1", { agent: "claude-code", kind: "howto", text: "o painel usa OnUpdate; evite FindEntities por frame", refs: ["scripts/x.lua:12"] });
S.modMemoryAppend("workshop-1", { agent: "codex", kind: "fact", text: "corrigido o cálculo de zoom", supersedes: "M-1" });
S.modMemoryAppend("workshop-1", { agent: "codex", kind: "fact", text: "adendo: o zoom também cacheia atlas", addendum_for: "M-1" });
S.modFeatureAppend("workshop-1", { agent: "claude-code", name: "Minimap", summary: "minimapa no HUD" });
S.modFeatureAppend("workshop-2", { agent: "codex", name: "minimap", summary: "outro minimapa" });

const mem = S.modMemoryList("workshop-1");
eq(mem.length, 3);
ok(S.readText("mods/workshop-1/MEMORY.md").includes("substituída por M-2"), "visão marca substituição");
ok(S.readText("mods/workshop-1/MEMORY.md").includes("adendo de codex"), "visão marca adendo");

const dups = S.regenerateFeatureConsolidation();
eq(dups, 1, "um par duplicado detectado (Minimap em dois mods)");
ok(S.readText("shared/MODFEATURES-ALL.md").includes("workshop-2"), "consolidação lista os dois mods");
ok(S.readText("shared/DUPLICATES.md").includes("workshop-2"), "duplicatas apontam os dois mods");

// kinds inválidos são recusados
let rejected = false;
try { S.modMemoryAppend("workshop-1", { agent: "x", kind: "qualquer", text: "y" }); } catch { rejected = true; }
ok(rejected, "kind inválido recusado");

// --- 6. índice ---------------------------------------------------------------
S.updateIndex();
const index = S.readJson("shared/index.json", null);
ok(index != null && Array.isArray(index.reports) && Array.isArray(index.perf_sessions), "índice com listas");
ok(index.updated > 0, "índice com timestamp");

// --- 7. ciclo único via serve (integração do módulo) --------------------------
await serve({ once: true, log: () => {} });
ok(true, "serve --once concluiu sem erro");

// --- 8. CLI de ponta a ponta (subprocesso com o mesmo state) ------------------
const cli = spawnSync(process.execPath, [path.join(ROOT, "workspace", "ww.mjs"), "status"], {
    env: { ...process.env, WW_STATE_DIR: tmp },
    encoding: "utf8",
});
ok(cli.status === 0, "CLI status sai com 0");
ok(cli.stdout.includes("T-0001") || cli.stdout.includes("quadro"), "CLI status mostra o quadro");

const cliVerify = spawnSync(process.execPath, [path.join(ROOT, "workspace", "ww.mjs"), "verify"], {
    env: { ...process.env, WW_STATE_DIR: tmp },
    encoding: "utf8",
});
ok(cliVerify.status === 0, "CLI verify íntegra");
ok(cliVerify.stdout.includes("íntegra"), "mensagem de cadeia íntegra");

// limpeza
fs.rmSync(tmp, { recursive: true, force: true });

console.log(`\nsmoke: ${pass} passaram, ${fail} falharam`);
process.exit(fail === 0 ? 0 : 1);
