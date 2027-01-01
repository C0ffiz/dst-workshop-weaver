"""Publica o mod na Oficina Steam, com a conta que estiver aberta na Steam. Não pede senha.

    python oficina/publicar.py            confere tudo e mostra o que seria enviado
    python oficina/publicar.py --enviar   publica

Na primeira vez cria o item e guarda o número dele em item.json. Depois, envia só o que mudou:
o mod, se a versão de modinfo.lua subiu; os textos e as imagens da página, se foram editados.
Terminado, grava a versão no git (etiqueta v0.3.0) e envia ao GitHub; --sem-git pula isso.
"""
import argparse
import ctypes as c
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
MOD = HERE.parent
GAME = Path(os.environ.get("DST_DIR", r"C:\Program Files (x86)\Steam\steamapps\common\Don't Starve Together"))
APP = 322330
RECORD = HERE / "item.json"
CONTENT = ["ai/excluded-mods.json", "modinfo.lua", "modmain.lua", "modicon.tex", "modicon.xml", "images", "scripts"]  # o resto fica no GitHub
TAGS = ["client_only_mod", "interface", "utility"]
VISIBLE = {"publico": 0, "amigos": 1, "so-eu": 2, "com-link": 3}
ERRORS = {2: "a Steam recusou", 3: "sem conexão com a Steam", 8: "algum texto ou caminho não serve", 9: "o item não existe mais",
          15: "esta conta não pode mudar o item", 16: "a Steam demorou demais", 17: "conta impedida de publicar", 21: "a Steam não está conectada",
          24: "conta limitada: só publica quem já gastou na loja", 25: "imagem grande demais (até 1 MB)"}


def stop(text):
    raise SystemExit("PAROU: " + text)


def digest(*paths):
    h = hashlib.sha256()
    for p in paths:
        h.update(p.name.encode() + p.read_bytes())
    return h.hexdigest()[:16]


class Steam:
    """As chamadas da Oficina que o próprio jogo usa, por steam_api64.dll."""

    class Message(c.Structure):
        _fields_ = [("user", c.c_int32), ("kind", c.c_int), ("param", c.c_void_p), ("size", c.c_int)]

    class Done(c.Structure):  # SteamAPICallCompleted_t
        _fields_ = [("call", c.c_uint64), ("kind", c.c_int), ("size", c.c_uint32)]

    class Created(c.Structure):  # CreateItemResult_t, 3403
        _fields_ = [("result", c.c_int32), ("id", c.c_uint64), ("agree", c.c_bool)]

    class Updated(c.Structure):  # SubmitItemUpdateResult_t, 3404
        _fields_ = [("result", c.c_int32), ("agree", c.c_bool), ("id", c.c_uint64)]

    class Strings(c.Structure):
        _fields_ = [("list", c.POINTER(c.c_char_p)), ("n", c.c_int32)]

    def __init__(self):
        os.environ["SteamAppId"] = os.environ["SteamGameId"] = str(APP)
        dll = GAME / "bin64" / "steam_api64.dll"
        if not dll.is_file():
            stop(f"não achei {dll}; diga a pasta do jogo em DST_DIR")
        self.api = c.CDLL(str(dll))
        for name in ("Init", "ManualDispatch_GetNextCallback", "ManualDispatch_GetAPICallResult"):
            getattr(self.api, "SteamAPI_" + name).restype = c.c_bool
        if not self.api.SteamAPI_Init():
            stop("a Steam precisa estar aberta, com a sua conta")
        self.pipe = self.api.SteamAPI_GetHSteamPipe()
        self.api.SteamAPI_ManualDispatch_Init()
        make = getattr(self.api, "SteamAPI_SteamUGC_v015", None)
        if make is None:
            stop("a steam_api do jogo mudou de versão: confira os nomes das funções aqui")
        make.restype = c.c_void_p
        self.ugc = make()

    def call(self, name, *args, result=c.c_bool):
        f = getattr(self.api, "SteamAPI_ISteamUGC_" + name)
        f.restype = result
        f.argtypes = [c.c_void_p] + [type(a) for a in args]
        return f(self.ugc, *args)

    def wait(self, call, kind, shape, seconds=600):
        """espera a resposta de uma chamada demorada"""
        api, msg = self.api, self.Message()
        end = time.time() + seconds
        while time.time() < end:
            api.SteamAPI_ManualDispatch_RunFrame(self.pipe)
            while api.SteamAPI_ManualDispatch_GetNextCallback(self.pipe, c.byref(msg)):
                done = c.cast(msg.param, c.POINTER(self.Done)).contents if msg.kind == 703 else None
                out = None
                if done is not None and done.call == call:
                    out, failed = shape(), c.c_bool()
                    ok = api.SteamAPI_ManualDispatch_GetAPICallResult(self.pipe, c.c_uint64(call), c.byref(out), c.sizeof(out), kind, c.byref(failed))
                    if not ok or failed.value:
                        out.result = 2
                api.SteamAPI_ManualDispatch_FreeLastCallback(self.pipe)
                if out is not None:
                    return out
            time.sleep(.2)
        stop("a Steam não respondeu")

    def create(self):
        call = self.call("CreateItem", c.c_uint32(APP), c.c_int(0), result=c.c_uint64)
        return self.wait(call, 3403, self.Created)

    def update(self, item, what, note=None):
        """what: lista de (função, argumentos); note: a nota da versão"""
        h = c.c_uint64(self.call("StartItemUpdate", c.c_uint32(APP), c.c_uint64(item), result=c.c_uint64))
        for name, *args in what:
            if not self.call(name, h, *args):
                stop(f"a Steam não aceitou {name}")
        call = self.call("SubmitItemUpdate", h, c.c_char_p(note.encode() if note else None), result=c.c_uint64)
        r = self.wait(call, 3404, self.Updated)
        if r.result != 1:
            stop(f"{ERRORS.get(r.result, 'erro')} (código {r.result} da Steam)")
        return r

    def close(self):
        self.api.SteamAPI_Shutdown()


def text(s):
    return c.c_char_p(s.encode("utf-8"))


def pages():
    """{idioma da Steam: (título, descrição)}; o inglês primeiro, que vale para quem não tem o seu"""
    out = {}
    for p in sorted((HERE / "pagina").glob("*.txt"), key=lambda p: (p.stem != "english", p.stem)):
        title, body = p.read_text(encoding="utf-8").split("\n", 1)
        body = body.strip()
        if len(title.encode()) >= 128 or len(body.encode()) >= 8000:
            stop(f"{p.name}: título até 128 bytes e texto até 8000")
        out[p.stem] = (title.strip(), body)
    return out


def note_of(version):
    m = re.search(rf"^## {re.escape(version)}\s*\n(.*?)(?=^## |\Z)", (HERE / "novidades.md").read_text(encoding="utf-8"), re.M | re.S)
    if m is None or not m[1].strip():
        stop(f"escreva o que mudou na {version} em oficina/novidades.md")
    return m[1].strip()


def git(*args, check=True):
    r = subprocess.run(["git", "-C", str(MOD), *args], capture_output=True, encoding="utf-8")
    if check and r.returncode != 0:
        stop("git " + args[0] + ": " + r.stderr.strip())
    return r.stdout.strip()


def number(v):
    return [int(x) for x in re.findall(r"\d+", v)]


def main():
    ap = argparse.ArgumentParser(description="Publica o mod na Oficina Steam")
    ap.add_argument("--enviar", action="store_true", help="publica de verdade")
    ap.add_argument("--visivel", choices=VISIBLE, help="quem vê o item (padrão: publico na primeira vez; depois, não muda)")
    ap.add_argument("--sem-git", action="store_true", help="não grava a versão no git")
    args = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")

    old = json.loads(RECORD.read_text(encoding="utf-8")) if RECORD.is_file() else {}
    info = (MOD / "modinfo.lua").read_text(encoding="utf-8")
    version = re.search(r'^version = "([^"]+)"', info, re.M)[1]
    content = [q for n in CONTENT for q in (sorted(p for p in (MOD / n).rglob("*") if p.is_file()) if (MOD / n).is_dir() else [MOD / n])]
    shots = sorted((HERE / "telas").glob("*.png"))
    new = {"mod": digest(*content), "capa": digest(HERE / "capa.png"), "telas": digest(*shots),
           "pagina": {k: hashlib.sha256("\n".join(v).encode()).hexdigest()[:16] for k, v in pages().items()}}
    for p in [HERE / "capa.png", *shots]:
        if p.stat().st_size >= 1_000_000:
            stop(f"{p.name}: a Steam aceita até 1 MB")

    release = old.get("mod") != new["mod"]
    if release and old.get("versao") is not None and number(version) <= number(old["versao"]):
        stop(f"o mod mudou, mas a versão ainda é a {version}, já publicada: suba em modinfo.lua")
    note = note_of(version) if release else None
    langs = [k for k in new["pagina"] if old.get("pagina", {}).get(k) != new["pagina"][k]]
    use_git = not args.sem_git and (MOD / ".git").exists()
    # item.json fica de fora: um envio interrompido o deixa mudado, e é só rodar de novo
    if use_git and args.enviar and [x for x in git("status", "--porcelain").splitlines() if not x.endswith("oficina/item.json")]:
        stop("há mudanças fora do git: faça o commit antes, para a etiqueta valer")

    print("Item:", old.get("id") or "novo")
    print("Mod: " + (f"{version}, {len(content)} arquivos, {sum(p.stat().st_size for p in content) // 1024} KB" if release else "sem mudança"))
    if release:
        print("Nota:", " / ".join(x for x in note.splitlines() if x))
    print("Textos da página:", ", ".join(langs) or "sem mudança")
    print("Imagens:", ", ".join(k for k in ("capa", "telas") if old.get(k) != new[k]) or "sem mudança")
    see = args.visivel or (None if old.get("id") else "publico")
    print("Quem vê:", see or "como está")
    if not args.enviar:
        print("\nNada foi enviado. Para publicar: python oficina/publicar.py --enviar")
        return
    if not (release or langs or see or old.get("capa") != new["capa"] or old.get("telas") != new["telas"]):
        print("\nNada a enviar.")
        return

    steam = Steam()

    def save(**x):
        old.update(x)
        RECORD.write_text(json.dumps(old, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")

    agree = False
    if not old.get("id"):
        r = steam.create()
        if r.result != 1:
            stop(f"{ERRORS.get(r.result, 'erro')} (código {r.result} da Steam)")
        save(id=str(r.id))  # antes de tudo: se algo falhar depois, não cria outro
        print("Criado:", r.id)
    item = int(old["id"])
    everyone = pages()
    with tempfile.TemporaryDirectory(prefix="oficina-") as tmp:
        what = []
        if release:
            for p in content:
                to = Path(tmp) / p.relative_to(MOD)
                to.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(p, to)
            tags = [t.encode() for t in [*TAGS, "version:" + version]]
            names = (c.c_char_p * len(tags))(*tags)
            what += [("SetItemContent", text(tmp)), ("SetItemTags", c.pointer(Steam.Strings(names, len(tags))))]
        if old.get("capa") != new["capa"]:
            what.append(("SetItemPreview", text(str(HERE / "capa.png"))))
        if old.get("telas") != new["telas"]:
            what += [("RemoveItemPreview", c.c_uint32(i)) for i in reversed(range(old.get("n_telas", 0)))]
            what += [("AddItemPreviewFile", text(str(p)), c.c_int(0)) for p in shots]
        if "english" in langs:
            what += [("SetItemTitle", text(everyone["english"][0])), ("SetItemDescription", text(everyone["english"][1]))]
        if what:
            agree = steam.update(item, what, note).agree
            save(capa=new["capa"], telas=new["telas"], n_telas=len(shots), **({"versao": version, "mod": new["mod"]} if release else {}))
            if "english" in langs:
                save(pagina={**old.get("pagina", {}), "english": new["pagina"]["english"]})
            print("Enviado.")
    for k in langs:
        if k != "english":
            steam.update(item, [("SetItemUpdateLanguage", text(k)), ("SetItemTitle", text(everyone[k][0])), ("SetItemDescription", text(everyone[k][1]))])
            save(pagina={**old.get("pagina", {}), k: new["pagina"][k]})
            print("Página:", k)
    if see:
        agree = steam.update(item, [("SetItemVisibility", c.c_int(VISIBLE[see]))]).agree or agree
        save(visivel=see)
    steam.close()

    link = f"https://steamcommunity.com/sharedfiles/filedetails/?id={item}"
    print("\nPronto:", link)
    if agree:
        print("FALTA VOCÊ: a Steam só mostra o item aos outros depois que você aceitar o contrato da Oficina, em\n"
              "https://steamcommunity.com/sharedfiles/workshoplegalagreement")
    if use_git:
        git("add", "oficina/item.json")
        if git("status", "--porcelain"):
            git("commit", "-q", "-m", f"Oficina: {version}")
        if not git("tag", "-l", "v" + version):
            git("tag", "v" + version)
        git("push", "-q", "origin", "HEAD", "v" + version)
        print("GitHub: versão gravada.")


if __name__ == "__main__":
    main()
