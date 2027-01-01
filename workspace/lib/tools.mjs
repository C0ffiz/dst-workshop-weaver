// tools.mjs — tudo que uma IA pode pedir ao Weaver. Uma lista só, usada pelo
// servidor MCP e pela CLI (`ww.mjs call <ferramenta> '<json>'`), para quem não
// tem MCP fazer exatamente a mesma coisa.

import { tr } from "./lang.mjs";
import fs from "node:fs";
import path from "node:path";
import * as S from "./store.mjs";
import * as B from "./branches.mjs";
import { claimDaemon, cycle, daemonInfo } from "./bridge.mjs";
import { scanAll, scanMod } from "./scan.mjs";
import { checkMod, createMod, importMod } from "./scaffold.mjs";
import { pngToTex } from "./ktex.mjs";
import * as W from "./workshop.mjs";
import { analyze } from "./gamelog.mjs";

const str = (description) => ({ type: "string", ...(description ? { description } : {}) });
const list = (description) => ({ type: "array", items: { type: "string" }, ...(description ? { description } : {}) });
const pick = (...values) => ({ type: "string", enum: values });
const MOD = str("pasta do mod: workshop-123, wwb-… ou nome da pasta");
const FOLDER = str("pasta da versão, começa com wwb-");
const STATUS = pick("planned", "in_progress", "blocked", "done", "cancelled");

const TOOLS = [];
// need: campos obrigatórios. Quem escreve (writes) precisa dizer quem é.
function tool(name, description, props, need, run, writes = false) {
    if (writes) { props = { ...props, agent: str("seu id, sempre o mesmo: claude-code, codex, gemini-cli…") }; need = [...need, "agent"]; }
    TOOLS.push({ name, description, writes, run, inputSchema: { type: "object", properties: props, required: need, additionalProperties: false } });
}

// ---- visão geral ----------------------------------------------------------------

tool("ww_status", "Comece aqui: o que está pendente, o que o jogo mandou, versões para unir e adendos para você.", { agent: str("seu id, para contar os adendos que esperam por você") }, [], (a) => {
    const snap = S.readJson("shared/last-snapshot.json", null);
    const chain = S.verifyChain();
    const d = daemonInfo();
    const board = S.readBoard();
    return {
        mods_folder: S.MODS_DIR, weaver: S.WW_VERSION, companion: d ? `rodando (processo ${d.pid})` : "parado",
        tasks: S.taskCounts(board),
        open: S.tasksArray(board).filter((t) => ["planned", "in_progress", "blocked"].includes(t.status)).slice(0, 12).map(brief),
        game: snap ? { seen_min_ago: Math.round((S.now() - snap.ts) / 60), version: snap.game_version, mods: snap.mods.length, enabled: snap.mods.filter((m) => m.enabled).length, world: snap.world } : null,
        branches: (S.readJson("shared/branches.json", null)?.branches ?? []).map((b) => ({ folder: b.folder, title: b.title, state: b.state })),
        addenda_for_you: a.agent ? S.addendaPending(a.agent).length : undefined,
        events_ok: chain.ok,
        read: "AGENTS.md",
    };
});

const brief = (t) => ({ id: t.id, status: t.status, title: t.title, kind: t.kind, mod: t.mod ?? undefined, owner: t.owner ?? undefined, summary: t.summary || undefined, times: t.times });

// ---- tarefas --------------------------------------------------------------------

tool("ww_board_list", "Tarefas compartilhadas entre o jogador e todas as IAs. Sem status: só as abertas.", { status: STATUS }, [], (a) => {
    const all = S.tasksArray(S.readBoard(), a.status).filter((t) => a.status || !["done", "cancelled"].includes(t.status));
    return { total: all.length, tasks: all.slice(0, 60).map(brief), more: all.length > 60 ? "só as 60 mais recentes; o resto em state/shared/BOARD.md" : undefined };
});

tool("ww_board_get", "Uma tarefa inteira: pedido, rastro de erro e notas.", { id: str() }, ["id"], (a) => {
    const t = S.readBoard().tasks[a.id];
    if (!t) throw new Error(`tarefa ${a.id} não existe`);
    return { ...t, notes_text: S.readText(path.join("shared", "tasks", S.safeKey(a.id) + ".md")) || undefined };
});

tool("ww_board_create", "Abre uma tarefa. Procure antes no quadro: pode já existir.", { title: str(), body: str(), kind: pick("bug", "crash", "perf", "merge", "feature", "newmod", "conflict", "other"), mod: MOD }, ["title"], (a, by) => {
    if (a.mod) S.assertAllowed(a.mod);
    return brief(S.taskCreate({ title: a.title, body: a.body, kind: a.kind || "other", mod: a.mod, source: "ai", created_by: by }));
}, true);

tool("ww_board_update", "Assume (in_progress), relata (summary) ou conclui (done, só depois de testar). Tarefa que está com outra IA é recusada.", { id: str(), status: STATUS, summary: str("uma frase: o que mudou e onde"), refs: list("arquivo.lua:linha") }, ["id"], (a, by) => {
    const t = S.taskUpdate(a.id, { status: a.status, summary: a.summary, refs: a.refs }, by);
    if (!t) throw new Error(`tarefa ${a.id} não existe`);
    if (a.status === "done" && t.created_by === "player") S.inboxSend("task", by, tr("{1} pronta: {2}", t.id, t.summary || t.title), t.id);
    return brief(t);
}, true);

tool("ww_board_note", "Nota longa presa à tarefa. Nunca apaga as anteriores.", { id: str(), text: str() }, ["id", "text"], (a, by) => { S.taskNote(a.id, by, a.text); return { ok: true }; }, true);

tool("ww_message_player", "Mensagem curta que aparece dentro do jogo, na tela do jogador.", { text: str("até ~200 letras, no idioma do jogador"), task: str() }, ["text"], (a, by) => ({ id: S.inboxSend("message", by, a.text.slice(0, 500), a.task ?? null) }), true);

// ---- memória --------------------------------------------------------------------

tool("ww_memory_list", "O que as IAs já descobriram sobre um mod. Leia antes de abrir o código.", { mod: MOD }, ["mod"], (a) => {
    const mem = S.modMemoryList(S.assertAllowed(a.mod));
    const old = new Set(mem.map((m) => m.supersedes).filter(Boolean));
    return mem.filter((m) => !m.addendum_for && !old.has(m.id)).map((m) => ({
        id: m.id, kind: m.kind, text: m.text, refs: m.refs, agent: m.agent,
        addenda: mem.filter((x) => x.addendum_for === m.id).map((x) => ({ id: x.id, agent: x.agent, text: x.text })),
    }));
});

tool("ww_memory_append", "Guarda algo que vale além desta conversa sobre um mod. Para corrigir uma entrada SUA use supersedes; na de outra IA, addendum_for.", {
    mod: MOD, kind: pick("fact", "decision", "howto", "warning", "structure"), text: str(), refs: list("arquivo.lua:linha"), supersedes: str(), addendum_for: str(),
}, ["mod", "text"], (a, by) => S.modMemoryAppend(a.mod, { ...a, agent: by, kind: a.kind || "fact" }), true);

tool("ww_features_list", "O que um mod faz, ou (sem mod) o que todos fazem e o que está repetido.", { mod: MOD }, [], (a) => {
    if (a.mod) return S.modFeatureList(S.assertAllowed(a.mod)).map(({ id, kind, name, summary, refs, agent }) => ({ id, kind, name, summary, refs, agent }));
    S.regenerateFeatureConsolidation();
    return { all: S.readText("shared/MODFEATURES-ALL.md"), duplicates: S.readJson("shared/mods-index.json", null)?.duplicates ?? S.duplicateFeatures() };
});

tool("ww_features_append", "Registra uma função, mudança ou correção de um mod. É assim que se descobre mod repetido.", {
    mod: MOD, kind: pick("feature", "change", "fix", "bug", "note"), name: str("curto e comparável: 'minimapa na tela'"), summary: str(), refs: list(), tags: list(), supersedes: str(),
}, ["mod", "name"], (a, by) => S.modFeatureAppend(a.mod, { ...a, agent: by, kind: a.kind || "feature" }), true);

tool("ww_agent_memory", "Sua memória (com text, acrescenta) ou a de outra IA, só leitura (com of).", { text: str(), kind: str(), refs: list(), of: str("id de outra IA") }, [], (a, by) =>
    a.text ? S.agentMemoryAppend(by, a) : S.agentMemoryList(a.of || by), true);

tool("ww_addenda_send", "Avisa outra IA que você mudou algo que ela escreveu ou usa, citando arquivo e seção.", { to: str(), file: str(), entry: str("seção, função ou id da entrada"), text: str() }, ["to", "file", "text"], (a, by) => S.addendumSend({ from: by, ...a }), true);

tool("ww_addenda_list", "Adendos que outras IAs deixaram para você. ack marca como lidos.", { ack: { type: "boolean" } }, [], (a, by) => (a.ack ? S.addendaAck(by) : S.addendaPending(by)), true);

tool("ww_events", "Últimos acontecimentos: jogo, companheiro e cada IA.", { limit: { type: "integer" } }, [], (a) => S.tailEvents(Math.min(a.limit || 20, 200)).map(({ seq, ts, agent, kind, summary, ref }) => ({ seq, ts, agent, kind, summary, ref: ref ?? undefined })));

// ---- mods ------------------------------------------------------------------------

tool("ww_mods", "Mods do jogador, como o jogo os vê: ligado, versão, falha. filter procura no nome.", { filter: str(), enabled: { type: "boolean" } }, [], (a) => {
    const snap = S.readJson("shared/last-snapshot.json", null);
    const cat = S.catalogRead();
    const groups = cat.groups || {};
    const base = snap ? snap.mods : S.installedMods().map((name) => ({ name, title: S.readJson(path.join("mods", S.safeKey(name), "structure.json"), null)?.title ?? name }));
    const q = (a.filter || "").toLowerCase();
    return base.filter((m) => (a.enabled === undefined || Boolean(m.enabled) === a.enabled) && (!q || `${m.title} ${m.name}`.toLowerCase().includes(q)))
        .map((m) => { const c = cat.mods?.[m.name]; return { ...m, tags: c?.tags?.length ? c.tags : undefined, groups: c?.groups?.length ? c.groups.map((g) => groups[g]?.name ?? g) : undefined, note: c?.note || undefined }; });
});

tool("ww_mod_structure", "Mapa de um mod: entrada, o que ele altera no jogo (arquivo:linha), prefabs e trechos pesados. Bem mais barato que ler o código.", { mod: MOD }, ["mod"], (a) => {
    const { signature: _, ...s } = scanMod(a.mod);
    return { ...s, memory: S.modMemoryList(a.mod).length, features: S.modFeatureList(a.mod).length };
});

tool("ww_mods_scan", "Relê o código de todos os mods e refaz conflitos e repetidos.", { force: { type: "boolean" } }, [], (a) => ({ ...scanAll({ force: a.force }), index: "state/mods/INDEX.md", conflicts: "state/shared/mods-index.json" }));

tool("ww_mod_check", "Procura os erros que mais derrubam o jogo (GLOBAL em arquivo de require, nome que não existe no modmain, modinfo incompleto). Rode antes de dizer que terminou.", { mod: MOD }, ["mod"], (a) => checkMod(a.mod));

tool("ww_mod_create", "Cria um mod novo que já abre no jogo, para você completar.", { name: str(), type: pick("client", "server"), author: str(), description: str() }, ["name"], (a, by) => {
    const r = createMod(a);
    S.modFeatureAppend(r.mod, { agent: by, kind: "note", name: "mod criado", summary: a.description || a.name });
    S.inboxSend("notice", by, tr("Mod novo: {1}. Ele está desligado na página Mods.", a.name), null, { mods: true });
    return r;
}, true);

tool("ww_mod_import", "Traz para mods/ uma pasta ou .zip que está neste computador.", { path: str("caminho completo") }, ["path"], (a) => importMod(a.path));

tool("ww_mod_organize", "Etiquetas, grupos, nota, favorito e oculto de um mod. Só quando o jogador pedir: é a organização dele.", { mod: MOD, tags: list(), groups: list("nomes; cria os que faltam"), note: str(), fav: { type: "boolean" }, hidden: { type: "boolean" } }, ["mod"], (a) => S.catalogUpdate(a.mod, a));

tool("ww_profile_save", "Sugere um conjunto de mods de cliente (ex.: Leve). Não liga nada: o jogador vê o que muda e escolhe em Mods > Perfis. Liste TODOS os que ficam ligados; os outros serão desligados.", { name: str("até 28 letras"), mods: list("pastas: workshop-123…") }, ["name", "mods"], (a, by) => {
    const known = new Set([...S.installedMods(), ...(S.readJson("shared/last-snapshot.json", null)?.mods || []).map((m) => m.name)]);
    const unknown = a.mods.filter((m) => !known.has(m));
    if (unknown.length) throw new Error(`não instalados: ${unknown.join(", ")}`);
    const name = a.name.trim().slice(0, 28);
    if (!name) throw new Error("dê um nome ao perfil");
    S.profileSave(name, a.mods, by);
    S.inboxSend("message", by, tr("Sugeri o perfil \"{1}\" (mods: {2}). Veja em Mods, no botão {3}.", name, a.mods.length, tr("Perfis")));
    return { profile: name, mods: a.mods.length };
}, true);

tool("ww_make_tex", "Converte PNG em .tex + .xml do jogo (ícones e imagens). Lados em potência de 2.", { png: str("caminho do PNG, dentro de mods/"), out_dir: str() }, ["png"], (a) => {
    const inside = (p) => { const r = path.resolve(S.MODS_DIR, p); if (!r.startsWith(S.MODS_DIR + path.sep)) throw new Error("o caminho precisa ficar dentro da pasta mods"); return r; };
    const png = inside(a.png);
    return pngToTex(png, a.out_dir ? inside(a.out_dir) : path.dirname(png));
});

// ---- versões do jogador ----------------------------------------------------------

tool("ww_branches", "Versões editadas de mods e a situação de cada uma: clean, ready (atualização para unir), conflict, missing.", {}, [], () => B.refreshBranchIndex());
tool("ww_branch_create", "Cria uma versão editável de um mod. Nunca edite a pasta de um mod do Workshop: a próxima atualização apaga.", { mod: MOD, branch: str("nome curto, ex.: sem_barulho") }, ["mod"], (a) => B.branchCreate({ mod: a.mod, branch: a.branch, title: (S.readJson("shared/last-snapshot.json", null)?.mods || []).find((m) => m.name === a.mod)?.title ?? scanMod(a.mod).title }));
tool("ww_branch_diff", "O que a versão mudou em relação ao original.", { folder: FOLDER }, ["folder"], async (a) => (await B.branchDiff(a.folder)) || "nenhuma mudança");
tool("ww_branch_commit", "Guarda um ponto de retorno com as mudanças feitas até aqui e avisa o jogador. message: o que mudou, em palavras dele.", { folder: FOLDER, message: str() }, ["folder", "message"], async (a, by) => {
    const r = await B.branchCommit(a.folder, a.message, by);
    const m = B.meta(a.folder);
    if (r.saved) S.inboxSend("message", by, `${m.title} (${m.branch}): ${a.message}`, null, { mods: a.folder });
    return r;
}, true);
tool("ww_branch_merge", "Une a atualização do original. Com disputa, a pasta do mod não muda e os arquivos a decidir ficam em state/repos/<versão>/merge.", { folder: FOLDER }, ["folder"], (a, by) => B.branchMerge(a.folder, by), true);
tool("ww_branch_resolve", "Conclui a união depois que você editou os arquivos em disputa e tirou os marcadores.", { folder: FOLDER }, ["folder"], async (a, by) => {
    const r = await B.branchResolve(a.folder, by);
    if (r.task) S.taskUpdate(r.task, { status: "done", summary: "união concluída" }, by);
    await B.refreshBranchIndex();
    return r;
}, true);
tool("ww_branch_log", "Pontos de retorno de uma versão.", { folder: FOLDER }, ["folder"], (a) => B.branchLog(a.folder));
tool("ww_branch_restore", "Volta a versão a um ponto anterior. O estado atual vira outro ponto, então dá para desfazer.", { folder: FOLDER, id: str() }, ["folder", "id"], (a, by) => B.branchRestore(a.folder, a.id, by), true);

// ---- jogo: desempenho, erros, teste ------------------------------------------------

tool("ww_perf", "Medições do jogo. Sem nada: a última. list: todas. before e after: compara duas.", { list: { type: "boolean" }, id: str(), before: str(), after: str() }, [], (a) => {
    const load = (id) => { const r = S.readJson(id ? path.join("perf", "sessions", S.safeKey(id) + ".json") : "perf/latest.json", null); if (!r) throw new Error(id ? `medição ${id} não existe` : "ainda não há medição: o jogador mede em Weaver > Desempenho"); return r; };
    if (a.list) return S.updateIndex().perf_sessions.reverse();
    if (a.before && a.after) return comparePerf(load(a.before), load(a.after));
    return load(a.id);
});

function comparePerf(x, y) {
    const out = {};
    for (const k of new Set([...Object.keys(x.frame || {}), ...Object.keys(y.frame || {})])) {
        const [p, q] = [x.frame?.[k], y.frame?.[k]];
        if (typeof p === "number" && typeof q === "number" && p !== q) out[k] = { before: p, after: q, change_pct: p ? Math.round((q - p) / p * 1000) / 10 : null };
    }
    const cost = (r) => new Map((r.mods_cpu || []).map((m) => [m.mod, m.ms_per_s]));
    const [cx, cy] = [cost(x), cost(y)];
    const mods = [...new Set([...cx.keys(), ...cy.keys()])].map((m) => ({ mod: m, before: cx.get(m) ?? 0, after: cy.get(m) ?? 0 }))
        .filter((m) => Math.abs(m.after - m.before) >= 0.1).sort((p, q) => Math.abs(q.after - q.before) - Math.abs(p.after - p.before)).slice(0, 15);
    const warn = Math.abs((x.entities?.total ?? 0) - (y.entities?.total ?? 0)) > 0.2 * Math.max(1, x.entities?.total ?? 0) ? "os dois momentos tinham quantidades bem diferentes de objetos em volta: compare com cuidado" : undefined;
    return { frame: out, mods, warn };
}

tool("ww_game_errors", "Erros do log do jogo, agrupados e com o mod suspeito, e as quedas registradas.", { max: { type: "integer" } }, [], (a) => {
    let log = null;
    try { log = analyze({ max: Math.min(a.max || 15, 50) }); } catch (err) { log = { error: err.message }; }
    return { crashes: S.readJsonlTail("log/crashes.jsonl", 131072).slice(-5).map(({ ts, culprit, message, file, line }) => ({ ts, culprit, message, file, line })), log };
});

tool("ww_game_exec", "Roda Lua no jogo aberto e devolve o resultado (return). Só funciona se o jogador ligou em Ajustes. Não use para mexer no mundo ou no servidor de outra pessoa.", { code: str(), note: str("o que o jogador vê na tela"), timeout_s: { type: "integer" } }, ["code"], async (a, by) => {
    if (S.readJson("settings.json", {})?.dev_channel !== true) throw new Error("o jogador precisa ligar 'Deixar a IA rodar código no jogo' em Weaver > Ajustes");
    const id = `${process.pid}-${Date.now()}`;
    S.writeJson("dev/request.json", { id, ts: S.now(), agent: by, note: a.note, code: a.code });
    S.appendEvent(by, "game.exec", a.note || a.code.slice(0, 100));
    const until = Date.now() + Math.min(60, a.timeout_s || 20) * 1000;
    while (Date.now() < until) {
        const r = S.readJson("dev/response.json", null);
        if (r?.id === id) return { ok: r.ok, result: r.result, error: r.error, log: r.log };
        await new Promise((ok) => setTimeout(ok, 200));
    }
    throw new Error("o jogo não respondeu: está aberto e com o Weaver ligado?");
}, true);

// ---- workshop -------------------------------------------------------------------

tool("ww_workshop_search", "Busca mods no Steam Workshop. Quem instala é o jogador, pela página Workshop dentro do jogo.", { text: str(), kind: pick("client", "all_clients", "server"), sort: pick(...W.SORTS), page: { type: "integer" } }, [], (a) => W.search(a));
tool("ww_workshop_info", "Descrição completa de mods do Workshop.", { ids: list() }, ["ids"], (a) => W.details(a.ids));

tool("ww_sync", "Lê agora o que o jogo mandou (normalmente é automático).", {}, [], async () => {
    if (!claimDaemon()) return { note: `o processo ${daemonInfo()?.pid} já cuida disso a cada 2 segundos` };
    return cycle({ settle: false });
});

// ---------------------------------------------------------------- chamar

export { TOOLS };

const TYPES = { string: (v) => typeof v === "string", boolean: (v) => typeof v === "boolean", integer: Number.isInteger, array: (v) => Array.isArray(v) && v.every((x) => typeof x === "string") };

// session.agent: a primeira identidade usada vale até o fim da conexão. Um
// subagente usa "claude-code/revisor".
export async function callTool(name, args = {}, session = {}) {
    const t = TOOLS.find((x) => x.name === name);
    if (!t) throw new Error(`ferramenta desconhecida: ${name}`);
    const props = t.inputSchema.properties;
    for (const k of t.inputSchema.required) if (args[k] === undefined || args[k] === "") throw new Error(`falta "${k}"`);
    for (const [k, v] of Object.entries(args)) {
        if (!props[k]) throw new Error(`"${k}" não existe em ${name}. Aceita: ${Object.keys(props).join(", ") || "nada"}`);
        if (!TYPES[props[k].type](v)) throw new Error(`"${k}" deveria ser ${props[k].type}`);
        if (props[k].enum && !props[k].enum.includes(v)) throw new Error(`"${k}" precisa ser um de: ${props[k].enum.join(", ")}`);
    }
    let by = null;
    if (t.writes) {
        by = args.agent.trim();
        if (!session.human && ["user", "player", "game", "companion", "companheiro"].includes(by.toLowerCase())) throw new Error(`"${by}" é reservado; use o id da sua ferramenta`);
        const root = by.split("/")[0];
        session.agent ??= root;
        if (session.agent !== root) throw new Error(`esta conexão já se apresentou como ${session.agent}`);
        const { agent: _, ...rest } = args;
        args = rest;
        S.ensureAgent(by);
    }
    const out = await t.run(args, by);
    if (t.writes) S.agentJournal(by, name, JSON.stringify(args).slice(0, 300));
    return out;
}

// pedidos prontos de ai/prompts/*.md: viram comandos nas ferramentas com MCP
export function readPrompts() {
    const dir = path.join(S.ROOT, "ai", "prompts");
    let files = [];
    try { files = fs.readdirSync(dir).filter((f) => f.endsWith(".md")).sort(); } catch { /* sem prompts */ }
    return files.flatMap((f) => {
        const m = /^---\r?\n([\s\S]*?)\r?\n---\r?\n([\s\S]*)$/.exec(fs.readFileSync(path.join(dir, f), "utf8"));
        if (!m) return [];
        const head = Object.fromEntries(m[1].split(/\r?\n/).map((l) => /^(\w+):\s*(.*)$/.exec(l)?.slice(1)).filter(Boolean));
        const names = [...new Set([...m[2].matchAll(/\{\{(\w+)\}\}/g)].map((x) => x[1]))];
        return [{ name: f.replace(/\.md$/, ""), description: head.description || "", args: names, text: m[2].trim() }];
    });
}
