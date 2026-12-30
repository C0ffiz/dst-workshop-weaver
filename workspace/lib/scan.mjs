// scan.mjs — lê o código dos mods instalados (sem rodar nada) e responde:
//   o que cada mod altera no jogo, com arquivo e linha  → state/mods/<mod>/structure.json e STRUCTURE.md
//   quem mexe no mesmo lugar e quem faz coisa parecida  → state/shared/mods-index.json (o jogo lê)
// É leitura por padrão de texto: acha o caso comum, não prova nada. Mods de
// ai/excluded-mods.json nunca são abertos.

import fs from "node:fs";
import path from "node:path";
import { tr } from "./lang.mjs";
import * as S from "./store.mjs";
import { listZip } from "./zip.mjs";

const SELF = path.basename(S.ROOT);
const MAX_FILE = 2 * 1024 * 1024;
const VERSION = 4; // mude quando a análise mudar: invalida o que está guardado

// apaga comentários sem mexer no número das linhas
export function stripComments(src) {
    return src
        .replace(/--\[(=*)\[[\s\S]*?\]\1\]/g, (m) => m.replace(/[^\n]/g, " "))
        .replace(/("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|--[^\n]*/g, (m, str) => str ?? "");
}

const STR = `\\s*\\(?\\s*["']([^"'\\n]+)["']`;
const HOOKS = [
    ["components", new RegExp(`AddComponentPostInit${STR}`, "g")],
    ["classes", new RegExp(`Add(?:Global)?ClassPostConstruct${STR}`, "g")],
    ["prefabs", new RegExp(`AddPrefabPostInit${STR}`, "g")],
    ["recipes", new RegExp(`Add(?:Character)?Recipe(?:2|PostInit)?${STR}`, "g")],
    ["stategraphs", new RegExp(`AddStategraph(?:PostInit|State|Event|ActionHandler)${STR}`, "g")],
    ["brains", new RegExp(`AddBrainPostInit${STR}`, "g")],
    ["rpc", /AddModRPCHandler\s*\(\s*["']([^"'\n]+)["']\s*,\s*["']([^"'\n]+)["']/g],
    ["keys", /AddKey(?:Up|Down)Handler\s*\(\s*(?:GLOBAL\s*\.\s*|_G\s*\.\s*)?(KEY_\w+)/g],
];

// custo que vale olhar primeiro numa investigação de desempenho
const COST = [
    [/\bFindEntities\s*\(/g, "FindEntities"],
    [/\bDoPeriodicTask\s*\(/g, "DoPeriodicTask"],
    [/\bOnUpdate\b|\bStartUpdating\b|\bOnWallUpdate\b/g, "OnUpdate"],
];

// mods que costumam fazer a mesma coisa. Só o nome e o começo da descrição contam.
const TOPICS = [
    [() => tr("minimapa na tela"), /mini ?map/i],
    [() => tr("barra de vida dos inimigos"), /health ?bar|barra(s)? de vida|epic health/i],
    [() => tr("procurar itens em baús"), /finder|chest (memory|search)|find items?|buscador/i],
    [() => tr("empilhar ou organizar baús"), /quick ?stack|auto ?sort|organi[sz]e (container|chest)|stack to (nearby )?chest/i],
    [() => tr("mostrar alcance de ataque"), /attack range|range indicator|true range|攻击范围/i],
    [() => tr("ações automáticas em fila"), /action ?queue|auto ?(actions?|collect|work)/i],
    [() => tr("números e detalhes do jogo na tela"), /\binsight\b|show ?me\b|combined status|extended indicators/i],
    [() => tr("planejar construções"), /geometric|base ?projection|placement|blueprint planner/i],
    [() => tr("luz automática"), /auto[- ]?(equip)?[- ]?(light|lantern|torch)/i],
    [() => tr("avisos de chefes e eventos"), /boss (timer|calendar|tracker)|event timer|attack warning|hound(ed)? (timer|warning)/i],
    [() => tr("posição dos outros jogadores no mapa"), /global ?(positions?|player)|shared map/i],
    [() => tr("trocar equipamento rápido"), /equipment (switch|control)|quick ?equip|slot ?keeper|item slot/i],
    [() => tr("mais quadros por segundo"), /\bfps\b|performance|optimi[sz]/i],
    [() => tr("câmera livre"), /camera|zoom/i],
];

let gameScripts = null;
// arquivos do próprio jogo: um mod com o mesmo caminho em scripts/ troca o original
function gameFiles() {
    if (gameScripts) return gameScripts;
    gameScripts = new Set();
    try {
        for (const e of listZip(path.join(S.MODS_DIR, "..", "data", "databundles", "scripts.zip"))) {
            if (e.name.endsWith(".lua")) gameScripts.add(e.name.replace(/^\/?(scripts\/)?/, ""));
        }
    } catch { /* sem o jogo ao lado: só não detecta trocas */ }
    return gameScripts;
}

function luaFiles(dir) {
    const out = [];
    (function walk(rel) {
        for (const d of fs.readdirSync(path.join(dir, rel), { withFileTypes: true })) {
            const r = rel ? rel + "/" + d.name : d.name;
            if (d.name === ".git" || d.name === "node_modules") continue;
            if (d.isDirectory()) walk(r);
            else if (d.isFile() && d.name.endsWith(".lua")) {
                const st = fs.statSync(path.join(dir, r));
                out.push({ rel: r, size: st.size, mtime: Math.floor(st.mtimeMs) });
            }
        }
    })("");
    return out.sort((a, b) => (a.rel < b.rel ? -1 : 1));
}

const field = (text, name) => {
    const m = new RegExp(`^\\s*(?:local\\s+)?${name}\\s*=\\s*(?:\\[\\[([\\s\\S]*?)\\]\\]|"((?:\\\\.|[^"\\\\])*)"|'((?:\\\\.|[^'\\\\])*)')`, "m").exec(text);
    return m ? (m[1] ?? m[2] ?? m[3]).replace(/\\n/g, "\n").replace(/\\(.)/g, "$1") : "";
};
// o nome do mod fica sem recuo; dentro das opções também há `name = "…"`
function titleOf(text) {
    const top = text.split(/^\s*configuration_options\s*=/m)[0];
    return field(top.replace(/^[ \t]+name\s*=/gm, "_ ="), "name").trim();
}
const flag = (text, name) => new RegExp(`^\\s*${name}\\s*=\\s*true\\b`, "m").test(text);

export function scanMod(mod, { force = false } = {}) {
    S.assertAllowed(mod);
    const dir = S.modDir(mod);
    if (!dir) throw new Error(`não achei os arquivos de ${mod}`);
    const list = luaFiles(dir);
    const signature = VERSION + ":" + list.map((f) => `${f.rel},${f.size},${f.mtime}`).join(";");
    const rel = path.join("mods", S.safeKey(mod), "structure.json");
    const old = S.readJson(rel, null);
    if (!force && old?.signature === signature) return old;

    const info = fs.readFileSync(path.join(dir, "modinfo.lua"), "utf8");
    const hooks = {}, cost = [], imports = [];
    const add = (cat, target, where) => {
        const c = (hooks[cat] ??= {});
        (c[target] ??= []).length < 6 && c[target].push(where);
    };
    let lines = 0;
    for (const f of list) {
        if (f.rel === "modinfo.lua" || f.size > MAX_FILE) continue;
        const src = stripComments(fs.readFileSync(path.join(dir, f.rel), "utf8"));
        const starts = [0];
        for (let i = src.indexOf("\n"); i >= 0; i = src.indexOf("\n", i + 1)) starts.push(i + 1);
        lines += starts.length;
        const lineOf = (at) => {
            let lo = 0, hi = starts.length - 1;
            while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (starts[mid] <= at) lo = mid; else hi = mid - 1; }
            return lo + 1;
        };
        for (const [cat, re] of HOOKS) for (const m of src.matchAll(re)) add(cat, m[2] ? `${m[1]}:${m[2]}` : m[1], `${f.rel}:${lineOf(m.index)}`);
        for (const [re, what] of COST) for (const m of src.matchAll(re)) if (cost.length < 60) cost.push(`${what} ${f.rel}:${lineOf(m.index)}`);
        for (const m of src.matchAll(/\bmodimport\s*\(?\s*["']([^"'\n]+)["']/g)) imports.push(m[1]);
        const inner = /^scripts\/(.+)$/.exec(f.rel)?.[1];
        if (inner && gameFiles().has(inner)) add("files", inner, f.rel);
    }
    const s = {
        mod, signature, ts: S.now(),
        title: titleOf(info) || mod, version: field(info, "version"), author: field(info, "author"),
        description: field(info, "description").slice(0, 400),
        client_only: flag(info, "client_only_mod"), all_clients: flag(info, "all_clients_require_mod"),
        dir: path.relative(path.join(S.MODS_DIR, ".."), dir).replaceAll("\\", "/"),
        entry: ["modmain.lua", "modworldgenmain.lua", "modservercreationmain.lua"].filter((n) => list.some((f) => f.rel === n)),
        imports, lua_files: list.length, lua_lines: lines,
        prefabs: list.filter((f) => f.rel.startsWith("scripts/prefabs/")).map((f) => f.rel.slice(16, -4)),
        hooks, cost,
    };
    S.withLock(() => {
        S.writeJson(rel, s);
        S.writeText(path.join("mods", S.safeKey(mod), "STRUCTURE.md"), structureMd(s));
    });
    return s;
}

const HOOK_TITLE = {
    files: "Troca arquivos do jogo", components: "Altera componentes", classes: "Altera telas e widgets", prefabs: "Altera prefabs",
    recipes: "Receitas", stategraphs: "Stategraphs", brains: "Comportamento de criaturas", rpc: "RPC", keys: "Teclas fixas",
};

function structureMd(s) {
    let md = `# Estrutura: ${s.title}\n\n> Gerado por \`ww scan\`. Aponta onde olhar; confirme no código.\n\n`
        + `- pasta: \`${s.dir}\` · versão ${s.version || "?"} · ${s.client_only ? "só cliente" : s.all_clients ? "servidor e todos os jogadores" : "servidor"}\n`
        + `- entrada: ${s.entry.join(", ") || "nenhuma"}${s.imports.length ? ` · modimport: ${s.imports.join(", ")}` : ""}\n`
        + `- ${s.lua_files} arquivos Lua, ${s.lua_lines} linhas\n`;
    for (const [cat, title] of Object.entries(HOOK_TITLE)) {
        const h = Object.entries(s.hooks[cat] ?? {});
        if (h.length === 0) continue;
        md += `\n## ${title}\n\n` + h.slice(0, 80).map(([t, at]) => `- \`${t}\` ${at.join(", ")}\n`).join("");
    }
    if (s.prefabs.length) md += `\n## Prefabs próprios\n\n${s.prefabs.slice(0, 80).join(", ")}\n`;
    if (s.cost.length) md += `\n## Trechos que rodam muito (olhe primeiro se estiver pesado)\n\n${s.cost.map((c) => `- ${c}\n`).join("")}`;
    return md;
}

export function scanAll({ force = false, log = () => {} } = {}) {
    const snap = S.readJson("shared/last-snapshot.json", null);
    const titles = new Map((snap?.mods || []).map((m) => [m.name, m.title]));
    const mods = {}, all = [];
    let failed = 0;
    for (const name of S.installedMods()) {
        if (name === SELF || name.startsWith("wwb-")) continue;
        try {
            const s = scanMod(name, { force });
            const hooks = {};
            for (const [cat, h] of Object.entries(s.hooks)) hooks[cat] = Object.keys(h).slice(0, 200);
            // o título do jogo vale mais: muitos modinfo montam o nome por idioma
            const title = titles.get(name) || s.title;
            mods[name] = { title, hooks };
            all.push({ name, title, description: s.description });
        } catch (err) {
            failed++;
            log(`${name}: ${err?.message ?? err}`);
        }
    }
    const duplicates = findDuplicates(all);
    S.withLock(() => {
        S.writeJson("shared/mods-index.json", { updated: S.now(), mods, duplicates });
        S.regenerateModIndex();
    });
    return { mods: all.length, failed, duplicates: duplicates.length };
}

export function findDuplicates(all) {
    const out = [];
    const same = new Map();
    for (const m of all) {
        const k = m.title.normalize("NFD").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, "");
        if (k) same.set(k, [...(same.get(k) ?? []), m]);
    }
    for (const g of same.values()) if (g.length > 1) out.push({ name: g[0].title, mods: g.map((m) => m.name), reason: tr("O mesmo nome em pastas diferentes: provavelmente é o mesmo mod duas vezes.") });
    for (const [label, re] of TOPICS) {
        const name = label();
        const hit = all.filter((m) => re.test(m.title) || re.test(m.description.slice(0, 160)));
        // nome igual ao de outro grupo já listado não precisa aparecer de novo
        if (hit.length > 1 && hit.length <= 8 && !out.some((d) => d.mods.length === hit.length && hit.every((m) => d.mods.includes(m.name)))) {
            out.push({ name, mods: hit.map((m) => m.name), reason: tr("Pelo nome ou pela descrição, estes mods fazem coisa parecida. Compare e veja se precisa de todos.") });
        }
    }
    return [...S.duplicateFeatures(), ...out];
}
