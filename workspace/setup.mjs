// setup.mjs — liga e desliga o que fica FORA da pasta do mod: registro do MCP
// nas ferramentas de IA, instruções globais e o início junto com o Windows.
// Quem chama: install-uninstall.bat ou `node workspace/ww.mjs setup`.
//
// O mod não precisa de nada disto para funcionar no jogo.
//
// Cada mudança entra em state/setup.json na hora em que é feita. Desinstalar
// tira só o que está lá e continua nosso; o que você editou depois fica. Antes
// da primeira mudança num arquivo, uma cópia vai para state/backups/.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn, spawnSync } from "node:child_process";
import { createInterface } from "node:readline/promises";
import { fileURLToPath } from "node:url";
import { tr } from "./lib/lang.mjs";
import * as S from "./lib/store.mjs";
import { FORMATS, SERVER, USER_MCP, USER_RULES, tomlBlock } from "./lib/adapters.mjs";
import { daemonInfo, daemonReady } from "./lib/bridge.mjs";

const HOME = process.env.WW_HOME || os.homedir();
const STARTUP = path.join(process.env.WW_HOME ? path.join(HOME, "AppData", "Roaming") : process.env.APPDATA || HOME, "Microsoft", "Windows", "Start Menu", "Programs", "Startup");
const AUTOSTART = path.join(STARTUP, "Workshop Weaver.cmd");
const SCRIPT = path.join(S.ROOT, "workspace", "mcp-server.mjs").replace(/\\/g, "/");
const CLI = path.join(S.ROOT, "workspace", "ww.mjs");
const CLAUDE = process.env.WW_CLAUDE || "claude";
const MARK = "dst-workshop-weaver";
const at = (rel) => path.join(HOME, ...rel.split("/"));
const fileOf = (t) => (t.or && !fs.existsSync(at(t.file)) && fs.existsSync(at(t.or)) ? at(t.or) : at(t.file));
const say = (text = "") => console.log(text);

// ---------------------------------------------------------------- registro do que foi feito

const readLog = () => S.readJson("setup.json", { version: 2, items: [] });
function remember(item) {
    const log = readLog();
    const i = log.items.findIndex((x) => x.kind === item.kind && x.file === item.file);
    // quem criou o arquivo da primeira vez continua sendo quem criou
    if (i >= 0) log.items[i] = { ...item, created: log.items[i].created };
    else log.items.push(item);
    S.writeJson("setup.json", log);
}

function backup(file) {
    if (!fs.existsSync(file) || readLog().items.some((x) => x.file === file)) return;
    const dst = S.statePath(path.join("backups", `${new Date().toISOString().replace(/\D/g, "").slice(0, 14)}-${path.relative(HOME, file).replace(/[\\/:]+/g, "_")}`));
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(file, dst);
}

const readText = (file) => { try { return fs.readFileSync(file, "utf8"); } catch { return null; } };
function writeText(file, text) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    const tmp = file + ".ww-tmp";
    fs.writeFileSync(tmp, text);
    fs.renameSync(tmp, file);
}

// ---------------------------------------------------------------- JSON e trechos marcados

// null: tem comentários ou erro, e reescrever perderia algo do usuário
function parse(text) {
    try {
        const v = JSON.parse(text.replace(/^\uFEFF/, ""));
        return v && typeof v === "object" && !Array.isArray(v) ? v : null;
    } catch { return null; }
}
const indentOf = (text) => /\n([ \t]+)"/.exec(text ?? "")?.[1] ?? "  ";

function putJson(file, format) {
    const f = FORMATS[format], text = readText(file);
    const doc = text?.trim() ? parse(text) : {};
    if (!doc) return "manual";
    let node = doc;
    for (const k of f.key) {
        if (node[k] !== undefined && (typeof node[k] !== "object" || node[k] === null || Array.isArray(node[k]))) return "manual";
        node = node[k] ??= {};
    }
    const value = f.value(SCRIPT);
    if (JSON.stringify(node[SERVER]) === JSON.stringify(value)) { remember({ kind: "json", file, format, created: false }); return "same"; }
    backup(file);
    node[SERVER] = value;
    remember({ kind: "json", file, format, created: text === null });
    writeText(file, JSON.stringify(doc, null, indentOf(text)) + "\n");
    return "ok";
}

function dropJson({ file, format, created }) {
    const text = readText(file);
    if (text === null) return "gone";
    const doc = parse(text), f = FORMATS[format];
    if (!doc) return "manual";
    const path_ = [doc];
    for (const k of f.key) path_.push(path_.at(-1)?.[k]);
    const node = path_.at(-1);
    if (!node?.[SERVER]) return "gone";
    // outra cópia do Weaver pode ter registrado a dela depois
    if (!JSON.stringify(node[SERVER]).includes(SCRIPT)) return "kept";
    delete node[SERVER];
    for (let i = f.key.length; i > 0 && Object.keys(path_[i]).length === 0; i--) delete path_[i - 1][f.key[i - 1]];
    if (created && Object.keys(doc).length === 0) fs.rmSync(file);
    else writeText(file, JSON.stringify(doc, null, indentOf(text)) + "\n");
    return "ok";
}

const MARKS = {
    toml: [`# >>> ${MARK}`, `# <<< ${MARK}`],
    md: [`<!-- ${MARK}:start -->`, `<!-- ${MARK}:end -->`],
};
function cutBlock(text, kind) {
    const [a, b] = MARKS[kind], i = text.indexOf(a), j = text.indexOf(b, i);
    if (i < 0 || j < 0) return null;
    return text.slice(0, i).replace(/(\r?\n)\r?\n$/, "$1") + text.slice(j + b.length).replace(/^\r?\n/, "");
}
function putBlock(file, kind, body) {
    const text = readText(file), eol = text?.includes("\r\n") ? "\r\n" : "\n";
    if (kind === "toml" && text && !text.includes(MARKS.toml[0]) && new RegExp(`^\\s*\\[mcp_servers\\.("?)${SERVER}\\1\\]`, "m").test(text)) return "manual";
    const block = [MARKS[kind][0], ...body.trim().split("\n"), MARKS[kind][1]].join(eol) + eol;
    if (text?.includes(block)) { remember({ kind: "block", file, format: kind, created: false }); return "same"; }
    backup(file);
    const rest = text === null ? "" : cutBlock(text, kind) ?? text;
    remember({ kind: "block", file, format: kind, created: text === null });
    writeText(file, rest === "" ? block : rest.replace(/(\r?\n)*$/, eol + eol) + block);
    return "ok";
}
function dropBlock({ file, format, created }) {
    const text = readText(file), rest = text === null ? null : cutBlock(text, format);
    if (rest === null) return "gone";
    if (created && rest.trim() === "") fs.rmSync(file);
    else writeText(file, rest);
    return "ok";
}

// ---------------------------------------------------------------- Claude Code pela CLI dele

// ~/.claude.json muda o tempo todo enquanto o Claude está aberto: só a própria
// CLI pode mexer nele com segurança. No Windows ela é um .cmd e precisa do shell.
function claude(...args) {
    const line = [CLAUDE, ...args].map((a) => (/^[\w@:.\/-]+$/.test(a) ? a : `"${a}"`)).join(" ");
    const r = spawnSync(line, { shell: true, encoding: "utf8", timeout: 60000, windowsHide: true });
    return { ok: r.status === 0, text: `${r.stdout ?? ""}${r.stderr ?? ""}`.trim() };
}
let claudeSeen = null;
const hasClaude = () => (claudeSeen ??= claude("--version").ok);

// ---------------------------------------------------------------- comandos

const WORD = {
    ok: tr("pronto"), same: tr("já estava pronto"), gone: tr("já não estava lá"),
    kept: tr("aponta para outra pasta, não mexi"), manual: tr("não mexi: o arquivo tem comentários ou um registro feito à mão"),
};
const RULE = `Mods de Don't Starve Together: a pasta \`${S.ROOT.replace(/\\/g, "/")}\` (Workshop Weaver) guarda ferramentas, tarefas e memória dos mods deste computador. Antes de mexer num mod, leia \`AGENTS.md\` nessa pasta.`;

function place() {
    const parent = path.basename(path.dirname(S.ROOT)).toLowerCase();
    if (parent === "mods") return null;
    const deeper = path.basename(path.dirname(path.dirname(S.ROOT))).toLowerCase() === "mods";
    return deeper ? tr("A pasta foi extraída dentro de outra. Mova-a um nível acima, direto para mods.") : tr("A pasta precisa ficar em {1} para o jogo achar o mod.", "Don't Starve Together\\mods");
}

function startWithWindows() {
    const text = `@echo off\r\nchcp 65001 >nul\r\nstart "Workshop Weaver" /min "${process.execPath}" "${CLI}" serve\r\n`;
    remember({ kind: "file", file: AUTOSTART, created: true });
    writeText(AUTOSTART, text);
    say(`${tr("Início com o Windows")}: ${WORD.ok}  (${AUTOSTART})`);
    return 0;
}

function install({ rules = false, autostart = false, only = null } = {}) {
    const bad = place();
    if (bad && !process.env.WW_HOME) { say(`${bad} ${tr("Nada foi alterado.")}`); return 1; }
    const want = (name) => !only || only.some((o) => name.toLowerCase().includes(o.trim().toLowerCase()));
    let n = 0;
    const row = (name, r, file) => { say(`  ${name.padEnd(18)} ${WORD[r] ?? r}${file ? `  (${file})` : ""}`); if (r === "ok" || r === "same") n++; };

    say(tr("Ferramentas de IA:"));
    if (want("Claude Code")) {
        if (hasClaude()) {
            claude("mcp", "remove", "--scope", "user", SERVER);
            const r = claude("mcp", "add", "--scope", "user", SERVER, "--", "node", SCRIPT);
            if (r.ok) remember({ kind: "claude", file: "claude mcp" });
            row("Claude Code", r.ok ? "ok" : tr("o comando recusou: {1}", r.text.slice(0, 200)));
        } else say(`  Claude Code        ${tr("não achei o comando {1}", "claude")}`);
    }
    for (const t of USER_MCP) {
        if (!want(t.name) || !fs.existsSync(at(t.home))) continue;
        const file = fileOf(t);
        const r = t.format === "toml" ? putBlock(file, "toml", tomlBlock(SCRIPT)) : putJson(file, t.format);
        row(t.name, r, file);
        if (r === "manual") say(`     ${tr("Para registrar você mesmo: servidor {1}, comando {2}", SERVER, `node "${SCRIPT}"`)}`);
    }
    if (n === 0) say("  " + tr("Nenhuma ferramenta encontrada na sua pasta de usuário."));

    if (rules) {
        say(tr("Instruções globais:"));
        for (const t of USER_RULES) if (want(t.name) && fs.existsSync(at(t.home))) row(t.name, putBlock(at(t.file), "md", RULE), at(t.file));
    }
    if (autostart) startWithWindows();
    say("\n" + tr("Feche e abra as ferramentas de IA para elas verem o servidor. Para desfazer, use a opção 3."));
    return 0;
}

function uninstall() {
    const log = readLog();
    if (!log.items.length) { say(tr("Não há nada instalado fora da pasta do mod.")); return 0; }
    const left = [];
    for (const it of log.items) {
        let r;
        try {
            if (it.kind === "json") r = dropJson(it);
            else if (it.kind === "block") r = dropBlock(it);
            else if (it.kind === "file") { r = fs.existsSync(it.file) ? "ok" : "gone"; fs.rmSync(it.file, { force: true }); }
            else if (it.kind === "claude") r = !hasClaude() ? tr("não achei o comando {1}", "claude") : claude("mcp", "remove", "--scope", "user", SERVER).ok ? "ok" : "gone";
        } catch (err) { r = tr("falhou: {1}", err.message); }
        if (!["ok", "gone", "kept"].includes(r)) left.push(it);
        say(`  ${it.file}  ${r === "ok" ? tr("removido") : WORD[r] ?? r}`);
    }
    // o que não deu para tirar continua anotado, para tentar de novo
    if (left.length) S.writeJson("setup.json", { version: 2, items: left });
    else fs.rmSync(S.statePath("setup.json"), { force: true });
    say("\n" + tr("Suas tarefas, memórias e versões continuam em {1}. Para tirar o mod, apague a pasta {2}.", "state\\", S.ROOT));
    if (S.gameDir()) say(tr("Perfis, ajustes e medições ficam em {1} (arquivos {2}).", S.gameDir(), "weaver.*"));
    return left.length ? 1 : 0;
}

function check() {
    const items = readLog().items, has = (file) => items.some((x) => x.file === file);
    const git = spawnSync("git", ["--version"], { encoding: "utf8", windowsHide: true });
    const d = daemonInfo();
    const registered = (x) => (x ? tr("registrado") : tr("sem registro"));
    say(`${tr("Lugar da pasta")}: ${place() ?? tr("certo")}`);
    say(`Node: ${process.versions.node}`);
    say(`Git: ${git.status === 0 ? git.stdout.trim().replace("git version ", "") : tr("não achei; só as versões editadas de mods precisam dele ({1})", "git-scm.com")}`);
    say(`${tr("Companheiro")}: ${d ? tr("ligado") : tr("desligado")}`);
    say(`${tr("Início com o Windows")}: ${fs.existsSync(AUTOSTART) ? tr("sim") : tr("não")}`);
    say(tr("Ferramentas de IA:"));
    say(`  Claude Code        ${hasClaude() ? registered(has("claude mcp")) : tr("não achei o comando {1}", "claude")}`);
    for (const t of USER_MCP) if (fs.existsSync(at(t.home))) say(`  ${t.name.padEnd(18)} ${registered((readText(fileOf(t)) ?? "").includes(SCRIPT))}`);
    return place() ? 1 : 0;
}

function openCompanion() {
    if (daemonReady()) { say(tr("O companheiro já está rodando.")); return 0; }
    // janela própria, que continua aberta quando esta fechar
    spawn("cmd.exe", ["/d", "/s", "/c", `"start "Workshop Weaver" "${process.execPath}" "${CLI}" serve"`], { detached: true, stdio: "ignore", windowsVerbatimArguments: true }).unref();
    say(tr("Abri o companheiro em outra janela. Deixe-a aberta enquanto joga."));
    return 0;
}

async function menu() {
    const rl = createInterface({ input: process.stdin, output: process.stdout });
    const letter = tr("s");
    const yes = async (q) => (await rl.question(`${q} [${letter}/N] `)).trim().toLowerCase().startsWith(letter);
    try {
        say(`\nWorkshop Weaver ${S.WW_VERSION}\n\n${tr("O companheiro busca no Workshop, abre pastas e cuida das suas versões de mods. O resto do mod funciona sem ele. Aqui você liga o companheiro e as IAs.")}\n`);
        [tr("Abrir o companheiro agora"), tr("Instalar: registrar nas ferramentas de IA"), tr("Remover tudo que a instalação fez"), tr("Verificar"), tr("Sair")].forEach((x, i) => say(`  ${i + 1}  ${x}`));
        say();
        const c = (await rl.question(tr("Escolha:") + " ")).trim();
        say();
        if (c === "1") {
            openCompanion();
            if (!fs.existsSync(AUTOSTART) && await yes(tr("Abrir o companheiro junto com o Windows (usa cerca de 50 MB de memória)?"))) startWithWindows();
            return 0;
        }
        if (c === "2") {
            const rules = await yes(tr("Acrescentar uma linha sobre o Weaver nas instruções globais das IAs?"));
            const autostart = await yes(tr("Abrir o companheiro junto com o Windows (usa cerca de 50 MB de memória)?"));
            say();
            return install({ rules, autostart });
        }
        if (c === "3") return uninstall();
        if (c === "4") return check();
        return 0;
    } finally { rl.close(); }
}

export async function main(mode, flags = {}) {
    if (!mode) return menu();
    if (mode === "install") return install({ rules: flags.rules === true, autostart: flags.autostart === true, only: typeof flags.only === "string" ? flags.only.split(",") : null });
    if (mode === "uninstall") return uninstall();
    if (mode === "check") return check();
    if (mode === "companion") return openCompanion();
    if (mode === "autostart") return startWithWindows();
    say("uso: setup [install [--rules] [--autostart] [--only=codex,cursor] | uninstall | check | companion | autostart]");
    return 2;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
    const args = process.argv.slice(2);
    const flags = Object.fromEntries(args.filter((a) => a.startsWith("--")).map((a) => { const [k, v] = a.slice(2).split("="); return [k, v ?? true]; }));
    process.exitCode = await main(args.find((a) => !a.startsWith("--")), flags);
}
