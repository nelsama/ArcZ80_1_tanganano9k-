#!/usr/bin/env python3
"""Comprueba el volcado de la PSRAM de la simulacion (build/psram_dump.bin) tras cargar un juego:
paginas 0-4 = programa y graficos del .ARC; paginas 5-6 = fuente del menu (menu.c, init_gfx).
Uso: chk_psram.py X.ARC [volcado]"""
import re, sys, os
arc = open(sys.argv[1], 'rb').read()
dump = open(sys.argv[2] if len(sys.argv) > 2 else 'build/psram_dump.bin', 'rb').read()
ok = True
def cmp(name, exp, got):
    global ok
    bad = sum(1 for a, b in zip(exp, got) if a != b)
    print('%-28s %5d bytes, distintos %d' % (name, len(exp), bad))
    if bad: ok = False
cmp('programa (pagina 0)', arc[512:512 + 65536], dump[0:65536])
G = 512 + 65536
for k, n in enumerate(('tiles columna', 'tiles fila', 'sprites columna', 'sprites fila')):
    cmp('%s (pagina %d)' % (n, k + 1), arc[G + 8192 * k:G + 8192 * (k + 1)], dump[0x10000 * (k + 1):0x10000 * (k + 1) + 8192])
# fuente del menu
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'menu', 'menu.c')).read()
m = re.search(r'font5x7\[64\]\[5\] = \{(.*?)\n\};', src, re.S)
nums = [int(x, 0) for x in re.findall(r'0x[0-9A-Fa-f]+|\b\d+\b', re.sub(r'//.*', '', m.group(1)))]
assert len(nums) == 64 * 5, len(nums)
font = [nums[i * 5:(i + 1) * 5] for i in range(64)]
def pix(c, xx, yy):
    if c < 32 or not (2 <= yy <= 6) or xx >= 7: return 0
    return (font[c - 32][6 - yy] >> xx) & 1
for pg, col in ((5, True), (6, False)):
    exp = bytearray()
    for c in range(96):
        for k in range(8):
            w = 0
            for j in range(8):
                xx, yy = (k, j) if col else (j, k)
                w |= pix(c, xx, yy) << (2 * j)
            exp += bytes((w & 255, w >> 8))
    cmp('fuente menu pagina %d' % pg, bytes(exp), dump[0x10000 * pg:0x10000 * pg + len(exp)])
print('OK' if ok else 'FALLO')
sys.exit(0 if ok else 1)
