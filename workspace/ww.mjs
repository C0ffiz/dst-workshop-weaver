#!/usr/bin/env node
// ww.mjs — CLI do companheiro do Workshop Weaver. Sem dependências externas.
//
//   node workspace/ww.mjs serve [--once] [--interval=2000]   daemon local
//   node workspace/ww.mjs status                             visão geral
//   node workspace/ww.mjs verify                             confere a cadeia de eventos
//   node workspace/ww.mjs board [list|create|set|note]       quadro de tarefas
//   node workspace/ww.mjs catalog <mod> [campos]             catálogo do jogador
//   node workspace/ww.mjs memory <mod> [add|list]            memória de um mod
//   node workspace/ww.mjs features <mod> [add|list]          funcionalidades de um mod
//   node workspace/ww.mjs dev on|off                         canal de desenvolvimento
//
// Os mesmos recursos existem como ferramentas MCP em workspace/mcp-server.mjs.

import * as S from "./lib/store.mjs";
import fs from "node:fs";
import { serve, processOutbox } from "./lib/bridge.mjs";

const argv = process.argv.slice(2);
const cmd = argv[0] || "status";
const rest = argv.slice(1);

function argValue(flag) {
    for (const a of rest) {
        if (a.startsWith(flag + "=")) return a.slice(flag.length + 1);
    }
    return null;
}

function usage() {
    console.log(`ww — companheiro do Workshop Weaver v${S.WW_VERSION}

  serve [--once] [--interval=ms]   daemon: processa a caixa do jogo, mantém hb e índice
  status                           visão geral do estado
  verify                           recalcula a cadeia de eventos
  board                            lista tarefas
  board create "<título>" [--kind=perf] [--mod=workshop-1] [--agent=<id>]
  board set <id> --status=in_progress [--owner=<agente>] [--summary="..."]
  board note <id> "<texto>" --agent=<id>
  catalog <mod> [--tags=a,b] [--note="..."] [--fav] [--hidden]
  memory <mod> add "<texto>" --agent=<id> [--kind=fact] [--refs=arq.lua:10]
  memory <mod> list
  features <mod> add "<nome>" --agent=<id> [--summary="..."] [--kind=feature]
  features <mod> list
  dev on|off`);
}

const STATUS_LABEL = {
    planned: "planejada", in_progress: "em andamento", blocked: "bloqueada",
    done: "concluída", cancelled: "cancelada",
};

function printBoard() {
    const board = S.readBoard();
    const tasks = S.tasksArray(board);
    const c = S.taskCounts(board);
    console.log(`Quadro: ${c.total} tarefa(s) — planejadas ${c.planned}, em andamento ${c.in_progress}, bloqueadas ${c.blocked}, concluídas ${c.done}`);
    for (const t of tasks) {
        const owner = t.owner ? ` · ${t.owner}` : "";
        const mod = t.mod ? ` · ${t.mod}` : "";
        console.log(`  ${t.id}  [${STATUS_LABEL[t.status] ?? t.status}] ${t.title}${owner}${mod} (atualizada há ${S.now() - t.updated}s)`);
    }
    if (tasks.length === 0) console.log("  (sem tarefas)");
}

switch (cmd) {
    case "serve": {
        const once = rest.includes("--once");
        const interval = Number(argValue("--interval")) || 2000;
        await serve({ once, interval, log: console.log });
        if (once) {
            console.log(`[ww] ciclo único concluído (v${S.WW_VERSION}, state: ${S.STATE})`);
        }
        break;
    }

    case "process": {
        const { processed, applied } = processOutbox();
        console.log(`caixa de saída: ${processed} lida(s), ${applied} aplicada(s)`);
        break;
    }

    case "status": {
        const board = S.readBoard();
        const c = S.taskCounts(board);
        const inbox = S.readInbox();
        const age = S.now() - (inbox.hb || 0);
        const chain = S.verifyChain();
        const events = S.tailEvents(5);
        console.log(`Workshop Weaver v${S.WW_VERSION}`);
        console.log(`state:  ${S.STATE}`);
        console.log(`quadro: ${c.total} tarefa(s) (planejadas ${c.planned}, em andamento ${c.in_progress}, concluídas ${c.done})`);
        console.log(`jogo:   caixa de entrada ${inbox.items.length} item(ns), heartbeat ${age}s atrás ${age <= 90 ? "(ativo)" : "(INATIVO)"}`);
        console.log(`eventos: ${chain.total} na cadeia — ${chain.ok ? "íntegra" : "QUEBRADA: " + chain.breaks.length + " ponto(s)"}`);
        for (const e of events) {
            console.log(`  #${e.seq} [${e.agent}] ${e.kind}: ${e.summary}`);
        }
        const snapshot = S.readJson("shared/last-snapshot.json", null);
        if (snapshot) {
            console.log(`última foto do jogo: ${snapshot.mods?.length ?? 0} mods (ctx ${snapshot.ctx}, ${S.now() - snapshot.ts}s atrás)`);
        }
        break;
    }

    case "verify": {
        const r = S.verifyChain();
        if (r.ok) {
            console.log(`cadeia íntegra: ${r.total} eventos`);
        } else {
            console.log(`cadeia QUEBRADA (${r.total} eventos):`);
            for (const b of r.breaks) console.log(`  seq ${b.seq}: ${b.reason}`);
            process.exitCode = 1;
        }
        break;
    }

    case "board": {
        const sub = rest[0] || "list";
        if (sub === "list") {
            printBoard();
        } else if (sub === "create") {
            const title = rest[1] || "";
            if (!title) {
                console.log("uso: board create \"<título>\" [--kind=perf] [--mod=...] [--agent=<id>]");
                break;
            }
            const agent = argValue("--agent") || "user";
            const t = S.taskCreate({
                title,
                kind: argValue("--kind") || "other",
                mod: argValue("--mod"),
                source: "user",
                created_by: agent,
            });
            console.log(`criada ${t.id}: ${t.title}`);
        } else if (sub === "set") {
            const id = rest[1];
            if (!id) {
                console.log("uso: board set <id> --status=in_progress [--owner=...] [--summary=\"...\"]");
                break;
            }
            const patch = {};
            const status = argValue("--status");
            if (status) patch.status = status;
            const owner = argValue("--owner");
            if (owner) patch.owner = owner;
            const summary = argValue("--summary");
            if (summary) patch.summary = summary;
            const t = S.taskUpdate(id, patch, argValue("--agent") || "user");
            console.log(t ? `${id} atualizada → ${t.status}` : `${id} não existe`);
        } else if (sub === "note") {
            const id = rest[1];
            const text = rest[2] || "";
            if (!id || !text) {
                console.log("uso: board note <id> \"<texto>\" --agent=<id>");
                break;
            }
            S.taskNote(id, argValue("--agent") || "user", text);
            console.log(`nota acrescentada em ${id}`);
        } else {
            usage();
        }
        break;
    }

    case "catalog": {
        const mod = rest[0];
        if (!mod) {
            const cat = S.catalogRead();
            const entries = Object.entries(cat.mods);
            console.log(`catálogo: rev ${cat.rev}, ${entries.length} mod(s) organizado(s)`);
            for (const [name, e] of entries) {
                console.log(`  ${name}${e.fav ? " ★" : ""}${e.hidden ? " (oculto)" : ""} etiquetas=[${e.tags}] grupos=[${e.groups}]`);
            }
            break;
        }
        const patch = {};
        const tags = argValue("--tags");
        if (tags) patch.tags = tags.split(",");
        const note = argValue("--note");
        if (note) patch.note = note;
        if (rest.includes("--fav")) patch.fav = true;
        if (rest.includes("--hidden")) patch.hidden = true;
        const e = S.catalogUpdate(mod, patch);
        console.log(`${mod}: fav=${e.fav} tags=[${e.tags}] note="${e.note}"`);
        break;
    }

    case "memory": {
        const mod = rest[0];
        const sub = rest[1] || "list";
        if (!mod) {
            console.log("uso: memory <mod> add|list");
            break;
        }
        if (sub === "add") {
            const text = rest[2] || "";
            const agent = argValue("--agent");
            if (!text || !agent) {
                console.log("uso: memory <mod> add \"<texto>\" --agent=<id> [--kind=fact|decision|howto|warning|structure] [--refs=arq.lua:10]");
                break;
            }
            const item = S.modMemoryAppend(mod, {
                agent,
                kind: argValue("--kind") || "fact",
                text,
                refs: (argValue("--refs") || "").split(",").filter(Boolean),
                supersedes: argValue("--supersedes"),
                addendum_for: argValue("--addendum-for"),
            });
            console.log(`${item.id} registrada por ${agent} (visões regeradas)`);
        } else {
            const mem = S.modMemoryList(mod);
            console.log(`${mod}: ${mem.length} entrada(s) de memória`);
            for (const m of mem) {
                console.log(`  ${m.id} [${m.kind}] ${m.text} (${m.agent})`);
            }
        }
        break;
    }

    case "features": {
        const mod = rest[0];
        const sub = rest[1] || "list";
        if (!mod) {
            console.log("uso: features <mod> add|list");
            break;
        }
        if (sub === "add") {
            const name = rest[2] || "";
            const agent = argValue("--agent");
            if (!name || !agent) {
                console.log("uso: features <mod> add \"<nome>\" --agent=<id> [--summary=\"...\"] [--kind=feature|change|fix|bug|note]");
                break;
            }
            const item = S.modFeatureAppend(mod, {
                agent,
                kind: argValue("--kind") || "feature",
                name,
                summary: argValue("--summary") || "",
                refs: (argValue("--refs") || "").split(",").filter(Boolean),
            });
            console.log(`${item.id} registrada (consolidação regerada)`);
        } else {
            const feats = S.modFeatureList(mod);
            console.log(`${mod}: ${feats.length} funcionalidade(s)`);
            for (const f of feats) {
                console.log(`  ${f.id} [${f.kind}] ${f.name} — ${f.summary}`);
            }
        }
        break;
    }

    case "dev": {
        const p = S.statePath("dev", "ENABLE");
        if (rest[0] === "on") {
            S.writeText("dev/ENABLE", String(S.now()));
            console.log("canal de desenvolvimento LIGADO (state/dev/ENABLE) — o jogo passará a executar state/dev/exec.lua");
        } else if (rest[0] === "off") {
            try { fs.unlinkSync(p); } catch { /* já ausente */ }
            console.log("canal de desenvolvimento desligado");
        } else {
            console.log("uso: dev on|off");
        }
        break;
    }

    default:
        usage();
}
