#!/usr/bin/env python3
"""Empaqueta las ROMs de un juego en un paquete .ARC para la SD de la placa.

Uso:
    python tools/mkarc.py pacman              # roms/pacman/    -> sd/PACMAN.ARC
    python tools/mkarc.py mspacman            # roms/ms-pacman/ -> sd/MSPACMAN.ARC
    python tools/mkarc.py pengo               # roms/pengo/     -> sd/PENGO.ARC
    python tools/mkarc.py puckman | hangly | pacmod | pengoa   (variantes, ROMs en roms/<juego>/)
    python tools/mkarc.py all
    opciones: --romdir DIR  --out DIR  --set pengoja|pengo (solo Pengo)

Copia los .ARC a la raiz (o a una carpeta) de una SD en FAT32. El menu de la
placa los lista y carga el que elijas.

Formato .ARC (195 sectores de 512 bytes = 99 840 bytes):
    sector 0         cabecera
        0   "ARC3"
        4   maquina: 1 = Pac-Man / Ms. Pac-Man, 2 = Pengo, 3 = Galaxian
        5   version del formato (3)
        8   titulo (32 bytes ASCII, relleno con espacios)
    sectores 1-128   programa: 64 KB, tal cual los lee el core desde la PSRAM
        Pengo:  direccion = {M1_n, A14..A0}  (0x0000 opcodes, 0x8000 datos)
        Pac-Man: direccion = {1, A15, A13..A0} (0x8000-0xFFFF)
    sectores 129-144 tiles por columna   -> PSRAM pagina 1  (8 KB; ver tools/gfxconv.py)
    sectores 145-160 tiles por fila      -> PSRAM pagina 2
    sectores 161-176 sprites por columna -> PSRAM pagina 3
    sectores 177-192 sprites por fila    -> PSRAM pagina 4
    sector 193       PROMs: lookup de color (256 B) + ondas del WSG (256 B)
    sector 194       paleta (32 B) + relleno
    (los graficos se leen de la PSRAM durante el barrido; cada pagina son 2 bancos de 4 KB)

Para anadir un juego nuevo con la misma plataforma: una funcion build_<juego>
que devuelva (maquina, titulo, prog64k, tiles8k, sprites8k, lut256, wave256,
pal32) y una entrada en GAMES.

Ms. Pac-Man: el programa se descifra y parchea aqui (init_mspacman() y
mspacman_install_patches() de MAME, driver pacman.cpp, BSD-3), con el overlay
de la placa auxiliar fijo y el salto de error del checksum anulado.
Pengo: el Sega 315-5010 se descifra con la tabla de MAME
(segacrpt_device.cpp, BSD-3), una vista de opcodes y otra de datos.
"""

import argparse
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gfxconv

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SECTOR = 512
N_PROG, N_GFX = 128, 64
TOTAL = 1 + N_PROG + N_GFX + 2


def need(romdir, names, size, crc=None):
    """Lee la primera ROM existente de `names`; comprueba el tamano."""
    if isinstance(names, str):
        names = [names]
    dirs = [romdir] if isinstance(romdir, str) else list(romdir)   # varios: el primero que lo tenga
    for rd in dirs:
        for n in names:
            p = os.path.join(rd, n)
            if os.path.exists(p):
                d = open(p, 'rb').read()
                if len(d) < size:
                    sys.exit('%s: %d bytes, se esperaban %d' % (p, len(d), size))
                if crc is not None and zlib.crc32(d) != crc:
                    print('  AVISO: %s: CRC32 %08X, MAME espera %08X'
                          % (n, zlib.crc32(d), crc))
                return d[:size]
    sys.exit('falta %s en %s' % (' / '.join(names), ' / '.join(dirs)))


# ---------------------------------------------------------------- Pac-Man ---
def pac_image(lo16k, hi8k=None):
    """Imagen de 64 KB: direccion {1, A15, A13..A0}."""
    img = bytearray(0x10000)
    img[0x8000:0xC000] = lo16k                      # A15 = 0
    if hi8k is None:
        img[0xC000:0x10000] = lo16k                 # Pac-Man ignora A15
    else:
        img[0xC000:0xE000] = hi8k                   # 0x8000-0x9FFF
        img[0xE000:0x10000] = hi8k                  # 0xA000-0xBFFF, espejo
    return bytes(img)


def pac_common(romdir, tile='pacman.5e', spr='pacman.5f'):
    tiles = need(romdir, tile, 4096) + bytes(4096)
    sprs = need(romdir, spr, 4096) + bytes(4096)
    lut = need(romdir, ['2s140.4a', '82s126.4a'], 256)   # Crush Roller trae su propia PROM de colores (2s140.4a)
    wave = need(romdir, '82s126.1m', 256)
    p7f = need(romdir, '82s123.7f', 32)
    pal = p7f[:16] + p7f[:16]                       # Pac-Man usa 16 colores
    return tiles, sprs, lut, wave, pal


def pac_variant(romdir, title, prog_names, tile, spr):
    """Juego de la placa de Pac-Man sin cifrar; las PROMs salen de roms/pacman."""
    dirs = [romdir, os.path.join(ROOT, 'roms', 'pacman')]
    prog = b''.join(need(dirs, n, 4096) for n in prog_names)
    t, s, lut, wave, pal = pac_common(dirs, tile, spr)
    return 1, title, pac_image(prog), t, s, lut, wave, pal


def build_puckman(romdir, args):
    return pac_variant(romdir, 'PUCK MAN', ['PUCKMAN.6E', 'PUCKMAN.6F', 'PUCKMAN.6H', 'PUCKMAN.6J'],
                       'PUCKMAN.5E', 'PUCKMAN.5F')


def build_hangly(romdir, args):
    return pac_variant(romdir, 'HANGLY MAN', ['HANGLY.6E', 'HANGLY.6F', 'HANGLY.6H', 'HANGLY.6J'],
                       'HANGLY.5E', 'HANGLY.5F')


def build_pacmod(romdir, args):
    return pac_variant(romdir, 'PAC-MAN (HARDER)', ['PACMANH.6E', 'PACMANH.6F', 'PACMANH.6H', 'PACMANH.6J'],
                       'PACMANH.5E', 'PACMANH.5F')


def pac_variant2k(romdir, title, prog_names, tile_names, spr_names):
    """Variante con ROMs de 2 KB (Crush Roller, Pac-Man japones)."""
    dirs = [romdir, os.path.join(ROOT, 'roms', 'pacman')]
    prog = b''.join(need(dirs, n, 2048) for n in prog_names)
    t, s, lut, wave, pal = pac_common(dirs)
    tiles = b''.join(need(dirs, n, 2048) for n in tile_names) + bytes(4096)
    sprs = b''.join(need(dirs, n, 2048) for n in spr_names) + bytes(4096)
    return 1, title, pac_image(prog), tiles, sprs, lut, wave, pal


def build_pacmanjp(romdir, args):
    return pac_variant2k(romdir, 'PAC-MAN (JAPAN)', ['PRG%d' % i for i in range(1, 9)],
                         ['CHG1', 'CHG2'], ['CHG3', 'CHG4'])


def build_crush(romdir, args):
    # los chips de 2 KB van intercalados (como tp1,tp5a,tp2,tp6... en MAME): 1,5,2,6,3,7,4,8
    return pac_variant2k(romdir, 'CRUSH ROLLER', ['CR%d' % i for i in (1, 5, 2, 6, 3, 7, 4, 8)],
                         ['CRA', 'CRC'], ['CRB', 'CRD'])   # MAME crush2: tpa@0 tpc@800 (tiles), tpb@1000 tpd@1800 (sprites)


def build_pacplus(romdir, args):
    # OJO: los pacplus.6e-6j de roms/pacplus son identicos a los de Pac-Man (no los de Plus)
    return pac_variant(romdir, 'PAC-MAN PLUS (?)',
                       ['pacplus.6E', 'pacplus.6F', 'pacplus.6H', 'pacplus.6J'],
                       'pacplus.5E', 'pacplus.5F')


def build_mspacatk(romdir, args):
    """Ms. Pac-Man Attack: ROMs ya sin cifrar; 1-4 = 0x0000-0x3FFF, 5-6 = overlay 0x8000-0x9FFF."""
    lo = b''.join(need(romdir, 'MSPACATK.%d' % i, 4096) for i in range(1, 5))
    hi = need(romdir, 'MSPACATK.5', 4096) + need(romdir, 'MSPACATK.6', 4096)
    dirs = [romdir, os.path.join(ROOT, 'roms', 'ms-pacman')]
    t, s, lut, wave, pal = pac_common(dirs, '5E', '5F')
    lo = bytearray(lo)
    if bytes(lo[0x301A:0x301C]) == b'\x20\x15':       # test de checksum de arranque
        lo[0x301A:0x301C] = b'\x00\x00'
    return 1, 'MS. PAC-MAN ATTACK', pac_image(bytes(lo), hi), t, s, lut, wave, pal


def build_pacman(romdir, args):
    prog = b''.join(need(romdir, n, 4096) for n in
                    ('pacman.6e', 'pacman.6f', 'pacman.6h', 'pacman.6j'))
    t, s, lut, wave, pal = pac_common(romdir)
    return 1, 'PAC-MAN', pac_image(prog), t, s, lut, wave, pal


def bitswap(val, *bits):
    """bitswap<N>() de MAME: bits[0] es la fuente del bit mas alto."""
    n = len(bits)
    out = 0
    for k, b in enumerate(bits):
        out |= ((val >> b) & 1) << (n - 1 - k)
    return out


MS_PATCHES = [
    (0x0410, 0x8008), (0x08e0, 0x81d8), (0x0a30, 0x8118), (0x0bd0, 0x80d8),
    (0x0c20, 0x8120), (0x0e58, 0x8168), (0x0ea8, 0x8198),
    (0x1000, 0x8020), (0x1008, 0x8010), (0x1288, 0x8098), (0x1348, 0x8048),
    (0x1688, 0x8088), (0x16b0, 0x8188), (0x16d8, 0x80c8), (0x16f8, 0x81c8),
    (0x19a8, 0x80a8), (0x19b8, 0x81a8),
    (0x2060, 0x8148), (0x2108, 0x8018), (0x21a0, 0x81a0), (0x2298, 0x80a0),
    (0x23e0, 0x80e8), (0x2418, 0x8000), (0x2448, 0x8058), (0x2470, 0x8140),
    (0x2488, 0x8080), (0x24b0, 0x8180), (0x24d8, 0x80c0), (0x24f8, 0x81c0),
    (0x2748, 0x8050), (0x2780, 0x8090), (0x27b8, 0x8190), (0x2800, 0x8028),
    (0x2b20, 0x8100), (0x2b30, 0x8110), (0x2bf0, 0x81d0), (0x2cc0, 0x80d0),
    (0x2cd8, 0x80e0), (0x2cf0, 0x81e0), (0x2d60, 0x8160),
]
BOOT5_CRC = 0x8c3e6de6
# test de checksum de arranque: con el overlay fijo fallaria; se anula el salto
MS_FIXED_PATCHES = [(0x301A, b'\x20\x15', b'\x00\x00')]


def build_mspacman(romdir, args):
    rom = bytearray(0x10000)
    for name, base, size in [('pacman.6e', 0x0000, 0x1000), ('pacman.6f', 0x1000, 0x1000),
                             ('pacman.6h', 0x2000, 0x1000), ('pacman.6j', 0x3000, 0x1000),
                             ('u5', 0x8000, 0x800), ('u6', 0x9000, 0x1000),
                             ('u7', 0xb000, 0x1000)]:
        rom[base:base + size] = need(romdir, name, size)
    dbits = (0, 4, 5, 7, 6, 3, 2, 1)
    drom = bytearray(0x10000)
    for i in range(0x1000):
        drom[0x0000 + i] = rom[0x0000 + i]
        drom[0x1000 + i] = rom[0x1000 + i]
        drom[0x2000 + i] = rom[0x2000 + i]
        drom[0x3000 + i] = bitswap(
            rom[0xb000 + bitswap(i, 11, 3, 7, 9, 10, 8, 6, 5, 4, 2, 1, 0)], *dbits)
    for i in range(0x800):
        drom[0x8000 + i] = bitswap(
            rom[0x8000 + bitswap(i, 8, 7, 5, 9, 10, 6, 3, 4, 2, 1, 0)], *dbits)
        drom[0x8800 + i] = bitswap(
            rom[0x9800 + bitswap(i, 3, 7, 9, 10, 8, 6, 5, 4, 2, 1, 0)], *dbits)
        drom[0x9000 + i] = bitswap(
            rom[0x9000 + bitswap(i, 3, 7, 9, 10, 8, 6, 5, 4, 2, 1, 0)], *dbits)
        drom[0x9800 + i] = rom[0x1800 + i]
    for i in range(8):
        for dst, src in MS_PATCHES:
            drom[dst + i] = drom[src + i]
    if zlib.crc32(bytes(drom[0x8000:0x9000])) != BOOT5_CRC:
        sys.exit('el descifrado de u5/u6 no coincide con boot5 de mspacmab')
    for addr, old, new in MS_FIXED_PATCHES:
        if bytes(drom[addr:addr + len(old)]) != old:
            sys.exit('parche 0x%04X: bytes inesperados' % addr)
        drom[addr:addr + len(new)] = new
    t, s, lut, wave, pal = pac_common(romdir, '5e', '5f')
    return 1, 'MS. PAC-MAN', pac_image(bytes(drom[0:0x4000]), bytes(drom[0x8000:0xA000])), \
        t, s, lut, wave, pal


# ------------------------------------------------------------------ Pengo ---
PENGO_SETS = {
    'pengoja': [('ep1689c.8', 0xF37066A8), ('ep1690b.7', 0xBAF48143),
                ('ep1691b.15', 0xADF0EBA0), ('ep1692b.14', 0xA086D60F),
                ('ep1693b.21', 0xB72084EC), ('ep1694b.20', 0x94194A89),
                ('ep5118b.32', 0xAF7B12C4), ('ep5119c.31', 0x933950FE)],
    'pengo': [('epr-5128.ic8', 0x3DFEB20E), ('epr-5129.ic7', 0x1DB341BD),
              ('epr-5130.ic15', 0x7C2842D5), ('epr-5131a.ic14', 0x6E3C1F2F),
              ('epr-5132.ic21', 0x95F354FF), ('epr-5133.ic20', 0x0FDB04B8),
              ('epr-5134.ic32', 0xE5920728), ('epr-5135a.ic31', 0x13DE47ED)],
}
CONV_5010 = [
    (0xA0, 0x80, 0xA8, 0x88), (0x28, 0xA8, 0x08, 0x88),
    (0x28, 0xA8, 0x08, 0x88), (0xA0, 0x80, 0xA8, 0x88),
    (0xA0, 0x80, 0x20, 0x00), (0xA0, 0x80, 0x20, 0x00),
    (0x08, 0x28, 0x88, 0xA8), (0xA0, 0x80, 0xA8, 0x88),
    (0x08, 0x00, 0x88, 0x80), (0x28, 0xA8, 0x08, 0x88),
    (0xA0, 0x80, 0x20, 0x00), (0x08, 0x00, 0x88, 0x80),
    (0xA0, 0x80, 0x20, 0x00), (0xA0, 0x80, 0x20, 0x00),
    (0xA0, 0x80, 0x20, 0x00), (0x00, 0x08, 0x20, 0x28),
    (0x88, 0x80, 0x08, 0x00), (0xA0, 0x80, 0x20, 0x00),
    (0x88, 0x80, 0x08, 0x00), (0x00, 0x08, 0x20, 0x28),
    (0x08, 0x28, 0x88, 0xA8), (0x08, 0x28, 0x88, 0xA8),
    (0xA0, 0x80, 0xA8, 0x88), (0xA0, 0x80, 0x20, 0x00),
    (0x08, 0x00, 0x88, 0x80), (0x88, 0x80, 0x08, 0x00),
    (0x00, 0x08, 0x20, 0x28), (0x88, 0x80, 0x08, 0x00),
    (0x08, 0x28, 0x88, 0xA8), (0x08, 0x28, 0x88, 0xA8),
    (0x08, 0x00, 0x88, 0x80), (0xA0, 0x80, 0x20, 0x00),
]


def sega_dec(addr, src, opcode):
    row = (addr & 1) | ((addr >> 4) & 1) << 1 | ((addr >> 8) & 1) << 2 \
        | ((addr >> 12) & 1) << 3
    col = ((src >> 3) & 1) | ((src >> 5) & 1) << 1
    xorval = 0
    if src & 0x80:
        col = 3 - col
        xorval = 0xA8
    t = CONV_5010[2 * row + (0 if opcode else 1)]
    return (src & ~0xA8 & 0xFF) | (t[col] ^ xorval)


PENGOA_FILES = ['PENGO.U8', 'PENGO.U7', 'PENGO.U15', 'PENGO.U14',
                'PENGO.U21', 'PENGO.U20', 'PENGO.U32', 'PENGO.U31']


def build_pengoa(romdir, args):
    """Pengo set 2 (sin cifrar; mismos CRC que 'epr-5128.ic8'...); PROMs de roms/pengo."""
    dirs = [romdir, os.path.join(ROOT, 'roms', 'pengo')]
    raw = b''.join(need(dirs, n, 0x1000) for n in PENGOA_FILES)
    print('  set Pengo: pengoa (sin cifrar)')
    g0 = need(dirs, ['PENGO.U92', 'ep1640.92'], 8192, 0xD7EEC6CD)
    g1 = need(dirs, ['PENGO.105', 'ep1695.105'], 8192, 0x5BFD26E9)
    pal = need(dirs, ['pr1633.78'], 32, 0x3A5844EC)
    lut = need(dirs, ['pr1634.88'], 256)
    wave = need(dirs, ['pr1635.51'], 256, 0xC29DEA27)
    return 2, 'PENGO (SET 2)', raw + raw, g0[:4096] + g1[:4096], g0[4096:] + g1[4096:], lut, wave, pal


def build_pengo(romdir, args):
    setname = args.set
    for cand in ([setname] if setname else ['pengoja', 'pengo']):
        files = PENGO_SETS[cand]
        if all(os.path.exists(os.path.join(romdir, n)) for n, _ in files):
            setname = cand
            break
    else:
        sys.exit('no se encuentra un set de Pengo completo en %s' % romdir)
    raw = b''.join(need(romdir, n, 0x1000, crc) for n, crc in PENGO_SETS[setname])
    if setname == 'pengoja':
        ops = bytes(sega_dec(a, raw[a], True) for a in range(0x8000))
        dat = bytes(sega_dec(a, raw[a], False) for a in range(0x8000))
    else:
        ops = dat = raw
    print('  set Pengo: %s' % setname)
    g0 = need(romdir, ['ep1640.92', 'epr-1640.ic92'], 8192, 0xD7EEC6CD)
    g1 = need(romdir, ['ep1695.105', 'epr-1695.ic105'], 8192, 0x5BFD26E9)
    pal = need(romdir, ['pr1633.78', 'pr1633.ic78'], 32, 0x3A5844EC)
    lut = need(romdir, ['pr1634.88', 'pr1634.ic88'], 256)
    wave = need(romdir, ['pr1635.51', 'pr1635.ic51'], 256, 0xC29DEA27)
    return 2, 'PENGO', ops + dat, g0[:4096] + g1[:4096], g0[4096:] + g1[4096:], lut, wave, pal


# ----------------------------------------------------------------- Galaxian ---
def build_galaxian(romdir, args):
    """Galaxian (maquina 3). Los gráficos se reordenan al formato 2bpp que lee arc_render.

    Fuente: 1h.bin (plano 1, MSB) y 1k.bin (plano 0): 256 tiles de 8 bytes y 64 sprites
    de 32 bytes (4 cuartos de 8 bytes: x0-7/y0-7, x8-15/y0-7, x0-7/y8-15, x8-15/y8-15).
    El bit 7-x de cada byte es el pixel x.
    """
    prog = b''.join(need(romdir, n, 2048, crc) for n, crc in [
        ('galmidw.u', 0x745E2D61), ('galmidw.v', 0x9C999A40), ('galmidw.w', 0xB5894925),
        ('galmidw.y', 0x6B3CA10B), ('7l', 0x1B933207)])
    p1 = need(romdir, '1h.bin', 2048, 0x39FB43A4)
    p0 = need(romdir, '1k.bin', 2048, 0x7E3F56A2)
    prom = need(romdir, '6l.bpr', 32, 0xC3AC9467)
    return _gal_pack(prog, p1, p0, prom, 3, 'GALAXIAN')


def _gal_pack(prog, p1, p0, prom, machine, title):

    def pixel(off, x, y):                       # off = byte de la fila y del cuarto; x 0..7
        return (((p1[off + y] >> (7 - x)) & 1) << 1) | ((p0[off + y] >> (7 - x)) & 1)

    def pack4(vals):                            # 4 pixeles -> byte {hi(3..0), lo(3..0)} de arc_render
        b = 0
        for k, v in enumerate(vals):            # k = x & 3
            b |= ((v >> 1) & 1) << (7 - k) | (v & 1) << (3 - k)
        return b

    tiles = bytearray(8192)
    for c in range(len(p1) // 8):
        for y in range(8):
            for half in (0, 1):                 # half 0: x 0..3 (byte +8); half 1: x 4..7 (byte +0)
                px = [pixel(c * 8, half * 4 + k, y) for k in range(4)]
                tiles[c * 16 + (8 if half == 0 else 0) + y] = pack4(px)
    sprs = bytearray(8192)
    for c in range(len(p1) // 32):
        for ly in range(16):
            yb = ly if ly < 8 else ly + 24
            for q in range(4):                  # q = lx // 4
                xb = {0: 8, 1: 16, 2: 24, 3: 0}[q]
                vals = []
                for k in range(4):
                    x = q * 4 + k
                    quarter = c * 32 + (8 if x >= 8 else 0) + (16 if ly >= 8 else 0)
                    vals.append(pixel(quarter, x % 8, ly % 8))
                sprs[c * 64 + xb + yb] = pack4(vals)
    # lookup: {ct(0), color(4:0), pixel} -> indice de paleta {color(2), color(1:0), pixel};
    # el pixel 0 es transparente (indice 0 = negro)
    lut = bytearray(256)
    for col in range(32):
        for pix in range(4):
            c = col & 7
            lut[col * 4 + pix] = 0 if pix == 0 else ((c >> 2) << 4) | ((c & 3) << 2) | pix
    return machine, title, pac_image(prog.ljust(0x4000, b'\0')), bytes(tiles), bytes(sprs), \
        bytes(lut), bytes(256), prom


def mooncrst_decode(raw):
    """Descifrado del programa de Moon Cresta (deducido comparando con la memoria que ve MAME):
    el byte de direccion par cambia el bit 2 por b6^b1 y el 6 por b5^b2; el de direccion impar, al reves."""
    out = bytearray(len(raw))
    for i, b in enumerate(raw):
        x = b & ~0x44
        b1, b2, b5, b6 = (b >> 1) & 1, (b >> 2) & 1, (b >> 5) & 1, (b >> 6) & 1
        if i & 1:
            x |= ((b5 ^ b2) << 2) | ((b6 ^ b1) << 6)
        else:
            x |= ((b6 ^ b1) << 2) | ((b5 ^ b2) << 6)
        out[i] = x
    return bytes(out)


def build_mooncrst(romdir, args):
    """Moon Cresta (maquina 3 con la variante de Moon Cresta: byte de maquina 7).
    Programa cifrado de 16 KB; graficos de 4 ROMs: planos {mcs_b, mcs_d} (MSB) y {mcs_a, mcs_c} (LSB), 512 tiles.
    (mcs_a/mcs_b: se usan los de las copias comunes, 4E79FF6B/528DA705, no los originales 631EBB5A/FB0F1F81.)"""
    prog = mooncrst_decode(b''.join(need(romdir, 'mc%d' % i, 2048) for i in range(1, 9)))
    p1 = need(romdir, 'mcs_b', 2048, 0xFB0F1F81) + need(romdir, 'mcs_d', 2048, 0x13932A15)
    p0 = need(romdir, 'mcs_a', 2048, 0x631EBB5A) + need(romdir, 'mcs_c', 2048, 0x24CFD145)
    prom = need(romdir, 'mmi6331.6l', 32, 0x6A0C7D87)
    return _gal_pack(prog, p1, p0, prom, 7, 'MOON CRESTA')



# ------------------------------------------------------------ Jr. Pac-Man ---
# Las PALs de cifrado alteran los bits 0, 2 y 7 del programa; MAME (jrpacman.cpp, init_jrpacman) lo descifra con
# esta tabla de (cantidad de bytes, valor XOR) recorriendo los 64 KB en orden de direccion.
JR_XOR = [
    (0x00C1, 0x00), (0x0002, 0x80), (0x0004, 0x00), (0x0006, 0x80), (0x0003, 0x00),
    (0x0002, 0x80), (0x0009, 0x00), (0x0004, 0x80), (0x9968, 0x00), (0x0001, 0x80),
    (0x0002, 0x00), (0x0001, 0x80), (0x0009, 0x00), (0x0002, 0x80), (0x0009, 0x00),
    (0x0001, 0x80), (0x00AF, 0x00), (0x000E, 0x04), (0x0002, 0x00), (0x0004, 0x04),
    (0x001E, 0x00), (0x0001, 0x80), (0x0002, 0x00), (0x0001, 0x80), (0x0002, 0x00),
    (0x0002, 0x80), (0x0009, 0x00), (0x0002, 0x80), (0x0009, 0x00), (0x0002, 0x80),
    (0x0083, 0x00), (0x0001, 0x04), (0x0001, 0x01), (0x0001, 0x00), (0x0002, 0x05),
    (0x0001, 0x00), (0x0003, 0x04), (0x0003, 0x01), (0x0002, 0x00), (0x0001, 0x04),
    (0x0003, 0x01), (0x0003, 0x00), (0x0003, 0x04), (0x0001, 0x01), (0x002E, 0x00),
    (0x0078, 0x01), (0x0001, 0x04), (0x0001, 0x05), (0x0001, 0x00), (0x0001, 0x01),
    (0x0001, 0x04), (0x0002, 0x00), (0x0001, 0x01), (0x0001, 0x04), (0x0002, 0x00),
    (0x0001, 0x01), (0x0001, 0x04), (0x0002, 0x00), (0x0001, 0x01), (0x0001, 0x04),
    (0x0001, 0x05), (0x0001, 0x00), (0x0001, 0x01), (0x0001, 0x04), (0x0002, 0x00),
    (0x0001, 0x01), (0x0001, 0x04), (0x0002, 0x00), (0x0001, 0x01), (0x0001, 0x04),
    (0x0001, 0x05), (0x0001, 0x00), (0x01B0, 0x01), (0x0001, 0x00), (0x0002, 0x01),
    (0x00AD, 0x00), (0x0031, 0x01), (0x005C, 0x00), (0x0005, 0x01), (0x604E, 0x00),
]


def build_jrpacman(romdir, args):
    """Jr. Pac-Man (maquina 1 + bit de variante = byte 5). Programa en 0000-3FFF y 8000-DFFF (descifrado aqui);
    las 5 PROMs: paleta = 9e (nibble bajo) + 9f (nibble alto), lookup = 9p, onda = 7p."""
    img = bytearray(0x10000)
    for name, base in (('jrp8d.8d', 0x0000), ('jrp8e.8e', 0x2000), ('jrp8h.8h', 0x8000),
                       ('jrp8j.8j', 0xA000), ('jrp8k.8k', 0xC000)):
        img[base:base + 0x2000] = need(romdir, name, 0x2000)
    a = 0
    for count, val in JR_XOR:
        for j in range(count):
            img[a + j] ^= val
        a += count
    assert a == 0x10000
    tiles = need(romdir, 'jrp2c.2c', 8192)
    sprs = need(romdir, 'jrp2e.2e', 8192)
    lo = need(romdir, 'a290-27axv-bxhd.9e', 256)
    hi = need(romdir, 'a290-27axv-cxhd.9f', 256)
    pal = bytes(((hi[i] & 15) << 4) | (lo[i] & 15) for i in range(32))
    lut = bytes(b & 15 for b in need(romdir, 'a290-27axv-axhd.9p', 256))
    wave = need(romdir, 'a290-27axv-dxhd.7p', 256)
    return 5, 'JR. PAC-MAN', bytes(img), tiles, sprs, lut, wave, pal


def build_invaders(romdir, args):
    """Space Invaders (Taito/Midway, 8080): maquina 2 + bit de variante = byte 6. ROM de 8 KB en 0000-1FFF.
    Sin graficos ni PROMs (video de mapa de bits)."""
    img = bytearray(0x10000)
    for name, base, crc in (('invaders.h', 0x0000, 0x734F5AD8), ('invaders.g', 0x0800, 0x6BFACA4A),
                            ('invaders.f', 0x1000, 0x0CCEAD96), ('invaders.e', 0x1800, 0x14E538B0)):
        img[base:base + 0x800] = need(romdir, name, 0x800, crc)
    import mkinvsnd
    blob, _ = mkinvsnd.layout()
    img[mkinvsnd.BASE0:mkinvsnd.BASE0 + len(blob)] = blob
    return 6, 'SPACE INVADERS', bytes(img), bytes(8192), bytes(8192), bytes(256), bytes(256), bytes(32)


GAMES = {
    'pacman':   (build_pacman,   'pacman',    'PACMAN.ARC'),
    'mspacman': (build_mspacman, 'ms-pacman', 'MSPACMAN.ARC'),
    'pengo':    (build_pengo,    'pengo',     'PENGO.ARC'),
    'puckman':  (build_puckman,  'puckman',   'PUCKMAN.ARC'),
    'hangly':   (build_hangly,   'hangly',    'HANGLY.ARC'),
    'pacmod':   (build_pacmod,   'pacmod',    'PACMOD.ARC'),
    'pengoa':   (build_pengoa,   'pengoa',    'PENGOA.ARC'),
    'galaxian': (build_galaxian, 'galaxian',  'GALAXIAN.ARC'),
    'mooncrst': (build_mooncrst, 'mooncrst',  'MOONCRST.ARC'),
    'pacmanjp': (build_pacmanjp, 'pacmanjp',  'PACMANJP.ARC'),
    'crush':    (build_crush,    'crush',     'CRUSH.ARC'),
    'pacplus':  (build_pacplus,  'pacplus',   'PACPLUS.ARC'),
    'mspacatk': (build_mspacatk, 'mspacatk',  'MSPACATK.ARC'),
    'jrpacman': (build_jrpacman, 'jrpacman',  'JRPACMAN.ARC'),
    'invaders': (build_invaders, 'invaders',  'INVADERS.ARC'),
}


def pack(machine, title, prog, tiles, sprs, lut, wave, pal):
    assert len(prog) == 0x10000 and len(tiles) == 8192 and len(sprs) == 8192
    assert len(lut) == 256 and len(wave) == 256 and len(pal) == 32
    hdr = bytearray(SECTOR)
    hdr[0:4] = b'ARC3'
    hdr[4] = machine
    hdr[5] = 3
    hdr[8:40] = title.encode('ascii').ljust(32, b' ')
    last = bytearray(SECTOR)
    last[0:32] = pal
    out = bytes(hdr) + prog + gfxconv.gfx_image(tiles, sprs) + lut + wave + bytes(last)
    assert len(out) == TOTAL * SECTOR, len(out)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('game', choices=sorted(GAMES) + ['all'])
    ap.add_argument('--romdir', default=None)
    ap.add_argument('--out', default=os.path.join(ROOT, 'sd'))
    ap.add_argument('--set', default=None, help='set de Pengo: pengoja o pengo')
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    todo = sorted(GAMES) if args.game == 'all' else [args.game]
    for g in todo:
        fn, rdir, outname = GAMES[g]
        romdir = args.romdir or os.path.join(ROOT, 'roms', rdir)
        print('%s <- %s' % (outname, romdir))
        data = pack(*fn(romdir, args))
        path = os.path.join(args.out, outname)
        open(path, 'wb').write(data)
        print('  %s: %d bytes, CRC32 %08X' % (path, len(data), zlib.crc32(data)))


if __name__ == '__main__':
    main()
