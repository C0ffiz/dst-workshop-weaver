"""Desenha a capa e as telas da página da Oficina, com as texturas e as letras do jogo. Precisa do que os testes precisam
(docs/TESTING.md) e do Pillow.

    python oficina/fontes/imagens.py          tudo
    python oficina/fontes/imagens.py capa     só a capa
"""
import math
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tests" / "game"))
import run  # noqa: E402  (acha o Pillow e o lupa)

MODS = {  # número: nome, autor, descrição, de servidor
    101: ("Pocket Sundial", "Maple", "Shows the time of day and the season in a corner of the screen."),
    102: ("Monster Almanac", "Juniper", "Tells you which boss comes next and how many days are left.\\n\\nWorks on any server."),
    103: ("Where Is My Axe", "Maple", "Remembers where you left your tools."),
    104: ("Tiny Map", "Willow Tree", "A small map that hides what you do not need."),
    105: ("Dancing Pigs", "Rook", "Pigs dance when the moon is full."),
    106: ("Grandma's Recipes", "Juniper", "Remembers the recipes you have cooked."),
    107: ("Smells Fishy", "Rook", "Warns you before the food goes bad."),
    108: ("Bottomless Chests", "Willow Tree", "Chests with 16 slots.", True),
    109: ("Polite Beefalo", "Maple", "Beefalo do not forget you.", True),
    110: ("Is It Winter Yet", "Juniper", "Counts the days left in the season."),
}


def telas(out: Path):
    import render
    game = run.find_game()
    assets = render.Assets(game)
    with tempfile.TemporaryDirectory(prefix="ww-vitrine-") as tmp:
        tmp = Path(tmp)
        extra = {run.STEAM: run.package(tmp / "mods" / run.STEAM)}
        for n, (name, author, about, *server) in MODS.items():
            p = tmp / "mods" / f"workshop-{n}"
            p.mkdir(parents=True)
            side = "all_clients_require_mod = true\nclient_only_mod = false" if server else "client_only_mod = true\nall_clients_require_mod = false"
            (p / "modinfo.lua").write_text(f'name = "{name}"\nauthor = "{author}"\ndescription = "{about}"\nversion = "1.{n % 7}"\napi_version = 10\n'
                                           f'dst_compatible = true\n{side}\nconfiguration_options = {{ {{ name = "A", label = "Side", options = '
                                           '{ { description = "Left", data = 1 }, { description = "Right", data = 2 } }, default = 1 } }\n', "utf-8")
            (p / "modmain.lua").write_text("", "utf-8")
            extra[p.name] = p
        host, vm, g, s = run.new_world(game, tmp, extra, assets, run.LANGS["en"])
        del host.mods[run.MOD]  # na vitrine só há a cópia da Steam
        g[b"VERBOSE"] = False
        g[b"shot"] = lambda name: render.render(vm, assets, host, out / (s(name) + ".png"))
        for f in out.glob("*.png"):
            f.unlink()
        vm.execute((HERE / "vitrine.lua").read_bytes())
        if int(vm.eval(b"T.finish()")[1]):
            raise SystemExit("a vitrine falhou")


def capa(out: Path):
    import render
    from PIL import Image, ImageDraw
    k, n = 3, 720
    img = Image.new("RGBA", (n * k, n * k), (14, 11, 9, 255))
    d = ImageDraw.Draw(img)
    osso, tinta, ouro, linha = (226, 214, 184), (14, 11, 9), (222, 160, 52), (196, 44, 38)
    d.rectangle([0, 0, n * k - 1, n * k - 1], outline=(240, 212, 154), width=8 * k)
    cx, cy = 360 * k, 440 * k

    def ponto(r, g):
        return cx + r * k * math.cos(math.radians(g)), cy - r * k * math.sin(math.radians(g))

    d.rounded_rectangle([cx - 236 * k, cy - 236 * k, cx + 236 * k, cy + 236 * k], 58 * k, fill=(64, 45, 30))
    d.rounded_rectangle([cx - 222 * k, cy - 222 * k, cx + 222 * k, cy + 222 * k], 48 * k, fill=(44, 31, 22))
    raios = [90 / 4 * i * 2 + 22.5 for i in range(8)]
    for grosso, cor in ((13, tinta), (6, osso)):
        for g in raios:
            d.line([(cx, cy), ponto(212, g)], fill=cor, width=grosso * k)
        for r in (92, 136, 176, 206):
            for g in raios:  # cada fio cede para dentro, entre um raio e outro
                p = [ponto(r * (1 - .13 * math.sin(math.pi * i / 14)), g + 45 * i / 14) for i in range(15)]
                d.line(p, fill=cor, width=grosso * k, joint="curve")
    for extra, cor in ((9, tinta), (0, ouro)):  # a engrenagem
        for i in range(8):
            g, m = 45 * i, 12
            d.polygon([ponto(84, g - m * 1.4 - extra * .3), ponto(124 + extra, g - m - extra * .25), ponto(124 + extra, g + m + extra * .25), ponto(84, g + m * 1.4 + extra * .3)], fill=cor)
        r = (100 + extra) * k
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=cor)
    for r, cor in ((47, tinta), (38, (44, 31, 22))):
        d.ellipse([cx - r * k, cy - r * k, cx + r * k, cy + r * k], fill=cor)
    fio = [(cx + (150 - 95 * math.sin(t * 3.4) * (1 - t * .3) - 30 * t) * k, cy + (-150 + 330 * t) * k) for t in (i / 60 for i in range(61))]
    for grosso, cor in ((22, tinta), (12, linha)):
        d.line(fio, fill=cor, width=grosso * k, joint="curve")
        for p in (fio[0], fio[-1]):
            d.ellipse([p[0] - grosso * k / 2, p[1] - grosso * k / 2, p[0] + grosso * k / 2, p[1] + grosso * k / 2], fill=cor)
    ax, ay = math.cos(math.radians(45)), math.sin(math.radians(45))

    def agulha(ao_longo, lado):
        return cx + (ao_longo * ax + lado * ay) * k, cy + (-ao_longo * ay + lado * ax) * k
    for extra, cor in ((8, tinta), (0, (233, 229, 217))):
        d.polygon([agulha(-212 - extra * 1.8, 0), agulha(-150, -11 - extra), agulha(178, -15 - extra), agulha(207 + extra, -9 - extra), agulha(216 + extra, 0), agulha(207 + extra, 9 + extra), agulha(178, 15 + extra), agulha(-150, 11 + extra)], fill=cor)
    d.line([agulha(158, 0), agulha(194, 0)], fill=tinta, width=11 * k)
    img = img.resize((n, n), Image.Resampling.LANCZOS)

    assets = render.Assets(run.find_game())

    def texto(alias, size, y, frase, cor):
        x = (n - assets.text_width(alias, size, frase)) / 2
        for ch in frase:
            f = assets.pick(alias, ord(ch))
            _, _, w, h, xo, yo, adv, _ = f.chars[ord(ch)]
            e = size / f.size
            if w and h:
                letra = f.glyph(ord(ch)).resize((max(1, round(w * e)), max(1, round(h * e))), Image.Resampling.LANCZOS)
                img.alpha_composite(render.tinted(letra, [c / 255 for c in cor] + [1]), (round(x + xo * e), round(y + yo * e)))
            x += adv * e
    texto("hammerhead", 84, 42, "Workshop Weaver", (240, 212, 154))
    texto("bellefair", 40, 134, "Change mods without leaving the game", osso)
    img.convert("RGB").save(out, optimize=True)


if __name__ == "__main__":
    so = sys.argv[1:] or ["capa", "telas"]
    if "capa" in so:
        capa(HERE.parent / "capa.png")
    if "telas" in so:
        (HERE.parent / "telas").mkdir(exist_ok=True)
        telas(HERE.parent / "telas")
