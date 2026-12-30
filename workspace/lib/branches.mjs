// branches.mjs — versões suas de um mod: criar, comparar, unir com a atualização.
//
// Uma versão é uma PASTA de mod separada (mods/wwb-…). O original continua onde
// o Steam o deixa, e nada aqui escreve nele. O histórico fica em
// state/repos/<versão>/git, fora da pasta do mod, com dois ramos:
//
//   upstream   fotos do original, uma por atualização
//   ww         o que você (ou uma IA) mudou
//
// Unir é um merge de três vias arquivo por arquivo. Sem disputa, entra na hora,
// com um ponto de retorno antes. Com disputa, a pasta do mod NÃO muda: os
// arquivos vão para state/repos/<versão>/merge/, com marcadores, e a versão
// continua jogável até alguém decidir.
//
// Precisa de git no PATH. Sem ele, só esta parte fica desligada.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { spawn } from "node:child_process";
import { tr } from "./lang.mjs";
import * as S from "./store.mjs";

const PREFIX = "wwb-";
const MARK = "-- [workshop-weaver] ";
const SHA0 = "0".repeat(40);

const key = (folder) => S.safeKey(folder);
const repoDir = (folder, ...rel) => S.statePath("repos", key(folder), ...rel);
const metaRel = (folder) => path.join("repos", key(folder), "meta.json");
const workDir = (folder) => path.join(S.MODS_DIR, folder);

// ---------------------------------------------------------------- git

function run(args, { env = {}, input, cwd } = {}) {
    return new Promise((resolve) => {
        const base = { ...process.env };
        for (const k of Object.keys(base)) if (/^GIT_/i.test(k)) delete base[k];
        const p = spawn("git", args, {
            cwd, windowsHide: true,
            env: {
                ...base,
                // nem a configuração nem a identidade do usuário entram aqui
                GIT_CONFIG_NOSYSTEM: "1", GIT_CONFIG_GLOBAL: "/dev/null", GIT_TERMINAL_PROMPT: "0", LC_ALL: "C",
                GIT_AUTHOR_NAME: "Workshop Weaver", GIT_AUTHOR_EMAIL: "weaver@localhost",
                GIT_COMMITTER_NAME: "Workshop Weaver", GIT_COMMITTER_EMAIL: "weaver@localhost",
                ...env,
            },
        });
        const out = [], err = [];
        p.stdout.on("data", (d) => out.push(d));
        p.stderr.on("data", (d) => err.push(d));
        p.on("error", (e) => resolve({ code: -1, buf: Buffer.alloc(0), err: e.message }));
        p.on("close", (code) => resolve({ code, buf: Buffer.concat(out), err: Buffer.concat(err).toString("utf8") }));
        p.stdin.on("error", () => { /* git saiu antes de ler tudo */ });
        p.stdin.end(input ?? "");
    });
}

const FLAGS = ["-c", "core.longpaths=true", "-c", "core.quotepath=off", "-c", "core.autocrlf=false",
    "-c", "core.safecrlf=false", "-c", "core.fileMode=false", "-c", "core.symlinks=false", "-c", "gc.auto=0"];

async function git(folder, args, { work, index, input, raw = false, may = false } = {}) {
    const full = [...FLAGS, "--git-dir=" + repoDir(folder, "git"), ...(work ? ["--work-tree=" + work] : []), ...args];
    const r = await run(full, { input, cwd: work, env: index ? { GIT_INDEX_FILE: repoDir(folder, "git", "index-" + index) } : {} });
    if (r.code !== 0 && !may) throw new Error(`git ${args[0]} falhou: ${(r.err || r.buf.toString("utf8")).trim().slice(0, 400)}`);
    if (raw) return r;
    return r.buf.toString("utf8").trim();
}

let gitOk = null;
export async function gitAvailable() {
    if (gitOk === null) gitOk = (await run(["--version"])).code === 0;
    return gitOk;
}

// ---------------------------------------------------------------- nomes e arquivos

export function branchFolderName(upstream, branch) {
    const slug = String(branch ?? "x").toLowerCase()
        .normalize("NFD").replace(/[\u0300-\u036f]/g, "")
        .replace(/[^0-9a-z]+/g, "_").replace(/^_+|_+$/g, "") || S.nameHash(branch);
    const base = upstream.startsWith("workshop-") ? "ws" + upstream.slice("workshop-".length) : "lo-" + upstream;
    return `${PREFIX}${S.safeKey(base)}-${slug}`;
}

export function meta(folder) {
    const m = S.readJson(metaRel(folder), null);
    if (!m) throw new Error(`não conheço a versão ${folder}. Veja a lista com ww_branches.`);
    return m;
}
const saveMeta = (m) => S.writeJson(metaRel(m.folder), m);

export function listBranches() {
    try {
        return fs.readdirSync(S.statePath("repos"))
            .map((k) => S.readJson(path.join("repos", k, "meta.json"), null)).filter(Boolean);
    } catch {
        return [];
    }
}

function walk(dir, fn, rel = "") {
    for (const d of fs.readdirSync(path.join(dir, rel), { withFileTypes: true })) {
        if (d.name === ".git") continue;
        const r = rel ? rel + "/" + d.name : d.name;
        if (d.isDirectory()) walk(dir, fn, r);
        else if (d.isFile()) fn(r, path.join(dir, r));
    }
}

export function copyTree(src, dst) {
    fs.mkdirSync(dst, { recursive: true });
    walk(src, (rel, abs) => {
        const to = path.join(dst, rel);
        fs.mkdirSync(path.dirname(to), { recursive: true });
        fs.writeFileSync(to, fs.readFileSync(abs));
    });
}

// muda quando qualquer arquivo muda de tamanho ou data; não lê o conteúdo
function signature(dir) {
    const h = crypto.createHash("sha1");
    walk(dir, (rel, abs) => { const s = fs.statSync(abs); h.update(`${rel}\0${s.size}\0${Math.floor(s.mtimeMs)}\n`); });
    return h.digest("hex");
}

export function modVersion(dir) {
    try {
        const text = fs.readFileSync(path.join(dir, "modinfo.lua"), "utf8");
        return /^\s*version\s*=\s*["']([^"']+)["']/m.exec(text)?.[1] ?? "";
    } catch {
        return "";
    }
}

// Nome diferente na lista de mods do jogo. A marca fica só no disco: nunca entra
// no histórico, senão toda atualização do modinfo viraria disputa.
function withoutMark(text) {
    const i = text.indexOf(MARK);
    return i < 0 ? text : text.slice(0, i).replace(/\r?\n$/, "");
}
// Sem funções na linha: o ambiente do modinfo não tem nem tostring.
function putMark(folder) {
    const m = meta(folder), p = path.join(workDir(folder), "modinfo.lua");
    const text = withoutMark(fs.readFileSync(p, "latin1"));
    const label = Buffer.from(m.branch.replace(/["\\\n]/g, ""), "utf8").toString("latin1");
    fs.writeFileSync(p, `${text}\n${MARK}linha gerada, muda so o nome mostrado no jogo\nif name then name = name .. " [${label}]" end\n`, "latin1");
}

// pasta no disco → árvore do git. index separado por origem: o git só relê o que mudou
async function treeOf(folder, dir, index) {
    await git(folder, ["add", "-A", "-f", "."], { work: dir, index });
    const info = path.join(dir, "modinfo.lua");
    if (fs.existsSync(info)) {
        const text = fs.readFileSync(info, "latin1");
        if (text.includes(MARK)) {
            const oid = await git(folder, ["hash-object", "-w", "--stdin"], { input: Buffer.from(withoutMark(text), "latin1") });
            await git(folder, ["update-index", "--add", "--cacheinfo", `100644,${oid},modinfo.lua`], { index });
        }
    }
    return git(folder, ["write-tree"], { index });
}

const rev = async (folder, name) => {
    const r = await git(folder, ["rev-parse", "--verify", "-q", name], { raw: true, may: true });
    return r.code === 0 ? r.buf.toString("utf8").trim() : null;
};

async function commit(folder, ref, tree, parents, message) {
    const id = await git(folder, ["commit-tree", tree, ...parents.filter(Boolean).flatMap((p) => ["-p", p]), "-m", message]);
    await git(folder, ["update-ref", "refs/heads/" + ref, id]);
    return id;
}

async function changed(folder, a, b) {
    if (a === b) return [];
    const r = await git(folder, ["diff-tree", "-r", "-z", "--no-renames", "--name-only", a, b]);
    return r.split("\0").filter(Boolean);
}

async function files(folder, tree) {
    const out = new Map();
    for (const line of (await git(folder, ["ls-tree", "-r", "-z", tree])).split("\0")) {
        const m = /^(\d+) blob ([0-9a-f]+)\t([\s\S]+)$/.exec(line);
        if (m) out.set(m[3], m[2]);
    }
    return out;
}

const blob = async (folder, oid) => (await git(folder, ["cat-file", "blob", oid], { raw: true })).buf;

// guarda o que está no disco como um ponto do histórico, se algo mudou
async function savePoint(folder, message) {
    const tree = await treeOf(folder, workDir(folder), "ww");
    const head = await rev(folder, "refs/heads/ww");
    if (tree === await rev(folder, head + "^{tree}")) return { id: head, tree, saved: false };
    return { id: await commit(folder, "ww", tree, [head], message), tree, saved: true };
}

// troca só os arquivos diferentes entre duas árvores na pasta do mod
async function writeOut(folder, from, to) {
    const next = await files(folder, to);
    for (const rel of await changed(folder, from, to)) {
        const p = path.join(workDir(folder), rel);
        if (next.has(rel)) {
            fs.mkdirSync(path.dirname(p), { recursive: true });
            fs.writeFileSync(p, await blob(folder, next.get(rel)));
        } else {
            fs.rmSync(p, { force: true });
        }
    }
    putMark(folder);
}

// ---------------------------------------------------------------- fila

// criar, unir e apagar a mesma versão ao mesmo tempo estragaria o histórico
const queue = new Map();
function serial(folder, fn) {
    const prev = queue.get(folder) ?? Promise.resolve();
    const next = prev.catch(() => { /* o erro já foi entregue a quem pediu */ }).then(() => exclusive(folder, fn));
    queue.set(folder, next);
    return next;
}
async function exclusive(folder, fn) {
    const p = S.statePath("repos", key(folder) + ".lock");
    fs.mkdirSync(path.dirname(p), { recursive: true });
    for (let i = 0; ; i++) {
        try { fs.writeFileSync(p, String(process.pid), { flag: "wx" }); break; } catch (err) {
            if (err.code !== "EEXIST") throw err;
            let age = 0;
            try { age = Date.now() - fs.statSync(p).mtimeMs; } catch { continue; }
            if (age > 120000) { fs.rmSync(p, { force: true }); continue; }
            if (i > 300) throw new Error(`outra operação em ${folder} não terminou`);
            await new Promise((r) => setTimeout(r, 100));
        }
    }
    try { return await fn(); } finally { fs.rmSync(p, { force: true }); }
}

function guard(folder) {
    if (!String(folder).startsWith(PREFIX)) throw new Error(`${folder} não é uma versão sua (o nome começa com ${PREFIX})`);
    return folder;
}

// ---------------------------------------------------------------- criar

export async function branchCreate({ mod, branch = "minha", title = null }) {
    S.assertAllowed(mod);
    if (!(await gitAvailable())) throw new Error(tr("o git não está instalado ({1}). As versões usam ele para guardar o histórico.", "https://git-scm.com"));
    if (String(mod).startsWith(PREFIX)) throw new Error(tr("crie a versão a partir do original, não de outra versão"));
    const src = S.modDir(mod);
    if (!src) throw new Error(tr("não achei os arquivos de {1}", mod));
    const folder = branchFolderName(mod, branch);
    return serial(folder, async () => {
        const dst = workDir(folder);
        if (fs.existsSync(dst) || fs.existsSync(repoDir(folder))) throw new Error(tr("a versão \"{1}\" deste mod já existe", branch));
        try {
            copyTree(src, dst);
            fs.mkdirSync(repoDir(folder, "git", "info"), { recursive: true });
            const r = await run(["init", "-q", "--bare", repoDir(folder, "git")]);
            if (r.code !== 0) throw new Error("git init falhou: " + r.err);
            await git(folder, ["config", "core.bare", "false"]);
            await git(folder, ["symbolic-ref", "HEAD", "refs/heads/ww"]);
            // bytes iguais aos do disco, mesmo que o mod traga um .gitattributes
            fs.mkdirSync(repoDir(folder, "git", "info"), { recursive: true });
            fs.writeFileSync(repoDir(folder, "git", "info", "attributes"), "* -text -filter -ident -eol\n");
            const version = modVersion(src);
            const base = await commit(folder, "upstream", await treeOf(folder, src, "upstream"), [], `original ${version}`.trim());
            await git(folder, ["update-ref", "refs/heads/ww", base]);
            saveMeta({
                folder, upstream: mod, branch, title: title || mod, created: S.now(),
                base_version: version, new_version: version, signature: signature(src), told: base, merge: null,
            });
            putMark(folder);
        } catch (err) {
            // nada pela metade
            fs.rmSync(dst, { recursive: true, force: true });
            fs.rmSync(repoDir(folder), { recursive: true, force: true });
            throw err;
        }
        S.appendEvent("companion", "branch.create", `${folder} criada a partir de ${mod}`, `mods/${folder}`);
        return meta(folder);
    });
}

// ---------------------------------------------------------------- acompanhar o original

async function syncUpstream(folder) {
    const m = meta(folder);
    const src = S.modDir(m.upstream);
    if (!src) return m;
    const sig = signature(src);
    if (sig === m.signature) return m;
    const tree = await treeOf(folder, src, "upstream");
    const head = await rev(folder, "refs/heads/upstream");
    m.signature = sig;
    m.new_version = modVersion(src);
    if (tree !== await rev(folder, head + "^{tree}")) {
        await commit(folder, "upstream", tree, [head], `original ${m.new_version}`.trim());
        S.appendEvent("companion", "branch.upstream", `${folder}: o original mudou${m.new_version ? ` (versão ${m.new_version})` : ""}`, `mods/${folder}`);
    }
    saveMeta(m);
    return m;
}

export async function branchStatus(folder) {
    const m = meta(guard(folder));
    const info = { folder, upstream: m.upstream, branch: m.branch, title: m.title, base_version: m.base_version, new_version: m.new_version };
    if (!fs.existsSync(path.join(workDir(folder), "modinfo.lua"))) return { ...info, state: "missing", upstream_changed: 0, mine_changed: 0, conflicts: [], files: [] };
    const mine = await treeOf(folder, workDir(folder), "ww");
    const base = await git(folder, ["merge-base", "refs/heads/ww", "refs/heads/upstream"]);
    const up = await rev(folder, "refs/heads/upstream");
    const mineFiles = await changed(folder, base + "^{tree}", mine);
    const upFiles = await changed(folder, base + "^{tree}", up + "^{tree}");
    return {
        ...info,
        state: m.merge ? "conflict" : up !== base ? "ready" : "clean",
        upstream_changed: upFiles.length, mine_changed: mineFiles.length,
        conflicts: m.merge?.conflicts ?? [], files: mineFiles.slice(0, 40),
        ...(m.merge ? { merge_dir: `state/repos/${key(folder)}/merge`, task: m.merge.task } : {}),
    };
}

// ---------------------------------------------------------------- unir

async function mergeText(ours, base, theirs) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "ww-merge-"));
    try {
        const p = (n, b) => { const f = path.join(dir, n); fs.writeFileSync(f, b ?? Buffer.alloc(0)); return f; };
        const r = await run(["merge-file", "-p", "-L", "sua versão", "-L", "antes", "-L", "original atualizado",
            p("ours", ours), p("base", base), p("theirs", theirs)]);
        // 0 = limpo; 1..127 = nº de disputas; o resto é erro (binário)
        return r.code === 0 ? { text: r.buf } : r.code > 0 && r.code < 128 ? { text: r.buf, conflict: true } : { conflict: true };
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
}

// devolve as mudanças a aplicar sobre a sua versão e a lista de disputas
async function plan(folder, baseId, oursTree, theirsId) {
    const [B, O, T] = [await files(folder, baseId), await files(folder, oursTree), await files(folder, theirsId)];
    const take = new Map(); // caminho → blob (null = apagar)
    const conflicts = new Map();
    for (const rel of new Set([...B.keys(), ...O.keys(), ...T.keys()])) {
        const [b, o, t] = [B.get(rel) ?? null, O.get(rel) ?? null, T.get(rel) ?? null];
        if (o === t || t === b) continue;      // iguais, ou o original não mexeu
        if (o === b) { take.set(rel, t); continue; } // só o original mexeu
        if (o === null || t === null) {
            conflicts.set(rel, { reason: o === null ? tr("você apagou, o original mudou") : tr("você mudou, o original apagou"), text: await blob(folder, o ?? t) });
            continue;
        }
        const ours = await blob(folder, o), theirs = await blob(folder, t);
        const r = await mergeText(ours, b ? await blob(folder, b) : null, theirs);
        if (!r.conflict) take.set(rel, await git(folder, ["hash-object", "-w", "--stdin"], { input: r.text }));
        else conflicts.set(rel, { reason: r.text ? tr("os dois mudaram o mesmo trecho") : tr("arquivo que não é texto, mudado nos dois lados"), text: r.text ?? ours, theirs });
    }
    return { take, conflicts };
}

async function finish(folder, m, mine, theirs, take, message) {
    await git(folder, ["read-tree", mine.tree], { index: "merge" });
    const lines = [...take].map(([rel, oid]) => oid ? `100644 ${oid}\t${rel}` : `0 ${SHA0}\t${rel}`);
    if (lines.length) await git(folder, ["update-index", "-z", "--index-info"], { index: "merge", input: lines.join("\0") + "\0" });
    const tree = await git(folder, ["write-tree"], { index: "merge" });
    await writeOut(folder, mine.tree, tree);
    await commit(folder, "ww", tree, [mine.id, theirs], message);
    fs.rmSync(repoDir(folder, "merge"), { recursive: true, force: true });
    Object.assign(m, { base_version: m.new_version, merge: null });
    saveMeta(m);
}

export function branchMerge(folder, agent = "player") {
    return serial(guard(folder), async () => {
        let m = meta(folder);
        S.assertAllowed(m.upstream);
        if (!fs.existsSync(path.join(workDir(folder), "modinfo.lua"))) throw new Error(`a pasta mods/${folder} sumiu`);
        m = await syncUpstream(folder);
        const theirs = await rev(folder, "refs/heads/upstream");
        const base = await git(folder, ["merge-base", "refs/heads/ww", "refs/heads/upstream"]);
        if (theirs === base) return { merged: false, reason: tr("não há atualização para unir") };
        const mine = await savePoint(folder, "antes de unir");
        const { take, conflicts } = await plan(folder, base, mine.tree, theirs);
        if (conflicts.size === 0) {
            await finish(folder, m, mine, theirs, take, `união com o original ${m.new_version}`.trim());
            S.appendEvent(agent, "branch.merge", `${folder}: unido com o original ${m.new_version}`, `mods/${folder}`);
            return { merged: true, files: [...take.keys()], restore: mine.id.slice(0, 10) };
        }
        const dir = repoDir(folder, "merge");
        fs.rmSync(dir, { recursive: true, force: true });
        for (const [rel, c] of conflicts) {
            const p = path.join(dir, rel);
            fs.mkdirSync(path.dirname(p), { recursive: true });
            fs.writeFileSync(p, c.text);
            if (c.theirs && !c.text.includes("<<<<<<<")) fs.writeFileSync(p + ".original-novo", c.theirs);
        }
        const list = [...conflicts].map(([rel, c]) => `- ${rel}: ${c.reason}`).join("\n");
        const t = S.taskCreate({
            title: tr("Unir a atualização em {1} ({2})", m.title, m.branch),
            body: `O original mudou para ${m.new_version || "uma versão nova"} e mexeu no mesmo lugar que a versão do jogador. A pasta do mod não foi alterada.\n\nDecida em state/repos/${key(folder)}/merge/:\n${list}\n\nEdite cada arquivo até não sobrar marcador (<<<<<<<, =======, >>>>>>>), mantendo a intenção das mudanças do jogador (veja ww_branch_diff). Para apagar o arquivo do mod, apague-o de lá. Depois use ww_branch_resolve.`,
            kind: "merge", mod: folder, source: "companion", key: `merge:${folder}`,
        });
        m.merge = { conflicts: [...conflicts.keys()], ours: mine.id, theirs, task: t.id, ts: S.now() };
        saveMeta(m);
        S.appendEvent(agent, "branch.conflict", `${folder}: ${conflicts.size} arquivo(s) em disputa`, t.id);
        return { merged: false, conflicts: m.merge.conflicts, task: t.id, dir: `state/repos/${key(folder)}/merge` };
    });
}

// depois que os arquivos de merge/ foram decididos
export function branchResolve(folder, agent) {
    return serial(guard(folder), async () => {
        const m = meta(folder);
        if (!m.merge) throw new Error("não há união em disputa nesta versão");
        const mine = await savePoint(folder, "antes de unir");
        const base = await git(folder, ["merge-base", mine.id, m.merge.theirs]);
        const { take, conflicts } = await plan(folder, base, mine.tree, m.merge.theirs);
        const known = new Set(m.merge.conflicts);
        const extra = [...conflicts.keys()].filter((rel) => !known.has(rel));
        if (extra.length) throw new Error(`a pasta do mod mudou depois da tentativa e surgiram outras disputas: ${extra.join(", ")}. Rode ww_branch_merge de novo.`);
        const open = [];
        for (const rel of conflicts.keys()) {
            const p = path.join(repoDir(folder, "merge"), rel);
            if (!fs.existsSync(p)) { take.set(rel, null); continue; }
            const data = fs.readFileSync(p);
            if (/^(<{7} |={7}\r?$|>{7} )/m.test(data.toString("latin1"))) open.push(rel);
            else take.set(rel, await git(folder, ["hash-object", "-w", "--stdin"], { input: data }));
        }
        if (open.length) throw new Error(`ainda há marcadores de disputa em: ${open.join(", ")}`);
        const task = m.merge.task;
        await finish(folder, m, mine, m.merge.theirs, take, `união decidida por ${agent}`);
        S.appendEvent(agent, "branch.merge", `${folder}: união decidida`, task);
        return { merged: true, task, restore: mine.id.slice(0, 10) };
    });
}

// ---------------------------------------------------------------- histórico

export function branchCommit(folder, message, agent) {
    return serial(guard(folder), async () => {
        const m = meta(folder);
        S.assertAllowed(m.upstream);
        const r = await savePoint(folder, `${message}\n\npor ${agent}`);
        if (r.saved) S.appendEvent(agent, "branch.commit", `${folder}: ${message}`, `mods/${folder}`);
        return { saved: r.saved, id: r.id.slice(0, 10) };
    });
}

export async function branchLog(folder, n = 20) {
    meta(guard(folder));
    const out = await git(folder, ["log", "-z", "--first-parent", `-${Math.min(100, n)}`, "--format=%h%x09%ct%x09%s", "refs/heads/ww"]);
    return out.split("\0").filter(Boolean).map((l) => { const [id, ts, ...s] = l.split("\t"); return { id, ts: Number(ts), text: s.join("\t") }; });
}

// o que você mudou em relação ao original de onde partiu
export async function branchDiff(folder, max = 24000) {
    const m = meta(guard(folder));
    S.assertAllowed(m.upstream);
    const mine = await treeOf(folder, workDir(folder), "ww");
    const base = await git(folder, ["merge-base", "refs/heads/ww", "refs/heads/upstream"]);
    const text = await git(folder, ["diff-tree", "-r", "-p", "--stat", "--no-renames", base + "^{tree}", mine]);
    return text.length > max ? text.slice(0, max) + `\n[cortado: ${text.length - max} caracteres a mais]` : text;
}

// diff do git → linhas para a tela do jogo. A primeira letra diz o que cada uma é:
// # arquivo, @ lugar, + entrou, - saiu, espaço contexto, ! aviso.
function diffLines(text, max) {
    const out = [];
    let add = 0, del = 0, head = -1;
    const close = () => { if (head >= 0) out[head] += `   +${add} -${del}`; add = del = 0; };
    for (const line of text.split(/\r?\n/)) {
        const file = /^diff --git a\/(.+) b\/\1$/.exec(line);
        if (file) { close(); head = out.push("#" + file[1]) - 1; continue; }
        const at = /^@@ -\d+(?:,\d+)? \+(\d+)/.exec(line);
        if (at) out.push("@" + tr("linha {1}", at[1]));
        else if (/^(\+\+\+|---) /.test(line) || /^(index|new file|deleted file|old mode|new mode|\\)/.test(line)) continue;
        else if (/^Binary files/.test(line)) out.push(" " + tr("imagem ou outro arquivo que não é texto"));
        else if (/^[-+ ]/.test(line)) {
            if (line[0] === "+") add++; else if (line[0] === "-") del++;
            out.push(line[0] + line.slice(1).replace(/\t/g, "    ").slice(0, 200));
        }
    }
    close();
    return out.length > max ? [...out.slice(0, max), "!" + tr("Mais linhas: {1}. Uma IA pode ler tudo e explicar.", out.length - max)] : out;
}

// tudo o que a janela Mudanças mostra
export async function branchView(folder, max = 600) {
    meta(guard(folder));
    const mine = await treeOf(folder, workDir(folder), "ww");
    const base = await git(folder, ["merge-base", "refs/heads/ww", "refs/heads/upstream"]);
    const diff = async (to) => diffLines(await git(folder, ["diff-tree", "-r", "-p", "-U2", "--no-renames", base + "^{tree}", to]), max);
    return { mine: await diff(mine), theirs: await diff("refs/heads/upstream^{tree}"), log: await branchLog(folder, 50) };
}

export function branchRestore(folder, id, agent) {
    return serial(guard(folder), async () => {
        meta(folder);
        if (!/^[0-9a-f]{7,40}$/.test(String(id))) throw new Error("ponto inválido; veja a lista com ww_branch_log");
        const target = await rev(folder, id + "^{tree}");
        if (!target) throw new Error(`ponto ${id} não existe`);
        const mine = await savePoint(folder, "antes de voltar");
        await writeOut(folder, mine.tree, target);
        await commit(folder, "ww", target, [mine.id], `volta ao ponto ${id}`);
        S.appendEvent(agent, "branch.restore", `${folder}: voltou ao ponto ${id}`, `mods/${folder}`);
        return { restored: id, undo: mine.id.slice(0, 10) };
    });
}

// vai para state/trash: nada é apagado de vez
export function branchDelete(folder, agent = "player") {
    return serial(guard(folder), async () => {
        meta(folder);
        const dst = S.statePath("trash", `${folder}-${S.stampIso().replace(/[^0-9]/g, "")}`);
        fs.mkdirSync(dst, { recursive: true });
        if (fs.existsSync(workDir(folder))) {
            try {
                fs.renameSync(workDir(folder), path.join(dst, "mod"));
            } catch {
                // state/ em outro disco, ou o jogo com um arquivo aberto
                copyTree(workDir(folder), path.join(dst, "mod"));
                fs.rmSync(workDir(folder), { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
            }
        }
        fs.renameSync(repoDir(folder), path.join(dst, "repo"));
        S.appendEvent(agent, "branch.delete", `${folder} foi para state/trash`, path.basename(dst));
        return { trash: "state/trash/" + path.basename(dst) };
    });
}

// ---------------------------------------------------------------- vigiar

// originais que mudaram desde a última olhada. O Steam grava aos poucos: só vale
// quando duas olhadas seguidas veem os mesmos arquivos (settle).
const seen = new Map();
export async function checkUpdates({ settle = false } = {}) {
    const ready = [];
    if (listBranches().length === 0 || !(await gitAvailable())) return ready;
    for (const b of listBranches()) {
        try {
            const src = S.modDir(b.upstream);
            if (!src || S.isExcluded(b.upstream)) continue;
            const sig = signature(src);
            if (sig === b.signature) continue;
            if (settle && seen.get(b.folder) !== sig) { seen.set(b.folder, sig); continue; }
            await serial(b.folder, async () => {
                const m = await syncUpstream(b.folder);
                const up = await rev(b.folder, "refs/heads/upstream");
                if (up === m.told) return;
                m.told = up;
                saveMeta(m);
                ready.push(m);
            });
        } catch (err) {
            S.appendText("log/companion.log", `${S.stampIso()} ${b.folder}: ${err?.message ?? err}\n`);
        }
    }
    return ready;
}

// state/shared/branches.json → index.json → página "Versões suas"
export async function refreshBranchIndex() {
    const branches = [];
    for (const m of listBranches()) {
        try {
            branches.push(await serial(m.folder, () => branchStatus(m.folder)));
        } catch (err) {
            branches.push({ folder: m.folder, upstream: m.upstream, branch: m.branch, title: m.title, state: "missing", error: String(err?.message ?? err), conflicts: [], files: [] });
        }
    }
    S.writeJson("shared/branches.json", { updated: S.now(), branches });
    return branches;
}
