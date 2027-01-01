#!/usr/bin/env python3
"""Roda o Workshop Weaver contra os scripts REAIS do Don't Starve Together.

O Lua do jogo é lido direto do scripts.zip da sua instalação (nada é extraído
nem copiado para o repositório); só o motor em C++ é simulado (engine.lua).

    python tests/game/run.py                     # todos os testes
    python tests/game/run.py menu                # só os que começam com "menu"
    python tests/game/run.py --render <pasta>    # grava prints das telas (.png)
    python tests/game/run.py --mod meu_mod       # os testes de outro mod: mods/meu_mod/tests/spec_*.lua

Pastas: o jogo é achado subindo a partir de mods/<weaver>; fora dela, defina
WW_DST_DIR. Precisa de `lupa` (veja tests/lua/run.py) em WW_LUPA_DIR; para
--render, também de Pillow em WW_PIL_DIR.
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MOD = "dst-workshop-weaver"
STEAM = "workshop-9990001"  # o Weaver como a Steam o entrega, para spec_oficina*


def find_game() -> Path:
    env = os.environ.get("WW_DST_DIR")
    cands = [Path(env)] if env else []
    cands += [ROOT.parent.parent]
    cands += [Path(r"C:\Program Files (x86)\Steam\steamapps\common\Don't Starve Together")]
    for c in cands:
        if (c / "data" / "databundles" / "scripts.zip").is_file():
            return c
    raise SystemExit("não achei data/databundles/scripts.zip; defina WW_DST_DIR=<pasta do jogo>")


class Host:
    """O que o motor falso pede ao Python: arquivos, medidas de texto e imagens."""

    def __init__(self, game: Path, state: Path, mods: dict[str, Path]):
        self.game = game
        self.state = state
        self.mods = mods
        self.zip = zipfile.ZipFile(game / "data" / "databundles" / "scripts.zip")
        self.names = set(self.zip.namelist())
        self.bundled = set()
        for bundle in ("images", "fonts", "bigportraits", "anim_dynamic", "shaders", "klump"):
            z = game / "data" / "databundles" / (bundle + ".zip")
            if z.is_file():
                with zipfile.ZipFile(z) as zf:
                    self.bundled.update(zf.namelist())
        self.assets = None  # preenchido por render.Assets quando houver Pillow
        self.lang = 9  # LANGUAGE.PORTUGUESE_BR

    def path_of(self, filename: str) -> Path | None:
        name = filename.replace("\\", "/")
        if name.startswith("../mods/"):
            parts = name[len("../mods/"):].split("/", 1)
            base = self.mods.get(parts[0])
            if base is None or len(parts) < 2:
                return None
            if parts[0] == MOD and parts[1].startswith("state/"):
                return self.state / parts[1][len("state/"):]
            return base / parts[1]
        return None

    def read(self, filename):
        name = str(filename).replace("\\", "/")
        if name.startswith("unsafedata/"):
            p = self.state / name  # o motor leva para client_save/unsafedata
            return p.read_bytes() if p.is_file() else None
        p = self.path_of(name)
        if p is not None:
            return p.read_bytes() if p.is_file() else None
        if name in self.names:
            # ler um .po inteiro em Lua leva segundos; sem --render, os textos do jogo
            # ficam em inglês e só o código do idioma muda
            if name.endswith(".po") and self.assets is None:
                return b""
            return self.zip.read(name)
        return None

    def exists(self, filename):
        name = str(filename).replace("\\", "/")
        p = self.path_of(name)
        if p is not None:
            return p.is_file()
        if name in self.names or name in self.bundled:
            return True
        return (self.game / "data" / name).is_file()

    def companion(self, args):
        """roda o companheiro de verdade (Node) sobre as pastas deste teste"""
        env = {**os.environ, "WW_STATE_DIR": str(self.state), "WW_MODS_DIR": str(self.state.parent / "mods"),
               "WW_STEAM_MODS_DIR": str(self.state.parent / "steam")}
        r = subprocess.run(["node", str(ROOT / "workspace" / "ww.mjs"), *args], env=env, capture_output=True, encoding="utf-8")
        for p in (self.state.parent / "mods").iterdir():
            self.mods.setdefault(p.name, p)
        for name in [n for n, p in self.mods.items() if not p.exists()]:
            del self.mods[name]
        return r.stdout + r.stderr

    def edit(self, mod, rel, data):
        (self.mods[mod] / rel).write_bytes(data)

    def list_mods(self):
        return "\n".join(self.mods)

    def tex_problem(self, atlas):
        """o que o motor faria com a textura de um mod: None, ou o motivo de fechar o jogo"""
        if not atlas.replace("\\", "/").startswith("../mods/") or not atlas.endswith(".xml"):
            return None
        xml = self.read(atlas)
        name = re.search(rb'<Texture\s+filename="([^"]+)"', xml or b"")
        if name is None:
            return None  # sem o arquivo, o motor só mostra a imagem vazia
        tex = self.read(atlas.replace("\\", "/").rsplit("/", 1)[0] + "/" + name.group(1).decode())
        if tex is None:
            return None
        if tex[:4] != b"KTEX" or len(tex) < 18:
            return "não é KTEX: " + atlas
        if tex[4] & 15 != 0:
            return "Assert failure 'Platform() == PLATFORM_OPENGL': " + atlas
        return None

    def image_size(self, atlas, tex):
        if self.assets is None:
            return (64, 64)
        return self.assets.image_size(self, str(atlas), str(tex))

    def text_width(self, font, size, text):
        if self.assets is None:
            s = text if isinstance(text, str) else bytes(text).decode("utf-8", "replace")
            # ideogramas ocupam a letra inteira; cirílico é mais largo que o latim
            return sum(1.0 if ord(c) > 0x2E80 else 0.52 if 0x400 <= ord(c) < 0x530 else 0.42 for c in s) * float(size)
        return self.assets.text_width(str(font), float(size), text)


def make_vm(host: Host):
    lupa_dir = os.environ.get("WW_LUPA_DIR", "")
    if lupa_dir:
        sys.path.insert(0, lupa_dir)
    try:
        from lupa import lua51
    except ImportError as exc:
        raise SystemExit("lupa não encontrado; veja tests/lua/run.py. " + str(exc)) from exc
    # encoding=None: o Lua do jogo trabalha com bytes, como no jogo
    vm = lua51.LuaRuntime(unpack_returned_tuples=True, encoding=None)
    g = vm.globals()

    def b(x):
        return x.encode("utf-8") if isinstance(x, str) else x

    def s(x):
        return x.decode("utf-8", "replace") if isinstance(x, (bytes, bytearray)) else x

    tbl = vm.eval(b"{}")
    tbl[b"read"] = lambda f: b(host.read(s(f)))
    tbl[b"exists"] = lambda f: host.exists(s(f))
    tbl[b"fixture"] = lambda n: (HERE / "fixtures" / s(n)).read_bytes()
    tbl[b"list_mods"] = lambda: b(host.list_mods())
    tbl[b"tex_problem"] = lambda a: b(host.tex_problem(s(a)))
    tbl[b"image_size"] = lambda a, t: host.image_size(s(a), s(t))
    tbl[b"text_width"] = lambda f, z, t: host.text_width(s(f), z, s(t))
    tbl[b"ww"] = lambda *a: b(host.companion([s(x) for x in a]))
    tbl[b"edit"] = lambda mod, rel, text: host.edit(s(mod), s(rel), bytes(text))

    # "arquivo:linha nome" de cada global que os arquivos de scripts/ de um mod usam
    def names(mod):
        from names import globals_of
        dump = vm.eval(b"function(text, name) return string.dump(assert(loadstring(text, name))) end")
        base, out = host.mods[s(mod)], []
        for p in sorted((base / "scripts").rglob("*.lua")):
            rel = p.relative_to(base).as_posix()
            out += [f"{rel}:{line} {name}" for name, line, _ in globals_of(dump(p.read_bytes(), b(rel)))]
        return b("\n".join(out))

    tbl[b"names"] = names
    tbl[b"print"] = lambda x: print(s(x), flush=True)
    tbl[b"state_dir"] = b(host.state.as_posix() + "/")
    tbl[b"lang"] = host.lang
    tbl[b"shots"] = host.assets is not None
    g[b"HOST"] = tbl
    return vm, g, s


# LANGUAGE.* de scripts/constants.lua, os idiomas que o jogo oferece
LANGS = {"en": 0, "fr": 2, "es": 4, "mex": 5, "de": 6, "it": 7, "pt": 9, "pl": 15, "ru": 16, "ko": 19, "zh": 22, "zht": 21}


def new_world(game: Path, tmp: Path, extra_mods: dict[str, Path] | None = None, assets=None, lang=9):
    state = tmp / "state"
    for d in ("agents", "game", "log", "mods", "perf/sessions", "reports", "repos", "requests", "shared", "workshop", "dev", "unsafedata"):
        (state / d).mkdir(parents=True, exist_ok=True)
    mods = {MOD: ROOT}
    mods.update(extra_mods or {})
    host = Host(game, state, mods)
    host.assets = assets
    host.lang = lang
    vm, g, s = make_vm(host)
    vm.execute((HERE / "engine.lua").read_bytes())
    vm.execute((HERE / "bootstrap.lua").read_bytes())
    return host, vm, g, s


def package(to: Path) -> Path:
    """Só o que oficina/publicar.py envia."""
    text = (ROOT / "oficina" / "publicar.py").read_text("utf-8")
    to.mkdir(parents=True)
    for name in re.findall(r'"([^"]+)"', re.search(r"^CONTENT = \[(.*?)\]", text, re.M)[1]):
        p = ROOT / name
        (to / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(p, to / name) if p.is_dir() else shutil.copy(p, to / name)
    return to


def main() -> int:
    ap = argparse.ArgumentParser(description="Testes do Weaver com os scripts reais do DST")
    ap.add_argument("only", nargs="?", default="", help="prefixo do teste")
    ap.add_argument("--lang", default="", help="só este idioma (pt, en, de…)")
    ap.add_argument("--render", metavar="PASTA", help="grava um .png de cada tela")
    ap.add_argument("--mod", default="", help="testa outro mod local: roda <mod>/tests/spec_*.lua com ele instalado")
    ap.add_argument("--verbose", action="store_true", help="mostra os prints do jogo")
    args = ap.parse_args()

    game = find_game()
    sys.path.insert(0, str(HERE))
    assets = None
    if args.render:
        import render
        assets = render.Assets(game)
        Path(args.render).mkdir(parents=True, exist_ok=True)

    failures = 0
    total = 0
    other = ROOT.parent / args.mod if args.mod else None
    if other is not None and not (other / "modinfo.lua").is_file():
        raise SystemExit(f"não achei {other / 'modinfo.lua'}")
    specs = sorted((other / "tests" if other else HERE).glob("spec_*.lua"))
    if not specs:
        raise SystemExit("nenhum tests/spec_*.lua")
    t0 = time.time()
    jobs = []
    for spec in specs:
        if args.only and not spec.stem[5:].startswith(args.only):
            continue
        # estes rodam uma vez por idioma do jogo; os outros, em português
        langs = LANGS if spec.stem in ("spec_idioma", "spec_oficina") else ["pt"]
        jobs += [(spec, code) for code in langs if not args.lang or code == args.lang]
    for spec, code in jobs:
        with tempfile.TemporaryDirectory(prefix="ww-game-") as tmp:
            fixtures = HERE / "fixtures"
            # cópia: o teste de ponta a ponta muda os mods
            extra = {p.name: Path(shutil.copytree(p, Path(tmp) / "mods" / p.name)) for p in sorted(fixtures.iterdir()) if p.is_dir()}
            if other is not None:
                extra[other.name] = Path(shutil.copytree(other, Path(tmp) / "mods" / other.name, ignore=shutil.ignore_patterns(".git")))
            if other is None and spec.stem.startswith("spec_oficina"):
                extra[STEAM] = package(Path(tmp) / "mods" / STEAM)
            host, vm, g, s = new_world(game, Path(tmp), extra, assets, LANGS[code])
            g[b"VERBOSE"] = args.verbose

            def shot(name):
                if args.render:
                    import render
                    out = Path(args.render) / (s(name) + ".png")
                    render.render(vm, assets, host, out)
                    print("    print:", out)
            g[b"shot"] = shot
            print(f"== {spec.stem}" + (f" ({code})" if len(LANGS) > 1 and spec.stem in ("spec_idioma", "spec_oficina") else ""))
            try:
                vm.execute(spec.read_bytes())
                res = vm.eval(b"T.finish()")
            except Exception as exc:
                failures += 1
                print("  FALHOU ao carregar:", s(exc.args[0]) if exc.args else exc)
                continue
            total += int(res[0])
            failures += int(res[1])
    print(f"\n{total} testes, {failures} falhas ({time.time() - t0:.1f} s)")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
