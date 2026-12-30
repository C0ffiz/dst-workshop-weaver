#!/usr/bin/env node
// Versões de mods: criar, unir, disputar, decidir, voltar, apagar.

import fs from "node:fs";
import path from "node:path";
import { MODS, STATE, STEAM, lib, write, read, fakeMod, test, ok, eq, fails, done } from "./util.mjs";

const S = await lib("store");
const B = await lib("branches");
if (!(await B.gitAvailable())) { console.log("versões: pulado, sem git"); process.exit(0); }

const LUA = Array.from({ length: 12 }, (_, i) => `linha${i + 1}`).join("\n") + "\n";
const edit = (text, n, to) => text.split("\n").map((l, i) => (i === n - 1 ? to : l)).join("\n");
let n = 0;
async function fresh(files = {}) {
    const mod = "mod_" + ++n, src = path.join(MODS, mod);
    fakeMod(src, { name: "Mod " + n, files: { "modmain.lua": LUA, ...files } });
    const m = await B.branchCreate({ mod, branch: "minha", title: "Mod " + n });
    return { mod, src, folder: m.folder, dir: path.join(MODS, m.folder) };
}

await test("a cópia é fiel, o original fica intacto e o nome muda só na cópia", async () => {
    const bin = Buffer.from([0, 255, 13, 10, 10, 13, 200]);
    const src = path.join(STEAM, "55");
    fakeMod(src, { name: "Olá", files: { "modmain.lua": "a\r\nb\r\n", "anim/x.zip": bin, "scripts/ação.lua": "ç", ".gitattributes": "* text=auto\n", ".gitignore": "*.zip\n" } });
    const before = read(path.join(src, "modinfo.lua"));
    const m = await B.branchCreate({ mod: "workshop-55", branch: "Sem Barulho!" });
    eq(m.folder, "wwb-ws55-sem_barulho");
    const dir = path.join(MODS, m.folder);
    ok(fs.readFileSync(path.join(dir, "anim/x.zip")).equals(bin));
    eq(read(path.join(dir, "scripts/ação.lua")), "ç");
    eq(read(path.join(src, "modinfo.lua")), before);
    ok(!fs.existsSync(path.join(dir, ".git")) && !fs.existsSync(path.join(src, ".git")), "sem .git nas pastas de mod");
    ok(read(path.join(dir, "modinfo.lua")).trim().endsWith('if name then name = name .. " [Sem Barulho!]" end'));
    const st = await B.branchStatus(m.folder);
    eq([st.state, st.mine_changed, st.files], ["clean", 0, []], "a marca do nome não conta como mudança");
    eq(await B.branchDiff(m.folder), "");
    // CRLF e binário sobrevivem a uma união
    write(path.join(src, "modmain.lua"), "a\r\nb novo\r\n");
    ok((await B.branchMerge(m.folder)).merged);
    eq(read(path.join(dir, "modmain.lua")), "a\r\nb novo\r\n");
    ok(fs.readFileSync(path.join(dir, "anim/x.zip")).equals(bin));
});

await test("recusa repetida, versão de versão, mod inexistente e nome que sai da pasta", async () => {
    const f = await fresh();
    await fails(() => B.branchCreate({ mod: f.mod, branch: "minha" }), /já existe/);
    await fails(() => B.branchCreate({ mod: f.folder, branch: "x" }), /a partir do original/);
    await fails(() => B.branchCreate({ mod: "nada", branch: "x" }), /não achei/);
    await fails(() => B.branchCreate({ mod: "../fora", branch: "x" }), /não achei/);
    await fails(() => B.branchDelete(f.mod), /não é uma versão sua/);
    await fails(() => B.branchDelete("wwb-../../x"), /não conheço/);
});

await test("janela Mudanças: o seu lado, o do autor e os pontos, em linhas prontas para a tela", async () => {
    const f = await fresh();
    write(path.join(f.dir, "modmain.lua"), edit(LUA, 2, "\tMINHA"));
    write(path.join(f.dir, "img.tex"), Buffer.from([0, 1, 2, 0]));
    eq((await B.branchCommit(f.folder, "troquei a linha 2", "codex")).saved, true);
    let v = await B.branchView(f.folder);
    eq(v.theirs, []);
    ok(v.mine.includes("#img.tex   +0 -0") && v.mine.includes(" imagem ou outro arquivo que não é texto"), JSON.stringify(v.mine));
    ok(v.mine.includes("#modmain.lua   +1 -1") && v.mine.includes("+    MINHA"));
    ok(!v.mine.some((l) => /modinfo/.test(l)), "a marca do nome não aparece");
    eq(v.log[0].text, "troquei a linha 2");
    fakeMod(f.src, { version: "2.0", files: { "modmain.lua": edit(LUA, 11, "DELE") } });
    await B.checkUpdates();
    v = await B.branchView(f.folder, 3);
    eq(v.theirs.length, 4);
    ok(v.theirs[3].startsWith("!Mais "));
});

await test("os dois lados mudam lugares diferentes: une sozinho, inclusive o modinfo", async () => {
    const f = await fresh({ "velho.lua": "x\n", "meu.lua": "x\n" });
    write(path.join(f.dir, "modmain.lua"), edit(LUA, 2, "MINHA"));
    write(path.join(f.dir, "novo_meu.lua"), "meu\n");
    fakeMod(f.src, { name: "Mod renomeado", version: "2.0", files: { "modmain.lua": edit(LUA, 11, "DELE"), "novo_dele.lua": "dele\n" } });
    fs.rmSync(path.join(f.src, "velho.lua"));
    const r = await B.branchMerge(f.folder);
    ok(r.merged);
    eq(read(path.join(f.dir, "modmain.lua")), edit(edit(LUA, 2, "MINHA"), 11, "DELE"));
    ok(fs.existsSync(path.join(f.dir, "novo_meu.lua")) && fs.existsSync(path.join(f.dir, "novo_dele.lua")) && !fs.existsSync(path.join(f.dir, "velho.lua")));
    const info = read(path.join(f.dir, "modinfo.lua"));
    ok(info.includes('name = "Mod renomeado"') && info.split("[workshop-weaver]").length === 2, "uma marca só");
    const st = await B.branchStatus(f.folder);
    eq([st.state, st.base_version, st.mine_changed], ["clean", "2.0", 2]);
    eq((await B.branchMerge(f.folder)).merged, false, "não há mais nada para unir");
});

await test("disputa: a pasta do mod não muda, vira tarefa, e a decisão conclui", async () => {
    const f = await fresh({ "apagado.lua": "x\n", "som.bin": Buffer.from([0, 1, 2]) });
    write(path.join(f.dir, "modmain.lua"), edit(LUA, 5, "MINHA"));
    fs.rmSync(path.join(f.dir, "apagado.lua"));
    fs.writeFileSync(path.join(f.dir, "som.bin"), Buffer.from([0, 9, 9]));
    fakeMod(f.src, { name: "M", version: "2.0", files: { "modmain.lua": edit(LUA, 5, "DELE"), "apagado.lua": "mudou\n", "limpo.lua": "ok\n" } });
    fs.writeFileSync(path.join(f.src, "som.bin"), Buffer.from([0, 7, 7]));
    const r = await B.branchMerge(f.folder);
    eq([r.merged, [...r.conflicts].sort()], [false, ["apagado.lua", "modmain.lua", "som.bin"]]);
    eq(read(path.join(f.dir, "modmain.lua")), edit(LUA, 5, "MINHA"), "continua jogável");
    ok(!fs.existsSync(path.join(f.dir, "limpo.lua")), "nada entra pela metade");
    const st = await B.branchStatus(f.folder);
    eq([st.state, st.task], ["conflict", r.task]);
    ok(S.readBoard().tasks[r.task].detail.includes("ww_branch_resolve"));
    const m = path.join(STATE, "repos", f.folder, "merge");
    ok(read(path.join(m, "modmain.lua")).includes("<<<<<<< sua versão"));
    ok(fs.existsSync(path.join(m, "som.bin.original-novo")));
    await fails(() => B.branchResolve(f.folder, "codex"), /ainda há marcadores.*modmain/);
    write(path.join(m, "modmain.lua"), edit(LUA, 5, "AS DUAS"));
    fs.rmSync(path.join(m, "apagado.lua"));
    ok((await B.branchResolve(f.folder, "codex")).merged);
    eq(read(path.join(f.dir, "modmain.lua")), edit(LUA, 5, "AS DUAS"));
    ok(!fs.existsSync(path.join(f.dir, "apagado.lua")) && fs.existsSync(path.join(f.dir, "limpo.lua")));
    ok(fs.readFileSync(path.join(f.dir, "som.bin")).equals(Buffer.from([0, 9, 9])));
    eq((await B.branchStatus(f.folder)).state, "clean");
});

await test("mudou a versão durante a disputa: não perde a mudança nova", async () => {
    const f = await fresh();
    write(path.join(f.dir, "modmain.lua"), edit(LUA, 5, "MINHA"));
    write(path.join(f.src, "modmain.lua"), edit(LUA, 5, "DELE"));
    write(path.join(f.src, "outro.lua"), "dele\n");
    await B.branchMerge(f.folder);
    write(path.join(f.dir, "outro.lua"), "meu, escrito depois\n");
    write(path.join(STATE, "repos", f.folder, "merge", "modmain.lua"), edit(LUA, 5, "FIM"));
    await fails(() => B.branchResolve(f.folder, "codex"), /surgiram outras disputas: outro\.lua/);
    eq(read(path.join(f.dir, "outro.lua")), "meu, escrito depois\n");
});

await test("pontos de retorno: guardar, voltar e desfazer a volta", async () => {
    const f = await fresh();
    write(path.join(f.dir, "modmain.lua"), "um\n");
    const p1 = await B.branchCommit(f.folder, "primeira", "codex");
    eq((await B.branchCommit(f.folder, "nada", "codex")).saved, false);
    write(path.join(f.dir, "modmain.lua"), "dois\n");
    write(path.join(f.dir, "extra.lua"), "x\n");
    const r = await B.branchRestore(f.folder, p1.id, "codex");
    eq(read(path.join(f.dir, "modmain.lua")), "um\n");
    ok(!fs.existsSync(path.join(f.dir, "extra.lua")));
    await B.branchRestore(f.folder, r.undo, "codex");
    eq(read(path.join(f.dir, "modmain.lua")), "dois\n");
    ok(fs.existsSync(path.join(f.dir, "extra.lua")), "nem o que não foi guardado se perde");
    ok((await B.branchLog(f.folder)).some((c) => c.text === "primeira"));
    await fails(() => B.branchRestore(f.folder, "HEAD; rm", "x"), /ponto inválido/);
});

await test("Steam gravando aos poucos: só avisa quando para de mudar", async () => {
    const f = await fresh();
    write(path.join(f.src, "modmain.lua"), "metade");
    eq((await B.checkUpdates({ settle: true })).filter((m) => m.folder === f.folder).length, 0);
    write(path.join(f.src, "modmain.lua"), "inteiro\n");
    eq((await B.checkUpdates({ settle: true })).filter((m) => m.folder === f.folder).length, 0);
    eq((await B.checkUpdates({ settle: true })).filter((m) => m.folder === f.folder).length, 1);
    eq((await B.branchStatus(f.folder)).state, "ready");
});

await test("apagar manda para state/trash; pasta sumida aparece como missing", async () => {
    const f = await fresh(), g = await fresh();
    write(path.join(f.dir, "modmain.lua"), "trabalho\n");
    const r = await B.branchDelete(f.folder);
    ok(!fs.existsSync(f.dir) && fs.existsSync(f.src));
    eq(read(path.join(STATE, "trash", path.basename(r.trash), "mod", "modmain.lua")), "trabalho\n");
    ok(await B.branchCreate({ mod: f.mod, branch: "minha" }), "dá para criar de novo");
    fs.rmSync(g.dir, { recursive: true });
    eq((await B.refreshBranchIndex()).find((b) => b.folder === g.folder).state, "missing");
});

done("versões");
