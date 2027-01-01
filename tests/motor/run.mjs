// O Weaver no motor de verdade, sem gráficos nem mundo: o servidor dedicado que vem
// com o jogo carrega o mod, roda probe.lua e é encerrado. Uns 10 s e 400 MB.
//
// Pega o que nenhuma simulação pega: o que o motor recusa ou o que o derruba. Usa uma
// pasta de configuração temporária, offline. Não toca nos seus mundos, na lista de
// mods ligados nem no Steam, e convive com o jogo aberto se houver memória.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, "..", "..");
const BIN = path.resolve(process.env.WW_GAME_BIN || path.join(ROOT, "..", "..", "bin64"));
const EXE = path.join(BIN, "dontstarve_dedicated_server_nullrenderer_x64" + (process.platform === "win32" ? ".exe" : ""));
const NEED = 900;

if (!fs.existsSync(EXE)) { console.error("não achei o servidor dedicado em " + BIN); process.exit(2); }
const free = Math.round(os.freemem() / 1048576);
if (free < NEED && !process.argv.includes("--force")) {
    console.error(`memória livre: ${free} MB; o teste pede ${NEED}. Feche o jogo ou use --force.`);
    process.exit(2);
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ww-motor-"));
const shard = path.join(tmp, "cfg", "c1", "Master");
fs.mkdirSync(shard, { recursive: true });
fs.writeFileSync(path.join(tmp, "cfg", "c1", "cluster.ini"), "[NETWORK]\noffline_cluster = true\nlan_only_cluster = true\ncluster_name = teste\n[SHARD]\nshard_enabled = false\n");
fs.writeFileSync(path.join(shard, "server.ini"), "[NETWORK]\nserver_port = 11987\n");
fs.writeFileSync(path.join(shard, "modoverrides.lua"), `return { ["${process.env.WW_MOD_NAME || path.basename(ROOT)}"] = { enabled = true } }\n`);
fs.copyFileSync(path.join(HERE, "probe.lua"), path.join(shard, "customcommands.lua"));

const log = path.join(shard, "server_log.txt");
const text = () => { try { return fs.readFileSync(log, "utf8"); } catch { return ""; } };
const child = spawn(EXE, ["-persistent_storage_root", tmp.replaceAll("\\", "/"), "-conf_dir", "cfg", "-cluster", "c1", "-shard", "Master", "-skip_update_server_mods"], { cwd: BIN, stdio: "ignore", windowsHide: true });
const gone = new Promise((ok) => child.on("exit", ok));
let exited = false;
gone.then(() => { exited = true; });
// como o companheiro faz: um arquivo temporário, trocado de nome
const OWN = path.join(shard, "save", "unsafedata");
let wrote = 0;
for (let i = 0; i < 180 && !exited && !text().includes("PROBE fim"); i++) {
    if (wrote < 2 && text().includes(`PROBE escreva ${wrote + 1}`)) {
        wrote++;
        const p = path.join(OWN, "weaver.game.inbox.json");
        fs.mkdirSync(OWN, { recursive: true });
        fs.writeFileSync(p + ".tmp", JSON.stringify({ hb: wrote * 111, seq: 0, items: [] }));
        fs.renameSync(p + ".tmp", p);
    }
    await new Promise((r) => setTimeout(r, 250));
}
child.kill();
await gone;

let pass = 0, fail = 0;
const check = (name, ok, more = "") => { if (ok) pass++; else { fail++; console.error(`FALHOU: ${name}${more ? "\n   " + more : ""}`); } };
const out = text(), lines = out.split(/\r?\n/).map((l) => l.replace(/^\[[\d:]+\]:\s?/, "").trim());

check("o Weaver carrega no motor", lines.some((l) => l.startsWith("[WW] Workshop Weaver v")), lines.filter((l) => /\[WW\]|LUA ERROR|not declared/.test(l)).join("\n   ") || "nenhuma linha [WW] no log");
check("sem erro do Weaver no log", !lines.some((l) => l.startsWith("[WW] ERRO")), lines.filter((l) => l.startsWith("[WW] ERRO")).join("\n   "));
check("o teste chegou ao fim (o motor não caiu)", lines.includes("PROBE fim"), lines.filter(Boolean).slice(-12).join("\n   "));
for (const l of lines) {
    const m = /^PROBE (ok|FALHOU) (.*)$/.exec(l);
    if (m) check(m[2], m[1] === "ok");
}
const saved = fs.existsSync(OWN) ? fs.readdirSync(OWN) : [];
for (const f of ["weaver.game.outbox.jsonl.txt", "weaver.catalog.json", "weaver.settings.json", "weaver.log.crashes.jsonl.txt", "weaver.perf.latest.json"]) {
    check(`gravou ${f}`, saved.includes(f) && fs.statSync(path.join(OWN, f)).size > 0, saved.join(", ") || "pasta vazia");
}
try { fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); } catch { /* o Windows ainda segura um arquivo */ }
console.log(`motor: ${pass} passaram, ${fail} falharam`);
process.exit(fail ? 1 : 0);
