#!/usr/bin/env node
// mcp-server.mjs — servidor MCP "dst_mod_bridge" do Workshop Weaver.
// JSON-RPC 2.0 por stdio (uma mensagem JSON por linha). Sem dependências.
//
// Registro nas ferramentas (feito pelo install-uninstall.bat ou à mão):
//   Claude Code : claude mcp add dst_mod_bridge -- node <pasta>/workspace/mcp-server.mjs
//   Codex CLI   : em ~/.codex/config.toml → [mcp_servers.dst_mod_bridge]
//   Cursor      : .cursor/mcp.json → {"mcpServers": {"dst_mod_bridge": {...}}}
//
// Padrões: docs/BRIDGE-PROTOCOL.md. Cada agente informa "agent" nas chamadas;
// a memória de cada um fica em state/agents/<id>/ e ninguém escreve na do outro.

import { createInterface } from "node:readline";
import * as S from "./lib/store.mjs";
import { processOutbox } from "./lib/bridge.mjs";

const SERVER_INFO = { name: "dst_mod_bridge", version: S.WW_VERSION };

// ---------------------------------------------------------------- esquemas

const AGENT = { agent: { type: "string", description: "seu id de agente (ex.: claude-code, codex). Memória e diário ficam por agente." } };
const MOD = { mod: { type: "string", description: "pasta do mod (ex.: workshop-345692228, wwb-…)" } };

const TOOLS = [
    {
        name: "ww_status",
        description: "Estado geral do Weaver: versão, quadro de tarefas, heartbeat do jogo, cadeia de eventos e última foto dos mods.",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
    },
    {
        name: "ww_board_list",
        description: "Lista as tarefas do quadro compartilhado (state/shared/board.json).",
        inputSchema: { type: "object", properties: { status: { type: "string", enum: ["planned", "in_progress", "blocked", "done", "cancelled"] } }, additionalProperties: false },
    },
    {
        name: "ww_board_update",
        description: "Atualiza uma tarefa: status, responsável e resumo do progresso. Registre o que você fez — as outras IAs leem isso.",
        inputSchema: { type: "object", properties: { id: { type: "string" }, status: { type: "string", enum: ["planned", "in_progress", "blocked", "done", "cancelled"] }, owner: { type: "string" }, summary: { type: "string" }, refs: { type: "array", items: { type: "string" } }, ...AGENT }, required: ["id"], additionalProperties: false },
    },
    {
        name: "ww_board_note",
        description: "Acrescenta uma nota anexada a uma tarefa (arquivo só-crescente, nunca apaga nada).",
        inputSchema: { type: "object", properties: { id: { type: "string" }, text: { type: "string" }, ...AGENT }, required: ["id", "text"], additionalProperties: false },
    },
    {
        name: "ww_outbox_read",
        description: "Lê as mensagens recentes do jogo (pedidos do jogador, fotos de mods, avisos de crash). Não adianta o cursor: isso fica com o companheiro.",
        inputSchema: { type: "object", properties: { limit: { type: "number", default: 20 } }, additionalProperties: false },
    },
    {
        name: "ww_inbox_send",
        description: "Deixa uma mensagem para o jogador ler no painel dentro do jogo.",
        inputSchema: { type: "object", properties: { text: { type: "string" }, task: { type: "string" }, ...AGENT }, required: ["text"], additionalProperties: false },
    },
    {
        name: "ww_memory_append",
        description: "Registra um fato/decisão/como-fazer sobre um mod. Use supersedes para corrigir a SUA própria entrada; para comentar a entrada de OUTRA IA, use addendum_for (nunca apague nada).",
        inputSchema: { type: "object", properties: { ...MOD, kind: { type: "string", enum: ["fact", "decision", "howto", "warning", "structure"] }, text: { type: "string" }, refs: { type: "array", items: { type: "string" } }, supersedes: { type: "string" }, addendum_for: { type: "string" }, ...AGENT }, required: ["mod", "text", "agent"], additionalProperties: false },
    },
    {
        name: "ww_memory_list",
        description: "Lista a memória de um mod (com estado: ativa, substituída, com adendos).",
        inputSchema: { type: "object", properties: { ...MOD }, required: ["mod"], additionalProperties: false },
    },
    {
        name: "ww_features_append",
        description: "Registra uma funcionalidade/alteração/correção de um mod (alimenta a consolidação e a lista de duplicatas).",
        inputSchema: { type: "object", properties: { ...MOD, kind: { type: "string", enum: ["feature", "change", "fix", "bug", "note"] }, name: { type: "string" }, summary: { type: "string" }, refs: { type: "array", items: { type: "string" } }, tags: { type: "array", items: { type: "string" } }, ...AGENT }, required: ["mod", "name", "agent"], additionalProperties: false },
    },
    {
        name: "ww_features_all",
        description: "Consolidação de funcionalidades de TODOS os mods + possíveis duplicatas (state/shared/MODFEATURES-ALL.md e DUPLICATES.md).",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
    },
    {
        name: "ww_catalog_list",
        description: "Catálogo do jogador: etiquetas, grupos, favoritos e notas por mod.",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
    },
    {
        name: "ww_catalog_set",
        description: "Define etiquetas/grupos/nota/favorito/oculto de um mod no catálogo do jogador.",
        inputSchema: { type: "object", properties: { ...MOD, tags: { type: "array", items: { type: "string" } }, groups: { type: "array", items: { type: "string" } }, note: { type: "string" }, fav: { type: "boolean" }, hidden: { type: "boolean" } }, required: ["mod"], additionalProperties: false },
    },
    {
        name: "ww_snapshot",
        description: "Última foto dos mods enviada pelo jogo (estado atual: ligado, versão, atualização pendente, falhas).",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
    },
    {
        name: "ww_perf_latest",
        description: "Última sessão de desempenho gravada (fps, entidades, custo por mod, avaliações).",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
    },
    {
        name: "ww_events_tail",
        description: "Últimos eventos da linha do tempo compartilhada (o que cada agente e o jogo fizeram).",
        inputSchema: { type: "object", properties: { limit: { type: "number", default: 20 } }, additionalProperties: false },
    },
    {
        name: "ww_addenda_send",
        description: "Envia um adendo a outra IA citando arquivo/entrada que você alterou (registro explícito de mudança entre agentes).",
        inputSchema: { type: "object", properties: { to: { type: "string" }, file: { type: "string" }, entry: { type: "string" }, text: { type: "string" }, ...AGENT }, required: ["to", "text", "agent"], additionalProperties: false },
    },
    {
        name: "ww_addenda_list",
        description: "Lista adendos pendentes para você (e confirma, marcando como lidos).",
        inputSchema: { type: "object", properties: { ack: { type: "boolean", default: false }, ...AGENT }, required: ["agent"], additionalProperties: false },
    },
    {
        name: "ww_process",
        description: "Roda um ciclo do companheiro agora (processa a caixa de saída do jogo). Normalmente o daemon já faz isso.",
        inputSchema: { type: "object", properties: {}, additionalProperties: false },
    },
];

// ---------------------------------------------------------------- handler

function toolCall(name, args) {
    const a = args || {};
    const agent = a.agent || "mcp-client";
    switch (name) {
        case "ww_status": {
            const c = S.taskCounts(S.readBoard());
            const inbox = S.readInbox();
            const chain = S.verifyChain();
            const snap = S.readJson("shared/last-snapshot.json", null);
            return {
                ww: S.WW_VERSION,
                state: S.STATE,
                board: c,
                game_inbox: { items: inbox.items.length, hb_age_s: S.now() - (inbox.hb || 0) },
                events: { total: chain.total, ok: chain.ok },
                last_snapshot: snap ? { ts: snap.ts, ctx: snap.ctx, mods: snap.mods?.length ?? 0 } : null,
            };
        }
        case "ww_board_list": {
            const tasks = S.tasksArray(S.readBoard(), a.status);
            return { total: tasks.length, tasks: tasks.map((t) => ({ id: t.id, status: t.status, title: t.title, kind: t.kind, mod: t.mod, owner: t.owner, summary: t.summary, updated: t.updated })) };
        }
        case "ww_board_update": {
            const t = S.taskUpdate(a.id, { status: a.status, owner: a.owner, summary: a.summary, refs: a.refs }, agent);
            if (t == null) throw new Error(`tarefa ${a.id} não existe`);
            S.agentJournal(agent, "task.update", `${a.id} → ${t.status}`, a.id);
            return { id: t.id, status: t.status, owner: t.owner };
        }
        case "ww_board_note": {
            S.taskNote(a.id, agent, String(a.text));
            S.agentJournal(agent, "task.note", `nota em ${a.id}`, a.id);
            return { ok: true };
        }
        case "ww_outbox_read": {
            const all = S.readJsonl("game/outbox.jsonl");
            const limit = Math.min(a.limit || 20, 200);
            return { count: all.length, messages: all.slice(-limit) };
        }
        case "ww_inbox_send": {
            const id = S.inboxSend("message", agent, String(a.text), a.task ?? null);
            S.agentJournal(agent, "inbox.send", a.task ? `mensagem na tarefa ${a.task}` : "mensagem ao jogador", a.task);
            return { id };
        }
        case "ww_memory_append": {
            const item = S.modMemoryAppend(a.mod, {
                agent,
                kind: a.kind || "fact",
                text: String(a.text),
                refs: a.refs || [],
                supersedes: a.supersedes ?? null,
                addendum_for: a.addendum_for ?? null,
            });
            S.agentJournal(agent, "memory.append", `${a.mod}: ${item.id}`);
            return item;
        }
        case "ww_memory_list": {
            const mem = S.modMemoryList(a.mod);
            const byId = new Map(mem.map((m) => [m.id, m]));
            return {
                mod: a.mod,
                entries: mem.filter((m) => !m.addendum_for).map((m) => ({
                    ...m,
                    superseded_by: mem.find((x) => x.supersedes === m.id)?.id ?? null,
                    addenda: mem.filter((x) => x.addendum_for === m.id).map((x) => ({ id: x.id, agent: x.agent, text: x.text })),
                })),
                note: `total bruto: ${mem.length} (use ww_memory_append; adendos vão em addendum_for)`,
                hint: byId.size ? null : "memória vazia: registre o que aprender sobre este mod",
            };
        }
        case "ww_features_append": {
            const item = S.modFeatureAppend(a.mod, {
                agent,
                kind: a.kind || "feature",
                name: String(a.name),
                summary: a.summary || "",
                refs: a.refs || [],
                tags: a.tags || [],
            });
            S.agentJournal(agent, "features.append", `${a.mod}: ${item.id} ${item.name}`);
            return item;
        }
        case "ww_features_all": {
            const files = {};
            for (const dir of S.listModsWithData()) {
                const feats = S.modFeatureList(dir);
                if (feats.length > 0) files[dir] = feats.length;
            }
            const dups = S.regenerateFeatureConsolidation();
            return {
                mods: files,
                duplicates: dups,
                view: "state/shared/MODFEATURES-ALL.md",
                duplicates_view: "state/shared/DUPLICATES.md",
            };
        }
        case "ww_catalog_list": {
            const cat = S.catalogRead();
            return { rev: cat.rev, mods: cat.mods, groups: cat.groups, tags: cat.tags };
        }
        case "ww_catalog_set": {
            const e = S.catalogUpdate(a.mod, a);
            return { mod: a.mod, entry: e };
        }
        case "ww_snapshot": {
            const snap = S.readJson("shared/last-snapshot.json", null);
            if (snap == null) throw new Error("sem foto ainda — abra o painel no jogo ou aguarde o companheiro");
            return snap;
        }
        case "ww_perf_latest": {
            const rep = S.readJson("perf/latest.json", null);
            if (rep == null) throw new Error("sem sessão de desempenho ainda — use o botão medir no jogo");
            return rep;
        }
        case "ww_events_tail": {
            return { events: S.tailEvents(Math.min(a.limit || 20, 200)) };
        }
        case "ww_addenda_send": {
            const addenda = S.readJsonl("shared/addenda.jsonl");
            const entry = {
                seq: addenda.length + 1,
                ts: S.now(),
                from: agent,
                to: String(a.to),
                ref: { file: a.file ?? null, entry: a.entry ?? null },
                text: String(a.text),
                ack: false,
            };
            S.appendJsonl("shared/addenda.jsonl", entry);
            S.appendEvent(agent, "addenda.send", `adendo para ${a.to}: ${String(a.text).slice(0, 80)}`, "state/shared/addenda.jsonl#" + entry.seq);
            return entry;
        }
        case "ww_addenda_list": {
            const addenda = S.readJsonl("shared/addenda.jsonl");
            const mine = addenda.filter((x) => x.to === agent && !x.ack);
            if (a.ack) {
                // marca como recebidos (o arquivo continua com tudo; ack é só o marcador)
                const updated = addenda.map((x) => (x.to === agent && !x.ack ? { ...x, ack: true, ack_ts: S.now() } : x));
                S.writeText("shared/addenda.jsonl", updated.map((x) => JSON.stringify(x)).join("\n") + "\n");
                return { acked: mine.length, items: mine };
            }
            return { pending: mine.length, items: mine };
        }
        case "ww_process": {
            const r = processOutbox();
            return r;
        }
        default:
            throw new Error(`ferramenta desconhecida: ${name}`);
    }
}

// ---------------------------------------------------------------- loop stdio

const rl = createInterface({ input: process.stdin, terminal: false });

function send(msg) {
    process.stdout.write(JSON.stringify(msg) + "\n");
}

rl.on("line", (line) => {
    const t = line.trim();
    if (!t) return;
    let req;
    try {
        req = JSON.parse(t);
    } catch {
        send({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "JSON inválido" } });
        return;
    }
    const { id, method, params } = req;
    try {
        if (method === "initialize") {
            send({ jsonrpc: "2.0", id, result: { protocolVersion: params?.protocolVersion ?? "2024-11-05", capabilities: { tools: {} }, serverInfo: SERVER_INFO } });
        } else if (method === "notifications/initialized" || method === "notifications/cancelled") {
            // notificações não recebem resposta
        } else if (method === "ping") {
            send({ jsonrpc: "2.0", id, result: {} });
        } else if (method === "tools/list") {
            send({ jsonrpc: "2.0", id, result: { tools: TOOLS } });
        } else if (method === "tools/call") {
            const name = params?.name;
            const args = params?.arguments || {};
            try {
                const result = toolCall(name, args);
                send({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify(result, null, 2) }], isError: false } });
            } catch (err) {
                send({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: String(err?.message ?? err) }], isError: true } });
            }
        } else {
            send({ jsonrpc: "2.0", id, error: { code: -32601, message: `método desconhecido: ${method}` } });
        }
    } catch (err) {
        send({ jsonrpc: "2.0", id, error: { code: -32603, message: String(err?.message ?? err) } });
    }
});

rl.on("close", () => {
    process.exit(0);
});

process.stderr.write(`[dst_mod_bridge] v${S.WW_VERSION} pronto (state: ${S.STATE})\n`);
