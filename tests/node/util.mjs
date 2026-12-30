// util.mjs — pastas temporárias e um mínimo de teste para tests/node/*.
// Nada aqui toca em state/, em mods/ ou no Steam de verdade.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
export const TMP = fs.mkdtempSync(path.join(os.tmpdir(), "ww-node-"));
export const STATE = path.join(TMP, "state"), MODS = path.join(TMP, "jogo", "mods"), STEAM = path.join(TMP, "steam");
for (const d of [STATE, MODS, STEAM]) fs.mkdirSync(d, { recursive: true });
Object.assign(process.env, { WW_LANG: "pt", WW_STATE_DIR: STATE, WW_MODS_DIR: MODS, WW_STEAM_MODS_DIR: STEAM, WW_CLIENT_LOG: path.join(TMP, "client_log.txt") });

export const lib = (name) => import(pathToFileURL(path.join(ROOT, "workspace", "lib", name + ".mjs")).href);

// a caixa de saída do jogo, regravada inteira a cada mensagem, como ele faz
export function gameBox(file, box = "caixa-1") {
    const lines = [JSON.stringify({ box })];
    let seq = 0;
    const save = (tail = "") => write(file, lines.join("\n") + "\n" + tail);
    return {
        lines, save,
        send(kind, data, ts = Math.floor(Date.now() / 1000)) { lines.push(JSON.stringify({ seq: ++seq, ts, ww: "0.2.0", ctx: "client", kind, data })); save(); },
    };
}

export function write(file, text) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
}
export const read = (file) => fs.readFileSync(file, "utf8");

const info = (name, version, extra = "") => `name = "${name}"\ndescription = "x"\nauthor = "a"\nversion = "${version}"\napi_version = 10\ndst_compatible = true\nclient_only_mod = true\nall_clients_require_mod = false\n${extra}`;
export function fakeMod(dir, { name = "Mod", version = "1.0", files = {}, extra = "" } = {}) {
    write(path.join(dir, "modinfo.lua"), info(name, version, extra));
    for (const [rel, text] of Object.entries(files)) write(path.join(dir, rel), text);
}

let pass = 0, fail = 0;
export async function test(name, fn) {
    try {
        await fn();
        pass++;
    } catch (err) {
        fail++;
        console.error(`FALHOU: ${name}\n   ${String(err?.stack ?? err).split("\n").slice(0, 5).join("\n   ")}`);
    }
}
export function ok(v, msg = "esperado verdadeiro") { if (!v) throw new Error(msg); return v; }
// a ordem das chaves não importa
const flat = (v) => JSON.stringify(v, (_, x) => (x && typeof x === "object" && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort()) : x));
export function eq(got, want, msg = "") {
    if (flat(got) !== flat(want)) throw new Error(`${msg}\n   esperado: ${JSON.stringify(want)}\n   obtido:   ${JSON.stringify(got)}`);
}
export async function fails(fn, re) {
    try { await fn(); } catch (err) {
        if (!re.test(String(err?.message ?? err))) throw new Error(`erro diferente do esperado: ${err?.message ?? err}`);
        return;
    }
    throw new Error("deveria ter recusado: " + re);
}
export function done(label) {
    fs.rmSync(TMP, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
    console.log(`${label}: ${pass} passaram, ${fail} falharam`);
    process.exit(fail ? 1 : 0);
}
