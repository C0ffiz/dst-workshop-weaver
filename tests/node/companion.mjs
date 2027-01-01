#!/usr/bin/env node
// O ciclo jogo → companheiro → jogo, memória entre IAs e trava entre processos.

import fs from "node:fs";
import path from "node:path";
import { spawn, spawnSync } from "node:child_process";
import { ROOT, STATE, MODS, STEAM, TMP, lib, write, read, fakeMod, gameBox, test, ok, eq, fails, done } from "./util.mjs";

const S = await lib("store");
const Br = await lib("bridge");
const { callTool, TOOLS } = await lib("tools");

const box = gameBox(S.statePath("game/outbox.jsonl"));
const game = box.send;
const texts = () => S.readInbox().items.map((i) => i.text);

await test("mensagens do jogo viram tarefas e respostas; linha pela metade espera", async () => {
    game("hello", {});
    game("mods.snapshot", { game_version: "768999", world: { day: 12 }, mods: [{ name: "workshop-1", title: "Um", enabled: true }, { name: "workshop-3852303403", title: "não pode aparecer", enabled: true }] });
    game("task.create", { title: "Reduzir custo do minimapa", kind: "perf", mod: "workshop-1" });
    const half = JSON.stringify({ seq: 99, kind: "task.create", data: { title: "Meio do caminho" } });
    box.save("{quebrada}\n" + half.slice(0, 40));
    const r = await Br.processOutbox();
    eq(r.applied, 3);
    eq(S.readInbox().ack, { box: "caixa-1", seq: 3 }, "o jogo sabe o que já pode descartar");
    eq(S.readBoard().tasks["T-0001"].title, "Reduzir custo do minimapa");
    // o jogo regrava a caixa: no meio disso ela aparece vazia ou cortada
    write(S.statePath("game/outbox.jsonl"), "");
    eq((await Br.processOutbox()).applied, 0);
    write(S.statePath("game/outbox.jsonl"), box.lines[0].slice(0, 5));
    eq((await Br.processOutbox()).applied, 0);
    // e tira o que já foi lido
    box.lines.splice(1, 3);
    game("task.create", { title: "Meio do caminho" });
    eq((await Br.processOutbox()).applied, 1);
    eq(S.readBoard().tasks["T-0002"].title, "Meio do caminho");
    eq((await Br.processOutbox()).applied, 0, "nada repete");
    ok(read(path.join(STATE, "shared", "BOARD.md")).includes("**T-0001**"), "BOARD.md gerado");
});

await test("mod que o autor proíbe para IA não entra em lugar nenhum", async () => {
    eq(S.readJson("shared/last-snapshot.json").mods.length, 1);
    game("task.create", { title: "Mexer nele", mod: "workshop-3852303403" });
    await Br.processOutbox();
    eq(Object.keys(S.readBoard().tasks).length, 2, "tarefa não criada");
    await fails(() => callTool("ww_mod_structure", { mod: "workshop-3852303403" }), /não permite/);
    await fails(() => callTool("ww_memory_append", { mod: "workshop-3843218492", text: "x", agent: "codex" }), /não permite/);
    await fails(() => callTool("ww_branch_create", { mod: "dst_smooth_highfps" }), /não permite/);
});

await test("a mesma queda conta de novo, não abre outra tarefa", async () => {
    const crash = { culprit: "workshop-1", message: "attempt to index a nil value", file: "../mods/workshop-1/modmain.lua", line: 42 };
    write(S.statePath("log/crashes.jsonl"), JSON.stringify({ ts: 1, ...crash, trace: "RASTRO" }) + "\n");
    game("crash", crash);
    game("crash", crash);
    await Br.processOutbox();
    const t = Object.values(S.readBoard().tasks).filter((x) => x.kind === "crash");
    eq(t.length, 1);
    eq(t[0].times, 2);
    ok(t[0].detail.includes("RASTRO"), "o rastro vai junto");
});

await test("pedido que falha avisa o jogador", async () => {
    game("import", { path: "C:\\não\\existe" });
    game("branch.create", { upstream: "workshop-404", branch: "x" });
    await Br.processOutbox();
    const last = texts().slice(-2);
    ok(last[0].startsWith("Não deu certo (Importar") && last[1].startsWith("Não deu certo (Criar versão)"), last.join(" | "));
});

await test("abrir a pasta: só de mod que existe, e só se o pedido for de agora", async () => {
    const opened = [];
    Br.desktop.run = (dir) => opened.push(dir);
    fakeMod(path.join(MODS, "pasta_local"));
    fakeMod(path.join(STEAM, "88"));
    game("folder.open", { mod: "pasta_local" });
    game("folder.open", { mod: "workshop-88" });
    game("folder.open", { mod: "pasta_local" }, Math.floor(Date.now() / 1000) - 600);
    await Br.processOutbox();
    eq(opened, [path.join(MODS, "pasta_local"), path.join(STEAM, "88")]);
    game("folder.open", { mod: "../.." });
    game("folder.open", { mod: "nao_existe" });
    await Br.processOutbox();
    eq(opened.length, 2);
    ok(texts().at(-1).startsWith("Não deu certo (Abrir a pasta)"), texts().at(-1));
});

await test("busca do Workshop: responde com o mesmo req, também quando a Steam falha", async () => {
    const { helper } = await lib("steam"), run = helper.run;
    const real = globalThis.fetch, answer = () => S.readJson("shared/workshop-search.json");
    let url;
    try {
        globalThis.fetch = async (u) => { url = u; return new Response(read(path.join(ROOT, "tests", "game", "fixtures", "workshop-page.html"))); };
        game("workshop.search", { req: "a", text: "panela", kind: "client", sort: "trend", page: 2 });
        await Br.processOutbox();
        eq([answer().req, answer().page, answer().total, answer().items.length], ["a", 2, 61, 3]);
        const first = answer().items[0].id;
        for (const [list, want] of [[async () => first + "\n", [true, false, false]], [async () => { throw new Error("sem Steam"); }, [null, null, null]]]) {
            helper.run = list;
            game("workshop.search", { req: "a2", text: "panela", kind: "client", sort: "trend", page: 2 });
            await Br.processOutbox();
            eq(answer().items.map((i) => i.mine), want, "inscrito ou não");
        }
        ok(url.includes("searchtext=panela") && url.includes("p=2") && url.includes("client_only_mod"), url);
        for (const [req, reply, want] of [
            ["b", async () => new Response("", { status: 429 }), /esperar/], ["c", async () => new Response("", { status: 503 }), /503/],
            ["d", async () => { throw new TypeError("fetch failed"); }, /internet/], ["e", async () => new Response("<html>"), /formato/],
        ]) {
            globalThis.fetch = reply;
            game("workshop.search", { req });
            await Br.processOutbox();
            ok(answer().req === req && want.test(answer().error), JSON.stringify(answer()));
        }
    } finally { globalThis.fetch = real; helper.run = run; }
});

await test("só inscritos e desinscrever: a Steam diz quais, a Oficina diz o resto", async () => {
    const { helper } = await lib("steam"), real = [globalThis.fetch, helper.run], calls = [];
    const answer = () => S.readJson("shared/workshop-search.json"), done = () => S.readJson("shared/workshop-action.json");
    try {
        helper.run = async (...a) => { calls.push(a.join(" ")); return "1111\r\n404\r\n"; };
        globalThis.fetch = async () => Response.json({ response: { publishedfiledetails: [{ result: 1, publishedfileid: "1111", title: "Pocket Watch", tags: [{ tag: "client_only_mod" }, { tag: "version:1.2" }, { tag: "hud" }], lifetime_subscriptions: 9, file_size: "2048", time_updated: 1700000000, description: "[b]Shows[/b] the time" }, { result: 9, publishedfileid: "404" }] } });
        game("workshop.mine", { req: "m" });
        await Br.processOutbox();
        eq([answer().req, answer().total, answer().items.map((i) => i.id)], ["m", 2, ["1111", "404"]], "o que saiu do ar continua na lista");
        eq([answer().items[0].style, answer().items[0].version, answer().items[0].desc, answer().items[0].tags, answer().items[0].size], ["client", "1.2", "Shows the time", ["hud"], 2048]);
        game("workshop.unsubscribe", { req: "u", id: "1111" });
        await Br.processOutbox();
        eq([done().req, done().done, calls], ["u", true, ["list", "unsubscribe 1111"]]);
        game("workshop.unsubscribe", { req: "v", id: "../x" });
        await Br.processOutbox();
        ok(done().error && calls.length === 2, "só número");
        helper.run = async () => { throw new Error("a Steam não está aberta"); };
        game("workshop.mine", { req: "w" });
        await Br.processOutbox();
        ok(answer().req === "w" && /Steam/.test(answer().error), JSON.stringify(answer()));
        game("workshop.unsubscribe", { req: "z", id: "1111" }, Math.floor(Date.now() / 1000) - 300);
        await Br.processOutbox();
        eq(done().req, "v", "pedido velho não vale");
    } finally { [globalThis.fetch, helper.run] = real; }
});

await test("versão de mod do Steam: criar, avisar da atualização, unir pelo jogo", async () => {
    const src = path.join(STEAM, "77");
    fakeMod(src, { name: "Sete", version: "1.0", files: { "modmain.lua": "a\nb\nc\nd\ne\n" } });
    game("branch.create", { upstream: "workshop-77", branch: "minha", title: "Sete" });
    await Br.cycle({ settle: false });
    const folder = "wwb-ws77-minha";
    write(path.join(MODS, folder, "modmain.lua"), "A minha\nb\nc\nd\ne\n");
    fakeMod(src, { name: "Sete", version: "1.1", files: { "modmain.lua": "a\nb\nc\nd\nE nova\n" } });
    await Br.cycle({ settle: false });
    ok(texts().at(-1).includes("versão 1.1 de Sete"), texts().at(-1));
    eq(S.readJson("shared/index.json").branches[0].state, "ready", "o jogo vê pelo index.json");
    eq(read(path.join(MODS, folder, "modmain.lua")), "A minha\nb\nc\nd\ne\n", "nada muda sem pedido");
    const n = texts().length;
    await Br.cycle({ settle: false });
    eq(texts().length, n, "o aviso não repete");
    game("branch.merge", { folder });
    await Br.cycle({ settle: false });
    eq(read(path.join(MODS, folder, "modmain.lua")), "A minha\nb\nc\nd\nE nova\n");
    eq(S.readJson("shared/index.json").branches[0].state, "clean");
});

await test("memória: só o dono substitui; os outros fazem adendo; nada some", async () => {
    const A = {}, C = {};
    await callTool("ww_memory_append", { mod: "workshop-1", kind: "howto", text: "usa OnUpdate", agent: "claude-code" }, A);
    await fails(() => callTool("ww_memory_append", { mod: "workshop-1", text: "errado", supersedes: "M-1", agent: "codex" }, C), /é de claude-code/);
    await callTool("ww_memory_append", { mod: "workshop-1", text: "e guarda o atlas", addendum_for: "M-1", agent: "codex" }, C);
    await callTool("ww_memory_append", { mod: "workshop-1", text: "usa tarefa periódica", supersedes: "M-1", agent: "claude-code" }, A);
    const mem = await callTool("ww_memory_list", { mod: "workshop-1" });
    eq(mem.map((m) => m.id), ["M-3"]);
    eq(S.modMemoryList("workshop-1").length, 3);
    ok(read(path.join(STATE, "mods", "INDEX.md")).includes("workshop-1"));
});

await test("identidade: uma conexão, uma IA; nomes reservados recusados", async () => {
    const s = {};
    await callTool("ww_agent_memory", { text: "prefiro nomes curtos", agent: "claude-code" }, s);
    await callTool("ww_agent_memory", { text: "do revisor", agent: "claude-code/revisor" }, s);
    await fails(() => callTool("ww_agent_memory", { text: "x", agent: "codex" }, s), /já se apresentou/);
    await fails(() => callTool("ww_agent_memory", { text: "x", agent: "player" }, {}), /reservado/);
    eq((await callTool("ww_agent_memory", { of: "claude-code", agent: "codex" }, {})).length, 1, "ler a dos outros pode");
});

await test("tarefa em andamento não é tomada por outra IA", async () => {
    await callTool("ww_board_update", { id: "T-0001", status: "in_progress", agent: "codex" });
    eq(S.readBoard().tasks["T-0001"].owner, "codex");
    await fails(() => callTool("ww_board_update", { id: "T-0001", status: "in_progress", agent: "claude-code" }), /já está com codex/);
    await callTool("ww_board_note", { id: "T-0001", text: "vi outra causa", agent: "claude-code" });
    await callTool("ww_board_update", { id: "T-0001", status: "done", summary: "cacheado", agent: "codex" });
    ok(texts().at(-1).includes("T-0001 pronta"), "o jogador é avisado");
});

await test("adendo entre IAs: confirmar não reescreve o arquivo", async () => {
    await callTool("ww_addenda_send", { to: "codex", file: "modmain.lua", entry: "OnUpdate", text: "mudei", agent: "claude-code" });
    const before = read(path.join(STATE, "shared", "addenda.jsonl"));
    eq((await callTool("ww_addenda_list", { ack: true, agent: "codex" })).length, 1);
    eq((await callTool("ww_addenda_list", { agent: "codex" })).length, 0);
    ok(read(path.join(STATE, "shared", "addenda.jsonl")).startsWith(before), "só cresceu");
});

await test("organização: grupo pelo nome vira o id que o jogo usa", async () => {
    await callTool("ww_mod_organize", { mod: "workshop-1", groups: ["Com amigos"], tags: ["hud"] });
    await callTool("ww_mod_organize", { mod: "workshop-77", groups: ["com amigos"] });
    const cat = S.catalogRead();
    eq(Object.keys(cat.groups).length, 1);
    eq(cat.mods["workshop-1"].groups, cat.mods["workshop-77"].groups);
});

await test("perfil sugerido por IA: não apaga o do jogador e recusa mod que não existe", async () => {
    fakeMod(path.join(MODS, "leve_a"));
    const cat = S.catalogRead();
    cat.profiles = { completo: { name: "Completo", mods: ["leve_a"], by: "player", updated: 1 } };
    S.writeJson("catalog.json", cat);
    await callTool("ww_profile_save", { name: "Leve", mods: ["leve_a", "leve_a"], agent: "codex" });
    await callTool("ww_profile_save", { name: "leve", mods: [], agent: "codex" });
    const p = S.catalogRead().profiles;
    eq(Object.keys(p).length, 2);
    eq([p.p1.by, p.p1.mods], ["codex", []]);
    await fails(() => callTool("ww_profile_save", { name: "completo", mods: [], agent: "codex" }), /não é seu/);
    await fails(() => callTool("ww_profile_save", { name: "Leve", mods: [], agent: "claude-code" }), /não é seu/);
    await fails(() => callTool("ww_profile_save", { name: "X", mods: ["workshop-000"], agent: "codex" }), /não instalados/);
});

await test("caixa nova (outra conta, ou apagada) começa do 1 sem perder nada", async () => {
    const other = gameBox(S.statePath("game/outbox.jsonl"), "caixa-2");
    other.send("task.create", { title: "Da outra conta" });
    eq((await Br.processOutbox()).applied, 1);
    eq(S.readInbox().ack, { box: "caixa-2", seq: 1 });
    box.save();
    eq((await Br.processOutbox()).applied, 0, "a primeira caixa continua de onde parou");
});

await test("catálogo cortado no meio da gravação não vira catálogo vazio", async () => {
    const before = S.catalogRead();
    ok(Object.keys(before.mods).length > 0);
    const file = S.statePath("catalog.json");
    write(file, JSON.stringify(before).slice(0, 50));
    await fails(() => callTool("ww_mod_organize", { mod: "workshop-1", note: "x" }), /tente de novo/);
    write(file, JSON.stringify(before));
    await callTool("ww_mod_organize", { mod: "workshop-1", note: "x" });
    eq(Object.keys(S.catalogRead().mods), Object.keys(before.mods));
});

await test("medições do jogo: lista, vazia some, comparação", async () => {
    const rep = (id, fps) => ({ id, ts: 1, frame: { fps_avg: fps }, findings: [] });
    S.writeJson("perf/sessions/a.json", rep("a", 30));
    S.writeJson("perf/sessions/b.json", rep("b", 60));
    write(S.statePath("perf/sessions/c.json"), "");
    fs.utimesSync(S.statePath("perf/sessions/c.json"), 1, 1);
    eq((await callTool("ww_perf", { list: true })).map((x) => x.id), ["b", "a"]);
    ok(!fs.existsSync(S.statePath("perf/sessions/c.json")));
    eq((await callTool("ww_perf", { id: "a" })).frame.fps_avg, 30);
});

await test("argumento errado explica o que é aceito", async () => {
    await fails(() => callTool("ww_board_update", { id: "T-0001", status: "pronto", agent: "codex" }), /precisa ser um de/);
    await fails(() => callTool("ww_board_get", {}), /falta "id"/);
    await fails(() => callTool("ww_board_get", { id: "T-1", foo: "x" }), /não existe em ww_board_get/);
    eq(new Set(TOOLS.map((t) => t.name)).size, TOOLS.length);
});

await test("linha do tempo: edição por fora é percebida", () => {
    ok(S.verifyChain().ok);
    const p = path.join(STATE, "shared", "events.jsonl"), text = read(p);
    fs.writeFileSync(p, text.replace("Reduzir", "Aumentar"));
    ok(!S.verifyChain().ok);
    fs.writeFileSync(p, text);
});

await test("seis processos gravando juntos não perdem nada", async () => {
    const before = Object.keys(S.readBoard().tasks).length, total = S.verifyChain().total;
    const run = (i) => new Promise((r) => {
        const code = `const S = await import(${JSON.stringify("file://" + path.join(ROOT, "workspace/lib/store.mjs").replace(/\\/g, "/").replace(/^([A-Z]):/, "/$1:"))}); for (let k = 0; k < 10; k++) { S.taskCreate({ title: "p${i}-" + k }); S.inboxSend("message", "x", "oi"); }`;
        spawn(process.execPath, ["--input-type=module", "-e", code], { stdio: "inherit" }).on("close", r);
    });
    const codes = await Promise.all([0, 1, 2, 3, 4, 5].map(run));
    eq(codes, [0, 0, 0, 0, 0, 0]);
    eq(Object.keys(S.readBoard().tasks).length, before + 60);
    const chain = S.verifyChain();
    ok(chain.ok && chain.total === total + 60, JSON.stringify(chain).slice(0, 200));
    const ids = S.readInbox().items.map((i) => i.id);
    eq(new Set(ids).size, ids.length, "ids sem repetição");
});

await test("um só companheiro por vez; o de reserva assume", async () => {
    const start = () => spawn(process.execPath, [path.join(ROOT, "workspace", "ww.mjs"), "serve", "--interval=100"], { stdio: "pipe" });
    const until = async (fn) => { for (let i = 0; i < 100; i++) { if (fn()) return; await new Promise((r) => setTimeout(r, 50)); } throw new Error("demorou demais"); };
    const a = start();
    await until(() => Br.daemonInfo()?.pid === a.pid);
    const b = start();
    await new Promise((r) => setTimeout(r, 500));
    eq(Br.daemonInfo().pid, a.pid);
    game("task.create", { title: "pelo daemon" });
    await until(() => Object.values(S.readBoard().tasks).filter((t) => t.title === "pelo daemon").length === 1);
    a.kill("SIGKILL");
    await until(() => Br.daemonInfo()?.pid === b.pid);
    b.kill("SIGKILL");
    eq(Object.values(S.readBoard().tasks).filter((t) => t.title === "pelo daemon").length, 1, "sem repetir");
});

await test("companheiro com código mais novo assume o lugar de um antigo ainda aberto", () => {
    const old = spawn(process.execPath, ["-e", "setTimeout(() => {}, 20000)"]);
    try {
        S.writeJson("game/daemon.json", { pid: old.pid, ts: S.now() });
        eq(Br.daemonReady(), false, "aberto antes da atualização não conta como pronto");
        eq(Br.claimDaemon(), true, "o antigo nem diz a versão");
        S.writeJson("game/daemon.json", { pid: old.pid, ts: S.now(), code: 9e9 });
        eq(Br.claimDaemon(), false);
    } finally {
        old.kill();
        fs.rmSync(S.statePath("game/daemon.json"), { force: true });
    }
});

await test("trava de um processo que morreu gravando não segura ninguém", () => {
    const dead = spawnSync(process.execPath, ["-e", "0"]).pid;
    const lock = S.statePath("shared/.lock");
    fs.writeFileSync(lock, String(dead));
    const t0 = Date.now();
    S.inboxHeartbeat();
    ok(Date.now() - t0 < 1000, `esperou ${Date.now() - t0} ms`);
    ok(!fs.existsSync(lock));
});

await test("CLI: ajuda, quadro e erro com código de saída", () => {
    const run = (...args) => spawnSync(process.execPath, [path.join(ROOT, "workspace", "ww.mjs"), ...args], { encoding: "utf8" });
    ok(run().stdout.includes("setup install"));
    ok(/T-\d{4} {2}a fazer/.test(run("board").stdout));
    eq(run("nada").status, 1);
    eq(run("verify").status, 0);
    ok(run("call", "ww_board_list", "{}").stdout.includes("só as 60 mais recentes"));
});

done("companheiro");
