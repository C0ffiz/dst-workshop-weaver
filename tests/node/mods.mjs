#!/usr/bin/env node
// Análise, criação, importação e conferência de mods; imagens; Workshop; log.

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { MODS, STATE, STEAM, TMP, ROOT, lib, write, read, fakeMod, test, ok, eq, fails, done } from "./util.mjs";

const S = await lib("store");
const Scan = await lib("scan");
const F = await lib("scaffold");
const K = await lib("ktex");
const Zip = await lib("zip");
const W = await lib("workshop");
const Log = await lib("gamelog");

// zip mínimo: entradas [nome, texto, comprimido?]
function zip(file, entries) {
    const parts = [], dir = [];
    let at = 0;
    for (const [name, text, pack = true] of entries) {
        const n = Buffer.from(name), raw = Buffer.from(text), data = pack ? zlib.deflateRawSync(raw) : raw;
        const h = Buffer.alloc(30);
        h.writeUInt32LE(0x04034b50, 0); h.writeUInt16LE(pack ? 8 : 0, 8); h.writeUInt32LE(data.length, 18); h.writeUInt32LE(raw.length, 22); h.writeUInt16LE(n.length, 26);
        const c = Buffer.alloc(46);
        c.writeUInt32LE(0x02014b50, 0); c.writeUInt16LE(pack ? 8 : 0, 10); c.writeUInt32LE(data.length, 20); c.writeUInt32LE(raw.length, 24); c.writeUInt16LE(n.length, 28); c.writeUInt32LE(at, 42);
        parts.push(h, n, data); dir.push(c, n);
        at += 30 + n.length + data.length;
    }
    const d = Buffer.concat(dir), e = Buffer.alloc(22);
    e.writeUInt32LE(0x06054b50, 0); e.writeUInt16LE(entries.length, 10); e.writeUInt32LE(d.length, 12); e.writeUInt32LE(at, 16);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, Buffer.concat([...parts, d, e]));
    return file;
}
const INFO = 'name = "Zipado"\nversion = "1"\napi_version = 10\n';

await test("análise: acha o que o mod altera, com linha, e ignora comentário", () => {
    zip(path.join(MODS, "..", "data", "databundles", "scripts.zip"), [["scripts/strings.lua", ""], ["scripts/main.lua", ""]]);
    fakeMod(path.join(MODS, "a"), { name: "Minimap HUD", extra: 'configuration_options = {\n  {\n    name = "KEY", label = "x" } }\n', files: {
        "modmain.lua": '-- AddPrefabPostInit("nao", f)\n--[[ AddPrefabPostInit("nem_este")\n]]\nAddPrefabPostInit("torch", f)\nAddComponentPostInit("combat", f)\nAddModRPCHandler("a", "b", f)\nGLOBAL.TheInput:AddKeyDownHandler(GLOBAL.KEY_F5, f)\nAddRecipe2("coisa", {})\nlocal s = "-- não é comentário" AddClassPostConstruct("widgets/controls", f)\n',
        "scripts/strings.lua": "x = 1", "scripts/prefabs/coisa.lua": "inst:DoPeriodicTask(0, f)" } });
    const s = Scan.scanMod("a");
    eq(s.title, "Minimap HUD");
    eq(s.hooks, { prefabs: { torch: ["modmain.lua:4"] }, components: { combat: ["modmain.lua:5"] }, rpc: { "a:b": ["modmain.lua:6"] }, keys: { KEY_F5: ["modmain.lua:7"] }, recipes: { coisa: ["modmain.lua:8"] }, classes: { "widgets/controls": ["modmain.lua:9"] }, files: { "strings.lua": ["scripts/strings.lua"] } });
    eq(s.prefabs, ["coisa"]);
    eq(s.cost, ["DoPeriodicTask scripts/prefabs/coisa.lua:1"]);
    ok(read(path.join(STATE, "mods", "a", "STRUCTURE.md")).includes("`torch` modmain.lua:4"));
});

await test("análise geral: conflitos e repetidos no formato do jogo; excluído nem é aberto", () => {
    fakeMod(path.join(STEAM, "9"), { name: "Outro minimap", files: { "scripts/strings.lua": "" } });
    fakeMod(path.join(MODS, "nome_por_idioma"), { files: {} });
    write(path.join(MODS, "nome_por_idioma", "modinfo.lua"), 'name = L("a", "b")\nconfiguration_options = {\n{\n name = "Language" } }\n');
    fakeMod(path.join(STEAM, "3852303403"), { name: "proibido" });
    const r = Scan.scanAll();
    eq(r.mods, 3);
    const x = S.readJson("shared/mods-index.json");
    ok(!JSON.stringify(x).includes("3852303403"));
    eq(x.mods["workshop-9"].hooks.files, ["strings.lua"]);
    eq(x.mods.nome_por_idioma.title, "nome_por_idioma");
    eq(x.duplicates.map((d) => d.name), ["minimapa na tela"]);
});

await test("mod novo: passa na própria conferência, nos dois tipos", async () => {
    for (const type of ["client", "server"]) {
        const r = F.createMod({ name: `Relógio "Bom" ${type}`, type });
        eq(r.mod, "relogio_bom_" + type);
        eq(F.checkMod(r.mod), { mod: r.mod, ok: true, problems: [] });
        ok(read(path.join(MODS, r.mod, "modinfo.lua")).startsWith(`name = "Relógio \\"Bom\\" ${type}"`));
    }
    await fails(() => F.createMod({ name: "Relógio Bom client" }), /já existe/);
});

await test("conferência acha o erro que derrubava o Weaver", () => {
    fakeMod(path.join(MODS, "ruim"), { files: {
        "modmain.lua": 'local G = GLOBAL\nlocal ok = pcall(f)\nlocal t = G.TheSim:GetTick()\nmodimport("scripts/extra")\nlocal os = G.os\nos.time()\n',
        "scripts/extra.lua": "GLOBAL.print(1)\nTheInput:AddKeyUpHandler(1, f)\n", "scripts/mod.lua": 'local x = GLOBAL.TheSim\n-- GLOBAL\nlocal s = "GLOBAL"\n', "scripts/bom.lua": "local GLOBAL = _G\nreturn GLOBAL.TheSim\n" } });
    const r = F.checkMod("ruim");
    eq(r.problems.map((p) => p.where), ["modmain.lua:2", "scripts/extra.lua:2", "scripts/mod.lua:1"]);
    ok(!r.ok);
});

await test("conferência aponta gravação que o motor recusa calado", () => {
    fakeMod(path.join(MODS, "grava"), { files: {
        "modmain.lua": 'local io = GLOBAL.io\nlocal f = io.open("unsafedata/ok.json", "w")\nlocal g = io.open("../mods/x/a.json", "rb")\nf:read("*a")\n',
        "scripts/ruim.lua": 'io.open(path(a), "a")\nio.open("dados.json", "w")\nos.remove("x")\nf:seek("end")\n' } });
    eq(F.checkMod("grava").problems.map((p) => p.where), ["scripts/ruim.lua:1", "scripts/ruim.lua:3", "scripts/ruim.lua:2", "scripts/ruim.lua:4"]);
});

await test("conferência acha variável usada dentro da própria criação", () => {
    fakeMod(path.join(MODS, "cedo"), { files: {
        "modmain.lua": "print(1)\n",
        // a queda de 26/12/2026: clicar num resultado da busca
        "scripts/ruim.lua": "local a = 1\nlocal list = K.list(root, {\n    x = a,\n    ctor = function(row)\n        hit(row, function() list:Refresh() end)\n    end,\n})\nlist:Set({})\n",
        "scripts/bom.lua": "local list\nlist = K.list(function() list:Set() end)\nlocal b = f(function(b) return b end)\nlocal c = { c = 1, d = function() return x.c end }\n"
            + "local W = set([[um do dois\n function end if]])\nlocal function usa(x) return W[x] end\nlocal Z = f('[[', function() return 1 end)\n"
            + "local d = nil\nlocal function e() d = 1 end\nlocal g = a and\n    f(function() local g = 2 return g end)\nlocal h = f(function() end) h = function() return h end\nlocal T = Class(function() T.x = 1 end)\n_G.T = T\n" } });
    eq(F.checkMod("cedo").problems.map((p) => p.where), ["scripts/ruim.lua:5"]);
});

await test("textura de outra plataforma ou cortada fecha o jogo: a conferência recusa", () => {
    const good = K.encodeTex({ w: 8, h: 8, px: Buffer.alloc(8 * 8 * 4, 200) });
    eq([good.readUInt32LE(4) & 15, K.texProblem(good)], [0, null]);
    const other = Buffer.from(good);
    other.writeUInt32LE((good.readUInt32LE(4) | 12) >>> 0, 4);
    fakeMod(path.join(MODS, "icone_ruim"), { files: { "modmain.lua": "print(1)\n", "certo.tex": good, "images/outra.tex": other, "cortada.tex": good.subarray(0, 60) } });
    eq(F.checkMod("icone_ruim").problems.map((p) => p.where).sort(), ["cortada.tex", "images/outra.tex"]);
});

await test("conferência aprova o próprio Weaver", () => {
    fs.cpSync(path.join(ROOT, "scripts"), path.join(MODS, "weaver", "scripts"), { recursive: true });
    for (const f of ["modinfo.lua", "modmain.lua", "modicon.tex", "modicon.xml"]) fs.copyFileSync(path.join(ROOT, f), path.join(MODS, "weaver", f));
    eq(F.checkMod("weaver").problems, []);
});

await test("importar zip (com pasta dentro) e pasta; recusa o que não é mod ou foge da pasta", async () => {
    const z = (n, e) => zip(path.join(TMP, "baixados", n), e);
    eq(F.importMod(z("legal-main.zip", [["legal-main/", ""], ["legal-main/modinfo.lua", INFO], ["legal-main/scripts/a.lua", "oi", false], ["leiame.txt", "fora"]])).mod, "legal");
    eq(read(path.join(MODS, "legal", "scripts", "a.lua")), "oi");
    ok(!fs.existsSync(path.join(MODS, "legal", "leiame.txt")));
    await fails(() => F.importMod(path.join(TMP, "baixados", "legal-main.zip")), /já existe/);
    await fails(() => F.importMod(z("nada.zip", [["x.txt", "x"]])), /não há modinfo/);
    await fails(() => F.importMod(z("mau.zip", [["modinfo.lua", INFO], ["../../fora.lua", "x"]])), /caminho inválido/);
    ok(!fs.existsSync(path.join(MODS, "mau")) && !fs.existsSync(path.join(TMP, "fora.lua")), "nada fica para trás");
    await fails(() => F.importMod("relativo/x"), /caminho completo/);
    fakeMod(path.join(TMP, "baixados", "workshop-12"), {});
    eq(F.importMod(`"${path.join(TMP, "baixados", "workshop-12")}"`).mod, "local-12");
    await fails(() => F.importMod(path.join(MODS, "a")), /já está na pasta mods/);
    await fails(() => Zip.listZip(path.join(TMP, "baixados", "workshop-12", "modinfo.lua")), /zip válido/);
});

await test("imagens: PNG vira .tex e volta quase igual; tamanho inválido é recusado", async () => {
    const w = 32, h = 16, px = Buffer.alloc(w * h * 4);
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) px.set([x * 8, y * 16, 128, x < 16 ? 255 : 0], (y * w + x) * 4);
    const png = path.join(TMP, "img", "icone.png");
    write(png, K.writePng({ w, h, px }));
    ok(K.readPng(fs.readFileSync(png)).px.equals(px), "PNG ida e volta sem perda");
    const r = K.pngToTex(png);
    const back = K.decodeTex(fs.readFileSync(r.tex));
    eq([back.w, back.h], [w, h]);
    let worst = 0;
    for (let i = 0; i < px.length; i += 4) {
        eq(back.px[i + 3], px[i + 3], "transparência exata");
        if (px[i + 3]) for (let k = 0; k < 3; k++) worst = Math.max(worst, Math.abs(px[i + k] - back.px[i + k]));
    }
    // DXT5 guarda 4 tons por bloco de 4x4; um degradê nos dois sentidos é o pior caso
    ok(worst <= 32, "erro de cor " + worst);
    ok(read(r.xml).includes('filename="icone.tex"'));
    await fails(() => K.encodeTex({ w: 100, h: 64, px: Buffer.alloc(100 * 64 * 4) }), /potência de 2/);
});

await test("Workshop: lê a página, com aspas e emoji; formato novo não quebra", async () => {
    const r = W.parse(read(path.join(ROOT, "tests", "game", "fixtures", "workshop-page.html")));
    eq([r.total, r.items.length], [61, 3]);
    eq([r.items[1].title, r.items[0].kind, r.items[0].version], ['Panela "Esperta"', "client", "1.4.2"]);
    eq(W.parse("<html>nada</html>"), null);
    // o que o jogo recebe: o mesmo arquivo que tests/game usa do outro lado
    const F = path.join(ROOT, "tests", "game", "fixtures"), html = read(path.join(F, "workshop-page.html"));
    eq({ req: null, ts: 0, ...W.gamePage(html, 1) }, JSON.parse(read(path.join(F, "workshop-answer.json"))));
    await fails(() => W.gamePage("<html>nada</html>"), /mudou de formato/);
    const hidden = W.gamePage(html.replace(/\\"publishedfileid\\":\\"\d+\\"/, '\\"publishedfileid\\":\\"3852303403\\"')).items.find((m) => m.id === "3852303403");
    eq(hidden.desc, "", "de um mod que IAs não podem ler, a descrição não vai para state/");
    const u = new URL(W.searchUrl({ text: "baú & cia", kind: "client", page: 2, sort: "trend" }));
    eq([u.searchParams.get("searchtext"), u.searchParams.get("requiredtags[]"), u.searchParams.get("browsesort")], ["baú & cia", "client_only_mod", "textsearch"]);
});

await test("log do jogo: agrupa, acha o mod e esconde o excluído", () => {
    const bloco = (m) => `[00:01:0${m.length % 10}]: [string "../mods/${m}/modmain.lua"]:12: attempt to index a nil value\nLUA ERROR stack traceback:\n    ../mods/${m}/modmain.lua:12 in (field) fn\n`;
    write(process.env.WW_CLIENT_LOG, "[00:00:01]: Loading\n" + bloco("workshop-5") + "[00:00:02]: ok\n" + bloco("workshop-5") + bloco("workshop-3843218492"));
    const r = Log.analyze();
    eq([r.kinds, r.errors[0].times, r.errors[0].mod, r.hidden], [1, 2, "workshop-5", 1]);
    ok(r.errors[0].trace.length === 2);
});

done("mods");
