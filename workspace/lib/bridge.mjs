// bridge.mjs — o ciclo do companheiro: lê o que o jogo pediu, faz e responde.
// Contrato: docs/BRIDGE-PROTOCOL.md.
//
// Só UM processo cuida disso por vez (state/game/daemon.json). Quem chegar
// depois fica de reserva e assume se o primeiro sair. Assim tanto faz rodar o
// companheiro sozinho ou deixar uma IA com o MCP aberto.

import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";
import * as S from "./store.mjs";
import * as B from "./branches.mjs";
import { scanAll } from "./scan.mjs";
import { importMod } from "./scaffold.mjs";
import { mineForGame, searchForGame } from "./workshop.mjs";
import { unsubscribe } from "./steam.mjs";
import { tr } from "./lang.mjs";

const OUTBOX = "game/outbox.jsonl";
const CURSOR = "game/outbox.cursor";
const DAEMON = "game/daemon.json";
const ME = "companheiro";

// ---------------------------------------------------------------- quem cuida

function alive(d) {
    if (!d?.pid || S.now() - (d.ts || 0) > 60) return false;
    return S.pidAlive(d.pid);
}

// data do arquivo mais novo destes: um companheiro que ficou aberto desde antes de
// uma mudança no código passa a vez para um mais novo
const CODE = Math.max(...fs.readdirSync(import.meta.dirname).map((f) => Math.floor(fs.statSync(path.join(import.meta.dirname, f)).mtimeMs / 1000)));

let how = "mcp"; // ou "serve": a janela própria, que o instalador pode fechar para atualizar
export function claimDaemon() {
    return S.withLock(() => {
        const d = S.readJson(DAEMON, null);
        if (alive(d) && d.pid !== process.pid && (d.code ?? 0) >= CODE) return false;
        S.writeJson(DAEMON, { pid: process.pid, ts: S.now(), code: CODE, how });
        return true;
    });
}

export function releaseDaemon() {
    S.withLock(() => {
        if (S.readJson(DAEMON, null)?.pid !== process.pid) return;
        fs.rmSync(S.statePath(DAEMON), { force: true });
        // o jogo mostra "desligado" na hora, sem esperar o sinal envelhecer
        const inbox = S.readInbox();
        inbox.hb = 0;
        S.writeJson("game/inbox.json", inbox);
    });
}

export const daemonInfo = () => { const d = S.readJson(DAEMON, null); return alive(d) ? d : null; };
// há um rodando, e com este mesmo código? Um de antes da atualização cede a vez
export const daemonReady = () => (daemonInfo()?.code ?? 0) >= CODE;

// ---------------------------------------------------------------- mensagens do jogo

const tell = (kind, text, task = null) => S.inboxSend(kind, ME, text, task);
const tellMods = (text, mods = true) => S.inboxSend("notice", ME, text, null, { mods });
const titleOf = (mod) => (S.readJson("shared/last-snapshot.json", null)?.mods || []).find((m) => m.name === mod)?.title || mod;

// o que o jogador espera ver na hora: se o companheiro só abriu bem depois, ele já desistiu
const late = (msg) => S.now() - (msg.ts || 0) > 60;

// abre no Explorer, Finder ou equivalente. Os testes trocam run.
export const desktop = {
    run(dir) {
        const cmd = { win32: "explorer.exe", darwin: "open" }[process.platform] ?? "xdg-open";
        spawn(cmd, [dir], { detached: true, stdio: "ignore" }).on("error", () => {}).unref();
    },
};

const HANDLERS = {
    hello: (d) => { if (d.lang) S.writeJson("shared/player.json", { lang: d.lang }); },

    "mods.snapshot": (d, msg) => {
        const mods = (d.mods || []).filter((m) => !S.isExcluded(m?.name));
        S.writeJson("shared/last-snapshot.json", {
            ts: msg.ts ?? S.now(), ctx: msg.ctx, game_version: d.game_version ?? "", mods, world: d.world ?? {},
        });
        const on = mods.filter((m) => m.enabled).length;
        S.appendEvent("game", "game.snapshot", `${mods.length} mods, ${on} ligados`);
    },

    "task.create": (d) => {
        if (!d.title) return;
        if (d.mod && S.isExcluded(d.mod)) return tell("notice", tr("O autor deste mod não permite que IAs leiam o código dele."));
        const t = S.taskCreate({ title: d.title, body: d.body || "", kind: d.kind || "other", mod: d.mod ?? null, source: "in-game", created_by: "player" });
        tell("task", tr("Pedido {1} no quadro: {2}", t.id, t.title), t.id);
    },

    "perf.session": (d) => {
        const rep = d.file ? S.readJson(String(d.file).replace(/^state\//, ""), null) : null;
        const worst = (rep?.findings || []).find((f) => f.level === "bad") ?? (rep?.findings || []).find((f) => f.level === "warn");
        S.appendEvent("game", "game.perf", worst ? `medição: ${worst.text}` : "medição sem problemas", d.file ?? null);
    },

    loadfail: (d) => {
        for (const m of d.mods || []) {
            if (S.isExcluded(m.name)) continue;
            const t = S.taskCreate({
                title: tr("Consertar {1}: não carregou", titleOf(m.name)), body: `${m.name}\n\n${m.error ?? ""}`,
                kind: "crash", mod: m.name, source: "in-game", created_by: "game", key: `load:${m.name}`,
            });
            if (!t.repeated) tell("notice", tr("{1} não carregou. Pedido {2} aberto com o erro.", titleOf(m.name), t.id), t.id);
        }
    },

    crash: (d) => {
        const rec = S.readJsonlTail("log/crashes.jsonl").findLast((c) => c.message === d.message);
        const who = d.culprit ? titleOf(d.culprit) : tr("Origem não identificada");
        if (d.culprit && S.isExcluded(d.culprit)) return;
        const t = S.taskCreate({
            title: tr("Consertar queda: {1}", who),
            body: `${d.message ?? ""}\n\n${d.culprit ?? "?"}  ${d.file ?? "?"}:${d.line ?? "?"}\n\n${rec?.trace ?? ""}`,
            kind: "crash", mod: d.culprit ?? null, source: "in-game", created_by: "game", key: `crash:${d.culprit}:${d.file}:${d.line}`,
        });
        S.appendEvent("game", "game.crash", `${who}: ${String(d.message ?? "").slice(0, 120)}`, t.id);
        if (!t.repeated) tell("notice", tr("O jogo caiu ({1}). Pedido {2} aberto com o rastro do erro.", who, t.id), t.id);
    },

    scan: () => {
        const r = scanAll();
        tell("notice", tr("Análise pronta. Mods lidos: {1}. Grupos parecidos: {2}. Veja em Diagnóstico.", r.mods, r.duplicates));
    },

    import: (d) => {
        const r = importMod(d.path);
        tellMods(tr("{1} foi instalado. Ele está desligado na página Mods.", r.mod));
    },

    "branch.create": async (d) => {
        const m = await B.branchCreate({ mod: d.upstream, branch: d.branch, title: d.title });
        tellMods(tr("Versão \"{1}\" de {2} criada. Em {3}, aperte {4} para trocar o original por ela.", m.branch, m.title, tr("Versões suas"), tr("Usar esta")));
    },

    "branch.merge": async (d) => {
        const r = await B.branchMerge(d.folder);
        const m = B.meta(d.folder);
        if (r.merged) tellMods(tr("Pronto: \"{1}\" de {2} já tem a versão {3}. Recarregue os mods para valer.", m.branch, m.title, m.new_version), d.folder);
        else if (r.conflicts) tell("notice", tr("A união de {1} precisa de decisão (arquivos: {2}). A sua versão continua como estava; pedido {3} aberto para uma IA.", m.title, r.conflicts.length, r.task), r.task);
        else tell("notice", `${m.title}: ${r.reason}.`);
    },

    "branch.delete": async (d) => {
        const m = B.meta(d.folder);
        await B.branchDelete(d.folder);
        tellMods(tr("A versão \"{1}\" de {2} foi para {3}.", m.branch, m.title, "state/trash"));
    },

    // a janela Mudanças do jogo espera a resposta com o mesmo req
    "branch.view": async (d) => {
        let r;
        try { r = await B.branchView(d.folder); } catch (err) { r = { error: String(err?.message ?? err) }; }
        S.writeJson("shared/branch-view.json", { req: d.req ?? null, folder: d.folder, ts: S.now(), ...r });
    },

    // a página Workshop do jogo espera a resposta com o mesmo req
    "workshop.search": async (d, msg) => {
        if (late(msg)) return;
        let r;
        try { r = await searchForGame(d); } catch (err) { r = { error: String(err?.message ?? err) }; }
        S.writeJson("shared/workshop-search.json", { req: d.req ?? null, ts: S.now(), ...r });
    },

    // a lista "Só inscritos" e o botão Desinscrever da mesma página
    "workshop.mine": async (d, msg) => {
        if (late(msg)) return;
        let r;
        try { r = await mineForGame(); } catch (err) { r = { error: String(err?.message ?? err) }; }
        S.writeJson("shared/workshop-search.json", { req: d.req ?? null, ts: S.now(), ...r });
    },
    "workshop.unsubscribe": async (d, msg) => {
        if (late(msg)) return;
        let r = { done: true };
        try { await unsubscribe(d.id); } catch (err) { r = { error: String(err?.message ?? err) }; }
        S.writeJson("shared/workshop-action.json", { req: d.req ?? null, id: String(d.id), ts: S.now(), ...r });
    },

    "folder.open": (d, msg) => {
        if (late(msg)) return;
        const dir = S.modDir(d.mod);
        if (!dir) throw new Error(tr("não achei a pasta de {1}", d.mod));
        desktop.run(dir);
    },

    "branch.commit": async (d) => {
        const r = await B.branchCommit(d.folder, String(d.message || "-"), "player");
        tell("notice", r.saved ? tr("Ponto guardado em \"{1}\".", B.meta(d.folder).branch) : tr("Nada mudou desde o último ponto."));
    },

    "branch.restore": async (d) => {
        await B.branchRestore(d.folder, d.id, "player");
        const m = B.meta(d.folder);
        tellMods(tr("\"{1}\" de {2} voltou ao ponto escolhido. Recarregue os mods para valer.", m.branch, m.title), d.folder);
    },

    event: (d) => S.appendEvent("game", "game.event", String(d.name || "?")),
    "catalog.changed": (d) => S.appendEvent("game", "game.catalog", `catálogo alterado no jogo (rev ${d.rev ?? "?"})`),
};

// o jogador pediu isto na tela: se falhar, ele precisa saber
const ASKED = {
    scan: () => tr("Analisar mods"), import: () => tr("Importar pasta ou zip"), "branch.create": () => tr("Criar versão"), "branch.merge": () => tr("Unir atualização"),
    "branch.delete": () => tr("Apagar versão"), "branch.commit": () => tr("Guardar um ponto"), "branch.restore": () => tr("Voltar a este"),
    "folder.open": () => tr("Abrir a pasta"),
};

async function apply(msg) {
    const fn = HANDLERS[msg.kind];
    if (!fn) {
        S.appendEvent("companion", "outbox.unknown", `tipo desconhecido: ${msg.kind}`);
        return;
    }
    try {
        await fn(msg.data || {}, msg);
    } catch (err) {
        const text = String(err?.message ?? err);
        S.appendText("log/companion.log", `${S.stampIso()} ${msg.kind}: ${text}\n`);
        if (ASKED[msg.kind]) tell("notice", tr("Não deu certo ({1}): {2}", ASKED[msg.kind](), text));
    }
}

// O jogo regrava a caixa inteira a cada pedido, então ela pode aparecer pela metade:
// linha cortada fica para a próxima volta. Quem manda é o seq, que só cresce dentro de
// uma caixa (box). O que já foi lido vai em inbox.ack, e o jogo tira da caixa.
export async function processOutbox() {
    let lines;
    try { lines = fs.readFileSync(S.statePath(OUTBOX), "utf8").split("\n").slice(0, -1); } catch { return { processed: 0, applied: 0 }; }
    const parse = (l) => { try { return JSON.parse(l); } catch { return null; } };
    const box = parse(lines[0] ?? "")?.box;
    if (typeof box !== "string") return { processed: 0, applied: 0 };
    const cursor = S.readJson(CURSOR, null);
    const boxes = cursor?.boxes ?? {};
    let done = boxes[box] ?? 0, applied = 0;
    for (const line of lines.slice(1)) {
        const msg = parse(line);
        if (!msg?.kind || !(msg.seq > done)) continue;
        // antes de aplicar: se este processo morrer no meio, o pedido não repete
        done = boxes[box] = msg.seq;
        S.writeJson(CURSOR, { ts: S.now(), boxes });
        await apply(msg);
        applied++;
    }
    if (applied > 0) S.inboxAck(box, done);
    return { processed: applied, applied };
}

// ---------------------------------------------------------------- ciclo

const announced = (m) => tr("Saiu a versão {1} de {2}. A sua versão \"{3}\" está pronta para unir.", m.new_version || "?", m.title, m.branch);

export async function cycle({ watch = true, settle = true } = {}) {
    const r = await processOutbox();
    if (watch) {
        for (const m of await B.checkUpdates({ settle })) tell("notice", announced(m));
        await B.refreshBranchIndex();
    } else if (r.processed > 0) {
        await B.refreshBranchIndex();
    }
    S.updateIndex();
    return r;
}

const outboxTime = () => { try { return fs.statSync(S.statePath(OUTBOX)).mtimeMs; } catch { return 0; } };

// roda até stop(). Devolve { stop }.
export function startLoop({ interval = 2000, log = () => {}, own = false } = {}) {
    how = own ? "serve" : "mcp";
    let stopped = false, timer = null, n = 0, mine = false, seen = 0;
    const beat = Math.max(1, Math.round(15000 / interval)), watch = Math.max(1, Math.round(30000 / interval));
    const tick = async () => {
        try {
            const was = mine;
            // a cada volta: renova a posse sem gravar toda hora
            mine = was && n % beat !== 0 ? true : claimDaemon();
            if (mine) {
                if (!was) log(tr("cuidando do jogo a partir de agora"));
                if (!was || n % beat === 0) { S.giveAll(); S.inboxHeartbeat(); }
                const r = await cycle({ watch: !was || n % watch === 0 });
                if (r.processed > 0) log(tr("Mensagens do jogo: {1}", r.processed));
            }
        } catch (err) {
            log(`erro no ciclo: ${err?.message ?? err}`);
        }
        n++;
        rest(interval);
    };
    // entre uma volta e outra, atende na hora se o jogo gravou um pedido
    const rest = (left) => {
        if (stopped) return;
        timer = setTimeout(async () => {
            if (left > 250 && mine && outboxTime() !== seen) {
                seen = outboxTime();
                try { await cycle({ watch: false }); } catch (err) { log(`erro no pedido: ${err?.message ?? err}`); }
            }
            if (left > 250) rest(left - 250); else tick();
        }, Math.min(left, 250));
    };
    tick();
    return {
        stop() {
            if (stopped) return;
            stopped = true;
            clearTimeout(timer);
            if (mine) try { releaseDaemon(); } catch { /* saindo mesmo assim */ }
        },
    };
}

export async function serveOnce() {
    if (!claimDaemon()) return { processed: 0, applied: 0, busy: daemonInfo()?.pid };
    try {
        S.giveAll();
        S.inboxHeartbeat();
        return await cycle({ settle: false });
    } finally {
        fs.rmSync(S.statePath(DAEMON), { force: true });
    }
}
