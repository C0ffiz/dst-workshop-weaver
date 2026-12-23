#!/usr/bin/env python3
"""Roda os testes Lua do Workshop Weaver fora do jogo.

Uso:
    python tests/lua/run.py                 # Lua 5.1 e LuaJIT 2.1, todos os specs
    python tests/lua/run.py --vm lua51      # só uma das máquinas
    python tests/lua/run.py perf            # só os testes cujo nome começa assim

Precisa do pacote `lupa` (Lua embutido em Python). Para não mexer no Python do
sistema, instale numa pasta à parte e aponte WW_LUPA_DIR:

    py -m pip install --target <pasta> lupa
    set WW_LUPA_DIR=<pasta>
"""
from __future__ import annotations

import argparse
import glob
import os
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LUA_DIR = ROOT / "tests" / "lua"


def load_lupa() -> dict[str, type]:
    lupa_dir = os.environ.get("WW_LUPA_DIR", "")
    if lupa_dir and lupa_dir not in sys.path:
        sys.path.insert(0, lupa_dir)
    try:
        import lupa  # type: ignore
    except ImportError as exc:
        raise SystemExit(
            "lupa não encontrado. Instale com `py -m pip install --target <pasta> lupa` "
            "e defina WW_LUPA_DIR=<pasta>.\nDetalhe: " + str(exc)
        ) from exc
    vms = {"lua51": lupa.lua51.LuaRuntime}
    if getattr(lupa, "luajit21", None) is not None:
        vms["luajit21"] = lupa.luajit21.LuaRuntime
    return vms


def lua_string(text: str) -> str:
    """Literal Lua seguro para um texto qualquer."""
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def run_vm(name: str, runtime, specs: list[Path], only: str | None, tmp_root: Path) -> bool:
    L = runtime(unpack_returned_tuples=True)
    tmp = tmp_root / name
    tmp.mkdir(parents=True, exist_ok=True)
    L.execute(
        f'package.path = "{(ROOT / "scripts").as_posix()}/?.lua;{LUA_DIR.as_posix()}/?.lua;" .. package.path\n'
        f'WW_TEST_TMP = "{tmp.as_posix()}"\n'
        f'WW_SCRIPTS_DIR = "{(ROOT / "scripts").as_posix()}"\n'
    )
    L.execute((LUA_DIR / "harness.lua").read_text(encoding="utf-8"), name="harness.lua")
    harness = L.globals().T
    for spec in specs:
        try:
            L.execute(spec.read_text(encoding="utf-8"), name=spec.name)
        except Exception as exc:  # erro de sintaxe ou de carga: conta como falha
            harness.load_error(spec.name, str(exc))
            print(f"[{name}] ERRO ao carregar {spec.name}: {str(exc)[:300]}")
    only_lua = "nil" if only is None else lua_string(only)
    ran = L.eval(f"T.run({only_lua})")
    ok = bool(L.eval("T.report()"))
    print(f"[{name}] specs: {len(specs)}, testes: {ran}")
    return ok


def main() -> int:
    ap = argparse.ArgumentParser(description="Testes Lua do Workshop Weaver")
    ap.add_argument("--vm", choices=["lua51", "luajit21"], action="append", help="roda só esta máquina virtual")
    ap.add_argument("only", nargs="?", help="prefixo do nome dos testes a rodar")
    args = ap.parse_args()

    vms = load_lupa()
    names = args.vm or list(vms)
    specs = [Path(p) for p in sorted(glob.glob(str(LUA_DIR / "spec_*.lua")))]
    if not specs:
        print("nenhum spec encontrado em", LUA_DIR)
        return 2
    with tempfile.TemporaryDirectory(prefix="dstww-lua-") as tmp:
        ok = True
        for name in names:
            ok = run_vm(name, vms[name], specs, args.only, Path(tmp)) and ok
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
