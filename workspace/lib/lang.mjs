// lang.mjs — textos do companheiro no idioma do jogador, com os mesmos arquivos do jogo
// (scripts/ww_lang/<código>.lua). A chave é o texto em português, por extenso dentro de tr("…").

import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import * as S from "./store.mjs";

const DIR = path.join(S.ROOT, "scripts", "ww_lang");
const ENTRY = /^\s*\["((?:\\.|[^"\\])*)"\]\s*=\s*"((?:\\.|[^"\\])*)",?\s*$/;
const raw = (s) => JSON.parse(`"${s}"`); // \n, \" e \\ valem igual em Lua e JSON

export const codes = () => fs.readdirSync(DIR).filter((f) => f.endsWith(".lua")).map((f) => f.slice(0, -4)).sort();

export function readLang(code) {
    const out = new Map();
    let text;
    try { text = fs.readFileSync(path.join(DIR, code + ".lua"), "utf8"); } catch { return out; }
    for (const line of text.split(/\r?\n/)) {
        const m = ENTRY.exec(line);
        if (m) out.set(raw(m[1]), raw(m[2]));
    }
    return out;
}

// muita gente deixa o Windows em inglês e a Steam na própria língua, e o jogo segue a Steam
const STEAM = { brazilian: "pt", portuguese: "pt", spanish: "es", latam: "es", french: "fr", german: "de", italian: "it", polish: "pl", russian: "ru", koreana: "ko", schinese: "zh", tchinese: "zht" };
let steam;
function steamLang() {
    if (steam !== undefined) return steam;
    steam = null;
    if (process.platform === "win32") {
        try {
            const out = execFileSync("reg", ["query", "HKCU\\Software\\Valve\\Steam", "/v", "Language"], { encoding: "utf8", windowsHide: true, stdio: ["ignore", "pipe", "ignore"] });
            steam = STEAM[/REG_SZ\s+(\w+)/.exec(out)?.[1]] ?? null;
        } catch { /* sem Steam */ }
    }
    return steam;
}

// idioma do jogo, que ele conta ao abrir; antes disso, o da Steam ou o do Windows
export function playerLang() {
    const known = new Set(["pt", ...codes()]);
    const pick = (c) => {
        const s = String(c ?? "").toLowerCase().replace("-", "_");
        if (/^zh_(tw|hk|mo|hant)/.test(s)) return "zht";
        return known.has(s) ? s : known.has(s.split("_")[0]) ? s.split("_")[0] : null;
    };
    return pick(process.env.WW_LANG) ?? pick(S.readJson("shared/player.json", null)?.lang) ?? steamLang()
        ?? pick(Intl.DateTimeFormat().resolvedOptions().locale) ?? "en";
}

const loaded = new Map();
const table = (code) => { if (!loaded.has(code)) loaded.set(code, readLang(code)); return loaded.get(code); };

export function tr(key, ...args) {
    const code = playerLang();
    const s = (code !== "pt" && (table(code).get(key) || table("en").get(key))) || key;
    return s.replace(/\{(\d)\}/g, (_, n) => String(args[n - 1]));
}

// ---------------------------------------------------------------- manutenção

// todos os textos que o código usa, no jogo e aqui
export function usedKeys() {
    const keys = new Set();
    const RE = /\btr\("((?:\\.|[^"\\])*)"/g;
    const scan = (dir, ext) => {
        for (const d of fs.readdirSync(dir, { withFileTypes: true })) {
            const p = path.join(dir, d.name);
            if (d.isDirectory()) { if (d.name !== "ww_lang" && d.name !== "bin") scan(p, ext); }
            else if (d.name.endsWith(ext) && !/^(ww_)?lang\./.test(d.name)) for (const m of fs.readFileSync(p, "utf8").matchAll(RE)) if (m[1] !== "…") keys.add(raw(m[1]));
        }
    };
    scan(path.join(S.ROOT, "scripts"), ".lua");
    scan(path.join(S.ROOT, "workspace"), ".mjs");
    return [...keys];
}

const marks = (s) => [...s.matchAll(/\{\d\}/g)].map((m) => m[0]).sort().join("");

export function checkLang(code) {
    const have = readLang(code), used = usedKeys();
    return {
        total: used.length,
        missing: used.filter((k) => !have.get(k)),
        extra: [...have.keys()].filter((k) => !used.includes(k)),
        broken: used.filter((k) => have.get(k) && marks(have.get(k)) !== marks(k)),
    };
}

// (re)escreve o arquivo na ordem do código: guarda o que já existe, tira o que saiu do
// código e deixa vazio o que falta, com o inglês ao lado. Vazio vale como não traduzido.
export function writeLang(code, extra = new Map()) {
    const have = new Map([...readLang(code), ...extra]), en = readLang("en");
    const lines = usedKeys().map((k) => {
        const v = have.get(k) || "";
        return `    [${JSON.stringify(k)}] = ${JSON.stringify(v)},${v || !en.get(k) ? "" : ` -- en: ${JSON.stringify(en.get(k)).slice(1, -1)}`}`;
    });
    fs.mkdirSync(DIR, { recursive: true });
    fs.writeFileSync(path.join(DIR, code + ".lua"), `-- Translation: ${code}. Edit only the text on the right and keep {1}, {2}…; their order may change.\n-- Check it with: node workspace/ww.mjs lang ${code}\nreturn {\n${lines.join("\n")}\n}\n`, "utf8");
}
