"""Desenha a árvore de widgets do jogo num .png, com as texturas e fontes reais.

É uma aproximação para revisar layout: animações (.zip de anim) não aparecem,
e o motor pode suavizar bordas de outro jeito. Letra que nenhuma fonte do jogo
tem sai como um quadrado vermelho, porque no jogo ela também não apareceria.
"""
from __future__ import annotations

import io
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

if os.environ.get("WW_PIL_DIR"):
    sys.path.insert(0, os.environ["WW_PIL_DIR"])
from PIL import Image, ImageChops, ImageDraw  # noqa: E402

W, H = 1280, 720


def decode_ktex(data: bytes) -> Image.Image:
    assert data[:4] == b"KTEX", "não é um .tex"
    head = struct.unpack_from("<I", data, 4)[0]
    comp = (head >> 4) & 0x1F
    mips = (head >> 13) & 0x1F
    w, h, _pitch, size = struct.unpack_from("<HHHI", data, 8)
    start = 8 + 10 * mips
    raw = data[start:start + size]
    if comp in (0, 1, 2):
        img = Image.frombytes("RGBA", (w, h), raw, "bcn", comp + 1)
    elif comp == 4:
        img = Image.frombytes("RGBA", (w, h), raw)
    else:
        img = Image.frombytes("RGB", (w, h), raw).convert("RGBA")
    return img.transpose(Image.Transpose.FLIP_TOP_BOTTOM)


class Font:
    def __init__(self, blob: bytes):
        z = zipfile.ZipFile(io.BytesIO(blob))
        root = ET.fromstring(z.read("font.fnt"))
        self.size = float(root.find("info").get("size"))
        self.line = float(root.find("common").get("lineHeight"))
        self.packed = root.find("common").get("packed") == "1"
        self.chars = {}
        for c in root.iter("char"):
            self.chars[int(c.get("id"))] = tuple(int(c.get(k)) for k in ("x", "y", "width", "height", "xoffset", "yoffset", "xadvance", "chnl"))
        self._zip, self._img, self._glyphs = z, None, {}

    @property
    def img(self):
        if self._img is None:
            self._img = decode_ktex(self._zip.read("font.tex"))
        return self._img

    def glyph(self, cp: int):
        if cp not in self._glyphs:
            x, y, w, h, *_rest, chnl = self.chars[cp]
            part = self.img.crop((x, y, x + w, y + h))
            if self.packed:
                band = {1: 2, 2: 1, 4: 0, 8: 3}.get(chnl, 3)
                mask = part.getchannel(band)
                part = Image.merge("RGBA", (Image.new("L", mask.size, 255),) * 3 + (mask,))
            self._glyphs[cp] = part
        return self._glyphs[cp]


FONT_FILES = {
    "opensans": "opensans50", "bp100": "belisaplumilla100", "bp50": "belisaplumilla50", "buttonfont": "buttonfont",
    "spirequal": "spirequal", "spirequal_small": "spirequal_small", "spirequal_outline": "spirequal_outline",
    "spirequal_outline_small": "spirequal_outline_small", "stint-ucr": "stint-ucr50", "talkingfont": "talkingfont",
    "bellefair": "bellefair50", "hammerhead": "hammerhead50", "bellefair_outline": "bellefair50_outline",
    "stint-small": "stint-ucr20", "ptmono": "ptmono32", "controllers": "controllers", "emoji": "emoji",
    "fallback_font": "fallback", "fallback_font_full": "fallback_full_packed",
}
FALLBACK = ("controllers", "emoji", "fallback_font", "fallback_font_full")


class Assets:
    def __init__(self, game: Path):
        self.game = game
        self.zips = {n: zipfile.ZipFile(game / "data" / "databundles" / f"{n}.zip") for n in ("images", "fonts")}
        self.atlases, self.fonts, self.cuts, self.missing_glyphs = {}, {}, {}, {}

    def blob(self, host, name: str):
        name = name.replace("\\", "/")
        p = host.path_of(name)
        if p is not None:
            return p.read_bytes() if p.is_file() else None
        try:
            return self.zips["images"].read(name)
        except KeyError:
            f = self.game / "data" / name
            return f.read_bytes() if f.is_file() else None

    def atlas(self, host, atlas: str):
        if atlas not in self.atlases:
            entry = None
            xml = self.blob(host, atlas)
            if xml is not None:
                root = ET.fromstring(xml)
                texname = root.find("Texture").get("filename")
                tex = self.blob(host, atlas.replace("\\", "/").rsplit("/", 1)[0] + "/" + texname)
                if tex is not None:
                    els = {e.get("name"): tuple(float(e.get(k)) for k in ("u1", "u2", "v1", "v2")) for e in root.iter("Element")}
                    entry = (decode_ktex(tex), els)
            self.atlases[atlas] = entry
        return self.atlases[atlas]

    def cut(self, host, atlas: str, tex: str):
        key = (atlas, tex)
        if key not in self.cuts:
            a = self.atlas(host, atlas)
            img = None
            if a is not None and tex in a[1]:
                u1, u2, v1, v2 = a[1][tex]
                w, h = a[0].size
                img = a[0].crop((round(u1 * w), round((1 - v2) * h), round(u2 * w), round((1 - v1) * h)))
            self.cuts[key] = img
        return self.cuts[key]

    def image_size(self, host, atlas, tex):
        img = self.cut(host, atlas, tex)
        return img.size if img is not None else (None, None)

    def font(self, alias: str) -> Font:
        if alias not in self.fonts:
            self.fonts[alias] = Font(self.zips["fonts"].read(f"fonts/{FONT_FILES.get(alias, 'opensans50')}.zip"))
        return self.fonts[alias]

    def pick(self, alias: str, cp: int):
        for name in (alias, *FALLBACK):
            f = self.font(name)
            if cp in f.chars:
                return f
        return None

    def text_width(self, font: str, size: float, text: str) -> float:
        total = 0.0
        for ch in text:
            f = self.pick(font, ord(ch))
            if f is None:
                self.missing_glyphs[ch] = self.missing_glyphs.get(ch, 0) + 1
                total += size * 0.5
            else:
                total += f.chars[ord(ch)][6] * size / f.size
        return total


CJK = "[\u3000-\u30ff\u3400-\u9fff\uff00-\uffef]"


def wrap_lines(assets, font, size, text, width):
    out = []
    for para in text.split("\n"):
        cur = ""
        for word in re.findall(CJK + r"| ?(?:(?!" + CJK + r")[^ ])+| ", para): # chinês não tem espaços: o motor quebra entre as letras
            cand = word.lstrip(" ") if cur == "" else cur + word
            if cur != "" and assets.text_width(font, size, cand) > width:
                out.append(cur)
                cur = word.lstrip(" ")
            else:
                cur = cand
        out.append(cur)
    return out


def paste(canvas, img, x, y, clip):
    """cola com alfa em (x, y) do canto superior esquerdo, respeitando o recorte"""
    x0, y0 = round(x), round(y)
    l, t = max(x0, clip[0], 0), max(y0, clip[1], 0)
    r, b = min(x0 + img.width, clip[2], W), min(y0 + img.height, clip[3], H)
    if r <= l or b <= t:
        return
    canvas.alpha_composite(img.crop((l - x0, t - y0, r - x0, b - y0)), (l, t))


def tinted(img, tint):
    r, g, b, a = (max(0.0, min(1.0, float(c if c is not None else 1))) for c in tint)
    if (r, g, b, a) == (1, 1, 1, 1):
        return img
    bands = img.split()
    return Image.merge("RGBA", tuple(band.point(lambda v, k=k: int(v * k)) for band, k in zip(bands, (r, g, b, a))))


def render(vm, assets: Assets, host, out: Path):
    canvas = Image.new("RGBA", (W, H), (38, 46, 40, 255))
    d = lambda v: v.decode("utf-8", "replace") if isinstance(v, (bytes, bytearray)) else v
    num = lambda v, default=0.0: float(v) if v is not None else default
    roots = vm.eval(b"(function() local t = {} for _, s in ipairs(TheFrontEnd.screenstack) do t[#t+1] = ENGINE.rec_of(s) end "
                    b"t[#t+1] = ENGINE.rec_of(TheFrontEnd.overlayroot) "
                    b"if ENGINE.extra_roots then for _, w in ipairs(ENGINE.extra_roots) do t[#t+1] = ENGINE.rec_of(w) end end return t end)()")

    def visit(rec, px, py, psx, psy, clip):
        if not rec[b"visible"]:
            return
        x, y = px + num(rec[b"x"]) * psx, py + num(rec[b"y"]) * psy
        if rec[b"hanchor"] is not None:
            x = {1: 0, 2: W}.get(int(rec[b"hanchor"]), W / 2) + num(rec[b"x"])
        if rec[b"vanchor"] is not None:
            y = {1: H, 2: 0}.get(int(rec[b"vanchor"]), H / 2) + num(rec[b"y"])
        sx, sy = psx * num(rec[b"sx"], 1), psy * num(rec[b"sy"], 1)
        if rec[b"scalemode"] is not None:
            sx, sy = num(rec[b"sx"], 1), num(rec[b"sy"], 1)
        if rec[b"scissor"] is not None:
            s = rec[b"scissor"]
            cx, cy, cw, ch = (num(s[i]) for i in (1, 2, 3, 4))
            box = (round(x + cx * sx), round(H - (y + (cy + ch) * sy)), round(x + (cx + cw) * sx), round(H - (y + cy * sy)))
            clip = (max(clip[0], box[0]), max(clip[1], box[1]), min(clip[2], box[2]), min(clip[3], box[3]))
        kind = d(rec[b"kind"])
        if kind == "image" and rec[b"atlas"] is not None:
            img = assets.cut(host, d(rec[b"atlas"]), d(rec[b"tex"]))
            w, h = abs(num(rec[b"w"], 1) * sx), abs(num(rec[b"h"], 1) * sy)
            if rec[b"scalemode"] is not None and int(rec[b"scalemode"]) == 1:
                w, h = W, H
            tint = rec[b"tint"]
            tint = tuple(tint[i] for i in (1, 2, 3, 4)) if tint is not None else (1, 1, 1, 1)
            if img is None:
                img = Image.new("RGBA", (max(1, round(w)), max(1, round(h))), (255, 0, 255, 160))
            if w >= 1 and h >= 1 and (tint[3] is None or float(tint[3]) > 0):
                im = img.resize((max(1, round(w)), max(1, round(h))), Image.Resampling.BILINEAR)
                if sx * num(rec[b"w"], 1) < 0:
                    im = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
                if sy * num(rec[b"h"], 1) < 0:
                    im = im.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
                im = tinted(im, tint)
                rot = num(rec[b"rot"])
                if rot:
                    im = im.rotate(-rot, expand=True, resample=Image.Resampling.BICUBIC)
                ha, va = int(num(rec[b"ihanchor"])), int(num(rec[b"ivanchor"]))
                left = {1: x, 2: x - im.width}.get(ha, x - im.width / 2)
                top = {1: H - y, 2: H - y - im.height}.get(va, H - y - im.height / 2)
                paste(canvas, im, left, top, clip)
        elif kind == "text" and rec[b"text"]:
            draw_text(rec, x, y, sx, sy, clip)
        kids = rec[b"children"]
        for i in range(1, len(kids) + 1):
            visit(kids[i], x, y, sx, sy, clip)

    def draw_text(rec, x, y, sx, sy, clip):
        text, font = d(rec[b"text"]), d(rec[b"font"])
        if "\ufffd" in text:
            print("    TEXTO QUEBRADO (UTF-8 cortado no meio):", repr(text))
        size = num(rec[b"tsize"], 20)
        colour = rec[b"colour"]
        colour = tuple(num(colour[i], 1) for i in (1, 2, 3, 4)) if colour is not None else (1, 1, 1, 1)
        rw, rh = rec[b"rw"], rec[b"rh"]
        lines = text.split("\n")
        if rec[b"wrap"] and rw is not None:
            lines = wrap_lines(assets, font, size, text, num(rw))
        lh = size
        block_h = lh * len(lines)
        ha, va = int(num(rec[b"halign"])), int(num(rec[b"valign"]))
        if rw is not None:
            top = {1: num(rh) / 2, 2: -num(rh) / 2 + block_h}.get(va, block_h / 2)
        else:
            top = block_h / 2
        if rw is not None and rec[b"wrap"]:
            max_lines = max(1, int(num(rh) / lh + 0.35))
            lines = lines[:max_lines]
        for i, line in enumerate(lines):
            lw = assets.text_width(font, size, line)
            if rw is not None:
                left = {1: -num(rw) / 2, 2: num(rw) / 2 - lw}.get(ha, -lw / 2)
            else:
                left = -lw / 2
            penx, base_y = left, top - i * lh
            for ch in line:
                f = assets.pick(font, ord(ch))
                if f is None:
                    box = Image.new("RGBA", (max(2, round(size * 0.4 * abs(sx))), max(2, round(size * 0.6 * abs(sy)))), (255, 0, 0, 255))
                    paste(canvas, box, x + penx * sx, H - (y + (base_y - size * 0.2) * sy), clip)
                    penx += size * 0.5
                    continue
                _x, _y, gw, gh, xo, yo, adv, _c = f.chars[ord(ch)]
                k = size / f.size
                if gw > 0 and gh > 0 and ch != " ":
                    gwpx, ghpx = gw * k * abs(sx), gh * k * abs(sy)
                    if gwpx >= 0.5 and ghpx >= 0.5:
                        g = f.glyph(ord(ch)).resize((max(1, round(gwpx)), max(1, round(ghpx))), Image.Resampling.BILINEAR)
                        paste(canvas, tinted(g, colour), x + (penx + xo * k) * sx, H - (y + (base_y - yo * k) * sy), clip)
                penx += adv * k

    full = (0, 0, W, H)
    for i in range(1, len(roots) + 1):
        visit(roots[i], 0.0, 0.0, 1.0, 1.0, full)
    canvas.convert("RGB").save(out)
    if assets.missing_glyphs:
        print("    letras que as fontes do jogo não têm:", " ".join(f"U+{ord(c):04X}" for c in assets.missing_glyphs))
        assets.missing_glyphs.clear()
