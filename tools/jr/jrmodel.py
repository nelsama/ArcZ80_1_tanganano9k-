# Modelo de referencia de Jr. Pac-Man (segun pacman_v.cpp / jrpacman.cpp de MAME 0.289): estado -> imagen 288x224
import sys, os, struct
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
ARC = os.path.join(ROOT, 'sd', 'JRPACMAN.ARC')

def load_roms(path=ARC):
    """Formato del .ARC: graficos en bruto de MAME (2c, 2e) no estan en el paquete (reordenados): se leen de roms/jrpacman"""
    d = os.path.join(ROOT, 'roms', 'jrpacman')
    rd = lambda n: open(os.path.join(d, n), 'rb').read()
    lo = rd('a290-27axv-bxhd.9e'); hi = rd('a290-27axv-cxhd.9f')
    return dict(tiles=rd('jrp2c.2c'), sprs=rd('jrp2e.2e'),
                pal=bytes(((hi[i] & 15) << 4) | (lo[i] & 15) for i in range(32)),
                lut=bytes(b & 15 for b in rd('a290-27axv-axhd.9p')))

def rgb(b):
    # pesos de pacman_palette (1k, 470, 220 ohm; azul 470/220) = los de arc_render (pal_rgb)
    rw = (0x21, 0x47, 0x97); bw = (0x51, 0xAE)
    r = rw[0]*(b&1) + rw[1]*((b>>1)&1) + rw[2]*((b>>2)&1)
    g = rw[0]*((b>>3)&1) + rw[1]*((b>>4)&1) + rw[2]*((b>>5)&1)
    bl = bw[0]*((b>>6)&1) + bw[1]*((b>>7)&1)
    return (r, g, bl)

def tpix(g, c, x, y):          # tile 8x8: codigo 0..511 (8 KB)
    b = g[c*16 + (8 if x < 4 else 0) + y]; x4 = x & 3
    return (((b >> (7-x4)) & 1) << 1) | ((b >> (3-x4)) & 1)

def spix(g, c, x, y):          # sprite 16x16: codigo 0..127
    q = {0: 8, 1: 16, 2: 24, 3: 0}[x//4]
    yb = y if y < 8 else y + 24
    b = g[c*64 + q + yb]; x4 = x & 3
    return (((b >> (7-x4)) & 1) << 1) | ((b >> (3-x4)) & 1)

def render(vram, spr, spr2, regs, R, scroll_sign=-1, ret_idx=False):
    """vram 2048 bytes, spr/spr2 16 bytes, regs = (scroll, pb, ctb, bgp, cb, sb)"""
    scroll, pb, ctb, bgp, cb, sb = regs
    W, H = 288, 224
    def tile_info(tc, row):                      # fila de tilemap 0..53 (columnas centrales) / 0..27 (laterales)
        r2 = row + 2
        if 2 <= tc <= 33:
            ti = (tc - 2) + (r2 << 5); ci = ti & 0x1f
        else:
            c2 = (tc - 2) & 0xffffffff
            ti = (((c2 & 3) | 0x38) << 5) + r2; ci = ti + 0x80
        code = vram[ti] | (cb << 8)
        attr = (vram[ci] & 0x1f) | (ctb << 5) | (pb << 6)
        return code, attr
    def pen(attr, p):                            # indice de la paleta (0..31) segun el banco de paleta de 'attr'
        return (R['lut'][(attr & 0x3f)*4 + p] & 15) | (16 if attr & 0x40 else 0)
    til = [[(0, 0)]*W for _ in range(H)]         # (pixel crudo, indice paleta)
    for y in range(H):
        for x in range(W):
            tc = x >> 3
            if 2 <= tc <= 33:
                py = (y - scroll_sign*scroll) % 432      # verificado contra MAME: scroll_sign = -1 -> (y + scroll) mod 432
            else:
                py = y
            code, attr = tile_info(tc, py >> 3)
            p = tpix(R['tiles'], code, x & 7, py & 7)
            til[y][x] = (p, pen(attr, p))
    pen0 = R['lut'][0] & 15
    out = [[(None, None)]*W for _ in range(H)]
    base = [[(pen0) if bgp else til[y][x][1] for x in range(W)] for y in range(H)]
    # sprites (clip x 16..287)
    for offs in list(range(14, 4, -2)) + [4, 2, 0]:
        sx = 272 - spr2[offs+1]; sy = spr2[offs] - 31
        if offs <= 4: sy += 1
        fx = spr[offs] & 1; fy = (spr[offs] >> 1) & 1
        code = (spr[offs] >> 2) | (sb << 6)
        attr = (spr[offs+1] & 0x1f) | (ctb << 5) | (pb << 6)
        for wrap in (0, -256):
            for yy in range(16):
                for xx in range(16):
                    p = spix(R['sprs'], code, 15-xx if fx else xx, 15-yy if fy else yy)
                    if (R['lut'][(attr & 0x3f)*4 + p] & 15) == 0: continue
                    X, Y = sx + wrap + xx, sy + yy
                    if 16 <= X < 288 and 0 <= Y < H:
                        base[Y][X] = pen(attr, p)
    if bgp:
        for y in range(H):
            for x in range(W):
                if til[y][x][0] != 0: base[y][x] = til[y][x][1]
    if ret_idx: return base
    return [[rgb(R['pal'][base[y][x]]) for x in range(W)] for y in range(H)]

def load_case(path):
    v = [int(l, 16) for l in open(path).read().split()]
    return v[:2048], v[2048:2064], v[2064:2080], tuple(v[2080:2086])

def load_px(path, W=288):
    d = open(path, 'rb').read()
    return lambda x, y: (d[(y*W+x)*4+2], d[(y*W+x)*4+1], d[(y*W+x)*4])
