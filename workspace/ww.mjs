#!/usr/bin/env node
// ww.mjs — o Workshop Weaver no terminal. Sem dependências.
// `node workspace/ww.mjs` mostra os comandos.

import path from "node:path";
import * as S from "./lib/store.mjs";
import { serveOnce, startLoop, daemonReady } from "./lib/bridge.mjs";
import { TOOLS, callTool } from "./lib/tools.mjs";
import { tr, codes, checkLang, writeLang } from "./lib/lang.mjs";

const HELP = `Workshop Weaver ${S.WW_VERSION}

  serve [--once]                       cuida dos pedidos do jogo (deixe aberto)
                                       "Workshop Weaver.exe" faz isto sozinho, sem janela, junto com o jogo
  status                               visão geral
  setup install|uninstall|check        liga e desliga a integração com as IAs

  board                                tarefas abertas
  board new "<título>" [--mod=]        abre uma tarefa
  board set <id> --status=done [--summary="…"]
  board note <id> "<texto>"

  scan [--force]                       lê os mods e acha conflitos e repetidos
  show <mod>                           estrutura e memória de um mod
  check <mod>                          erros comuns que derrubam o jogo
  new "<nome>" [--type=client|server]  cria um mod que já abre
  import "<pasta ou zip>"              traz um mod de fora do Workshop
  tex <imagem.png>                     PNG para .tex + .xml

  branch                               suas versões de mods
  branch new <mod> [nome]              cria uma versão editável
  branch diff|log|merge|resolve <versão>
  branch save <versão> "<mensagem>"    ponto de retorno
  branch restore <versão> <ponto>
  branch delete <versão>               vai para state/trash

  workshop "<busca>" [--kind=client]   procura no Steam Workshop
  log                                  erros do jogo, por mod
  exec "<lua>"                         roda no jogo aberto (ligue em Ajustes)
  verify                               confere a linha do tempo

  agents [--check]                     regera os arquivos de cada ferramenta de IA
  lang [código]                        o que falta traduzir; com código, cria ou arruma o arquivo
  tools                                ferramentas para IAs
  call <ferramenta> '<json>'           chama uma delas sem MCP

Uma IA se identifica com --agent=<id> ou a variável WW_AGENT.`;

const argv = process.argv.slice(2);
const flags = {}, words = [];
for (const a of argv) {
    const m = /^--([\w-]+)(?:=([\s\S]*))?$/.exec(a);
    if (m) flags[m[1]] = m[2] ?? true; else words.push(a);
}
const [cmd = "help", ...rest] = words;
const agent = flags.agent || process.env.WW_AGENT || "user";

async function call(name, args = {}) {
    const clean = Object.fromEntries(Object.entries(args).filter(([, v]) => v !== undefined));
    const t = TOOLS.find((x) => x.name === name);
    return callTool(name, t?.writes ? { ...clean, agent } : clean, { human: agent === "user" });
}
const show = (v) => console.log(typeof v === "string" ? v : JSON.stringify(v, null, 2));
const need = (v, usage) => { if (!v) throw new Error("uso: ww " + usage); return v; };
// pasta do mod, id do Workshop ou "workshop-id"
const mod = (v) => (/^\d+$/.test(v ?? "") ? "workshop-" + v : v);

const LABEL = { planned: "a fazer", in_progress: "em andamento", blocked: "bloqueada", done: "pronta", cancelled: "cancelada" };
const line = (t) => `  ${t.id}  ${LABEL[t.status]}  ${t.title}${t.mod ? `  (${t.mod})` : ""}${t.owner ? `  ${t.owner}` : ""}`;

const COMMANDS = {
    help: () => console.log(HELP),

    async serve() {
        if (flags.once) {
            const r = await serveOnce();
            console.log(r.busy ? tr("O companheiro já está rodando.") : tr("Mensagens do jogo: {1}", r.processed));
            return;
        }
        console.log(`Workshop Weaver ${S.WW_VERSION}. ${tr("Deixe esta janela aberta enquanto joga; Ctrl+C encerra.")}`);
        if (daemonReady()) console.log(tr("O companheiro já está rodando."));
        const loop = startLoop({ own: true, interval: Number(flags.interval) || 2000, log: (t) => console.log(`${new Date().toTimeString().slice(0, 8)}  ${t}`) });
        // aberto por "Workshop Weaver.exe", junto com o jogo: quando ele fecha a nossa entrada, acabou
        if (flags["with-game"]) process.stdin.on("error", () => {}).on("close", () => { loop.stop(); process.exit(0); }).resume();
        for (const s of ["SIGINT", "SIGTERM", "SIGHUP", "SIGBREAK"]) process.on(s, () => { loop.stop(); process.exit(0); });
    },

    lang() {
        const code = rest[0];
        if (code) writeLang(need(/^[a-z]{2,3}$/.test(code) && code, "lang <código de 2 ou 3 letras>"));
        for (const c of code ? [code] : codes()) {
            const r = checkLang(c);
            console.log(`${c}: ${r.total - r.missing.length} de ${r.total}${r.broken.length ? `, ${r.broken.length} com {n} trocado` : ""}${r.extra.length ? `, ${r.extra.length} sobrando` : ""}`);
            if (code) for (const k of [...r.missing, ...r.broken]) console.log("  " + k.replaceAll("\n", " ").slice(0, 110));
        }
    },

    async status() {
        const s = await call("ww_status");
        console.log(`Workshop Weaver ${s.weaver}. Companheiro ${s.companion}.`);
        console.log(s.game ? `Jogo visto há ${s.game.seen_min_ago} min: ${s.game.mods} mods, ${s.game.enabled} ligados.` : "O jogo ainda não mandou nada.");
        console.log(`Tarefas: ${s.tasks.planned} a fazer, ${s.tasks.in_progress} em andamento, ${s.tasks.done} prontas.`);
        s.open.forEach((t) => console.log(line(t)));
        s.branches.filter((b) => b.state !== "clean").forEach((b) => console.log(`  versão ${b.folder}: ${b.state}`));
        if (!s.events_ok) console.log("A linha do tempo foi alterada por fora: rode ww verify.");
    },

    verify() {
        const r = S.verifyChain();
        console.log(r.ok ? `linha do tempo íntegra: ${r.total} eventos` : `linha do tempo alterada em ${r.breaks.length} ponto(s):`);
        r.breaks.forEach((b) => console.log(`  evento ${b.seq}: ${b.reason}`));
        if (!r.ok) process.exitCode = 1;
    },

    async board() {
        const [sub = "list", id, text] = rest;
        if (sub === "new") return show(await call("ww_board_create", { title: need(id, 'board new "<título>"'), kind: flags.kind, mod: mod(flags.mod), body: flags.body }));
        if (sub === "set") return show(await call("ww_board_update", { id: need(id, "board set <id> --status="), status: flags.status, summary: flags.summary }));
        if (sub === "note") return show(await call("ww_board_note", { id: need(id, 'board note <id> "<texto>"'), text: need(text, 'board note <id> "<texto>"') }));
        const r = await call("ww_board_list", { status: flags.status });
        console.log(r.total ? r.tasks.map(line).join("\n") + (r.more ? `\n  (${r.more})` : "") : "Nenhuma tarefa aberta.");
    },

    async scan() {
        const r = scan(await call("ww_mods_scan", { force: flags.force === true }));
        console.log(r);
    },
    async show() {
        const s = await call("ww_mod_structure", { mod: need(mod(rest[0]), "show <mod>") });
        console.log(S.readText(path.join("mods", S.safeKey(s.mod), "STRUCTURE.md")) + "\n" + S.readText(path.join("mods", S.safeKey(s.mod), "MEMORY.md")));
    },
    async check() {
        const r = await call("ww_mod_check", { mod: need(mod(rest[0]), "check <mod>") });
        r.problems.forEach((p) => console.log(`  ${p.level === "bad" ? "ERRO " : "aviso"} ${p.where}  ${p.text}`));
        console.log(r.ok ? "Nada que derrube o jogo entre os erros conhecidos." : "Corrija os erros acima antes de ligar.");
        if (!r.ok) process.exitCode = 1;
    },
    async new() { show(await call("ww_mod_create", { name: need(rest[0], 'new "<nome>"'), type: flags.type, author: flags.author, description: flags.description })); },
    async import() { show(await call("ww_mod_import", { path: path.resolve(need(rest[0], 'import "<pasta ou zip>"')) })); },
    async tex() { show((await import("./lib/ktex.mjs")).pngToTex(path.resolve(need(rest[0], "tex <imagem.png>")))); },

    async branch() {
        const [sub = "list", folder, text] = rest;
        const f = () => need(folder, `branch ${sub} <versão>`);
        const by = {
            list: ["ww_branches"], new: ["ww_branch_create", () => ({ mod: mod(f()), branch: text })],
            diff: ["ww_branch_diff", () => ({ folder: f() })], log: ["ww_branch_log", () => ({ folder: f() })],
            merge: ["ww_branch_merge", () => ({ folder: f() })], resolve: ["ww_branch_resolve", () => ({ folder: f() })],
            save: ["ww_branch_commit", () => ({ folder: f(), message: need(text, 'branch save <versão> "<mensagem>"') })],
            restore: ["ww_branch_restore", () => ({ folder: f(), id: need(text, "branch restore <versão> <ponto>") })],
        }[sub];
        // apagar é decisão do jogador: existe aqui e no jogo, não como ferramenta de IA
        if (sub === "delete") return show(await (await import("./lib/branches.mjs")).branchDelete(f(), agent));
        if (!by) throw new Error(`branch ${sub} não existe`);
        const r = await call(by[0], by[1]?.() ?? {});
        if (sub !== "list") return show(r);
        console.log(r.length ? r.map((b) => `  ${b.folder}  ${b.state}  ${b.title} [${b.branch}]  você mudou ${b.mine_changed}, o original ${b.upstream_changed}`).join("\n") : "Nenhuma versão sua ainda.");
    },

    async workshop() {
        const r = await call("ww_workshop_search", { text: rest[0] ?? "", kind: flags.kind, sort: flags.sort, page: flags.page ? Number(flags.page) : undefined });
        console.log(`${r.total} mods`);
        r.items.forEach((m) => console.log(`  ${m.mod}  ${m.title}  (${m.kind ?? "?"}, ${m.subscriptions} inscritos, ${m.updated})${m.installed ? "  instalado" : ""}`));
    },
    async log() {
        const r = await call("ww_game_errors", { max: 30 });
        if (r.log.error) return console.log(r.log.error);
        console.log(`${r.log.kinds} erro(s) diferente(s) no log de ${r.log.written}${r.log.hidden ? `; ${r.log.hidden} de mods que não leio` : ""}`);
        r.log.errors.forEach((e) => console.log(`  ${e.times}x  ${e.mod ?? "jogo"}  ${e.message}`));
    },
    async exec() { show(await call("ww_game_exec", { code: need(rest[0], 'exec "<lua>"') })); },

    tools() { TOOLS.forEach((t) => console.log(`${t.name}(${Object.keys(t.inputSchema.properties).map((k) => t.inputSchema.required.includes(k) ? k : k + "?").join(", ")})\n    ${t.description}`)); },
    async call() {
        const args = rest[1] ? JSON.parse(rest[1]) : {};
        show(await callTool(need(rest[0], "call <ferramenta> '<json>'"), TOOLS.find((t) => t.name === rest[0])?.writes ? { agent, ...args } : args, { human: agent === "user" }));
    },
    async agents() {
        const changed = (await import("./lib/adapters.mjs")).syncProject({ check: flags.check === true });
        console.log(changed.length ? `${flags.check ? "fora de dia" : "gerados"}:\n  ${changed.join("\n  ")}` : "tudo em dia");
        if (flags.check && changed.length) process.exitCode = 1;
    },
    async setup() { process.exitCode = await (await import("./setup.mjs")).main(rest[0], { ...flags, dir: rest[1] }); },
};

const scan = (r) => `${r.mods} mods lidos, ${r.duplicates} grupos parecidos${r.failed ? `, ${r.failed} não deu para ler` : ""}. Índice: ${r.index}`;

try {
    if (!COMMANDS[cmd]) throw new Error(`comando desconhecido: ${cmd}\n\n${HELP}`);
    await COMMANDS[cmd]();
} catch (err) {
    console.error(String(err?.message ?? err));
    process.exitCode = 1;
}
