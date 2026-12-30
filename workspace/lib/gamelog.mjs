// gamelog.mjs — erros do client_log.txt do jogo, agrupados e com o mod culpado.

import fs from "node:fs";
import path from "node:path";
import * as S from "./store.mjs";

export function logPath() {
    if (process.env.WW_CLIENT_LOG) return process.env.WW_CLIENT_LOG;
    return S.kleiDirs().map((d) => path.join(d, "client_log.txt")).find((p) => fs.existsSync(p)) ?? null;
}

const START = /LUA ERROR|\[string "[^"]*"\]:\d+:|attempt to (?:index|call|perform|compare|concatenate)|variable '[^']+' is not declared|Error loading mod|Disabling .*because|module '[^']+' not found/;
const MOD = /mods[\\/]([^\\/:"\]]+)[\\/]/;
const STAMP = /^\[\d+:\d+:\d+\]:\s?/;

export function analyze({ max = 30, bytes = 8 * 1024 * 1024, file = logPath() } = {}) {
    if (!file) throw new Error("não achei o client_log.txt do jogo");
    const st = fs.statSync(file);
    const fd = fs.openSync(file, "r");
    const buf = Buffer.alloc(Math.min(bytes, st.size));
    fs.readSync(fd, buf, 0, buf.length, st.size - buf.length);
    fs.closeSync(fd);
    const lines = buf.toString("utf8").split(/\r?\n/);
    const groups = new Map();
    let hidden = 0;
    for (let i = 0; i < lines.length; i++) {
        if (!START.test(lines[i])) continue;
        const from = i;
        const block = [lines[i].replace(STAMP, "")];
        // o rastro vem em linhas recuadas ou logo depois de "stack traceback"
        while (i + 1 < lines.length && block.length < 40 && /^(\[\d+:\d+:\d+\]:\s)?(\s+\S|LUA ERROR stack|stack traceback|\s*@|scripts\/|\.\.\/mods)/.test(lines[i + 1])) block.push(lines[++i].replace(STAMP, ""));
        const mods = [...new Set(block.map((l) => MOD.exec(l)?.[1]).filter(Boolean))];
        if (mods.some((m) => S.isExcluded(m))) { hidden++; continue; }
        const key = block[0].replace(/0x[0-9a-f]+|\b\d{6,}\b/gi, "#").trim();
        const g = groups.get(key);
        if (g) g.times++;
        else groups.set(key, { message: block[0].trim().slice(0, 400), mod: mods[0] ?? null, times: 1, line: from + 1, trace: block.slice(1, 14).map((l) => l.trim().slice(0, 200)) });
    }
    const all = [...groups.values()].sort((a, b) => b.times - a.times);
    return { file: path.basename(file), written: new Date(st.mtimeMs).toISOString().slice(0, 19), kinds: all.length, hidden, errors: all.slice(0, max) };
}
