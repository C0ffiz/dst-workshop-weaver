// steam.mjs — o que o companheiro faz com a Steam neste PC:
//   as opções de inicialização do jogo, para ele abrir e fechar junto (setup.mjs)
//   as inscrições na Oficina, que o jogo só sabe cancelar todas de uma vez (bridge.mjs)
//
// "Workshop Weaver.exe" (workspace/launcher/Launcher.cs) é quem abre o companheiro sem janela e quem fala com
// a biblioteca da Steam. O instalador o compila neste PC.

import fs from "node:fs";
import path from "node:path";
import { execFile, execFileSync, spawn, spawnSync } from "node:child_process";
import * as S from "./store.mjs";
import { tr } from "./lang.mjs";

export const APP = "322330";
export const LAUNCHER = path.join(S.ROOT, "Workshop Weaver.exe");

// ---------------------------------------------------------------- o abridor

const CSC = ["Framework64", "FrameworkArm64", "Framework"].map((f) => path.join(process.env.WINDIR ?? "C:\\Windows", "Microsoft.NET", f, "v4.0.30319", "csc.exe"));

// compila o abridor e troca o antigo. Devolve o erro, ou null
export function buildLauncher() {
    if (process.platform !== "win32") return tr("só existe para o Windows");
    const csc = CSC.find((f) => fs.existsSync(f));
    if (!csc) return tr("o compilador do Windows não está neste PC");
    const source = path.join(S.ROOT, "workspace", "launcher", "Launcher.cs"), icon = path.join(S.ROOT, "workspace", "launcher", "weaver.ico"), fresh = LAUNCHER + ".new", old = LAUNCHER + ".old";
    const r = spawnSync(csc, ["-nologo", "-target:winexe", "-platform:x64", "-optimize+", `-out:${fresh}`, "-r:System.Windows.Forms.dll", ...(fs.existsSync(icon) ? [`-win32icon:${icon}`] : []), source], { encoding: "utf8", windowsHide: true });
    if (r.status !== 0 || !fs.existsSync(fresh)) return String(r.stdout || r.stderr || r.error || "csc").trim().slice(0, 300);
    fs.mkdirSync(S.STATE, { recursive: true });
    fs.writeFileSync(path.join(S.STATE, "node.txt"), process.execPath);
    // com o jogo aberto, o de agora está em uso: no Windows dá para trocar o nome, mas não apagar
    try { fs.rmSync(old, { force: true }); } catch { /* ainda em uso */ }
    try { if (fs.existsSync(LAUNCHER)) fs.renameSync(LAUNCHER, old); } catch { /* o novo entra na próxima */ }
    try { fs.renameSync(fresh, LAUNCHER); } catch (err) { return err.message; }
    try { fs.rmSync(old, { force: true }); } catch { /* sai na próxima */ }
    return null;
}

// ---------------------------------------------------------------- opções de inicialização

const reg = (key, name) => {
    try { return /REG_\w+\s+(.+?)\s*$/m.exec(execFileSync("reg", ["query", key, "/v", name], { encoding: "utf8", windowsHide: true, stdio: ["ignore", "pipe", "ignore"] }))?.[1] ?? null; } catch { return null; }
};
export const steamDir = () => process.env.WW_STEAM_DIR || reg("HKCU\\Software\\Valve\\Steam", "SteamPath");

// As contas deste PC que já abriram o jogo
export function configFiles() {
    const users = path.join(steamDir() ?? "", "userdata");
    let list = [];
    try { list = fs.readdirSync(users); } catch { /* sem Steam */ }
    return list.filter((u) => /^\d+$/.test(u)).map((u) => path.join(users, u, "config", "localconfig.vdf")).filter((f) => { try { return find(fs.readFileSync(f, "utf8")) !== null; } catch { return false; } });
}

const WHERE = ["UserLocalConfigStore", "Software", "Valve", "Steam", "apps", APP].map((k) => k.toLowerCase());
const unescape = (s) => s.replace(/\\(.)/g, (_, c) => ({ n: "\n", t: "\t" })[c] ?? c);
const escape = (s) => s.replace(/[\\"]/g, "\\$&");

// Anda pelo arquivo sem reescrevê-lo: devolve onde começa o bloco do jogo e, se houver, onde está o valor de LaunchOptions
export function find(text) {
    const token = /"((?:\\[\s\S]|[^"\\])*)"|([{}])|\/\/[^\n]*/g, stack = [];
    let key = null, open = null, value = null, from = null, m;
    while ((m = token.exec(text))) {
        if (m[2] === "{") {
            stack.push((key ?? "").toLowerCase());
            key = null;
            if (stack.length === WHERE.length && stack.every((k, i) => k === WHERE[i])) open = token.lastIndex;
        } else if (m[2] === "}") {
            if (open !== null && stack.length === WHERE.length) return { open, value, from };
            stack.pop();
            key = null;
        } else if (m[1] !== undefined) {
            if (key === null) key = unescape(m[1]);
            else {
                if (open !== null && stack.length === WHERE.length && key.toLowerCase() === "launchoptions") [value, from] = [unescape(m[1]), m.index];
                key = null;
            }
        }
    }
    return null;
}

const mine = `"${LAUNCHER}"`;
// o que já havia continua: argumentos soltos vão depois do jogo, e outro programa que o abra continua antes
export function withUs(now) {
    now = (now ?? "").trim();
    if (now.includes(mine)) return now;
    return now.includes("%command%") ? now.replace("%command%", () => `${mine} %command%`) : `${mine} %command%${now ? " " + now : ""}`;
}
export function withoutUs(now) {
    now = (now ?? "").trim();
    if (!now.includes(mine)) return now;
    now = now.split(mine).join("").replace(/\s{2,}/g, " ").trim();
    return now === "%command%" ? "" : now.startsWith("%command% ") ? now.slice(10).trim() : now;
}

export function change(text, turn) {
    const at = find(text);
    if (!at) return null;
    const next = turn(at.value);
    if (next === (at.value ?? "")) return text;
    if (at.value !== null) {
        const end = at.from + /^"(?:\\[\s\S]|[^"\\])*"/.exec(text.slice(at.from))[0].length;
        return `${text.slice(0, at.from)}"${escape(next)}"${text.slice(end)}`;
    }
    const nl = text.includes("\r\n") ? "\r\n" : "\n", tab = "\t".repeat(WHERE.length);
    return `${text.slice(0, at.open)}${nl}${tab}"LaunchOptions"\t\t"${escape(next)}"${text.slice(at.open)}`;
}

export const opensWithGame = () => configFiles().some((f) => (find(fs.readFileSync(f, "utf8"))?.value ?? "").includes(mine));

const steamRunning = () => !process.env.WW_STEAM_DIR && /steam\.exe/i.test(spawnSync("tasklist", ["/fi", "imagename eq steam.exe", "/fo", "csv", "/nh"], { encoding: "utf8", windowsHide: true }).stdout ?? "");

// A Steam guarda as opções na memória e regrava o arquivo ao sair: com ela aberta, a mudança se perderia.
// Fecha, muda, confere e abre de novo. Devolve quantas contas mudaram; lança erro se não deu.
export async function setLaunch(on) {
    const files = configFiles().filter((f) => { const t = fs.readFileSync(f, "utf8"); return change(t, on ? withUs : withoutUs) !== t; });
    if (!files.length) return 0;
    const exe = path.join(steamDir(), "steam.exe"), was = steamRunning();
    if (was) {
        spawn(exe, ["-shutdown"], { detached: true, stdio: "ignore" }).unref();
        for (let i = 0; i < 60 && steamRunning(); i++) await new Promise((r) => setTimeout(r, 1000));
        if (steamRunning()) throw new Error(tr("a Steam não fechou"));
    }
    try {
        for (const f of files) {
            const text = fs.readFileSync(f, "utf8"), next = change(text, on ? withUs : withoutUs);
            const want = (on ? withUs : withoutUs)(find(text).value), got = find(next);
            // só grava se o arquivo novo, lido de novo, diz exatamente o que se queria e nada mais mudou de tamanho
            if (!got || (got.value ?? "") !== want || Buffer.byteLength(next) - Buffer.byteLength(text) > 2000) throw new Error(tr("não entendi o arquivo da Steam"));
            const safe = S.statePath(path.join("backups", `${new Date().toISOString().replace(/\D/g, "").slice(0, 14)}-localconfig-${path.basename(path.dirname(path.dirname(f)))}.vdf`));
            fs.mkdirSync(path.dirname(safe), { recursive: true });
            fs.copyFileSync(f, safe);
            fs.writeFileSync(f + ".ww-tmp", next);
            fs.renameSync(f + ".ww-tmp", f);
        }
    } finally {
        if (was) spawn(exe, ["-silent"], { detached: true, stdio: "ignore" }).unref();
    }
    return files.length;
}

// ---------------------------------------------------------------- inscrições

// os testes trocam run
export const helper = {
    run(...args) {
        const dll = path.join(S.GAME_ROOT ?? "", "bin64", "steam_api64.dll");
        if (!fs.existsSync(LAUNCHER) || !fs.existsSync(dll)) return Promise.reject(new Error(tr("isto precisa do companheiro instalado no Windows")));
        return new Promise((done, fail) => execFile(LAUNCHER, ["--steam", dll, ...args], { timeout: 20000, windowsHide: true }, (err, out) =>
            (err ? fail(new Error(err.code === 3 ? tr("a Steam não está aberta") : tr("a Steam não respondeu ao pedido"))) : done(out))));
    },
};
export const subscribed = async () => (await helper.run("list")).split(/\s+/).filter((x) => /^\d+$/.test(x));
export async function unsubscribe(id) {
    if (!/^\d+$/.test(String(id))) throw new Error(tr("este mod não veio do Workshop"));
    await helper.run("unsubscribe", String(id));
}
