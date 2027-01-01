// setup.mjs — prepara o companheiro: acha o jogo, tira a cópia antiga do Weaver da
// pasta mods, e liga e desliga o que fica FORA desta pasta (ferramentas de IA,
// instruções globais, menu Iniciar e as opções de inicialização do jogo na Steam).
// Quem chama: install.ps1, install-uninstall.bat ou `node workspace/ww.mjs setup`.
//
// O mod, que vem da Oficina, funciona no jogo sem nada disto.
//
// Cada mudança entra em state/setup.json na hora em que é feita. Desinstalar
// tira só o que está lá e continua nosso; o que você editou depois fica. Antes
// da primeira mudança num arquivo, uma cópia vai para state/backups/.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { tr } from "./lib/lang.mjs";
import * as S from "./lib/store.mjs";
import { FORMATS, SERVER, USER_MCP, USER_RULES, tomlBlock } from "./lib/adapters.mjs";
import { daemonInfo } from "./lib/bridge.mjs";
import { LAUNCHER, buildLauncher, configFiles, opensWithGame, setLaunch } from "./lib/steam.mjs";

const HOME = process.env.WW_HOME || os.homedir();
const PROGRAMS = path.join(process.env.WW_HOME ? path.join(HOME, "AppData", "Roaming") : process.env.APPDATA || HOME, "Microsoft", "Windows", "Start Menu", "Programs");
const AUTOSTART = path.join(PROGRAMS, "Startup", "Workshop Weaver.cmd"); // até a 0.5, abria com o Windows
const SHORTCUT = path.join(PROGRAMS, "Workshop Weaver.lnk");
const WORKSHOP = "https://steamcommunity.com/sharedfiles/filedetails/?id=3866393074";
const SCRIPT = path.join(S.ROOT, "workspace", "mcp-server.mjs").replace(/\\/g, "/");
const CLI = path.join(S.ROOT, "workspace", "ww.mjs");
const CLAUDE = process.env.WW_CLAUDE || "claude";
// o node do próprio companheiro não está no PATH
const NODE = spawnSync("node", ["--version"], { windowsHide: true }).status === 0 ? "node" : process.execPath;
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
    const value = f.value(SCRIPT, NODE);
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

// ---------------------------------------------------------------- o jogo e a cópia antiga

const noGame = () => (S.GAME_ROOT ? null : tr("Não achei o jogo neste computador. Diga a pasta dele com: {1}", `node "${CLI}" setup game "…\\Don't Starve Together"`));

function setGame(dir) {
    dir = path.resolve(String(dir ?? "").trim().replace(/^"|"$/g, ""));
    if (!fs.existsSync(path.join(dir, "mods")) || !fs.existsSync(path.join(dir, "data"))) { say(tr("Esta não é a pasta do jogo: {1}", dir)); return 1; }
    S.writeJson("game.json", { dir });
    say(tr("Jogo: {1}", dir));
    return 0;
}

const gameRunning = () => {
    if (process.env.WW_HOME) return false;
    const r = process.platform === "win32" ? spawnSync("tasklist", ["/fo", "csv", "/nh"], { encoding: "utf8", windowsHide: true }) : spawnSync("ps", ["-A", "-o", "comm="], { encoding: "utf8" });
    return /dontstarve(?!.*dedicated)/i.test((r.stdout ?? "").split("\n").filter((l) => !/dedicated/i.test(l)).join("\n"));
};

// Até a 0.4 o Weaver completo ia inteiro para a pasta mods. Com a cópia da Oficina, o jogo mostra dois iguais.
function oldCopies() {
    let list = [];
    try { list = fs.readdirSync(S.MODS_DIR, { withFileTypes: true }); } catch { /* sem jogo */ }
    return list.filter((d) => d.isDirectory() && !/^(workshop-|wwb-)/.test(d.name)).map((d) => path.join(S.MODS_DIR, d.name)).filter((d) => S.isWeaver(d) && path.resolve(d) !== S.ROOT);
}

// fs.cpSync, no Windows, erra o nome da pasta quando o caminho tem acento (Node 22.23, 31/12/2026)
function copyDir(from, to, skip = new Set(), rel = "") {
    fs.mkdirSync(path.join(to, rel), { recursive: true });
    for (const d of fs.readdirSync(path.join(from, rel), { withFileTypes: true })) {
        const p = path.join(rel, d.name);
        if (skip.has(p)) continue;
        if (d.isDirectory()) copyDir(from, to, skip, p);
        else if (d.isFile()) fs.copyFileSync(path.join(from, p), path.join(to, p));
    }
}

// Traz tarefas, memórias e versões, refaz os registros das IAs com o lugar novo, e guarda a pasta
// antiga aqui dentro. Nada é apagado.
function migrate(old) {
    old = path.resolve(old);
    const from = path.join(old, "state");
    let items = [];
    try { items = JSON.parse(fs.readFileSync(path.join(from, "setup.json"), "utf8")).items ?? []; } catch { /* nada registrado */ }
    const script = path.join(old, "workspace", "setup.mjs");
    if (items.length && fs.existsSync(script)) {
        const env = { ...process.env };
        delete env.WW_STATE_DIR;
        spawnSync(process.execPath, [script, "uninstall"], { stdio: "ignore", windowsHide: true, env });
    }
    // com tarefas aqui, as duas ficam como estão: as antigas continuam na pasta guardada
    if (fs.existsSync(from) && !fs.existsSync(S.statePath("shared/board.json"))) {
        const skip = new Set(["setup.json", "game.json", path.join("shared", ".lock"), path.join("game", "daemon.json")]);
        copyDir(from, S.STATE, skip);
        say("  " + tr("Tarefas, memórias e versões: trazidas."));
    }
    const kept = path.join(S.ROOT, "old-copy", `${path.basename(old)}-${new Date().toISOString().replace(/\D/g, "").slice(0, 14)}`);
    copyDir(old, kept); // copiar e apagar: o jogo pode estar em outro disco
    fs.rmSync(old, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
    say("  " + tr("A cópia saiu da pasta mods e está guardada em {1}.", kept));
    const ai = items.some((x) => ["json", "claude"].includes(x.kind) || (x.kind === "block" && x.format === "toml"));
    if (ai) install({ rules: items.some((x) => x.kind === "block" && x.format === "md") });
    return 0;
}

// O install.ps1 vai tirar o companheiro daqui. 3: as opções de inicialização da Steam ainda chamam o
// abridor, então ele precisa ficar, ou o jogo não abriria
async function leave(quiet) {
    const r = uninstall();
    S.takeBack();
    if (!opensWithGame()) return r;
    const rl = quiet ? null : terminal();
    try {
        const go = quiet ? false : await asker(rl)("\n" + tr("As opções de inicialização do jogo ainda chamam o companheiro. Tirar de lá? A Steam fecha e abre de novo."), true);
        if (go) { await setLaunch(false); return r; }
    } catch (err) { say(tr("Não deu: {1}.", err.message)); } finally { rl?.close(); }
    say(tr("Um arquivo fica, {1}, para o jogo continuar abrindo. Para tirá-lo, limpe antes as opções de inicialização do jogo na Steam.", LAUNCHER));
    return 3;
}

// ---------------------------------------------------------------- menu Iniciar

// O atalho abre o jogo já com o companheiro, ou o companheiro para o jogo que já está aberto
function shortcut() {
    if (process.platform !== "win32") return;
    const why = buildLauncher();
    if (why) say(tr("O companheiro vai abrir numa janela: {1}.", why));
    const [target, args] = why && !fs.existsSync(LAUNCHER) ? [process.execPath, `"${CLI}" serve`] : [LAUNCHER, ""];
    if (fs.existsSync(AUTOSTART)) fs.rmSync(AUTOSTART, { force: true });
    const q = (s) => `'${s.replaceAll("'", "''")}'`;
    fs.mkdirSync(PROGRAMS, { recursive: true });
    const r = spawnSync("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command",
        `$s=(New-Object -ComObject WScript.Shell).CreateShortcut(${q(SHORTCUT)});$s.TargetPath=${q(target)};$s.Arguments=${q(args)};$s.WorkingDirectory=${q(S.ROOT)};$s.WindowStyle=7;$s.Save()`], { windowsHide: true });
    if (r.status === 0) remember({ kind: "file", file: SHORTCUT, created: true });
}

// O companheiro abre e fecha com o jogo: nada fica rodando com ele fechado, nem abre com o Windows.
async function openWithGame(ask) {
    if (process.platform !== "win32" || !fs.existsSync(LAUNCHER) || opensWithGame()) return;
    const byHand = tr("Para fazer você mesmo, cole isto na Steam, em Don't Starve Together > Propriedades > Opções de inicialização: {1}", `"${LAUNCHER}" %command%`);
    if (!configFiles().length) return say("\n" + byHand);
    if (!await ask(tr("Abrir o companheiro junto com o jogo, sem janela, e fechar com ele? A Steam fecha e abre de novo, para guardar isso nas opções de inicialização do jogo."), true)) {
        return say(tr("Tudo bem. Quando quiser o companheiro, abra o jogo por {1}, no menu Iniciar.", "Workshop Weaver"));
    }
    try {
        await setLaunch(true);
        say("  " + tr("Pronto: ele abre e fecha com o jogo."));
    } catch (err) { say("  " + tr("Não deu: {1}.", err.message) + " " + byHand); }
}

function install({ rules = false, only = null } = {}) {
    if (noGame()) say(noGame());
    const want = (name) => !only || only.some((o) => name.toLowerCase().includes(o.trim().toLowerCase()));
    let n = 0;
    const row = (name, r, file) => { say(`  ${name.padEnd(18)} ${WORD[r] ?? r}${file ? `  (${file})` : ""}`); if (r === "ok" || r === "same") n++; };

    say(tr("Ferramentas de IA:"));
    if (want("Claude Code")) {
        if (hasClaude()) {
            claude("mcp", "remove", "--scope", "user", SERVER);
            const r = claude("mcp", "add", "--scope", "user", SERVER, "--", NODE, SCRIPT);
            if (r.ok) remember({ kind: "claude", file: "claude mcp" });
            row("Claude Code", r.ok ? "ok" : tr("o comando recusou: {1}", r.text.slice(0, 200)));
        } else say(`  Claude Code        ${tr("não achei o comando {1}", "claude")}`);
    }
    for (const t of USER_MCP) {
        if (!want(t.name) || !fs.existsSync(at(t.home))) continue;
        const file = fileOf(t);
        const r = t.format === "toml" ? putBlock(file, "toml", tomlBlock(SCRIPT, NODE)) : putJson(file, t.format);
        row(t.name, r, file);
        if (r === "manual") say(`     ${tr("Para registrar você mesmo: servidor {1}, comando {2}", SERVER, `${NODE} "${SCRIPT}"`)}`);
    }
    if (n === 0) say("  " + tr("Nenhuma ferramenta encontrada na sua pasta de usuário."));

    if (rules) {
        say(tr("Instruções globais:"));
        for (const t of USER_RULES) if (want(t.name) && fs.existsSync(at(t.home))) row(t.name, putBlock(at(t.file), "md", RULE), at(t.file));
    }
    say("\n" + tr("Feche e abra as ferramentas de IA para elas verem o servidor."));
    return 0;
}

function uninstall() {
    const log = readLog();
    if (!log.items.length) { say(tr("Não há nada instalado fora desta pasta.")); return 0; }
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
    say("\n" + tr("Suas tarefas, memórias e versões continuam em {1}.", S.STATE));
    if (S.gameDir()) say(tr("Perfis, ajustes e medições ficam em {1} (arquivos {2}).", S.gameDir(), "weaver.*"));
    return left.length ? 1 : 0;
}

function check() {
    const items = readLog().items, has = (file) => items.some((x) => x.file === file);
    const git = spawnSync("git", ["--version"], { encoding: "utf8", windowsHide: true });
    const d = daemonInfo();
    const registered = (x) => (x ? tr("registrado") : tr("sem registro"));
    say(tr("Jogo: {1}", S.GAME_ROOT ?? tr("não achei")));
    for (const c of oldCopies()) say(tr("Há outra cópia do Weaver na pasta mods: {1}", c));
    say(`Node: ${process.versions.node}`);
    say(`Git: ${git.status === 0 ? git.stdout.trim().replace("git version ", "") : tr("não achei; só as versões editadas de mods precisam dele ({1})", "git-scm.com")}`);
    say(`${tr("Companheiro")}: ${d ? tr("ligado") : tr("desligado")}`);
    say(`${tr("Abre com o jogo")}: ${opensWithGame() ? tr("sim") : tr("não")}`);
    say(tr("Ferramentas de IA:"));
    say(`  Claude Code        ${hasClaude() ? registered(has("claude mcp")) : tr("não achei o comando {1}", "claude")}`);
    for (const t of USER_MCP) if (fs.existsSync(at(t.home))) say(`  ${t.name.padEnd(18)} ${registered((readText(fileOf(t)) ?? "").includes(SCRIPT))}`);
    return S.GAME_ROOT ? 0 : 1;
}

// fecha a janela do companheiro, para trocar os arquivos. Um que uma IA abriu passa a vez sozinho
function closeCompanion() {
    const d = daemonInfo();
    if (d?.how === "serve") try { process.kill(d.pid); } catch { /* já fechou */ }
    return 0;
}

// Depois de o install.ps1 pôr os arquivos no lugar. again: já estava instalado, e só se pergunta o que é novo
async function first({ again = false, quiet = false } = {}) {
    const rl = quiet ? null : terminal();
    const yes = quiet ? async () => false : asker(rl);
    try {
        say(`\nWorkshop Weaver ${S.WW_VERSION}\n`);
        if (!S.GAME_ROOT) {
            if (quiet) { say(noGame()); return 1; }
            const dir = await rl.question(tr("Não achei o jogo. Cole aqui a pasta dele (a que tem mods e data):") + " ");
            if (setGame(dir)) return 1;
            // as pastas do jogo são lidas ao abrir: recomeça já sabendo
            rl.close();
            return spawnSync(process.execPath, [fileURLToPath(import.meta.url), again ? "updated" : "first"], { stdio: "inherit" }).status ?? 1;
        }
        say(tr("Jogo: {1}", S.GAME_ROOT));
        for (const old of oldCopies()) {
            say("\n" + tr("O Weaver também está na pasta mods, então o jogo mostra dois iguais: {1}", old));
            if (!await yes(tr("Tirar essa cópia? Suas tarefas, memórias e versões vêm junto, e a pasta fica guardada."))) continue;
            while (gameRunning()) await rl.question(tr("Feche o jogo e aperte Enter.") + " ");
            migrate(old);
            say("  " + tr("No jogo, confira em Mods se o Workshop Weaver da Oficina está ligado."));
        }
        shortcut();
        say();
        await openWithGame(yes);
        if (!again) {
            const tools = [...(hasClaude() ? ["Claude Code"] : []), ...USER_MCP.filter((t) => fs.existsSync(at(t.home))).map((t) => t.name)];
            if (tools.length && await yes("\n" + tr("Registrar nas ferramentas de IA que você tem ({1})?", tools.join(", ")))) install();
        }
        say();
        if (!quiet && gameRunning()) openCompanion();
        if (!S.modDir("workshop-3866393074") && !oldCopies().length) say("\n" + tr("Falta o mod: assine na Oficina e ligue em Mods. {1}", WORKSHOP));
        say("\n" + tr("Pronto. Para atualizar ou tirar o companheiro, rode o mesmo comando de novo."));
        return 0;
    } finally { rl?.close(); }
}

function openCompanion() {
    if (daemonInfo()) { say(tr("O companheiro já está rodando.")); return 0; }
    if (fs.existsSync(LAUNCHER)) {
        if (!gameRunning()) { say(tr("O companheiro trabalha com o jogo aberto. Abra o jogo por {1}, no menu Iniciar.", "Workshop Weaver")); return 0; }
        spawn(LAUNCHER, [], { detached: true, stdio: "ignore" }).unref();
        say(tr("Companheiro aberto, sem janela. Ele fecha com o jogo."));
        return 0;
    }
    if (process.platform !== "win32") { say(tr("Para abrir o companheiro: {1}", `node "${CLI}" serve`)); return 0; }
    // janela própria, que continua aberta quando esta fechar
    spawn("cmd.exe", ["/d", "/s", "/c", `"start "Workshop Weaver" "${process.execPath}" "${CLI}" serve"`], { detached: true, stdio: "ignore", windowsVerbatimArguments: true }).unref();
    say(tr("Abri o companheiro em outra janela. Deixe-a aberta enquanto joga."));
    return 0;
}

// perguntas no terminal. As respostas entram numa fila: coladas de uma vez, nenhuma se perde
function terminal() {
    const rl = createInterface({ input: process.stdin }), lines = [];
    let waiting = null, ended = false;
    rl.on("line", (l) => { if (waiting) { waiting(l); waiting = null; } else lines.push(l); });
    rl.on("close", () => { ended = true; waiting?.(""); });
    return {
        question(text) {
            process.stdout.write(text);
            return lines.length || ended ? Promise.resolve(lines.shift() ?? "") : new Promise((done) => { waiting = done; });
        },
        close: () => rl.close(),
    };
}

// a pergunta mostra em maiúscula o que o Enter sozinho responde
const asker = (rl) => async (q, usual = false) => {
    const y = tr("s");
    const a = (await rl.question(`${q} [${usual ? `${y.toUpperCase()}/n` : `${y}/N`}] `)).trim().toLowerCase();
    return a === "" ? usual : a.startsWith(y);
};

async function menu() {
    const rl = terminal(), yes = asker(rl);
    try {
        say(`\nWorkshop Weaver ${S.WW_VERSION}\n\n${tr("O companheiro busca no Workshop, abre pastas e cuida das suas versões de mods. O resto do mod funciona sem ele. Aqui você liga o companheiro e as IAs.")}\n`);
        [tr("Abrir o companheiro agora"), tr("Abrir o companheiro junto com o jogo"), tr("Instalar: registrar nas ferramentas de IA"), tr("Remover tudo que a instalação fez"), tr("Verificar"), tr("Sair")].forEach((x, i) => say(`  ${i + 1}  ${x}`));
        say();
        const c = (await rl.question(tr("Escolha:") + " ")).trim();
        say();
        if (c === "1") return openCompanion();
        if (c === "2") {
            if (!fs.existsSync(LAUNCHER)) shortcut();
            if (opensWithGame()) say(tr("Pronto: ele abre e fecha com o jogo."));
            else await openWithGame(yes);
            return 0;
        }
        if (c === "3") {
            const rules = await yes(tr("Acrescentar uma linha sobre o Weaver nas instruções globais das IAs?"));
            say();
            return install({ rules });
        }
        if (c === "4") return uninstall();
        if (c === "5") return check();
        return 0;
    } finally { rl.close(); }
}

export async function main(mode, flags = {}) {
    if (!mode) return menu();
    if (mode === "install") return install({ rules: flags.rules === true, only: typeof flags.only === "string" ? flags.only.split(",") : null });
    if (mode === "uninstall") return flags.all ? leave(flags.quiet === true) : uninstall();
    if (mode === "check") return check();
    if (mode === "companion") return openCompanion();
    if (mode === "with-game") { await setLaunch(flags.dir !== "off"); return check(); }
    if (mode === "game") return setGame(flags.dir);
    if (mode === "first") return first({ quiet: flags.quiet === true });
    if (mode === "updated") return first({ again: true, quiet: flags.quiet === true });
    if (mode === "close") return closeCompanion();
    if (mode === "migrate") { for (const old of oldCopies()) migrate(old); return 0; }
    say("uso: setup [install [--rules] [--only=codex,cursor] | uninstall | check | companion | with-game [off] | game <pasta> | migrate]");
    return 2;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
    const args = process.argv.slice(2);
    const flags = Object.fromEntries(args.filter((a) => a.startsWith("--")).map((a) => { const [k, v] = a.slice(2).split("="); return [k, v ?? true]; }));
    const [mode, dir] = args.filter((a) => !a.startsWith("--"));
    process.exitCode = await main(mode, { ...flags, dir });
}
