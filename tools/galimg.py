#!/usr/bin/env python3
"""Dibuja un volcado de la simulacion (M/V/C/A/X) de Galaxian en un PNG, como lo haria
arc_render: tiles con scroll por columna, sprites y balas.  Uso: galimg.py volcado.txt X.ARC salida.png"""
import sys, struct, zlib

d = {}
for ln in open(sys.argv[1]):
    k, _, v = ln.strip().partition(' ')
    d[k] = v
arc = open(sys.argv[2], 'rb').read()
tiles = arc[512 + 65536: 512 + 65536 + 8192]
sprs = arc[512 + 65536 + 8192: 512 + 65536 + 16384]
prom = arc[512 + 65536 + 16384 + 512: 512 + 65536 + 16384 + 512 + 32]
vram = bytes.fromhex(d['V'])
obj = bytes.fromhex(d['C'])[:256]      # 0x5800-0x58FF llega como 0x400-0x4FF


def rgb(c):
    r = 0x21 * (c & 1) + 0x47 * ((c >> 1) & 1) + 0x97 * ((c >> 2) & 1)
    g = 0x21 * ((c >> 3) & 1) + 0x47 * ((c >> 4) & 1) + 0x97 * ((c >> 5) & 1)
    b = 0x51 * ((c >> 6) & 1) + 0xAE * ((c >> 7) & 1)
    return (r, g, b)


def pix(buf, off, x4):                      # 2 bpp del formato arc_render
    b = buf[off]; k = 3 - x4
    return (((b >> (4 + k)) & 1) << 1) | ((b >> k) & 1)


W, H = 256, 224                              # x nativa, y nativa
img = [[(0, 0, 0)] * W for _ in range(H)]
col_of = lambda c: (obj[2 * c + 1] & 7)
for y in range(H):
    for x in range(W):
        col = x // 8
        yy = (y + 16 + obj[2 * col]) & 255
        code = vram[(yy // 8) * 32 + col]
        xx = x % 8
        p = pix(tiles, code * 16 + (8 if xx < 4 else 0) + (yy % 8), xx & 3)
        if p:
            img[y][x] = rgb(prom[col_of(col) * 4 + p])
# balas
for k in range(8):
    by = 255 - obj[0x60 + 4 * k + 1]
    bx = 255 - obj[0x60 + 4 * k + 3]
    if 16 <= by <= 239:
        for i in range(1, 5):
            if 0 <= bx - i < 256:
                img[by - 16][bx - i] = (0xEF, 0xEF, 0x00) if k == 7 else (0xEF, 0xEF, 0xEF)
# sprites (7 primero, 0 encima)
for s in range(7, -1, -1):
    b = obj[0x40 + 4 * s: 0x44 + 4 * s]
    sx = (b[3] + 1) & 255
    sy = (240 - b[0]) & 255
    if s < 3:
        sy = (sy + 1) & 255
    code, fx, fy, col = b[1] & 63, b[1] & 64, b[1] & 128, b[2] & 7
    for ly in range(16):
        for lx in range(16):
            lxf = 15 - lx if fx else lx
            lyf = 15 - ly if fy else ly
            xb = {0: 8, 1: 16, 2: 24, 3: 0}[lxf // 4]
            yb = lyf if lyf < 8 else lyf + 24
            p = pix(sprs, code * 64 + xb + yb, lxf % 4)
            X, Y = sx + lx, sy + ly - 16
            if p and X >= 17 and X < 256 and 0 <= Y < 224:
                img[Y][X] = rgb(prom[col * 4 + p])
# ROT90: la imagen "de pie" tiene x nativa hacia abajo e y nativa hacia la izquierda
out = [[img[H - 1 - r][c] for r in range(H)] for c in range(W)]   # filas = x, columnas = y invertida
S = 2
rows = []
for r in out:
    line = b''.join(bytes(p) * S for p in r)
    rows += [b'\x00' + line] * S
raw = b''.join(rows)
w, h = H * S, W * S
def chunk(t, dat): return struct.pack('>I', len(dat)) + t + dat + struct.pack('>I', zlib.crc32(t + dat) & 0xFFFFFFFF)
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + \
      chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
open(sys.argv[3], 'wb').write(png)
print('ok', w, h, 'sprites:', [list(obj[0x40 + 4 * s:0x44 + 4 * s]) for s in range(8)][:3])
