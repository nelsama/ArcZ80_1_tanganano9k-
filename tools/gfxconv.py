#!/usr/bin/env python3
"""Reorganiza las ROMs de graficos (formato de arc_render antes de pasar a la PSRAM) en las cuatro
tablas que lee el renderizador por la PSRAM, palabra de 16 bits little-endian:

  tiles columna  (bank, code, x 0..7)   : 1 palabra, pixel y (0..7) en los bits 2y+1:2y   -> 8 KB
  tiles fila     (bank, code, y 0..7)   : 1 palabra, pixel x (0..7) en los bits 2x+1:2x   -> 8 KB
  sprites columna (bank, code6, x 0..15): 2 palabras (y 0..7, y 8..15), pixel y en 2(y%8)+1:..  -> 8 KB
  sprites fila    (bank, code6, y 0..15): 2 palabras (x 0..7, x 8..15)                       -> 8 KB

El pixel es el que daba el hardware anterior: pix2(byte, x%4) con
  tile:   byte = rom[bank<<12 | code<<4 | (not x(2))<<3 | y]
  sprite: byte = rom[bank<<12 | code6<<6 | (xb + yb)], xb = {0:8, 1:16, 2:24, 3:0}[x//4], yb = y if y<8 else y+24
  pix2(b, xx) = b(4+k) & b(k), k = 3 - xx
"""


def pix2(b, xx):
    k = 3 - xx
    return (((b >> (4 + k)) & 1) << 1) | ((b >> k) & 1)


def tile_px(rom, bank, code, x, y):
    return pix2(rom[(bank << 12) | (code << 4) | ((((x >> 2) & 1) ^ 1) << 3) | y], x & 3)


def spr_px(rom, bank, code, x, y):
    xb = {0: 8, 1: 16, 2: 24, 3: 0}[x >> 2]
    yb = y if y < 8 else y + 24
    return pix2(rom[(bank << 12) | (code << 6) | (xb + yb)], x & 3)


def _word(px):
    w = 0
    for i, p in enumerate(px):
        w |= p << (2 * i)
    return w


def tiles(rom, by_col):
    out = bytearray()
    for bank in range(2):
        for code in range(256):
            for k in range(8):
                if by_col:
                    px = [tile_px(rom, bank, code, k, y) for y in range(8)]
                else:
                    px = [tile_px(rom, bank, code, x, k) for x in range(8)]
                w = _word(px)
                out += bytes((w & 255, w >> 8))
    return bytes(out)


def sprites(rom, by_col):
    out = bytearray()
    for bank in range(2):
        for code in range(64):
            for k in range(16):
                for half in range(2):
                    if by_col:
                        px = [spr_px(rom, bank, code, k, half * 8 + y) for y in range(8)]
                    else:
                        px = [spr_px(rom, bank, code, half * 8 + x, k) for x in range(8)]
                    w = _word(px)
                    out += bytes((w & 255, w >> 8))
    return bytes(out)


def gfx_image(tile_rom, spr_rom):
    """4 x 8 KB: tiles columna, tiles fila, sprites columna, sprites fila."""
    return tiles(tile_rom, True) + tiles(tile_rom, False) + sprites(spr_rom, True) + sprites(spr_rom, False)


def write_gfx_txt(tile_rom, spr_rom, path):
    """Imagen para sim/gfx_model.vhd: una palabra (4 hex) por linea."""
    im = gfx_image(tile_rom, spr_rom)
    with open(path, 'w') as f:
        for i in range(0, len(im), 2):
            f.write('%02x%02x\n' % (im[i + 1], im[i]))


# ---- inversa: de las tablas por columna al formato de bytes anterior (herramientas de depuracion) ----
def _setpix(rom, idx, xx, v):
    k = 3 - (xx & 3)
    rom[idx] = (rom[idx] & ~((1 << k) | (1 << (4 + k)))) | ((v & 1) << k) | (((v >> 1) & 1) << (4 + k))


def old_roms(gfx):
    """(tiles8k, sprites8k) en el formato de bytes de arc_render anterior, desde las paginas por columna."""
    tr = bytearray(8192)
    sr = bytearray(8192)
    for bank in range(2):
        for code in range(256):
            for x in range(8):
                o = ((bank * 256 + code) * 8 + x) * 2
                w = gfx[o] | (gfx[o + 1] << 8)
                for y in range(8):
                    _setpix(tr, (bank << 12) | (code << 4) | ((((x >> 2) & 1) ^ 1) << 3) | y, x, (w >> (2 * y)) & 3)
    base = 16384
    for bank in range(2):
        for code in range(64):
            for x in range(16):
                for half in range(2):
                    o = base + (((bank * 64 + code) * 16 + x) * 2 + half) * 2
                    w = gfx[o] | (gfx[o + 1] << 8)
                    for yy in range(8):
                        y = half * 8 + yy
                        xb = {0: 8, 1: 16, 2: 24, 3: 0}[x >> 2]
                        yb = y if y < 8 else y + 24
                        _setpix(sr, (bank << 12) | (code << 6) | (xb + yb), x, (w >> (2 * yy)) & 3)
    return bytes(tr), bytes(sr)


def arc_gfx(arc):
    """Desde un .ARC3: (tiles8k, sprites8k, lookup256, ondas256, paleta32) en el formato de bytes anterior."""
    G = 512 + 65536
    t, s = old_roms(arc[G:G + 32768])
    P = G + 32768
    return t, s, arc[P:P + 256], arc[P + 256:P + 512], arc[P + 512:P + 544]
