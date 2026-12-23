// bridge.mjs — processa a caixa de saída do jogo e responde na caixa de entrada.
// Contrato: docs/BRIDGE-PROTOCOL.md §10. O cursor fica em game/outbox.cursor.

import * as S from "./store.mjs";

const CURSOR = "game/outbox.cursor";

function readCursor() {
    return S.readJson(CURSOR, { n: 0 });
}

function writeCursor(n) {
    S.writeJson(CURSOR, { n, ts: S.now() });
}

// mensagem → efeitos. Cada tipo é independente; erro num tipo não para os outros.
function applyMessage(msg, dry) {
    const data = msg.data || {};
    switch (msg.kind) {
        case "hello": {
            S.inboxSend("notice", "companion", `Weaver conectado (v${msg.ww}, ctx ${msg.ctx})`);
            break;
        }
        case "mods.snapshot": {
            S.writeJson("shared/last-snapshot.json", {
                ts: msg.ts ?? S.now(),
                ctx: msg.ctx,
                game_version: data.game_version ?? "",
                mods: data.mods ?? [],
                world: data.world ?? {},
            });
            const server = (data.mods || []).filter((m) => m.kind === "server").length;
            const client = (data.mods || []).filter((m) => m.kind === "client").length;
            S.appendEvent("game", "game.snapshot",
                `${(data.mods || []).length} mods (${client} cliente, ${server} servidor) · ctx ${msg.ctx}`);
            break;
        }
        case "task.create": {
            if (!data.title) break;
            const t = S.taskCreate({
                title: data.title,
                body: data.body || "",
                kind: data.kind || "other",
                mod: data.mod ?? null,
                source: "in-game",
                created_by: "player",
            });
            S.inboxSend("task", "companion", `Tarefa ${t.id} criada: ${t.title}`, t.id);
            break;
        }
        case "perf.session": {
            const rel = String(data.file || "").replace(/^state\//, "");
            const rep = rel ? S.readJson(rel, null) : null;
            if (rep != null) {
                const findings = rep.findings || [];
                const bad = findings.filter((f) => f.level === "bad");
                const warn = findings.filter((f) => f.level === "warn");
                const text = bad.length > 0
                    ? `Medição ${rep.id}: ${bad.length} anormal(ais) — ${bad[0].text}`
                    : warn.length > 0
                        ? `Medição ${rep.id}: ${warn.length} ponto(s) de atenção — ${warn[0].text}`
                        : `Medição ${rep.id}: tudo dentro do esperado.`;
                S.inboxSend("perf", "companion", text);
            } else {
                S.inboxSend("perf", "companion", `Medição registrada (${data.id ?? "?"}, arquivo ausente).`);
            }
            S.updateIndex();
            break;
        }
        case "loadfail": {
            const mods = data.mods || [];
            if (mods.length > 0) {
                const names = mods.map((m) => m.name).join(", ");
                const detail = mods.map((m) => `${m.name}: ${m.error}`).join("\n");
                const t = S.taskCreate({
                    title: `Corrigir falha de carga: ${names}`,
                    body: detail,
                    kind: "crash",
                    source: "in-game",
                    created_by: "player",
                });
                S.inboxSend("notice", "companion", `${mods.length} mod(s) falharam ao carregar — tarefa ${t.id} aberta`, t.id);
            }
            break;
        }
        case "event": {
            const name = data.name || "?";
            // mundo entra/sai vira registro; o resto só na linha do tempo
            S.appendEvent("game", "game.event", name, name === "perf.done" ? data.data?.id ?? null : null);
            break;
        }
        case "catalog.changed": {
            S.appendEvent("game", "game.catalog", `catálogo alterado no jogo (rev ${data.rev ?? "?"})`);
            break;
        }
        default: {
            S.appendEvent("companion", "outbox.unknown", `tipo desconhecido: ${msg.kind}`);
        }
    }
}

// Processa tudo que está depois do cursor. Devolve quantas mensagens foram
// aplicadas. dry = true aplica nada (só conta).
export function processOutbox({ dry = false } = {}) {
    const outbox = S.readJsonl("game/outbox.jsonl");
    const cur = readCursor();
    let processed = 0;
    let applied = 0;
    for (let i = cur.n; i < outbox.length; i++) {
        processed++;
        const msg = outbox[i];
        if (!msg || typeof msg !== "object" || !msg.kind) continue;
        if (!dry) {
            try {
                applyMessage(msg, dry);
                applied++;
            } catch (err) {
                // um erro num tipo não pode travar a fila
                S.appendText("log/companion.log",
                    `${new Date().toISOString()} erro em ${msg.kind}: ${err?.message ?? err}\n`);
            }
        }
    }
    if (!dry && processed > 0) {
        writeCursor(outbox.length);
    }
    return { processed, applied };
}

export async function serve({ once = false, interval = 2000, log = console.error } = {}) {
    do {
        try {
            const { processed } = processOutbox();
            S.inboxHeartbeat();
            S.updateIndex();
            if (processed > 0) {
                log(`[ww] ${processed} mensagem(ns) processada(s) da caixa de saída`);
            }
        } catch (err) {
            log(`[ww] erro no ciclo: ${err?.message ?? err}`);
        }
        if (!once) {
            await new Promise((r) => setTimeout(r, interval));
        }
    } while (!once);
}
