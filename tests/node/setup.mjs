#!/usr/bin/env node
// Instalador, numa pasta de usuário falsa. Nada aqui toca nas suas ferramentas.

import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { ROOT, STATE, TMP, lib, write, read, test, ok, eq, done } from "./util.mjs";

const HOME = path.join(TMP, "Usuário d'Água (x86)");
const h = (...p) => path.join(HOME, ...p);
// claude falso: anota o que recebeu
const bin = path.join(TMP, "bin dir"), calls = path.join(TMP, "claude.txt");
write(path.join(bin, "claude.cmd"), `@echo off\r\necho %*>>"${calls}"\r\nexit /b 0\r\n`);
Object.assign(process.env, { WW_HOME: HOME, WW_CLAUDE: path.join(bin, "claude.cmd") });
if (process.platform !== "win32") { console.log("instalador: pulado, só no Windows"); process.exit(0); }

// não com fs.cpSync: ele erra pastas com acento no Windows
function copyDir(from, to) {
    fs.mkdirSync(to, { recursive: true });
    for (const d of fs.readdirSync(from, { withFileTypes: true })) d.isDirectory() ? copyDir(path.join(from, d.name), path.join(to, d.name)) : fs.copyFileSync(path.join(from, d.name), path.join(to, d.name));
}
const setup = (...args) => spawnSync(process.execPath, [path.join(ROOT, "workspace", "setup.mjs"), ...args], { encoding: "utf8" });
const SCRIPT = path.join(ROOT, "workspace", "mcp-server.mjs").replace(/\\/g, "/");
const snapshot = () => Object.fromEntries(fs.readdirSync(HOME, { recursive: true, withFileTypes: true }).filter((d) => d.isFile()).map((d) => { const p = path.join(d.parentPath, d.name); return [path.relative(HOME, p), read(p)]; }));

const CODEX = 'model = "x"\r\n\r\n[mcp_servers.outro]\r\ncommand = "a"\r\n';
write(h(".codex", "config.toml"), CODEX);
write(h(".cursor", "mcp.json"), '{\n\t"mcpServers": {\n\t\t"outro": {\n\t\t\t"command": "a"\n\t\t}\n\t}\n}\n');
write(h(".config", "kilo", "kilo.jsonc"), '{\n  // meu comentário\n  "mcp": {}\n}\n');
write(h(".config", "opencode", "opencode.jsonc"), '{\n  "$schema": "https://opencode.ai/config.json"\n}\n');
write(h(".claude", "CLAUDE.md"), "# Minhas regras\n");
fs.mkdirSync(h(".gemini"), { recursive: true });
const before = snapshot();

await test("instalar: registra em cada formato, sem perder o que já havia", () => {
    const r = setup("install", "--rules", "--autostart");
    eq(r.status, 0, r.stdout + r.stderr);
    eq(JSON.parse(read(h(".cursor", "mcp.json"))).mcpServers, { outro: { command: "a" }, dst_mod_bridge: { command: "node", args: [SCRIPT] } });
    ok(read(h(".cursor", "mcp.json")).includes('\n\t"mcpServers"'), "mantém a indentação");
    const toml = read(h(".codex", "config.toml"));
    ok(toml.startsWith(CODEX) && !/[^\r]\n/.test(toml), "só acrescenta, com a mesma quebra de linha");
    ok(!fs.existsSync(h(".config", "opencode", "opencode.json")), "usa o arquivo que já existe");
    eq(JSON.parse(read(h(".config", "opencode", "opencode.jsonc"))).mcp.dst_mod_bridge.command, ["node", SCRIPT]);
    eq(JSON.parse(read(h(".gemini", "settings.json"))).mcpServers.dst_mod_bridge.args, [SCRIPT]);
    eq(read(h(".config", "kilo", "kilo.jsonc")), before[path.join(".config", "kilo", "kilo.jsonc")], "com comentário: não mexe");
    ok(r.stdout.includes("Para registrar você mesmo"));
    ok(!fs.existsSync(h(".qwen")), "ferramenta que não existe não ganha pasta");
    ok(read(h(".claude", "CLAUDE.md")).startsWith("# Minhas regras\n") && read(h(".claude", "CLAUDE.md")).includes("AGENTS.md"));
    ok(/mcp add --scope user dst_mod_bridge -- node "?.*mcp-server\.mjs/.test(read(calls)), read(calls));
    ok(fs.readdirSync(path.join(STATE, "backups")).length >= 3);
});

await test("o TOML é válido com o apóstrofo do caminho", () => {
    const py = spawnSync("python", ["-I", "-c", "import sys,tomllib;print(tomllib.load(open(sys.argv[1],'rb'))['mcp_servers']['dst_mod_bridge']['args'][0])", h(".codex", "config.toml")], { encoding: "utf8", env: { ...process.env, PYTHONUTF8: "1" } });
    if (py.error) return; // sem Python: nada a conferir
    eq(py.stdout.trim(), SCRIPT, py.stderr);
});

await test("instalar de novo não duplica nada", () => {
    const a = snapshot();
    eq(setup("install", "--rules", "--autostart").status, 0);
    eq(snapshot(), a);
});

await test("remover: volta ao que era e respeita o que você mudou depois", () => {
    const p = h(".cursor", "mcp.json"), j = JSON.parse(read(p));
    j.mcpServers.novo = { command: "b" };
    fs.writeFileSync(p, JSON.stringify(j, null, "\t") + "\n");
    fs.appendFileSync(h(".claude", "CLAUDE.md"), "\nlinha nova\n");
    write(path.join(STATE, "shared", "nota.txt"), "fica");
    const r = setup("uninstall");
    eq(r.status, 0, r.stdout + r.stderr);
    const after = snapshot();
    eq(Object.keys(JSON.parse(after[path.join(".cursor", "mcp.json")]).mcpServers), ["outro", "novo"]);
    eq(after[path.join(".claude", "CLAUDE.md")], "# Minhas regras\n\nlinha nova\n");
    for (const k of Object.keys(before)) if (!/cursor|CLAUDE/.test(k)) eq(after[k], before[k], k);
    eq(Object.keys(after).sort(), Object.keys(before).sort(), "nenhum arquivo novo sobrou");
    ok(read(calls).trim().endsWith("mcp remove --scope user dst_mod_bridge"));
    ok(fs.existsSync(path.join(STATE, "shared", "nota.txt")), "state/ intacto");
    ok(setup("uninstall").stdout.includes("Não há nada instalado"));
    // só o companheiro, para quem não usa IA
    eq(setup("autostart").status, 0);
    const extra = Object.entries(snapshot()).filter(([k]) => !(k in after));
    eq(extra.length, 1, "um arquivo, o de início");
    ok(extra[0][0].endsWith("Workshop Weaver.cmd") && extra[0][1].includes(" serve"), extra[0].join("\n"));
    eq(setup("uninstall").status, 0);
    eq(snapshot(), after);
});

await test("registro de outra cópia do Weaver não é apagado", () => {
    setup("install", "--only=cursor");
    const p = h(".cursor", "mcp.json"), j = JSON.parse(read(p));
    j.mcpServers.dst_mod_bridge.args = ["D:/outra/copia/mcp-server.mjs"];
    fs.writeFileSync(p, JSON.stringify(j));
    ok(setup("uninstall").stdout.includes("aponta para outra pasta"));
    ok(read(p).includes("D:/outra/copia"));
});

await test("o .bat funciona num caminho com apóstrofo e parênteses, de qualquer pasta", () => {
    const run = (bat, ...args) => spawnSync("cmd.exe", ["/d", "/s", "/c", `""${bat}" ${args.join(" ")}"`], { encoding: "utf8", windowsVerbatimArguments: true });
    const away = path.join(TMP, "Downloads (1)", "d'Água");
    for (const d of ["workspace", "scripts/ww_lang"]) copyDir(path.join(ROOT, d), path.join(away, d));
    for (const f of ["install-uninstall.bat", "modinfo.lua"]) fs.copyFileSync(path.join(ROOT, f), path.join(away, f));
    const r = run(path.join(away, "install-uninstall.bat"), "check");
    ok(r.stdout.includes("Jogo: ") && r.stdout.includes("Companheiro"), r.stdout + r.stderr);
    const lone = path.join(TMP, "solto", "x.bat");
    fs.mkdirSync(path.dirname(lone)); fs.copyFileSync(path.join(ROOT, "install-uninstall.bat"), lone);
    ok(run(lone, "install").stdout.includes("Extraia a pasta inteira"));
});

// o companheiro numa pasta só dele, como o install.ps1 deixa
const COMP = path.join(TMP, "João", "Local", "Workshop Weaver"), GAME = path.join(TMP, "Steam (x86)", "steamapps", "common", "Don't Starve Together");
const answer = (input, ...args) => spawnSync(process.execPath, [path.join(COMP, "workspace", "setup.mjs"), ...args], { encoding: "utf8", input, env: { ...process.env, WW_STATE_DIR: "", WW_MODS_DIR: path.join(GAME, "mods"), WW_GAME_DIR: path.join(TMP, "unsafedata") } });
function place(dir) { for (const d of ["workspace", "scripts", "ai"]) copyDir(path.join(ROOT, d), path.join(dir, d)); fs.copyFileSync(path.join(ROOT, "modinfo.lua"), path.join(dir, "modinfo.lua")); }
for (const d of ["mods", "data"]) fs.mkdirSync(path.join(GAME, d), { recursive: true });
place(COMP);

await test("a cópia antiga da pasta mods: sem um sim, fica", () => {
    const old = path.join(GAME, "mods", "dst-workshop-weaver-main");
    place(old);
    write(path.join(old, "state", "shared", "board.json"), '{"version":1,"seq":3,"updated":1,"tasks":{"T-0001":{"id":"T-0001","title":"antiga","status":"planned","updated":1}}}');
    write(path.join(old, "state", "repos", "wwb-x", "meta.json"), "{}");
    const r = answer("n\nn\nn\n", "first");
    eq(r.status, 0, r.stdout + r.stderr);
    ok(r.stdout.includes("dois iguais") && fs.existsSync(path.join(old, "modinfo.lua")), r.stdout);
});

await test("com um sim, sai do jogo e fica guardada; tarefas, versões e registros das IAs vêm junto", () => {
    const old = path.join(GAME, "mods", "dst-workshop-weaver-main");
    // registrada a partir da pasta antiga
    const reg = spawnSync(process.execPath, [path.join(old, "workspace", "setup.mjs"), "install", "--only=cursor"], { encoding: "utf8", env: { ...process.env, WW_STATE_DIR: "", WW_GAME_DIR: path.join(TMP, "unsafedata") } });
    ok(read(h(".cursor", "mcp.json")).includes("dst-workshop-weaver-main"), reg.stdout + reg.stderr);
    const r = answer("s\n", "updated");
    eq(r.status, 0, r.stdout + r.stderr);
    ok(!fs.existsSync(old), "saiu da pasta mods");
    const kept = fs.readdirSync(path.join(COMP, "old-copy"));
    ok(kept.length === 1 && fs.existsSync(path.join(COMP, "old-copy", kept[0], "state", "shared", "board.json")), "guardada inteira");
    eq(JSON.parse(read(path.join(COMP, "state", "shared", "board.json"))).tasks["T-0001"].title, "antiga");
    ok(fs.existsSync(path.join(COMP, "state", "repos", "wwb-x", "meta.json")), "versões");
    const reg2 = JSON.parse(read(h(".cursor", "mcp.json"))).mcpServers.dst_mod_bridge;
    ok(reg2.args[0].startsWith(COMP.replaceAll("\\", "/")), JSON.stringify(reg2));
    ok(fs.existsSync(h("AppData", "Roaming", "Microsoft", "Windows", "Start Menu", "Programs", "Workshop Weaver.lnk")), "menu Iniciar");
    ok(!answer("", "updated").stdout.includes("dois iguais"), "não pergunta de novo");
});

await test("o jogo lê do lado dele o que o companheiro escreve, também depois de trocar de conta da Steam", () => {
    const run = (dir) => spawnSync(process.execPath, [path.join(COMP, "workspace", "ww.mjs"), "serve", "--once"], { encoding: "utf8", env: { ...process.env, WW_STATE_DIR: "", WW_MODS_DIR: path.join(GAME, "mods"), WW_GAME_DIR: dir } });
    for (const conta of ["conta1", "conta2"]) {
        const dir = path.join(TMP, conta, "client_save", "unsafedata");
        fs.mkdirSync(dir, { recursive: true });
        const r = run(dir);
        eq(r.status, 0, r.stdout + r.stderr);
        eq(JSON.parse(read(path.join(dir, "weaver.shared.board.json"))).tasks["T-0001"].title, "antiga", conta);
        ok(JSON.parse(read(path.join(dir, "weaver.game.inbox.json"))).hb > 0, "sinal de vida");
        ok(fs.existsSync(path.join(dir, "weaver.shared.index.json")), "índice");
    }
});

await test("desinstalar tira os registros e o atalho, e deixa os dados", () => {
    const r = answer("", "uninstall");
    eq(r.status, 0, r.stdout + r.stderr);
    ok(!read(h(".cursor", "mcp.json")).includes("Workshop Weaver/workspace"), "registro");
    ok(!fs.existsSync(h("AppData", "Roaming", "Microsoft", "Windows", "Start Menu", "Programs", "Workshop Weaver.lnk")), "atalho");
    ok(fs.existsSync(path.join(COMP, "state", "shared", "board.json")));
});

await test("sem o jogo nas bibliotecas da Steam: aceita a pasta colada, com aspas", () => {
    const r = answer("", "game", `"${GAME}"`);
    eq(r.status, 0, r.stdout + r.stderr);
    eq(JSON.parse(read(path.join(COMP, "state", "game.json"))).dir, GAME);
    eq(answer("", "game", TMP).status, 1, "uma pasta qualquer, não");
});

await test("os arquivos de cada ferramenta de IA estão em dia com ai/", async () => {
    const { syncProject, PROJECT_MCP } = await lib("adapters");
    eq(syncProject({ check: true }), [], "rode: node workspace/ww.mjs agents");
    for (const t of PROJECT_MCP) JSON.parse(read(path.join(ROOT, t.file)));
});

await test("todo arquivo e ferramenta citados nas instruções existem", async () => {
    const { TOOLS } = await lib("tools");
    const names = new Set(TOOLS.map((t) => t.name));
    const docs = ["AGENTS.md", "CLAUDE.md", "README.md", ...["ai", "ai/prompts", "docs", ".claude/agents", ".claude/workflows"].flatMap((d) => fs.readdirSync(path.join(ROOT, d)).filter((f) => /\.(md|js)$/.test(f)).map((f) => `${d}/${f}`))];
    const bad = [];
    for (const d of docs) {
        const text = read(path.join(ROOT, d));
        for (const m of text.matchAll(/(?<![\w/])ww_[a-z]+(?:_[a-z]+)*(?![\w.(*/])/g)) if (!names.has(m[0]) && !fs.existsSync(path.join(ROOT, "scripts", m[0] + ".lua"))) bad.push(`${d}: ${m[0]}`);
        for (const m of text.matchAll(/`((?:ai|docs|scripts\/ww_|tests|workspace)[\w./-]*\.\w+)`/g)) if (!fs.existsSync(path.join(ROOT, m[1]))) bad.push(`${d}: ${m[1]}`);
    }
    eq(bad, []);
});

await test("traduções completas, sem sobras e com os mesmos {1}, {2}", async () => {
    const L = await lib("lang");
    ok(L.codes().length >= 10);
    for (const c of L.codes()) { const r = L.checkLang(c); eq([c, r.missing, r.extra, r.broken], [c, [], [], []], "rode: node workspace/ww.mjs lang " + c); }
});

done("instalador");
