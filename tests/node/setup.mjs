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
    ok(/mcp add --scope user dst_mod_bridge -- node "?.*Don't Starve Together.*mcp-server\.mjs/.test(read(calls)), read(calls));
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

await test("o .bat funciona num caminho com apóstrofo e parênteses, e explica pasta errada", () => {
    const place = (dir) => { fs.mkdirSync(dir, { recursive: true }); for (const f of ["install-uninstall.bat", "modinfo.lua"]) fs.copyFileSync(path.join(ROOT, f), path.join(dir, f)); return path.join(dir, "install-uninstall.bat"); };
    const run = (bat, ...args) => spawnSync("cmd.exe", ["/d", "/s", "/c", `""${bat}" ${args.join(" ")}"`], { encoding: "utf8", windowsVerbatimArguments: true });
    const here = run(path.join(ROOT, "install-uninstall.bat"), "check");
    ok(here.stdout.includes("Lugar da pasta"), here.stdout + here.stderr);
    const game = path.join(TMP, "Steam (x86)", "Don't Starve Together", "mods");
    ok(run(place(path.join(game, "zip-main", "zip-main")), "install").stdout.includes("dentro de outra pasta"));
    ok(run(place(path.join(TMP, "Downloads (1)", "ww")), "install").stdout.includes("fora do lugar"));
    const lone = path.join(TMP, "solto", "x.bat");
    fs.mkdirSync(path.dirname(lone)); fs.copyFileSync(path.join(ROOT, "install-uninstall.bat"), lone);
    ok(run(lone, "install").stdout.includes("Extraia a pasta inteira"));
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
