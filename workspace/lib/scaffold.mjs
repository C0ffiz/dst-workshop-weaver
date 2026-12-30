// scaffold.mjs — criar um mod novo que já abre, importar um de fora do Workshop
// e conferir os erros que mais derrubam o jogo.

import fs from "node:fs";
import path from "node:path";
import * as S from "./store.mjs";
import { copyTree } from "./branches.mjs";
import { extractZip, listZip } from "./zip.mjs";
import { stripComments } from "./scan.mjs";
import { tr } from "./lang.mjs";
import { texProblem } from "./ktex.mjs";

const lua = (s) => '"' + String(s ?? "").replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\r?\n/g, "\\n") + '"';

const slugOf = (s) => String(s).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");

const TEMPLATES = {
    // painel simples que abre com uma tecla; roda só no PC do jogador
    client: (slug) => ({
        "modmain.lua": `-- Entrada do mod. Este arquivo roda num ambiente próprio: o que é do jogo
-- (TheInput, ThePlayer, pcall, os...) vem por GLOBAL.

local G = GLOBAL
local KEY = GetModConfigData("KEY")

-- O painel mora no HUD do jogador e some junto com ele.
AddClassPostConstruct("widgets/controls", function(self)
    local Panel = require("widgets/${slug}_panel")
    self.${slug}_panel = self:AddChild(Panel(self.owner))
    self.${slug}_panel:Hide()
end)

if KEY ~= nil and KEY ~= "" then
    G.TheInput:AddKeyUpHandler(G.rawget(G, KEY), function()
        local player = G.ThePlayer
        local hud = player ~= nil and player.HUD or nil
        -- não reage enquanto o jogador digita ou está em outra tela
        if hud == nil or hud:HasInputFocus() or hud.controls == nil then
            return
        end
        local panel = hud.controls.${slug}_panel
        if panel.shown then panel:Hide() else panel:Show() end
    end)
end
`,
        [`scripts/widgets/${slug}_panel.lua`]: `-- Módulo carregado com require: aqui GLOBAL NÃO existe, use os nomes direto.

local Widget = require("widgets/widget")
local Text = require("widgets/text")
local Image = require("widgets/image")

local Panel = Class(Widget, function(self, owner)
    Widget._ctor(self, "${slug}_panel")
    self.owner = owner
    self:SetVAnchor(ANCHOR_TOP)
    self:SetHAnchor(ANCHOR_MIDDLE)
    self:SetScaleMode(SCALEMODE_PROPORTIONAL)

    self.bg = self:AddChild(Image("images/global.xml", "square.tex"))
    self.bg:SetSize(260, 60)
    self.bg:SetTint(0, 0, 0, .6)
    self.bg:SetPosition(0, -80)

    self.text = self:AddChild(Text(BODYTEXTFONT, 28, "Funciona!"))
    self.text:SetPosition(0, -80)
end)

return Panel
`,
    }),
    // muda um item no servidor; quem hospeda liga
    server: () => ({
        "modmain.lua": `-- Entrada do mod. Este arquivo roda num ambiente próprio: o que é do jogo
-- (TheWorld, SpawnPrefab, pcall...) vem por GLOBAL.

local MULT = GetModConfigData("MULT")

-- Exemplo: a tocha dura mais. Só o servidor manda nos componentes.
AddPrefabPostInit("torch", function(inst)
    if not GLOBAL.TheWorld.ismastersim then
        return
    end
    if inst.components.fueled ~= nil then
        inst.components.fueled:InitializeFuelLevel(inst.components.fueled.maxfuel * MULT)
    end
end)
`,
    }),
};

const OPTIONS = {
    client: `configuration_options = {
    {
        name = "KEY", label = "Tecla", hover = "Abre e fecha o painel",
        options = {
            { description = "F6", data = "KEY_F6" }, { description = "F7", data = "KEY_F7" },
            { description = "F8", data = "KEY_F8" }, { description = "Nenhuma", data = "" },
        },
        default = "KEY_F7",
    },
}
`,
    server: `configuration_options = {
    {
        name = "MULT", label = "Duração da tocha", hover = "Quantas vezes mais ela dura",
        options = {
            { description = "Normal", data = 1 }, { description = "2x", data = 2 }, { description = "4x", data = 4 },
        },
        default = 2,
    },
}
`,
};

export function createMod({ name, type = "client", author = "", description = "" }) {
    if (!TEMPLATES[type]) throw new Error("tipo de mod: client ou server");
    if (!String(name ?? "").trim()) throw new Error(tr("escreva um nome"));
    const slug = slugOf(name) || "mod_" + S.nameHash(name); // nome em outro alfabeto
    const dst = path.join(S.MODS_DIR, slug);
    if (fs.existsSync(dst)) throw new Error(tr("já existe uma pasta {1}", `mods/${slug}`));
    const files = {
        "modinfo.lua": `name = ${lua(name)}
description = ${lua(description || name)}
author = ${lua(author || "eu")}
version = "0.1.0"

api_version = 10
dst_compatible = true
client_only_mod = ${type === "client"}
all_clients_require_mod = ${type === "server"}

-- icon_atlas = "modicon.xml"  -- gere com: node workspace/ww.mjs tex <imagem.png>
-- icon = "modicon.tex"

${OPTIONS[type]}`,
        ...TEMPLATES[type](slug),
    };
    for (const [rel, text] of Object.entries(files)) {
        const p = path.join(dst, rel);
        fs.mkdirSync(path.dirname(p), { recursive: true });
        fs.writeFileSync(p, text, "utf8");
    }
    S.appendEvent("companion", "mod.create", `mod ${slug} criado (${type})`, `mods/${slug}`);
    return { mod: slug, dir: `mods/${slug}`, files: Object.keys(files) };
}

// ---------------------------------------------------------------- importar

// pasta ou .zip com um modinfo.lua (na raiz ou uma pasta para dentro)
export function importMod(src) {
    src = String(src ?? "").trim().replace(/^"(.*)"$/, "$1");
    if (!src || !path.isAbsolute(src)) throw new Error(tr("informe o caminho completo da pasta ou do .zip"));
    if (!fs.existsSync(src)) throw new Error(tr("não encontrei {1}", src));
    const zip = fs.statSync(src).isFile();
    let from = src, prefix = "", base;
    if (zip) {
        if (!/\.zip$/i.test(src)) throw new Error(tr("só importo pasta ou .zip"));
        const found = listZip(src).map((e) => e.name).filter((n) => /(^|\/)modinfo\.lua$/.test(n)).sort((a, b) => a.split("/").length - b.split("/").length)[0];
        if (!found) throw new Error(tr("não há {1} aqui: não parece um mod do DST", "modinfo.lua"));
        prefix = found.slice(0, -"modinfo.lua".length);
        base = prefix ? prefix.split("/").at(-2) : path.basename(src).replace(/\.zip$/i, "");
    } else {
        if (!fs.existsSync(path.join(src, "modinfo.lua"))) {
            const inner = fs.readdirSync(src, { withFileTypes: true }).filter((d) => d.isDirectory() && fs.existsSync(path.join(src, d.name, "modinfo.lua")));
            if (inner.length !== 1) throw new Error(tr("não há {1} aqui: não parece um mod do DST", "modinfo.lua"));
            from = path.join(src, inner[0].name);
        }
        base = path.basename(from);
        if (path.resolve(from, "..") === S.MODS_DIR) throw new Error(tr("este mod já está na pasta mods do jogo"));
    }
    // sufixos de download (mod-main, mod-1.2) não atrapalham; nome de Workshop confundiria o jogo
    let name = base.replace(/-(main|master)$/i, "").replace(/[^0-9A-Za-z._-]+/g, "_").replace(/^[._]+|[._]+$/g, "") || "mod_" + S.nameHash(base);
    if (/^workshop-/i.test(name)) name = "local-" + name.replace(/^workshop-/i, "");
    S.assertAllowed(base);
    S.assertAllowed(name);
    const dst = path.join(S.MODS_DIR, name);
    if (fs.existsSync(dst)) throw new Error(tr("já existe uma pasta {1}", `mods/${name}`));
    try {
        if (zip) extractZip(src, dst, prefix);
        else copyTree(from, dst);
    } catch (err) {
        fs.rmSync(dst, { recursive: true, force: true });
        throw err;
    }
    S.appendEvent("companion", "mod.import", `${name} importado`, `mods/${name}`);
    return { mod: name, dir: `mods/${name}` };
}

// ---------------------------------------------------------------- conferir

// nomes que existem no jogo mas NÃO no ambiente do modmain (scripts/mods.lua)
const OUTSIDE = ["pcall", "xpcall", "rawget", "rawset", "rawequal", "os", "io", "tonumber", "unpack", "setmetatable", "getmetatable",
    "select", "next", "error", "assert", "loadstring", "setfenv", "getfenv", "debug", "TheSim", "TheNet", "TheInput", "TheFrontEnd",
    "ThePlayer", "TheWorld", "TheCamera", "AllPlayers", "Ents", "STRINGS", "ACTIONS", "Vector3", "SpawnPrefab", "GetTime", "FindEntity",
    "FRAMES", "EQUIPSLOTS", "UICOLOURS", "Profile", "KnownModIndex", "ModManager"];

// `local lista = Lista(function() lista:Set() end)`: dentro da função, `lista` ainda não é a
// variável local, é um global que não existe. Só quebra quando alguém clica, e fecha o jogo.
// src sem comentários nem textos. Devolve [{ name, at }]; na dúvida, não acusa.
function usedTooSoon(src) {
    const out = [];
    for (const m of src.matchAll(/\blocal\s+([A-Za-z_]\w*)\s*=(?!=)/g)) {
        const name = m[1], from = m.index + m[0].length;
        // o mesmo nome antes no arquivo: a função pode estar usando aquele
        if (new RegExp(`(?<![.:\\w])${name}\\b`).test(src.slice(0, m.index))) continue;
        let depth = 0, blocks = 0, last = "=";
        const re = /[A-Za-z_]\w*|\d[\w.]*|\n|\.\.\.?|[^\s\w]/g;
        re.lastIndex = from;
        for (let t; (t = re.exec(src));) {
            const w = t[0], free = depth === 0 && blocks === 0;
            if (w === "\n") {
                // a expressão continua na linha de baixo só se um dos lados pedir
                if (free && !/^(?:=|and|or|not|\.\.|[-+*\/%^<>~,])$/.test(last) && !/^\s*(?:and\b|or\b|[.:([{\-+*\/%^<>=~,])/.test(src.slice(t.index))) break;
                continue;
            }
            if (free && /^(?:local|if|for|while|repeat|do|return|end|else|elseif|until|break|;)$/.test(w)) break;
            // valor seguido de nome: outra instrução na mesma linha
            if (free && /^(?:[A-Za-z_]\w*|\d.*|[)\]}"])$/.test(last) && !/^(?:and|or|not)$/.test(last) && /^[A-Za-z_]/.test(w) && !/^(?:and|or)$/.test(w)) break;
            if (/^[([{]$/.test(w)) depth++;
            else if (/^[)\]}]$/.test(w)) { if (--depth < 0) break; }
            else if (/^(?:function|do|if|repeat)$/.test(w)) blocks++;
            else if (w === "end" || w === "until") blocks--;
            else if (w === name && blocks > 0 && last !== "." && last !== ":") {
                const inside = src.slice(from, t.index);
                // parâmetro, local ou laço com o mesmo nome lá dentro; ou chave de tabela
                if (new RegExp(`\\b(?:function[^()]*\\([^()]*|local\\s[^=\\n]*|for\\s[^\\n]*)\\b${name}\\b`).test(inside + name)) break;
                if (/^\s*=[^=]/.test(src.slice(t.index + w.length)) && /[{,;]/.test(last)) continue;
                out.push({ name, at: t.index });
                break;
            }
            last = w;
        }
    }
    return out;
}

export function checkMod(mod) {
    S.assertAllowed(mod);
    const dir = S.modDir(mod);
    if (!dir) throw new Error(`não achei os arquivos de ${mod}`);
    const problems = [];
    const say = (level, where, text) => problems.push({ level, where, text });
    const read = (rel) => stripComments(fs.readFileSync(path.join(dir, rel), "utf8"));

    const info = read("modinfo.lua");
    for (const k of ["name", "version", "author", "description"]) if (!new RegExp(`^\\s*${k}\\s*=`, "m").test(info)) say("bad", "modinfo.lua", `falta ${k}`);
    if (!/^\s*api_version(_dst)?\s*=\s*10\b/m.test(info)) say("bad", "modinfo.lua", "api_version precisa ser 10");
    if (!/^\s*dst_compatible\s*=\s*true/m.test(info)) say("warn", "modinfo.lua", "dst_compatible não está como true");
    if (/^\s*client_only_mod\s*=\s*true/m.test(info) && /^\s*all_clients_require_mod\s*=\s*true/m.test(info)) say("bad", "modinfo.lua", "client_only_mod e all_clients_require_mod ao mesmo tempo");
    const icon = /^\s*icon\s*=\s*["']([^"']+)["']/m.exec(info)?.[1], atlas = /^\s*icon_atlas\s*=\s*["']([^"']+)["']/m.exec(info)?.[1];
    for (const f of [icon, atlas]) if (f && !fs.existsSync(path.join(dir, f))) say("warn", "modinfo.lua", `o ícone ${f} não existe`);
    if (/\b(GetModConfigData|require|GLOBAL)\b/.test(info)) say("bad", "modinfo.lua", "o modinfo roda isolado: não pode usar GLOBAL, require nem GetModConfigData");

    // quem roda no ambiente do mod: modmain e o que ele traz com modimport
    const inEnv = new Set();
    const visit = (rel) => {
        if (inEnv.has(rel) || !fs.existsSync(path.join(dir, rel))) return;
        inEnv.add(rel);
        for (const m of read(rel).matchAll(/\bmodimport\s*\(?\s*["']([^"'\n]+)["']/g)) visit(m[1].replace(/(\.lua)?$/, ".lua"));
    };
    ["modmain.lua", "modworldgenmain.lua"].forEach(visit);
    if (!inEnv.has("modmain.lua") && !inEnv.has("modworldgenmain.lua")) say("warn", "", "não há modmain.lua: o mod não faz nada");

    // o que o motor recusa calado, ou o que fecha o jogo (ai/MOD-DEVELOPMENT.md, Guardar dados)
    const files = (rel, src) => {
        const at = (re, level, text) => { const m = re.exec(src); if (m) say(level, `${rel}:${src.slice(0, m.index).split("\n").length}`, text); };
        at(/\bio\.open\s*\([^()\n]*(?:\([^()\n]*\)[^()\n]*)*,\s*["'](?:a|[rwa]b?\+|[wa]b)/, "warn", 'o motor só grava com o modo "w"; este é recusado sem aviso');
        at(/\bos\.(?:rename|remove|execute|getenv|exit|tmpname)\s*\(|\bio\.popen\s*\(/, "warn", "esta função não existe para mods");
        at(/\bio\.open\s*\(\s*["'](?!unsafedata\/)[^"'\n]*["'][^\n]*,\s*["']w["']/, "warn", 'o motor só grava em "unsafedata/nome.json"');
        at(/\w:seek\s*\(/, "warn", "seek num arquivo fecha o jogo");
    };

    // o texto longo [[ ]] pode ter qualquer palavra, até "do" e "end"; as linhas ficam no lugar
    const noStrings = (src) => src.replace(/"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\[(=*)\[[\s\S]*?\]\1\]/g, (s) => s[0] === "["
        ? '""' + s.slice(2).replace(/[^\n]/g, " ") : '"' + " ".repeat(Math.max(0, s.length - 2)) + '"');
    const lineAt = (src, i) => src.slice(0, i).split("\n").length;

    // o mod pode ter um global com o mesmo nome, posto por outro arquivo dele
    let all = null;
    const isGlobal = (name) => {
        all ??= fs.readdirSync(dir, { recursive: true }).filter((f) => f.endsWith(".lua")).map((f) => read(f)).join("\n");
        return new RegExp(`\\b(?:GLOBAL|_G)\\s*(?:\\.\\s*${name}\\b|\\[\\s*["']${name}["'])|\\brawset\\s*\\([^\\n]*["']${name}["']|\\bglobal\\s*\\(\\s*["']${name}["']`).test(all);
    };
    const early = (rel, src) => {
        for (const x of usedTooSoon(src)) if (!isGlobal(x.name)) say("bad", `${rel}:${lineAt(src, x.at)}`, `${x.name} é usado dentro da própria criação, antes de existir: fecha o jogo ao clicar. Separe: local ${x.name}; ${x.name} = …`);
    };

    for (const rel of inEnv) {
        files(rel, read(rel));
        const src = noStrings(read(rel));
        early(rel, src);
        if (/setmetatable\s*\(\s*env\b|setfenv\s*\(\s*1/.test(src)) continue; // o mod abre o _G inteiro para si
        for (const name of OUTSIDE) {
            if (new RegExp(`\\blocal\\b[^=\\n]*\\b${name}\\b|(^|[^.:\\w])${name}\\s*=[^=]|\\bfunction\\s*\\w*\\s*\\([^)]*\\b${name}\\b`, "m").test(src)) continue;
            const m = new RegExp(`(^|[^.:\\w])${name}\\s*[.:([]`, "m").exec(src);
            if (m) say("bad", `${rel}:${lineAt(src, m.index + m[1].length)}`, `${name} não existe neste ambiente; use GLOBAL.${name}`);
        }
    }
    (function walk(rel) {
        for (const d of fs.readdirSync(path.join(dir, rel), { withFileTypes: true })) {
            const r = rel ? rel + "/" + d.name : d.name;
            if (d.isDirectory()) { if (d.name !== ".git") walk(r); continue; }
            const tex = r.endsWith(".tex") && texProblem(fs.readFileSync(path.join(dir, r)));
            if (tex) say("bad", r, tex);
            if (!r.startsWith("scripts/") || !r.endsWith(".lua") || inEnv.has(r)) continue;
            files(r, read(r));
            const src = noStrings(read(r));
            early(r, src);
            const m = /(^|[^.:\w])GLOBAL\b/.exec(src);
            if (m && !/\blocal\s+GLOBAL\b|(^|[^.\w])GLOBAL\s*=[^=]/m.test(src)) {
                say("bad", `${r}:${lineAt(src, m.index + m[1].length)}`, "GLOBAL não existe em arquivo carregado com require: o jogo cai ao abrir. Use o nome direto");
            }
        }
    })("");
    return { mod, ok: !problems.some((p) => p.level === "bad"), problems };
}
