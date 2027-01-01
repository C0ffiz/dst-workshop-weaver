// workshop.mjs — busca e detalhes no Steam Workshop. Só consulta: quem instala é
// o jogador, dentro do jogo, porque isso muda as inscrições da conta dele.
//
// O motor do jogo recusa endereços de fora da Klei, então a página Workshop do
// jogo também busca por aqui (gamePage).

import * as S from "./store.mjs";
import { tr } from "./lang.mjs";
import { subscribed } from "./steam.mjs";

export const SORTS = ["textsearch", "trend", "totaluniquesubscribers", "lastupdated", "mostrecent"];
export const KINDS = { client: "client_only_mod", all_clients: "all_clients_require_mod", server: "server_only_mod" };
const APP = "322330";

export function searchUrl({ text = "", kind = null, sort = "textsearch", page = 1 }) {
    if (!SORTS.includes(sort)) sort = "textsearch";
    const u = new URL("https://steamcommunity.com/workshop/browse/");
    u.searchParams.set("appid", APP);
    u.searchParams.set("searchtext", text);
    u.searchParams.set("browsesort", sort === "trend" && text ? "textsearch" : sort);
    if (sort === "trend" && !text) u.searchParams.set("days", "7");
    u.searchParams.set("p", String(Math.max(1, page)));
    u.searchParams.set("l", "english");
    if (KINDS[kind]) u.searchParams.append("requiredtags[]", KINDS[kind]);
    return u.href;
}

const kindOf = (tags) => tags.includes("client_only_mod") ? "client" : tags.includes("all_clients_require_mod") ? "all_clients" : tags.includes("server_only_mod") ? "server" : null;

const item = (r) => {
    const tags = (r.tags || []).map((t) => t?.tag ?? t).filter((t) => typeof t === "string");
    const text = String(r.short_description ?? r.file_description ?? r.description ?? "").replace(/\[\/?[a-z0-9*=:/."' _-]+\]/gi, "").replace(/\s+/g, " ").trim();
    return {
        mod: "workshop-" + r.publishedfileid, title: r.title, kind: kindOf(tags),
        version: tags.find((t) => t.startsWith("version:"))?.slice(8) ?? null,
        subscriptions: Number(r.subscriptions ?? r.lifetime_subscriptions ?? 0),
        updated: r.time_updated ? new Date(r.time_updated * 1000).toISOString().slice(0, 10) : null,
        size_kb: Math.round(Number(r.file_size ?? 0) / 1024), description: text,
    };
};

// a página traz a lista como texto JSON dentro de outro JSON → { total, rows } ou null
function readRows(html) {
    const mark = '\\"results\\":[';
    const at = html.indexOf(mark);
    if (at < 0) return null;
    let i = at + mark.length - 1, depth = 0, inStr = false;
    const start = i;
    for (; i < html.length; i++) {
        const c = html[i];
        if (c === "\\") {
            if (html[i + 1] === '"') { inStr = !inStr; i++; continue; }
            if (html.startsWith('\\\\\\"', i)) { i += 3; continue; } // aspas dentro do texto
            i++;
            continue;
        }
        if (inStr) continue;
        if (c === "[" || c === "{") depth++;
        else if ((c === "]" || c === "}") && --depth === 0) break;
    }
    try {
        const list = JSON.parse(JSON.parse('"' + html.slice(start, i + 1) + '"'));
        const total = Number(/\\"total_count\\":(\d+)/.exec(html)?.[1] ?? list.length);
        return { total, rows: list.filter((r) => r?.publishedfileid) };
    } catch {
        return null;
    }
}

export function parse(html) {
    const r = readRows(html);
    return r && { total: r.total, items: r.rows.map(item) };
}

async function fetchPage(q) {
    let r, html;
    try {
        r = await fetch(searchUrl(q), { signal: AbortSignal.timeout(12000), headers: { "user-agent": "Mozilla/5.0" } });
        html = await r.text();
    } catch {
        throw new Error(tr("não consegui falar com a Steam. Veja a internet"));
    }
    if (r.status === 429) throw new Error(tr("a Steam pediu para esperar: muitas buscas seguidas"));
    if (!r.ok) throw new Error(tr("a Steam não respondeu (código {1})", r.status));
    return html;
}

// as fontes do jogo não têm emoji: viram quadrados vazios
const plain = (s) => String(s ?? "").replace(/[\u{10000}-\u{10FFFF}\uFE0F]/gu, "").replace(/\r/g, "").trim();
const STYLE = { client: "client", all_clients: "all_clients", server: "server_only" };

// o que a página Workshop do jogo mostra. A resposta fica em state/, que as IAs leem:
// de um mod que elas não podem ler vai só o que aparece na lista.
export function gamePage(html, page = 1) {
    const r = readRows(html);
    if (!r) throw new Error(tr("a página do Workshop mudou de formato"));
    return {
        total: r.total, page,
        items: r.rows.map((row) => gameRow(row, row.short_description ?? row.file_description)),
    };
}
function gameRow(row, text) {
    const m = item(row), tags = (row.tags || []).map((t) => t?.tag ?? t).filter((t) => typeof t === "string");
    return {
        id: String(row.publishedfileid), title: plain(row.title) || m.mod, style: STYLE[m.kind] ?? null, version: m.version,
        tags: tags.filter((t) => !t.endsWith("_mod") && !t.startsWith("version:")),
        desc: S.isExcluded(m.mod) ? "" : plain(text),
        subs: m.subscriptions, votes: Number(row.total_votes ?? 0), size: Number(row.file_size ?? 0), updated: Number(row.time_updated ?? 0),
    };
}

// os mods em que a conta está inscrita, com os números da página de cada um. Um que o autor tirou do ar continua na lista
export async function mineForGame() {
    const ids = await subscribed(), rows = new Map();
    for (let i = 0; i < ids.length; i += 100) for (const d of await published(ids.slice(i, i + 100))) if (d.result === 1) rows.set(String(d.publishedfileid), d);
    return {
        total: ids.length, page: 1,
        items: ids.map((id) => ({ ...(rows.has(id) ? gameRow(rows.get(id), item(rows.get(id)).description.slice(0, 500)) : { id, title: "Mod " + id, style: null, version: null, tags: [], desc: "", subs: 0, votes: 0, size: 0, updated: 0 }), mine: true })),
    };
}

// junto com a busca, quais deles a conta assina: o jogo também tem em disco os que vieram de servidores. Sem a resposta, null
export async function searchForGame(q) {
    const late = new Promise((ok) => setTimeout(ok, 3000, null).unref());
    const [html, ids] = await Promise.all([fetchPage(q), Promise.race([subscribed().catch(() => null), late])]);
    const r = gamePage(html, Math.max(1, q.page || 1));
    for (const it of r.items) it.mine = ids ? ids.includes(it.id) : null;
    return r;
}

export async function search(q) {
    const res = parse(await fetchPage(q));
    if (!res) throw new Error(tr("a página do Workshop mudou de formato") + "; " + searchUrl(q));
    const installed = new Set(S.installedMods());
    return { total: res.total, items: res.items.filter((m) => !S.isExcluded(m.mod)).map((m) => ({ ...m, installed: installed.has(m.mod), description: m.description.slice(0, 220) })) };
}

async function published(ids) {
    const body = new URLSearchParams({ itemcount: String(ids.length) });
    ids.forEach((id, i) => body.set(`publishedfileids[${i}]`, id));
    let r;
    try { r = await fetch("https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/", { method: "POST", body, signal: AbortSignal.timeout(12000) }); } catch { throw new Error(tr("não consegui falar com a Steam. Veja a internet")); }
    if (!r.ok) throw new Error(tr("a Steam não respondeu (código {1})", r.status));
    return (await r.json())?.response?.publishedfiledetails ?? [];
}

export async function details(ids) {
    ids = ids.map((x) => String(x).replace(/^workshop-/, "")).filter((x) => /^\d+$/.test(x) && !S.isExcluded("workshop-" + x)).slice(0, 50);
    if (ids.length === 0) throw new Error("informe ao menos um id do Workshop");
    return (await published(ids)).filter((d) => d.result === 1).map((d) => ({ ...item(d), url: "https://steamcommunity.com/sharedfiles/filedetails/?id=" + d.publishedfileid }));
}
