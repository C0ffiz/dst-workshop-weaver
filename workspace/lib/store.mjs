// store.mjs — estado do Workshop Weaver no disco (state/), e onde está o jogo.
// Contrato dos arquivos: docs/BRIDGE-PROTOCOL.md. Sem dependências externas.
// Caminho de state/: ao lado de workspace/, ou WW_STATE_DIR (útil nos testes).
// O que passa entre o jogo e o companheiro fica fora daqui: veja "arquivos do jogo" abaixo.

import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import crypto from "node:crypto";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const ROOT = path.resolve(__dirname, "..", "..");
export const WW_VERSION = (() => {
    try { return /^version = "([^"]+)"/m.exec(fs.readFileSync(path.join(ROOT, "modinfo.lua"), "utf8"))[1]; } catch { return "?"; }
})();
export const STATE = process.env.WW_STATE_DIR
    ? path.resolve(process.env.WW_STATE_DIR)
    : path.join(ROOT, "state");

export const now = () => Math.floor(Date.now() / 1000);
export const stampIso = () => new Date().toISOString().slice(0, 19).replace("T", " ");

// ---------- onde está o jogo ----------------------------------------------------
// O companheiro mora numa pasta só dele. O instalador anota o lugar do jogo em
// state/game.json; sem isso, procura nas bibliotecas da Steam.

const GAME = "Don't Starve Together";
const isGame = (dir) => Boolean(dir) && fs.existsSync(path.join(dir, "mods")) && fs.existsSync(path.join(dir, "data"));

export function steamLibraries() {
    const home = os.homedir(), roots = [];
    if (process.platform === "win32") {
        for (const [key, name] of [["HKCU\\Software\\Valve\\Steam", "SteamPath"], ["HKLM\\SOFTWARE\\WOW6432Node\\Valve\\Steam", "InstallPath"]]) {
            try {
                const out = execFileSync("reg", ["query", key, "/v", name], { encoding: "utf8", windowsHide: true, stdio: ["ignore", "pipe", "ignore"] });
                const v = /REG_\w+\s+(.+?)\s*$/m.exec(out)?.[1];
                if (v) roots.push(path.resolve(v));
            } catch { /* sem Steam nesta chave */ }
        }
        roots.push("C:\\Program Files (x86)\\Steam");
    } else {
        roots.push(path.join(home, ".steam", "steam"), path.join(home, ".local", "share", "Steam"), path.join(home, ".var", "app", "com.valvesoftware.Steam", ".local", "share", "Steam"),
            path.join(home, "Library", "Application Support", "Steam"));
    }
    const out = [];
    for (const r of roots) {
        out.push(r);
        try {
            for (const m of fs.readFileSync(path.join(r, "steamapps", "libraryfolders.vdf"), "utf8").matchAll(/"path"\s+"([^"]+)"/g)) out.push(path.resolve(m[1].replaceAll("\\\\", "\\")));
        } catch { /* só esta */ }
    }
    return [...new Set(out)].filter((d) => fs.existsSync(d));
}

// o registro guarda o caminho todo em minúsculas
const asOnDisk = (dir) => { try { return fs.realpathSync.native(dir); } catch { return dir; } };
export function findGame() { const dir = lookForGame(); return dir && asOnDisk(dir); }
function lookForGame() {
    // quem desenvolve o Weaver abre o companheiro de dentro da pasta mods
    const above = path.resolve(ROOT, "..", "..");
    if (path.basename(path.dirname(ROOT)).toLowerCase() === "mods" && isGame(above)) return above;
    try {
        const { dir } = JSON.parse(fs.readFileSync(path.join(STATE, "game.json"), "utf8"));
        if (isGame(dir)) return path.resolve(dir);
    } catch { /* ainda não anotado */ }
    return steamLibraries().map((l) => path.join(l, "steamapps", "common", GAME)).find(isGame) ?? null;
}

// pasta mods/ do jogo e a da Steam, onde fica a maior parte dos mods do Workshop.
// As duas podem ser trocadas nos testes.
export const GAME_ROOT = process.env.WW_MODS_DIR ? path.resolve(process.env.WW_MODS_DIR, "..") : findGame();
export const MODS_DIR = path.resolve(process.env.WW_MODS_DIR || path.join(GAME_ROOT ?? path.join(ROOT, ".."), "mods"));
export const STEAM_DIR = path.resolve(process.env.WW_STEAM_MODS_DIR
    || path.join(MODS_DIR, "..", "..", "..", "workshop", "content", "322330"));

// o próprio Weaver, com o nome de pasta que tiver
export const isWeaver = (dir) => { try { return /^name = "Workshop Weaver"/m.test(fs.readFileSync(path.join(dir, "modinfo.lua"), "utf8")); } catch { return false; } };

const FOLDER_OK = /^[^\\/:*?"<>|\x00-\x1f]+$/;

// onde os arquivos de um mod estão no disco, ou null
export function modDir(name) {
    name = String(name ?? "");
    if (!FOLDER_OK.test(name) || name === "." || name === "..") return null;
    const here = path.join(MODS_DIR, name);
    if (fs.existsSync(path.join(here, "modinfo.lua"))) return here;
    const id = /^workshop-(\d+)$/.exec(name)?.[1];
    if (id) {
        const steam = path.join(STEAM_DIR, id);
        if (fs.existsSync(path.join(steam, "modinfo.lua"))) return steam;
    }
    return null;
}

export function installedMods() {
    const out = new Set();
    const list = (dir) => { try { return fs.readdirSync(dir, { withFileTypes: true }); } catch { return []; } };
    for (const d of list(MODS_DIR)) if (d.isDirectory()) out.add(d.name);
    for (const d of list(STEAM_DIR)) if (d.isDirectory() && /^\d+$/.test(d.name)) out.add("workshop-" + d.name);
    return [...out].filter((n) => !isExcluded(n) && modDir(n)).sort();
}

// ---------- mods que as IAs não podem ler (ai/excluded-mods.json) --------------

let excludedCache = null;
export function excludedMods() {
    if (excludedCache) return excludedCache;
    let list = [];
    try {
        list = JSON.parse(fs.readFileSync(path.join(ROOT, "ai", "excluded-mods.json"), "utf8")).mods || [];
    } catch { /* sem lista: nada excluído */ }
    excludedCache = new Set(list.map(String));
    return excludedCache;
}
export const isExcluded = (mod) => excludedMods().has(String(mod ?? ""));
export function assertAllowed(mod) {
    if (isExcluded(mod)) throw new Error(`o autor de ${mod} não permite que IAs leiam este mod (ai/excluded-mods.json)`);
    return mod;
}

// ---------- trava entre processos ----------------------------------------------
// O daemon, a CLI e um servidor MCP por IA podem escrever ao mesmo tempo. Tudo
// que lê, muda e grava passa por aqui. fn precisa ser síncrona.

const sleepSync = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
let lockDepth = 0;

export function pidAlive(pid) {
    if (pid === process.pid) return true;
    try { process.kill(pid, 0); return true; } catch (err) { return err.code === "EPERM"; }
}

// quem segurava morreu no meio? A trava guarda o pid; vazia, só a idade diz.
function lockIsOrphan(p) {
    try {
        const pid = Number(fs.readFileSync(p, "utf8"));
        return (pid > 0 && !pidAlive(pid)) || Date.now() - fs.statSync(p).mtimeMs > 10000;
    } catch { return false; /* acabou de sumir */ }
}

export function withLock(fn) {
    if (lockDepth > 0) return fn();
    const p = path.join(STATE, "shared", ".lock");
    fs.mkdirSync(path.dirname(p), { recursive: true });
    const start = Date.now();
    for (;;) {
        try {
            fs.writeFileSync(p, String(process.pid), { flag: "wx" });
            break;
        } catch (err) {
            if (!["EEXIST", "EPERM", "EACCES", "EBUSY"].includes(err.code)) throw err;
            if (lockIsOrphan(p)) try { fs.unlinkSync(p); } catch { /* outro processo limpou */ }
            if (Date.now() - start > 15000) throw new Error("a pasta state/ está ocupada por outro processo");
            sleepSync(15);
        }
    }
    lockDepth++;
    try {
        return fn();
    } finally {
        lockDepth--;
        try { fs.unlinkSync(p); } catch { /* já saiu */ }
    }
}

// no Windows, trocar um arquivo que o jogo está lendo falha por um instante
function replaceFile(tmp, p) {
    for (let i = 0; ; i++) {
        try {
            fs.renameSync(tmp, p);
            return;
        } catch (err) {
            if (i >= 20 || !["EPERM", "EACCES", "EBUSY"].includes(err.code)) {
                try { fs.unlinkSync(tmp); } catch { /* nada */ }
                throw err;
            }
            sleepSync(10);
        }
    }
}

// ---------- arquivos do jogo ------------------------------------------------------
// O motor só deixa um mod gravar em client_save/unsafedata, na pasta de documentos,
// e sem subpastas. Por isso o que o JOGO grava mora lá, com o caminho achatado, e o
// resto mora em state/. Do que ele LÊ de nós, uma cópia vai para lá também: na pasta
// de um mod que veio pela Steam, ele não enxerga arquivos que aparecem depois.
// Mesmas duas tabelas de scripts/ww_util.lua.

const GAME_FILE = /^(catalog\.json|catalog\.bak\.json|settings\.json|game\/outbox\.jsonl|game\/seen\.json|perf\/.+|log\/crashes\.jsonl|log\/game-errors\.log|dev\/response\.json)$/;
const FOR_GAME = ["game/inbox.json", "shared/board.json", "shared/index.json", "shared/mods-index.json", "shared/branch-view.json", "shared/workshop-search.json", "shared/workshop-action.json", "dev/request.json"];
// o motor só aceita gravar .json, .txt e .xml
const flat = (rel) => "weaver." + rel.replaceAll("/", ".") + (rel.endsWith(".json") ? "" : ".txt");

// a pasta Documentos pode ter sido movida (OneDrive, outro disco)
let docs = null;
export function kleiDirs() {
    if (docs) return docs;
    const home = os.homedir();
    const list = [path.join(home, "Documents"), path.join(home, "OneDrive", "Documents"), path.join(home, "OneDrive", "Documentos"), path.join(home, "Documentos")]
        .map((d) => path.join(d, "Klei"));
    if (process.platform === "win32") {
        try {
            const out = execFileSync("reg", ["query", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders", "/v", "Personal"], { encoding: "utf8", windowsHide: true, stdio: ["ignore", "pipe", "ignore"] });
            const v = /REG_\w+\s+(.+?)\s*$/m.exec(out)?.[1]?.replace(/%([^%]+)%/g, (m, n) => process.env[n] ?? m);
            if (v) list.unshift(path.join(v, "Klei"));
        } catch { /* fica com os lugares comuns */ }
    }
    list.push(path.join(home, ".klei"), path.join(home, "Library", "Application Support", "Klei"));
    docs = [...new Set(list)].map((d) => path.join(d, "DoNotStarveTogether")).filter((d) => fs.existsSync(d));
    return docs;
}

const mtime = (p) => { try { return fs.statSync(p).mtimeMs; } catch { return 0; } };

// Cada conta da Steam tem a sua pasta: vale a que o Weaver usou por último e, antes
// do primeiro uso, a do último jogo. null se o jogo nunca rodou aqui.
let gameDirCache = { at: 0, dir: null };
export function gameDir() {
    if (process.env.WW_GAME_DIR) return path.resolve(process.env.WW_GAME_DIR);
    if (process.env.WW_STATE_DIR) return path.join(STATE, "unsafedata");
    if (Date.now() - gameDirCache.at < 10000) return gameDirCache.dir;
    let best = null, top = [0, 0];
    for (const root of kleiDirs()) {
        for (const d of fs.readdirSync(root, { withFileTypes: true })) {
            const dir = path.join(root, d.name, "client_save", "unsafedata");
            if (!d.isDirectory() || !fs.existsSync(dir)) continue;
            const rank = [mtime(path.join(dir, flat("game/outbox.jsonl"))), mtime(path.join(root, d.name, "client_save", "modindex"))];
            if (!best || rank[0] > top[0] || (rank[0] === top[0] && rank[1] > top[1])) [best, top] = [dir, rank];
        }
    }
    gameDirCache = { at: Date.now(), dir: best };
    return best;
}

export function statePath(...parts) {
    const rel = parts.join("/").replaceAll("\\", "/");
    if (!GAME_FILE.test(rel)) return path.join(STATE, ...parts);
    return path.join(gameDir() ?? path.join(STATE, "unsafedata"), flat(rel));
}

// nomes dos arquivos do jogo dentro de rel (ex.: perf/sessions). O jogo não apaga
// arquivos, só esvazia: os vazios somem aqui.
export function gameFiles(rel) {
    const dir = gameDir(), start = "weaver." + rel.replaceAll("/", ".") + ".";
    if (!dir || !fs.existsSync(dir)) return [];
    return fs.readdirSync(dir).filter((f) => f.startsWith(start) && !f.endsWith(".tmp")).filter((f) => {
        const p = path.join(dir, f);
        if (fs.statSync(p).size > 0) return true;
        if (Date.now() - mtime(p) > 60000) fs.rmSync(p, { force: true });
        return false;
    }).map((f) => f.slice(start.length)).sort();
}

// mesmo critério do ww_util.safe_key no lado Lua
export function safeKey(s) {
    s = String(s ?? "");
    let out = "";
    for (const ch of s) {
        const code = ch.codePointAt(0);
        if ((code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
            (code >= 97 && code <= 122) || code === 46 || code === 95 || code === 45) {
            out += ch;
        } else {
            for (const b of Buffer.from(ch, "utf8")) out += "_x" + b.toString(16).toUpperCase().padStart(2, "0");
        }
    }
    out = out.replace(/^\.+/, "").replace(/\.+$/, "");
    return out === "" ? "_" : out;
}

// nome curto e estável para textos sem nenhuma letra latina (中文, русский, 한국어)
export const nameHash = (s) => crypto.createHash("sha1").update(String(s)).digest("hex").slice(0, 6);

// ---------- JSON --------------------------------------------------------------

export function readJson(rel, fallback = null) {
    try {
        const text = fs.readFileSync(statePath(rel), "utf8");
        if (!text.trim()) return fallback;
        return JSON.parse(text);
    } catch {
        return fallback;
    }
}

function writeWhole(p, text) {
    fs.mkdirSync(path.dirname(p), { recursive: true });
    const tmp = `${p}.${process.pid}.tmp`;
    fs.writeFileSync(tmp, text, "utf8");
    replaceFile(tmp, p);
}

export function writeJson(rel, obj) {
    const text = JSON.stringify(obj) + "\n";
    writeWhole(statePath(rel), text);
    if (FOR_GAME.includes(rel)) toGame(rel, text);
}

// a cópia que o jogo lê. Sem o jogo ter rodado aqui, ainda não há para onde
function toGame(rel, text) {
    const dir = gameDir();
    if (dir) try { writeWhole(path.join(dir, flat(rel)), text); } catch { /* o jogo está lendo: vai na próxima */ }
}

// ao assumir, e quando o jogador troca de conta da Steam: a pasta muda, e com ela tudo que o jogo lê
// ao desinstalar: sem isto, o jogo acharia que o companheiro só está fechado
export function takeBack() {
    const dir = gameDir();
    if (dir) for (const rel of FOR_GAME) fs.rmSync(path.join(dir, flat(rel)), { force: true });
}

let given = null;
export function giveAll() {
    const dir = gameDir();
    if (!dir || dir === given) return false;
    given = dir;
    for (const rel of FOR_GAME) {
        const text = readText(rel);
        if (text) toGame(rel, text);
    }
    return true;
}

export function readJsonl(rel) {
    const out = [];
    try {
        const text = fs.readFileSync(statePath(rel), "utf8");
        for (const line of text.split("\n")) {
            const t = line.trim();
            if (!t) continue;
            try {
                const v = JSON.parse(t);
                if (v && typeof v === "object") out.push(v);
            } catch { /* linha inválida: ignora (igual ao lado Lua) */ }
        }
    } catch { /* arquivo ausente */ }
    return out;
}

export function appendJsonl(rel, obj) {
    const p = statePath(rel);
    fs.mkdirSync(path.dirname(p), { recursive: true });
    fs.appendFileSync(p, JSON.stringify(obj) + "\n", "utf8");
}

// ---------- linha do tempo com cadeia de hashes ----------

function stableStringify(v) {
    if (Array.isArray(v)) return "[" + v.map(stableStringify).join(",") + "]";
    if (v !== null && v !== undefined && typeof v === "object") {
        return "{" + Object.keys(v).sort()
            .map((k) => JSON.stringify(k) + ":" + stableStringify(v[k])).join(",") + "}";
    }
    return JSON.stringify(v);
}

export { stableStringify };

const EVENTS = "shared/events.jsonl";

function entryHash(prevHash, entry) {
    return crypto.createHash("sha256")
        .update(prevHash + "\n" + stableStringify(entry))
        .digest("hex");
}

// só as linhas inteiras do fim: a linha do tempo cresce para sempre
export function readJsonlTail(rel, bytes = 65536) {
    let fd;
    try {
        fd = fs.openSync(statePath(rel), "r");
        const size = fs.fstatSync(fd).size;
        const from = Math.max(0, size - bytes);
        const buf = Buffer.alloc(size - from);
        fs.readSync(fd, buf, 0, buf.length, from);
        let lines = buf.toString("utf8").split("\n");
        if (from > 0) lines = lines.slice(1);
        return lines.flatMap((l) => {
            try {
                const v = JSON.parse(l);
                return v && typeof v === "object" ? [v] : [];
            } catch { return []; }
        });
    } catch {
        return [];
    } finally {
        if (fd !== undefined) fs.closeSync(fd);
    }
}

export function lastEvent() {
    return readJsonlTail(EVENTS).at(-1) ?? readJsonl(EVENTS).at(-1) ?? null;
}

export const appendEvent = (...args) => withLock(() => appendEventNow(...args));
function appendEventNow(agent, kind, summary, ref = null) {
    const prev = lastEvent();
    const entry = {
        seq: prev ? prev.seq + 1 : 1,
        ts: now(),
        agent,
        kind,
        summary: String(summary ?? ""),
        ref: ref ?? null,
    };
    entry.hash = entryHash(prev ? prev.hash : "GENESIS", entry);
    appendJsonl(EVENTS, entry);
    return entry;
}

export function verifyChain() {
    const events = readJsonl(EVENTS);
    const breaks = [];
    let prevHash = "GENESIS";
    for (const e of events) {
        const { hash, ...rest } = e;
        if (hash !== entryHash(prevHash, rest)) {
            breaks.push({ seq: e.seq, reason: "hash não confere" });
        }
        prevHash = hash;
    }
    // seq contínua?
    for (let i = 0; i < events.length; i++) {
        if (events[i].seq !== i + 1) {
            breaks.push({ seq: events[i].seq, reason: `esperada seq ${i + 1}` });
        }
    }
    return { ok: breaks.length === 0, total: events.length, breaks };
}

export function tailEvents(n = 20) {
    return readJsonlTail(EVENTS, Math.max(65536, n * 600)).slice(-n);
}

// ---------- quadro compartilhado ----------

const BOARD = "shared/board.json";

export function readBoard() {
    return readJson(BOARD, { version: 1, seq: 0, updated: 0, tasks: {} });
}

const STATUS_TITLE = { in_progress: "Em andamento", planned: "A fazer", blocked: "Bloqueadas", done: "Prontas", cancelled: "Canceladas" };

function writeBoard(board) {
    board.seq = (board.seq || 0) + 1;
    board.updated = now();
    writeJson(BOARD, board);
    // a mesma informação em Markdown, para quem abre a pasta sem ferramenta
    let md = "# Quadro de tarefas\n\n> Gerado. Não edite: use ww_board_update (MCP) ou `node workspace/ww.mjs board`.\n";
    for (const [status, title] of Object.entries(STATUS_TITLE)) {
        const list = tasksArray(board, status);
        if (list.length === 0) continue;
        const shown = status === "done" || status === "cancelled" ? list.slice(0, 20) : list;
        md += `\n## ${title} (${list.length})\n\n`;
        for (const t of shown) {
            md += `- **${t.id}** ${t.title}${t.mod ? ` · \`${t.mod}\`` : ""}${t.owner ? ` · ${t.owner}` : ""}${t.summary ? `: ${t.summary}` : ""}\n`;
        }
    }
    writeText("shared/BOARD.md", md);
}

function nextTaskId(board) {
    let max = 0;
    for (const id of Object.keys(board.tasks || {})) {
        const m = /^T-(\d+)$/.exec(id);
        if (m) max = Math.max(max, Number(m[1]));
    }
    return `T-${String(max + 1).padStart(4, "0")}`;
}

// key: identifica o mesmo problema (ex.: a mesma queda). Com uma tarefa aberta
// de mesma key, anota nela em vez de abrir outra.
export const taskCreate = (args) => withLock(() => taskCreateNow(args));
function taskCreateNow({ title, body = "", kind = "other", mod = null, source = "companion", created_by = "companion", key = null }) {
    const board = readBoard();
    const same = key && Object.values(board.tasks).find((t) => t.key === key && t.status !== "done" && t.status !== "cancelled");
    if (same) {
        same.times = (same.times || 1) + 1;
        same.updated = now();
        writeBoard(board);
        return { ...same, repeated: true };
    }
    const id = nextTaskId(board);
    board.tasks[id] = {
        id,
        title: String(title ?? "sem título"),
        status: "planned",
        kind,
        source,
        owner: null,
        mod: mod ?? null,
        priority: 1,
        created: now(),
        updated: now(),
        created_by,
        summary: "",
        detail: String(body ?? ""),
        refs: [],
        notes: 0,
        ...(key ? { key } : {}),
    };
    writeBoard(board);
    appendJsonl("shared/board.log.jsonl", { ts: now(), kind: "create", id, by: created_by, title: board.tasks[id].title });
    appendEvent(created_by, "task.create", `${id} criada: ${board.tasks[id].title}`, id);
    return board.tasks[id];
}

const STATUS = new Set(["planned", "in_progress", "blocked", "done", "cancelled"]);

export const taskUpdate = (...args) => withLock(() => taskUpdateNow(...args));
function taskUpdateNow(id, patch, agent = "companion") {
    const board = readBoard();
    const t = board.tasks[id];
    if (!t) return null;
    // duas IAs não pegam a mesma tarefa: quem está com ela tem 2 h sem dar notícia
    const taking = (patch.owner ?? agent) !== t.owner && (patch.owner !== undefined || patch.status === "in_progress");
    if (taking && t.status === "in_progress" && t.owner && agent !== "user" && now() - t.updated < 7200) {
        throw new Error(`${id} já está com ${t.owner} (atualizada há ${Math.round((now() - t.updated) / 60)} min). Deixe uma nota com ww_board_note ou escolha outra.`);
    }
    if (patch.status === "in_progress" && patch.owner === undefined) patch = { ...patch, owner: agent };
    const changes = {};
    if (patch.status && STATUS.has(patch.status) && patch.status !== t.status) {
        t.status = patch.status;
        changes.status = patch.status;
    }
    if (patch.owner !== undefined && patch.owner !== t.owner) {
        t.owner = patch.owner;
        changes.owner = patch.owner;
    }
    if (patch.summary !== undefined && patch.summary !== t.summary) {
        t.summary = String(patch.summary);
        changes.summary = t.summary;
    }
    if (patch.refs !== undefined && Array.isArray(patch.refs)) {
        t.refs = patch.refs.map(String);
        changes.refs = t.refs.length;
    }
    t.updated = now();
    writeBoard(board);
    appendJsonl("shared/board.log.jsonl", { ts: now(), kind: "update", id, by: agent, changes });
    appendEvent(agent, "task.update", `${id} → ${t.status}${changes.owner ? ` (responsável: ${t.owner})` : ""}`, id);
    return t;
}

export function tasksArray(board, statusFilter) {
    const list = [];
    for (const [id, t] of Object.entries(board?.tasks || {})) {
        if (t && typeof t === "object" && (!statusFilter || t.status === statusFilter)) {
            list.push({ ...t, id });
        }
    }
    const order = { planned: 2, in_progress: 3, blocked: 4, done: 5, cancelled: 6 };
    list.sort((a, b) => (order[a.status] ?? 9) - (order[b.status] ?? 9) || (b.updated || 0) - (a.updated || 0));
    return list;
}

export function taskCounts(board) {
    const c = { total: 0, planned: 0, in_progress: 0, blocked: 0, done: 0, cancelled: 0 };
    for (const t of tasksArray(board)) {
        c.total++;
        c[t.status] = (c[t.status] || 0) + 1;
    }
    return c;
}

export const taskNote = (...args) => withLock(() => taskNoteNow(...args));
function taskNoteNow(id, agent, text) {
    if (!readBoard().tasks[id]) throw new Error(`tarefa ${id} não existe`);
    const p = path.join("shared", "tasks", safeKey(id) + ".md");
    const stamp = new Date().toISOString().slice(0, 16).replace("T", " ");
    appendText(p, `\n### [${agent}] ${stamp}\n\n${text}\n`);
    const board = readBoard();
    if (board.tasks[id]) {
        board.tasks[id].notes = (board.tasks[id].notes || 0) + 1;
        board.tasks[id].updated = now();
        writeBoard(board);
    }
}

// ---------- catálogo (compartilhado com o jogo, com rev) ----------

const CATALOG = "catalog.json";

// O jogo não grava de uma vez só: lido no meio, o arquivo vem cortado. Tomar isso
// por catálogo vazio e gravar por cima apagaria a organização do jogador.
export function catalogRead() {
    for (let i = 0; ; i++) {
        let text;
        try { text = fs.readFileSync(statePath(CATALOG), "utf8"); } catch (err) {
            if (err.code === "ENOENT") return { version: 1, rev: 0, updated: 0, mods: {}, groups: {}, tags: {} };
            text = "";
        }
        try { return JSON.parse(text); } catch { /* tenta de novo */ }
        if (i >= 20) throw new Error("não consegui ler a organização do jogador agora; tente de novo");
        sleepSync(25);
    }
}

// nome do grupo → id, criando o grupo se preciso (o jogo guarda o id nos mods)
function groupIds(cat, names) {
    cat.groups = cat.groups && !Array.isArray(cat.groups) ? cat.groups : {};
    return names.map(String).map((n) => {
        if (cat.groups[n]) return n;
        const found = Object.entries(cat.groups).find(([, g]) => String(g?.name ?? "").toLowerCase() === n.toLowerCase());
        if (found) return found[0];
        let id, i = Object.keys(cat.groups).length;
        do id = "g" + ++i; while (cat.groups[id]);
        cat.groups[id] = { name: n, order: i };
        return id;
    });
}

export const catalogUpdate = (mod, patch) => withLock(() => catalogUpdateNow(mod, patch));
function catalogUpdateNow(mod, patch) {
    const cat = catalogRead();
    const e = (cat.mods[mod] = cat.mods[mod] || { fav: false, tags: [], groups: [], order: 0, note: "", hidden: false });
    if (typeof patch.fav === "boolean") e.fav = patch.fav;
    if (typeof patch.hidden === "boolean") e.hidden = patch.hidden;
    if (Array.isArray(patch.tags)) e.tags = [...new Set(patch.tags.map(String))];
    if (Array.isArray(patch.groups)) e.groups = [...new Set(groupIds(cat, patch.groups))];
    if (typeof patch.note === "string") e.note = patch.note;
    cat.rev = (cat.rev || 0) + 1;
    cat.updated = now();
    writeJson(CATALOG, cat);
    appendEvent("companion", "catalog.update", `${mod}: etiquetas=${e.tags.length} grupos=${e.groups.length}`, mod);
    return e;
}

// Perfil sugerido por uma IA: só guarda; quem troca de conjunto é o jogador.
export const profileSave = (name, mods, by) => withLock(() => {
    const cat = catalogRead();
    cat.profiles = cat.profiles && !Array.isArray(cat.profiles) ? cat.profiles : {};
    const old = Object.entries(cat.profiles).find(([, p]) => String(p?.name ?? "").toLowerCase() === name.toLowerCase());
    if (old && old[1].by !== by) throw new Error(`já existe um perfil "${name}" que não é seu; use outro nome`);
    let id = old?.[0], i = 0;
    while (!id) { const k = "p" + ++i; if (!cat.profiles[k]) id = k; }
    cat.profiles[id] = { name, mods: [...new Set(mods)].sort(), by, updated: now() };
    cat.rev = (cat.rev || 0) + 1;
    cat.updated = now();
    writeJson(CATALOG, cat);
    appendEvent(by, "catalog.profile", `perfil "${name}" com ${mods.length} mods`);
    return id;
});

// ---------- agentes ----------

export const ensureAgent = (agent, tool = null) => withLock(() => ensureAgentNow(agent, tool));
function ensureAgentNow(agent, tool) {
    const rel = path.join("agents", safeKey(agent));
    const a = readJson(path.join(rel, "agent.json"), null) || { agent, first_seen: now(), last_seen: 0, tool: null, last_event: 0 };
    a.last_seen = now();
    if (tool) a.tool = tool;
    writeJson(path.join(rel, "agent.json"), a);
    return a;
}

// memória da própria IA (preferências, aprendizados). Só ela escreve aqui; as
// outras podem ler e deixar um adendo com ww_addenda_send.
export const agentMemoryList = (agent) => readJsonl(path.join("agents", safeKey(agent), "memory.jsonl"));

export function listAgents() {
    try {
        return fs.readdirSync(statePath("agents"))
            .map((d) => readJson(path.join("agents", d, "agent.json"), null))
            .filter(Boolean).sort((a, b) => b.last_seen - a.last_seen);
    } catch {
        return [];
    }
}

export const agentMemoryAppend = (agent, entry) => withLock(() => agentMemoryAppendNow(agent, entry));
function agentMemoryAppendNow(agent, entry) {
    ensureAgent(agent);
    const mem = readJsonl(path.join("agents", safeKey(agent), "memory.jsonl"));
    const item = {
        id: `A-${mem.length + 1}`,
        ts: now(),
        kind: entry.kind || "note",
        text: String(entry.text ?? ""),
        refs: entry.refs || [],
    };
    appendJsonl(path.join("agents", safeKey(agent), "memory.jsonl"), item);
    writeText(path.join("agents", safeKey(agent), "MEMORY.md"),
        `# Memória de ${agent}\n\n> Gerado. Só ${agent} acrescenta aqui (ww_agent_memory).\n\n`
        + [...mem, item].map((m) => `- **${m.id}** [${m.kind}] ${m.text}${m.refs?.length ? ` (${m.refs.join(", ")})` : ""}\n`).join(""));
    return item;
}

export function agentJournal(agent, kind, summary, ref = null) {
    ensureAgent(agent);
    appendJsonl(path.join("agents", safeKey(agent), "journal.jsonl"), { ts: now(), kind, summary, ref: ref ?? null });
}

// ---------- memória e funcionalidades por mod ----------

const MEMORY_KINDS = new Set(["fact", "decision", "howto", "warning", "structure"]);
const FEATURE_KINDS = new Set(["feature", "change", "fix", "bug", "note"]);

// uma IA só substitui o que ela mesma escreveu; no que é de outra, faz adendo
function checkLinks(list, agent, supersedes, addendum_for) {
    if (supersedes) {
        const old = list.find((m) => m.id === supersedes);
        if (!old) throw new Error(`${supersedes} não existe`);
        if (old.agent !== agent) throw new Error(`${supersedes} é de ${old.agent}. Use addendum_for: "${supersedes}" para acrescentar sem apagar.`);
    }
    if (addendum_for && !list.some((m) => m.id === addendum_for)) throw new Error(`${addendum_for} não existe`);
}

export const modMemoryAppend = (mod, entry) => withLock(() => modMemoryAppendNow(assertAllowed(mod), entry));
function modMemoryAppendNow(mod, { agent, kind = "fact", text, refs = [], supersedes = null, addendum_for = null }) {
    if (!MEMORY_KINDS.has(kind)) throw new Error(`kind inválido: ${kind}`);
    const mem = modMemoryList(mod);
    checkLinks(mem, agent, supersedes, addendum_for);
    const item = {
        id: `M-${mem.length + 1}`,
        agent,
        ts: now(),
        kind,
        text: String(text ?? ""),
        refs: refs.map(String),
        supersedes: supersedes ?? null,
        addendum_for: addendum_for ?? null,
    };
    appendJsonl(path.join("mods", safeKey(mod), "memory.jsonl"), item);
    appendEvent(agent, "memory.append", `memória de ${mod}: ${item.id} (${kind})`, `state/mods/${safeKey(mod)}/memory.jsonl#${item.id}`);
    regenerateModViews(mod);
    return item;
}

export function modMemoryList(mod) {
    return readJsonl(path.join("mods", safeKey(mod), "memory.jsonl"));
}

export const modFeatureAppend = (mod, entry) => withLock(() => modFeatureAppendNow(assertAllowed(mod), entry));
function modFeatureAppendNow(mod, { agent, kind = "feature", name, summary = "", detail = "", refs = [], tags = [], supersedes = null }) {
    if (!FEATURE_KINDS.has(kind)) throw new Error(`kind inválido: ${kind}`);
    const feats = modFeatureList(mod);
    checkLinks(feats, agent, supersedes, null);
    const item = {
        id: `F-${feats.length + 1}`,
        agent,
        ts: now(),
        kind,
        name: String(name ?? "sem nome"),
        summary: String(summary ?? ""),
        detail: String(detail ?? ""),
        refs: refs.map(String),
        tags: tags.map(String),
        supersedes: supersedes ?? null,
    };
    appendJsonl(path.join("mods", safeKey(mod), "features.jsonl"), item);
    appendEvent(agent, "features.append", `funcionalidade de ${mod}: ${item.id} ${item.name}`, `state/mods/${safeKey(mod)}/features.jsonl#${item.id}`);
    regenerateModViews(mod);
    regenerateFeatureConsolidation();
    return item;
}

export function modFeatureList(mod) {
    return readJsonl(path.join("mods", safeKey(mod), "features.jsonl"));
}

export function listModsWithData() {
    try {
        return fs.readdirSync(statePath("mods")).filter((d) => !d.startsWith("."));
    } catch {
        return [];
    }
}

// visões geradas (nunca editadas à mão): MEMORY.md e MODFEATURES.md por mod
export function regenerateModViews(mod) {
    const dir = safeKey(mod);
    const mem = modMemoryList(mod);
    const addendaOf = (id) => mem.filter((m) => m.addendum_for === id);
    const supersededBy = (id) => mem.find((m) => m.supersedes === id);

    let md = `# Memória — ${mod}\n\n> Gerado pelo companheiro. Não edite à mão: use ww_memory_append (MCP ou CLI).\n\n`;
    for (const m of mem) {
        if (m.addendum_for) continue;
        const status = supersededBy(m.id)
            ? `substituída por ${supersededBy(m.id).id}`
            : addendaOf(m.id).length > 0
                ? `adendos: ${addendaOf(m.id).map((a) => `${a.id} (${a.agent})`).join(", ")}`
                : "ativa";
        md += `- **${m.id}** [${m.kind}] ${m.text}${m.refs.length ? ` (${m.refs.join(", ")})` : ""} — _${m.agent}, ${status}_\n`;
        for (const a of addendaOf(m.id)) {
            md += `  - ↳ **${a.id}** adendo de ${a.agent}: ${a.text}\n`;
        }
    }
    writeText(path.join("mods", dir, "MEMORY.md"), md);

    const feats = modFeatureList(mod);
    let fd = `# Funcionalidades — ${mod}\n\n> Gerado pelo companheiro. Não edite à mão: use ww_features_append.\n\n`;
    for (const f of feats) {
        fd += `- **${f.id}** [${f.kind}] ${f.name} — ${f.summary || ""}${f.refs.length ? ` (${f.refs.join(", ")})` : ""} — _${f.agent}_\n`;
    }
    writeText(path.join("mods", dir, "MODFEATURES.md"), fd);
    regenerateModIndex();
}

// porta de entrada: uma linha por mod conhecido, para a IA abrir só o que precisa
export function regenerateModIndex() {
    const snap = readJson("shared/last-snapshot.json", null);
    const titles = new Map((snap?.mods || []).map((m) => [safeKey(m.name), m.title]));
    let md = "# Mods com informação guardada\n\n> Gerado. Uma linha por mod; abra só a pasta do que interessa.\n\n| pasta | mod | memória | funcionalidades | estrutura |\n|---|---|---|---|---|\n";
    for (const dir of listModsWithData()) {
        const s = readJson(path.join("mods", dir, "structure.json"), null);
        const n = readJsonl(path.join("mods", dir, "memory.jsonl")).length;
        const f = readJsonl(path.join("mods", dir, "features.jsonl")).length;
        md += `| \`${dir}\` | ${String(titles.get(dir) ?? s?.title ?? "").replaceAll("|", "/")} | ${n || ""} | ${f || ""} | ${s ? `${s.lua_files} arquivos, ${s.lua_lines} linhas` : ""} |\n`;
    }
    writeText("mods/INDEX.md", md);
}

// consolidação entre mods + candidatos a duplicação
export function regenerateFeatureConsolidation() {
    const all = [];
    for (const dir of listModsWithData()) {
        const raw = readJsonl(path.join("mods", dir, "features.jsonl"));
        const old = new Set(raw.map((f) => f.supersedes).filter(Boolean));
        const feats = raw.filter((f) => !old.has(f.id));
        if (feats.length > 0) all.push({ mod: dir, feats });
    }
    let md = "# Funcionalidades — todos os mods\n\n> Gerado pelo companheiro.\n\n";
    for (const { mod, feats } of all) {
        md += `## ${mod} (${feats.length})\n`;
        for (const f of feats) {
            md += `- [${f.kind}] **${f.name}** — ${f.summary || ""}\n`;
        }
        md += "\n";
    }
    writeText(path.join("shared", "MODFEATURES-ALL.md"), md);

    const byName = new Map();
    for (const { mod, feats } of all) {
        for (const f of feats) {
            const key = String(f.name).normalize("NFD").toLowerCase().replace(/[^a-z0-9]+/g, "");
            if (!key) continue;
            if (!byName.has(key)) byName.set(key, []);
            byName.get(key).push({ mod, f });
        }
    }
    const dups = [...byName.values()].filter((v) => new Set(v.map((x) => x.mod)).size > 1);
    let dd = "# Possíveis funcionalidades duplicadas\n\n> Mesmo nome normalizado em mods diferentes. Confirme antes de agir.\n\n";
    if (dups.length === 0) dd += "Nada detectado.\n";
    for (const group of dups) {
        dd += `- **${group[0].f.name}**\n`;
        for (const { mod, f } of group) {
            dd += `  - ${mod} · ${f.id} [${f.kind}] ${f.summary || ""}\n`;
        }
    }
    writeText(path.join("shared", "DUPLICATES.md"), dd);
    return dups.length;
}

// pares com o mesmo nome de funcionalidade, no formato que o jogo mostra
export function duplicateFeatures() {
    const by = new Map();
    for (const dir of listModsWithData()) {
        for (const f of readJsonl(path.join("mods", dir, "features.jsonl"))) {
            if (f.kind !== "feature") continue;
            const key = String(f.name).normalize("NFD").toLowerCase().replace(/[^a-z0-9]+/g, "");
            if (!key) continue;
            if (!by.has(key)) by.set(key, { name: f.name, mods: new Set() });
            by.get(key).mods.add(dir);
        }
    }
    return [...by.values()].filter((d) => d.mods.size > 1)
        .map((d) => ({ name: d.name, mods: [...d.mods], reason: "Uma IA registrou a mesma funcionalidade nos dois mods." }));
}

// ---------- adendos entre IAs (só cresce: a confirmação é uma linha nova) ----------

const ADDENDA = "shared/addenda.jsonl";

export const addendumSend = (args) => withLock(() => addendumSendNow(args));
function addendumSendNow({ from, to, file = null, entry = null, text }) {
    const all = readJsonl(ADDENDA).filter((x) => x.to);
    const item = { seq: all.length + 1, ts: now(), from, to: String(to), ref: { file, entry }, text: String(text) };
    appendJsonl(ADDENDA, item);
    appendEvent(from, "addenda.send", `adendo para ${item.to}: ${item.text.slice(0, 80)}`, `state/${ADDENDA}#${item.seq}`);
    return item;
}

export function addendaPending(agent) {
    const all = readJsonl(ADDENDA);
    const read = new Set(all.filter((x) => x.ack && x.by === agent).map((x) => x.ack));
    return all.filter((x) => x.to === agent && !read.has(x.seq));
}

export function addendaAck(agent) {
    return withLock(() => {
        const items = addendaPending(agent);
        for (const x of items) appendJsonl(ADDENDA, { ack: x.seq, by: agent, ts: now() });
        return items;
    });
}

// ---------- caixa de entrada e índice ----------

const INBOX = "game/inbox.json";

export function readInbox() {
    return readJson(INBOX, { hb: 0, seq: 0, items: [] });
}

// mods: a pasta mods/ mudou, e o jogo precisa relê-la. O nome de uma pasta diz
// qual mod mudou por dentro; se ele estiver em uso, o jogo oferece recarregar.
// hb não muda aqui: quem diz que o companheiro está vivo é só o companheiro.
export const inboxSend = (...args) => withLock(() => inboxSendNow(...args));
function inboxSendNow(kind, agent, text, task = null, { mods = false } = {}) {
    const inbox = readInbox();
    let max = inbox.seq || 0;
    for (const it of inbox.items) if (it.id > max) max = it.id;
    const id = max + 1;
    inbox.items.push({ id, ts: now(), kind, agent, text: String(text ?? ""), task: task ?? null, ...(mods ? { mods } : {}) });
    while (inbox.items.length > 50) inbox.items.shift();
    inbox.seq = id;
    writeJson(INBOX, inbox);
    return id;
}

// até onde a caixa de saída do jogo foi lida
export const inboxAck = (box, seq) => withLock(() => {
    const inbox = readInbox();
    inbox.ack = { box, seq };
    writeJson(INBOX, inbox);
});

export const inboxHeartbeat = () => withLock(() => {
    const inbox = readInbox();
    inbox.hb = now();
    inbox.ww = WW_VERSION;
    writeJson(INBOX, inbox);
});

export function updateIndex() {
    const reports = [];
    try {
        for (const f of fs.readdirSync(statePath("reports")).sort()) {
            if (!f.endsWith(".json")) continue;
            const r = readJson(path.join("reports", f), null);
            reports.push({
                id: f.replace(/\.json$/, ""),
                kind: r?.kind ?? "report",
                ts: r?.ts ?? 0,
                title: r?.title ?? f,
                summary: r?.summary ?? "",
                file: "state/reports/" + f,
            });
        }
    } catch { /* pasta ausente */ }
    const perf_sessions = [];
    try {
        for (const f of gameFiles("perf/sessions")) {
            const s = readJson(path.join("perf", "sessions", f), null);
            perf_sessions.push({
                id: s?.id ?? f.replace(/\.json$/, ""),
                ts: s?.ts ?? 0,
                fps_avg: s?.frame?.fps_avg ?? null,
                worst: (s?.findings || []).some((x) => x.level === "bad") ? "bad" : (s?.findings || []).some((x) => x.level === "warn") ? "warn" : "ok",
            });
        }
    } catch { /* pasta ausente */ }
    const index = {
        ww: WW_VERSION,
        game_version: readJson("shared/last-snapshot.json", null)?.game_version ?? "",
        reports: reports.slice(-40),
        perf_sessions: perf_sessions.slice(-40),
        branches: readJson("shared/branches.json", null)?.branches ?? [],
    };
    const { updated: _, ...old } = readJson("shared/index.json", {});
    if (stableStringify(old) !== stableStringify(index)) writeJson("shared/index.json", { updated: now(), ...index });
    return index;
}

// ---------- texto ----------

export function readText(rel, fallback = "") {
    try {
        return fs.readFileSync(statePath(rel), "utf8");
    } catch {
        return fallback;
    }
}

export function writeText(rel, text) {
    const p = statePath(rel);
    fs.mkdirSync(path.dirname(p), { recursive: true });
    try { if (fs.readFileSync(p, "utf8") === text) return; } catch { /* ainda não existe */ }
    const tmp = `${p}.${process.pid}.tmp`;
    fs.writeFileSync(tmp, text, "utf8");
    replaceFile(tmp, p);
}

export function appendText(rel, text) {
    const p = statePath(rel);
    fs.mkdirSync(path.dirname(p), { recursive: true });
    fs.appendFileSync(p, text, "utf8");
}
