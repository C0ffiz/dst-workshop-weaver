"""Nomes globais que um arquivo Lua usa, lidos do código compilado (Lua 5.1).

Pega o que só aparece quando alguém clica: `local lista = K.list(... lista:Set() ...)`
compila, mas dentro da função `lista` é um global que não existe, e o strict.lua do jogo
fecha tudo.
"""
import struct


def globals_of(code: bytes):
    """[(nome, linha, escreve)] de um string.dump"""
    size_t = code[8]
    pos = 12
    out = []

    def take(fmt):
        nonlocal pos
        v = struct.unpack_from("<" + fmt, code, pos)[0]
        pos += struct.calcsize("<" + fmt)
        return v

    def text():
        nonlocal pos
        n = take("Q" if size_t == 8 else "I")
        s = code[pos:pos + max(0, n - 1)]
        pos += n
        return s.decode("utf-8", "replace")

    def function():
        nonlocal pos
        text()
        take("i"), take("i")
        pos += 4
        ops = [take("I") for _ in range(take("i"))]
        consts = []
        for _ in range(take("i")):
            kind = take("B")
            consts.append(None if kind == 0 else take("B") if kind == 1 else take("d") if kind == 3 else text())
        for _ in range(take("i")):
            function()
        lines = [take("i") for _ in range(take("i"))]
        for _ in range(take("i")):
            text(), take("i"), take("i")
        for _ in range(take("i")):
            text()
        for i, op in enumerate(ops):
            if op & 63 in (5, 7):  # GETGLOBAL, SETGLOBAL
                out.append((consts[op >> 14], lines[i], op & 63 == 7))

    function()
    return out
