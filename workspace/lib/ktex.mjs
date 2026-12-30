// ktex.mjs — imagens do jogo (.tex) a partir de PNG, e de volta. Sem dependências.
//
// O jogo lê KTEX: 4 bytes "KTEX", 32 bits de campos, um cabeçalho por mipmap e
// os pixels, de baixo para cima. Aqui sai sempre DXT5 com mipmaps, o formato
// que o próprio jogo usa. Os lados precisam ser potência de 2.

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const DXT1 = 0, DXT3 = 1, DXT5 = 2, ARGB = 4;

// 0 é o que a Klei e todos os mods usam. Com 12 ("PC") o jogo fecha na hora, sem
// erro de Lua: Assert failure 'Platform() == PLATFORM_OPENGL'. Basta abrir a tela
// de Mods, que carrega o ícone até dos mods desligados.
const PLATFORM = 0;

// motivo de um .tex derrubar o jogo, ou null
export function texProblem(buf) {
    if (buf.length < 18 || buf.toString("latin1", 0, 4) !== "KTEX") return "não é um .tex do jogo";
    const f = buf.readUInt32LE(4), count = (f >> 13) & 31;
    if ((f & 15) !== PLATFORM) return `está marcado para outra plataforma (${f & 15}; o certo é ${PLATFORM}) e fecha o jogo`;
    let size = 8 + count * 10;
    if (count === 0 || buf.length < size) return "está incompleto";
    for (let i = 0; i < count; i++) size += buf.readUInt32LE(8 + i * 10 + 6);
    return buf.length < size ? "está incompleto" : null;
}

// ---- PNG ---------------------------------------------------------------------

export function readPng(buf) {
    if (buf.length < 33 || buf.readUInt32BE(0) !== 0x89504e47) throw new Error("não é um PNG");
    let p = 8, w = 0, h = 0, depth = 0, type = 0, interlace = 0, plte = null, trns = null;
    const idat = [];
    while (p + 8 <= buf.length) {
        const len = buf.readUInt32BE(p);
        const id = buf.toString("latin1", p + 4, p + 8);
        const d = buf.subarray(p + 8, p + 8 + len);
        if (id === "IHDR") {
            w = d.readUInt32BE(0); h = d.readUInt32BE(4);
            depth = d[8]; type = d[9]; interlace = d[12];
        } else if (id === "PLTE") plte = d;
        else if (id === "tRNS") trns = d;
        else if (id === "IDAT") idat.push(d);
        else if (id === "IEND") break;
        p += 12 + len;
    }
    if (depth !== 8 || interlace !== 0) throw new Error("use PNG de 8 bits por canal, sem entrelaçamento");
    const ch = { 0: 1, 2: 3, 3: 1, 4: 2, 6: 4 }[type];
    if (!ch) throw new Error("tipo de PNG desconhecido: " + type);
    const raw = zlib.inflateSync(Buffer.concat(idat));
    const stride = w * ch;
    const px = Buffer.alloc(stride * h);
    for (let y = 0; y < h; y++) {
        const f = raw[y * (stride + 1)];
        for (let x = 0; x < stride; x++) {
            const v = raw[y * (stride + 1) + 1 + x];
            const a = x >= ch ? px[y * stride + x - ch] : 0;
            const b = y > 0 ? px[(y - 1) * stride + x] : 0;
            const c = x >= ch && y > 0 ? px[(y - 1) * stride + x - ch] : 0;
            let add = 0;
            if (f === 1) add = a;
            else if (f === 2) add = b;
            else if (f === 3) add = (a + b) >> 1;
            else if (f === 4) {
                const q = a + b - c, pa = Math.abs(q - a), pb = Math.abs(q - b), pc = Math.abs(q - c);
                add = pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
            }
            px[y * stride + x] = (v + add) & 255;
        }
    }
    const out = Buffer.alloc(w * h * 4);
    for (let i = 0; i < w * h; i++) {
        let r, g, b, a = 255;
        if (type === 6) [r, g, b, a] = px.subarray(i * 4, i * 4 + 4);
        else if (type === 2) [r, g, b] = px.subarray(i * 3, i * 3 + 3);
        else if (type === 0) r = g = b = px[i];
        else if (type === 4) { r = g = b = px[i * 2]; a = px[i * 2 + 1]; }
        else { const k = px[i]; r = plte[k * 3]; g = plte[k * 3 + 1]; b = plte[k * 3 + 2]; a = trns && k < trns.length ? trns[k] : 255; }
        out[i * 4] = r; out[i * 4 + 1] = g; out[i * 4 + 2] = b; out[i * 4 + 3] = a;
    }
    return { w, h, px: out };
}

const CRC = Array.from({ length: 256 }, (_, n) => {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c >>> 0;
});
function crc32(b) {
    let c = 0xffffffff;
    for (const x of b) c = CRC[(c ^ x) & 255] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
}

export function writePng({ w, h, px }) {
    const chunk = (id, d) => {
        const body = Buffer.concat([Buffer.from(id, "latin1"), d]);
        const out = Buffer.alloc(body.length + 8);
        out.writeUInt32BE(d.length, 0);
        body.copy(out, 4);
        out.writeUInt32BE(crc32(body), body.length + 4);
        return out;
    };
    const head = Buffer.alloc(13);
    head.writeUInt32BE(w, 0); head.writeUInt32BE(h, 4);
    head[8] = 8; head[9] = 6;
    const raw = Buffer.alloc((w * 4 + 1) * h);
    for (let y = 0; y < h; y++) px.copy(raw, y * (w * 4 + 1) + 1, y * w * 4, (y + 1) * w * 4);
    return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
        chunk("IHDR", head), chunk("IDAT", zlib.deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}

// ---- DXT5 ----------------------------------------------------------------------

const to565 = (r, g, b) => ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3);
const from565 = (v) => {
    const r = (v >> 11) & 31, g = (v >> 5) & 63, b = v & 31;
    return [(r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)];
};

function alphaTable(a0, a1) {
    const t = [a0, a1];
    if (a0 > a1) for (let i = 1; i < 7; i++) t.push(Math.round(((7 - i) * a0 + i * a1) / 7));
    else {
        for (let i = 1; i < 5; i++) t.push(Math.round(((5 - i) * a0 + i * a1) / 5));
        t.push(0, 255);
    }
    return t;
}

function encodeBlock(b, out, at) {
    // alfa: extremos do bloco e 8 níveis
    let amin = 255, amax = 0;
    for (let i = 0; i < 16; i++) { const a = b[i * 4 + 3]; if (a < amin) amin = a; if (a > amax) amax = a; }
    out[at] = amax; out[at + 1] = amin;
    const table = alphaTable(amax, amin);
    let bits = 0n;
    if (amax !== amin) {
        for (let i = 0; i < 16; i++) {
            let best = 0, err = 1e9;
            for (let k = 0; k < 8; k++) { const e = Math.abs(table[k] - b[i * 4 + 3]); if (e < err) { err = e; best = k; } }
            bits |= BigInt(best) << BigInt(i * 3);
        }
    }
    for (let i = 0; i < 6; i++) out[at + 2 + i] = Number((bits >> BigInt(i * 8)) & 255n);

    // cor: os dois pixels visíveis mais distantes; cada pixel escolhe o tom mais perto
    const vis = [];
    for (let i = 0; i < 16; i++) if (b[i * 4 + 3] > 8) vis.push(i);
    let p0 = 0, p1 = 0, far = -1;
    for (const i of vis) for (const j of vis) {
        const d = (b[i * 4] - b[j * 4]) ** 2 + (b[i * 4 + 1] - b[j * 4 + 1]) ** 2 + (b[i * 4 + 2] - b[j * 4 + 2]) ** 2;
        if (d > far) { far = d; p0 = i; p1 = j; }
    }
    let c0 = vis.length ? to565(b[p0 * 4], b[p0 * 4 + 1], b[p0 * 4 + 2]) : 0;
    let c1 = vis.length ? to565(b[p1 * 4], b[p1 * 4 + 1], b[p1 * 4 + 2]) : 0;
    if (c0 < c1) [c0, c1] = [c1, c0];
    out.writeUInt16LE(c0, at + 8); out.writeUInt16LE(c1, at + 10);
    let idx = 0;
    if (c0 !== c1) {
        const A = from565(c0), B = from565(c1);
        const pal = [A, B, A.map((v, i) => (2 * v + B[i]) / 3), A.map((v, i) => (v + 2 * B[i]) / 3)];
        for (let i = 0; i < 16; i++) {
            let best = 0, err = 1e12;
            for (let k = 0; k < 4; k++) {
                const e = (pal[k][0] - b[i * 4]) ** 2 + (pal[k][1] - b[i * 4 + 1]) ** 2 + (pal[k][2] - b[i * 4 + 2]) ** 2;
                if (e < err) { err = e; best = k; }
            }
            idx |= best << (i * 2);
        }
    }
    out.writeUInt32LE(idx >>> 0, at + 12);
}

function dxt5(w, h, px) {
    const bw = Math.max(1, w >> 2), bh = Math.max(1, h >> 2);
    const out = Buffer.alloc(bw * bh * 16);
    const block = Buffer.alloc(64);
    for (let by = 0; by < bh; by++) for (let bx = 0; bx < bw; bx++) {
        for (let i = 0; i < 16; i++) {
            const x = Math.min(w - 1, bx * 4 + (i & 3)), y = Math.min(h - 1, by * 4 + (i >> 2));
            px.copy(block, i * 4, (y * w + x) * 4, (y * w + x) * 4 + 4);
        }
        encodeBlock(block, out, (by * bw + bx) * 16);
    }
    return out;
}

function halve({ w, h, px }) {
    const nw = Math.max(1, w >> 1), nh = Math.max(1, h >> 1);
    const out = Buffer.alloc(nw * nh * 4);
    for (let y = 0; y < nh; y++) for (let x = 0; x < nw; x++) {
        const s = [0, 0, 0, 0];
        for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1]]) {
            const i = (Math.min(h - 1, y * 2 + dy) * w + Math.min(w - 1, x * 2 + dx)) * 4;
            const a = px[i + 3];
            s[0] += px[i] * a; s[1] += px[i + 1] * a; s[2] += px[i + 2] * a; s[3] += a;
        }
        const o = (y * nw + x) * 4;
        for (let k = 0; k < 3; k++) out[o + k] = s[3] ? Math.round(s[k] / s[3]) : 0;
        out[o + 3] = Math.round(s[3] / 4);
    }
    return { w: nw, h: nh, px: out };
}

function flip({ w, h, px }) {
    const out = Buffer.alloc(px.length);
    for (let y = 0; y < h; y++) px.copy(out, (h - 1 - y) * w * 4, y * w * 4, (y + 1) * w * 4);
    return { w, h, px: out };
}

// ---- KTEX ----------------------------------------------------------------------

export function encodeTex(img) {
    const pow2 = (n) => n >= 4 && n <= 4096 && (n & (n - 1)) === 0;
    if (!pow2(img.w) || !pow2(img.h)) throw new Error(`o lado precisa ser potência de 2 (64, 128, 256...); veio ${img.w}x${img.h}`);
    const mips = [flip(img)];
    while (mips.at(-1).w > 1 || mips.at(-1).h > 1) mips.push(halve(mips.at(-1)));
    const data = mips.map((m) => dxt5(m.w, m.h, m.px));
    const head = Buffer.alloc(8 + mips.length * 10);
    head.write("KTEX", 0, "latin1");
    // plataforma, compressão, tipo 1 (2D), nº de mipmaps, flags 3, sobra em 1
    head.writeUInt32LE((PLATFORM | (DXT5 << 4) | (1 << 9) | (mips.length << 13) | (3 << 18) | (0xfff << 20)) >>> 0, 4);
    mips.forEach((m, i) => {
        const at = 8 + i * 10;
        head.writeUInt16LE(m.w, at); head.writeUInt16LE(m.h, at + 2);
        head.writeUInt16LE(Math.max(1, m.w >> 2) * 16, at + 4);
        head.writeUInt32LE(data[i].length, at + 6);
    });
    return Buffer.concat([head, ...data]);
}

export function decodeTex(buf) {
    if (buf.toString("latin1", 0, 4) !== "KTEX") throw new Error("não é um .tex do jogo");
    const f = buf.readUInt32LE(4);
    const comp = (f >> 4) & 31, count = (f >> 13) & 31;
    const w = buf.readUInt16LE(8), h = buf.readUInt16LE(10);
    const at = 8 + count * 10;
    const px = Buffer.alloc(w * h * 4);
    if (comp === ARGB) {
        buf.copy(px, 0, at, at + px.length);
        return flip({ w, h, px });
    }
    if (![DXT1, DXT3, DXT5].includes(comp)) throw new Error("compressão não suportada: " + comp);
    const size = comp === DXT1 ? 8 : 16;
    const bw = Math.max(1, w >> 2);
    for (let i = 0; i < bw * Math.max(1, h >> 2); i++) {
        const b = at + i * size, c = b + size - 8;
        const c0 = buf.readUInt16LE(c), c1 = buf.readUInt16LE(c + 2), idx = buf.readUInt32LE(c + 4);
        const A = from565(c0), B = from565(c1);
        const three = comp === DXT1 && c0 <= c1;
        const pal = [A, B,
            A.map((v, k) => three ? (v + B[k]) >> 1 : Math.round((2 * v + B[k]) / 3)),
            three ? [0, 0, 0] : A.map((v, k) => Math.round((v + 2 * B[k]) / 3))];
        const at5 = comp === DXT5 ? alphaTable(buf[b], buf[b + 1]) : null;
        let abits = 0n;
        if (comp === DXT5) for (let k = 0; k < 6; k++) abits |= BigInt(buf[b + 2 + k]) << BigInt(k * 8);
        for (let k = 0; k < 16; k++) {
            const x = (i % bw) * 4 + (k & 3), y = Math.floor(i / bw) * 4 + (k >> 2);
            if (x >= w || y >= h) continue;
            const s = (idx >>> (k * 2)) & 3, o = (y * w + x) * 4;
            px[o] = pal[s][0]; px[o + 1] = pal[s][1]; px[o + 2] = pal[s][2];
            px[o + 3] = comp === DXT5 ? at5[Number((abits >> BigInt(k * 3)) & 7n)]
                : comp === DXT3 ? ((buf[b + (k >> 1)] >> ((k & 1) * 4)) & 15) * 17
                    : three && s === 3 ? 0 : 255;
        }
    }
    return flip({ w, h, px });
}

// PNG → .tex + .xml (uma imagem só, inteira). Devolve os caminhos criados.
export function pngToTex(png, outDir = path.dirname(png)) {
    const img = readPng(fs.readFileSync(png));
    const base = path.basename(png).replace(/\.png$/i, "");
    const tex = path.join(outDir, base + ".tex"), xml = path.join(outDir, base + ".xml");
    // meio pixel para dentro: evita que a borda vaze ao reduzir
    const u = 0.5 / img.w, v = 0.5 / img.h;
    fs.writeFileSync(tex, encodeTex(img));
    fs.writeFileSync(xml, `<Atlas><Texture filename="${base}.tex" /><Elements><Element name="${base}.tex" u1="${u}" u2="${1 - u}" v1="${v}" v2="${1 - v}" /></Elements></Atlas>\n`);
    return { tex, xml, w: img.w, h: img.h };
}

export function texToPng(tex, out) {
    fs.writeFileSync(out, writePng(decodeTex(fs.readFileSync(tex))));
    return out;
}
