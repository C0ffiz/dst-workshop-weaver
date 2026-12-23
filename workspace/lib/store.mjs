// store.mjs — estado do Workshop Weaver no disco (state/).
// Contrato dos arquivos: docs/BRIDGE-PROTOCOL.md. Sem dependências externas.
// Caminho de state/: raiz do repositório, ou WW_STATE_DIR (útil nos testes).

import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const ROOT = path.resolve(__dirname, "..", "..");
export const WW_VERSION = "0.1.0";
export const STATE = process.env.WW_STATE_DIR
    ? path.resolve(process.env.WW_STATE_DIR)
    : path.join(ROOT, "state");

export const now = () => Math.floor(Date.now() / 1000);

export function statePath(...rel) {
    return path.join(STATE, ...rel);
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

export function writeJson(rel, obj) {
    const p = statePath(rel);
    fs.mkdirSync(path.dirname(p), { recursive: true });
    const tmp = p + ".tmp";
    fs.writeFileSync(tmp, JSON.stringify(obj) + "\n", "utf8");
    fs.renameSync(tmp, p);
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

export function lastEvent() {
    const all = readJsonl(EVENTS);
    return all.length > 0 ? all[all.length - 1] : null;
}

export function appendEvent(agent, kind, summary, ref = null) {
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
    return readJsonl(EVENTS).slice(-n);
}

// ---------- quadro compartilhado ----------

const BOARD = "shared/board.json";

export function readBoard() {
    return readJson(BOARD, { version: 1, seq: 0, updated: 0, tasks: {} });
}

function nextTaskId(board) {
    let max = 0;
    for (const id of Object.keys(board.tasks || {})) {
        const m = /^T-(\d+)$/.exec(id);
        if (m) max = Math.max(max, Number(m[1]));
    }
    return `T-${String(max + 1).padStart(4, "0")}`;
}

export function taskCreate({ title, body = "", kind = "other", mod = null, source = "companion", created_by = "companion" }) {
    const board = readBoard();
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
    };
    board.seq = (board.seq || 0) + 1;
    writeJson(BOARD, board);
    appendJsonl("shared/board.log.jsonl", { ts: now(), kind: "create", id, by: created_by, title: board.tasks[id].title });
    appendEvent(created_by, "task.create", `${id} criada: ${board.tasks[id].title}`, id);
    return board.tasks[id];
}

const STATUS = new Set(["planned", "in_progress", "blocked", "done", "cancelled"]);

export function taskUpdate(id, patch, agent = "companion") {
    const board = readBoard();
    const t = board.tasks[id];
    if (!t) return null;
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
    board.seq = (board.seq || 0) + 1;
    writeJson(BOARD, board);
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
    const order = { bad: 1, planned: 2, in_progress: 3, blocked: 4, done: 5, cancelled: 6 };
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

export function taskNote(id, agent, text) {
    const p = path.join("shared", "tasks", safeKey(id) + ".md");
    const stamp = new Date().toISOString().slice(0, 16).replace("T", " ");
    appendText(p, `\n### [${agent}] ${stamp}\n\n${text}\n`);
    const board = readBoard();
    if (board.tasks[id]) {
        board.tasks[id].notes = (board.tasks[id].notes || 0) + 1;
        board.tasks[id].updated = now();
        writeJson(BOARD, board);
    }
}

// ---------- catálogo (compartilhado com o jogo, com rev) ----------

const CATALOG = "catalog.json";

export function catalogRead() {
    return readJson(CATALOG, { version: 1, rev: 0, updated: 0, mods: {}, groups: {}, tags: {} });
}

export function catalogUpdate(mod, patch) {
    const cat = catalogRead();
    const e = (cat.mods[mod] = cat.mods[mod] || { fav: false, tags: [], groups: [], order: 0, note: "", hidden: false });
    if (typeof patch.fav === "boolean") e.fav = patch.fav;
    if (typeof patch.hidden === "boolean") e.hidden = patch.hidden;
    if (Array.isArray(patch.tags)) e.tags = [...new Set(patch.tags.map(String))];
    if (Array.isArray(patch.groups)) e.groups = [...new Set(patch.groups.map(String))];
    if (typeof patch.note === "string") e.note = patch.note;
    cat.rev = (cat.rev || 0) + 1;
    cat.updated = now();
    writeJson(CATALOG, cat);
    appendEvent("companion", "catalog.update", `${mod}: etiquetas=${e.tags.length} grupos=${e.groups.length}`, mod);
    return e;
}

// ---------- agentes ----------

export function ensureAgent(agent, tool = null) {
    const rel = path.join("agents", safeKey(agent));
    const a = readJson(path.join(rel, "agent.json"), null) || { agent, first_seen: now(), last_seen: 0, tool: null, last_event: 0 };
    a.last_seen = now();
    if (tool) a.tool = tool;
    writeJson(path.join(rel, "agent.json"), a);
    return a;
}

export function agentMemoryAppend(agent, entry) {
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
    return item;
}

export function agentJournal(agent, kind, summary, ref = null) {
    ensureAgent(agent);
    appendJsonl(path.join("agents", safeKey(agent), "journal.jsonl"), { ts: now(), kind, summary, ref: ref ?? null });
}

// ---------- memória e funcionalidades por mod ----------

const MEMORY_KINDS = new Set(["fact", "decision", "howto", "warning", "structure"]);
const FEATURE_KINDS = new Set(["feature", "change", "fix", "bug", "note"]);

export function modMemoryAppend(mod, { agent, kind = "fact", text, refs = [], supersedes = null, addendum_for = null }) {
    if (!MEMORY_KINDS.has(kind)) throw new Error(`kind inválido: ${kind}`);
    const mem = modMemoryList(mod);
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

export function modFeatureAppend(mod, { agent, kind = "feature", name, summary = "", detail = "", refs = [], tags = [] }) {
    if (!FEATURE_KINDS.has(kind)) throw new Error(`kind inválido: ${kind}`);
    const feats = modFeatureList(mod);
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
        supersedes: null,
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
    const byId = new Map(mem.map((m) => [m.id, m]));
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
}

// consolidação entre mods + candidatos a duplicação
export function regenerateFeatureConsolidation() {
    const all = [];
    for (const dir of listModsWithData()) {
        const feats = readJsonl(path.join("mods", dir, "features.jsonl"));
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
            const key = String(f.name).toLowerCase().replace(/[^a-z0-9]+/g, "");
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

// ---------- caixa de entrada e índice ----------

const INBOX = "game/inbox.json";

export function readInbox() {
    return readJson(INBOX, { hb: 0, seq: 0, items: [] });
}

export function inboxSend(kind, agent, text, task = null) {
    const inbox = readInbox();
    let max = inbox.seq || 0;
    for (const it of inbox.items) if (it.id > max) max = it.id;
    const id = max + 1;
    inbox.items.push({ id, ts: now(), kind, agent, text: String(text ?? ""), task: task ?? null });
    while (inbox.items.length > 50) inbox.items.shift();
    inbox.seq = id;
    inbox.hb = now();
    writeJson(INBOX, inbox);
    return id;
}

export function inboxHeartbeat() {
    const inbox = readInbox();
    inbox.hb = now();
    writeJson(INBOX, inbox);
}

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
        for (const f of fs.readdirSync(statePath("perf", "sessions")).sort()) {
            if (!f.endsWith(".json")) continue;
            const s = readJson(path.join("perf", "sessions", f), null);
            perf_sessions.push({
                id: s?.id ?? f.replace(/\.json$/, ""),
                ts: s?.ts ?? 0,
                fps_avg: s?.frame?.fps_avg ?? null,
                worst: (s?.findings || []).some((x) => x.level === "bad") ? "bad" : (s?.findings || []).some((x) => x.level === "warn") ? "warn" : "ok",
                file: "state/perf/sessions/" + f,
            });
        }
    } catch { /* pasta ausente */ }
    const index = {
        updated: now(),
        ww: WW_VERSION,
        game_version: readJson("shared/last-snapshot.json", null)?.data?.game_version ?? "",
        reports: reports.slice(-40),
        perf_sessions: perf_sessions.slice(-40),
        branches: [],
    };
    writeJson("shared/index.json", index);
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
    const tmp = p + ".tmp";
    fs.writeFileSync(tmp, text, "utf8");
    fs.renameSync(tmp, p);
}

export function appendText(rel, text) {
    const p = statePath(rel);
    fs.mkdirSync(path.dirname(p), { recursive: true });
    fs.appendFileSync(p, text, "utf8");
}
