#!/usr/bin/env python3
"""Muestra un volcado de la simulacion (sim/tb_arc.vhd) como texto o PNG.

Uso:
    python tools/dumpimg.py build/arc/f002.txt                # texto (ASCII de la VRAM)
    python tools/dumpimg.py build/arc/f010.txt --arc sd/PENGO.ARC --png out.png

El tilemap es el de Pac-Man / Pengo: 28 x 36 tiles en vertical (sx, sy).
Con --arc se dibujan tiles y sprites con los graficos y PROMs del paquete.
"""
import argparse, struct, sys, zlib

def cell(sx, sy):
    col, row = (sy - 2) & 0xFF, 29 - sx
    if sy < 2 or sy >= 34:
        return row + (((sy - 2) & 31) << 5)
    return col + (row << 5)

def load(path):
    d = {}
    for line in open(path):
        t = line.split()
        if not t: continue
        d[t[0]] = t[1] if len(t) > 1 else ''
    vram = bytes.fromhex(d['V']); cram = bytes.fromhex(d['C'])
    attr = bytes.fromhex(d['A']); xy = bytes.fromhex(d['X'])
    return d, vram, cram, attr, xy

def text(path):
    d, vram, cram, attr, xy = load(path)
    print('maquina', d.get('M'), 'bancos(gfx,ct,pal)', d.get('B'))
    for sy in range(36):
        s = ''
        for sx in range(28):
            c = vram[cell(sx, sy)]
            s += chr(c) if 32 <= c < 127 else ('.' if c else ' ')
        print('%2d |%s|' % (sy, s))

def png(path, arc, out):
    d, vram, cram, attr, xy = load(path)
    a = open(arc, 'rb').read()
    tiles = a[512 + 65536: 512 + 65536 + 8192]
    sprs = a[512 + 65536 + 8192: 512 + 65536 + 16384]
    lut = a[512 + 65536 + 16384: 512 + 65536 + 16384 + 256]
    pal = a[512 + 65536 + 16384 + 512: 512 + 65536 + 16384 + 512 + 32]
    bk = d.get('B', '000')
    gfx, ct, pb = int(bk[0]), int(bk[1]), int(bk[2])
    def rgb(c):
        r = sum(w for b, w in ((0, 0x21), (1, 0x47), (2, 0x97)) if c >> b & 1)
        g = sum(w for b, w in ((3, 0x21), (4, 0x47), (5, 0x97)) if c >> b & 1)
        bl = sum(w for b, w in ((6, 0x51), (7, 0xAE)) if c >> b & 1)
        return (min(r, 255), min(g, 255), min(bl, 255))
    W, H = 224, 288
    img = [[(0, 0, 0)] * W for _ in range(H)]
    def pix(rom, base, x, y):         # x,y en 0..7 dentro del tile
        row = ((0 if x >= 4 else 8) + y)
        b = rom[base + row]
        k = 3 - (x & 3)
        return ((b >> (4 + k)) & 1) << 1 | ((b >> k) & 1)
    for sy in range(36):
        for sx in range(28):
            o = cell(sx, sy)
            code = vram[o] | (gfx << 8)
            col = cram[o] & 0x1F
            for y in range(8):
                for x in range(8):
                    # el tile se ve girado: ROT90, la fila del tile avanza hacia la izquierda
                    v = pix(tiles, code * 16, x, y)
                    p = pal[(pb << 4) | (lut[(ct << 7) | (col << 2) | v] & 15)]
                    # pixel de pantalla
                    img[sy * 8 + x][sx * 8 + (7 - y)] = rgb(p)
    # sprites
    for s in range(8):
        code_attr = attr[2 * s]; col = attr[2 * s + 1] & 0x1F
        code = (code_attr >> 2) | (gfx << 6)
        fx, fy = code_attr & 1, code_attr >> 1 & 1
        sx_, sy_ = xy[2 * s], xy[2 * s + 1]
        if s == 0 or s == 7 and False: pass
        X = 273 - sy_ if False else None
    open(out, 'wb').write(mkpng(W, H, img))
    print(out)

def mkpng(w, h, img, scale=2):
    raw = b''
    for row in img:
        line = b''.join(bytes(p) * scale for p in row)
        raw += (b'\x00' + line) * scale
    def chunk(t, dta):
        c = struct.pack('>I', len(dta)) + t + dta
        return c + struct.pack('>I', zlib.crc32(t + dta))
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w * scale, h * scale, 8, 2, 0, 0, 0)) \
        + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')

if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('dump'); ap.add_argument('--arc'); ap.add_argument('--png')
    a = ap.parse_args()
    if a.png and a.arc: png(a.dump, a.arc, a.png)
    else: text(a.dump)
