// zip.mjs — leitor de .zip sem dependências, para importar mods e listar os
// scripts do jogo. Recusa caminhos que saem da pasta e arquivos exagerados.

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const MAX_TOTAL = 512 * 1024 * 1024;

export function listZip(file) {
    const fd = fs.openSync(file, "r");
    try {
        const size = fs.fstatSync(fd).size;
        const tail = Buffer.alloc(Math.min(size, 65557));
        fs.readSync(fd, tail, 0, tail.length, size - tail.length);
        const end = tail.lastIndexOf(Buffer.from([0x50, 0x4b, 5, 6]));
        if (end < 0) throw new Error("não é um .zip válido");
        const count = tail.readUInt16LE(end + 10), len = tail.readUInt32LE(end + 12), at = tail.readUInt32LE(end + 16);
        if (at === 0xffffffff) throw new Error("zip64 não é suportado");
        const dir = Buffer.alloc(len);
        fs.readSync(fd, dir, 0, len, at);
        const out = [];
        for (let p = 0, i = 0; i < count && p + 46 <= len && dir.readUInt32LE(p) === 0x02014b50; i++) {
            const n = dir.readUInt16LE(p + 28), x = dir.readUInt16LE(p + 30), c = dir.readUInt16LE(p + 32);
            out.push({
                name: dir.toString("utf8", p + 46, p + 46 + n).replaceAll("\\", "/"),
                flags: dir.readUInt16LE(p + 8), method: dir.readUInt16LE(p + 10),
                packed: dir.readUInt32LE(p + 20), size: dir.readUInt32LE(p + 24), at: dir.readUInt32LE(p + 42),
            });
            p += 46 + n + x + c;
        }
        return out;
    } finally {
        fs.closeSync(fd);
    }
}

export function readEntry(file, e) {
    if (e.flags & 1) throw new Error("o zip tem senha");
    const fd = fs.openSync(file, "r");
    try {
        const head = Buffer.alloc(30);
        fs.readSync(fd, head, 0, 30, e.at);
        const raw = Buffer.alloc(e.packed);
        fs.readSync(fd, raw, 0, e.packed, e.at + 30 + head.readUInt16LE(26) + head.readUInt16LE(28));
        if (e.method === 0) return raw;
        if (e.method === 8) return zlib.inflateRawSync(raw, { maxOutputLength: Math.max(1, e.size) });
        throw new Error("compressão de zip não suportada: " + e.method);
    } finally {
        fs.closeSync(fd);
    }
}

// extrai o que está sob `prefix` para `dst`
export function extractZip(file, dst, prefix = "") {
    const list = listZip(file).filter((e) => !e.name.endsWith("/") && e.name.startsWith(prefix));
    if (list.reduce((n, e) => n + e.size, 0) > MAX_TOTAL) throw new Error("zip grande demais (limite de 512 MB)");
    const root = path.resolve(dst);
    for (const e of list) {
        const rel = e.name.slice(prefix.length);
        const to = path.resolve(root, rel);
        if (!to.startsWith(root + path.sep) || /[:*?"<>|\x00-\x1f]/.test(rel)) throw new Error(`caminho inválido no zip: ${e.name}`);
        fs.mkdirSync(path.dirname(to), { recursive: true });
        fs.writeFileSync(to, readEntry(file, e));
    }
    return list.length;
}
