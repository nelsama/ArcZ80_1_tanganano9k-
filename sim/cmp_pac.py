# Compara el renderizador VHDL (Pac-Man) con los pixeles de MAME 0.289, cuadro a cuadro.
# Uso: python sim/cmp_pac.py ARC N      (necesita build/rt3/tb_pac.exe y tools/mame_ref/out/pmem_N.txt)
import sys, subprocess, os
arc = open(sys.argv[1], 'rb').read(); n = sys.argv[2]
sys.path.insert(0, 'tools'); import gfxconv
tiles, sprs, lut, _wave, pal = gfxconv.arc_gfx(arc)
mem = [int(l, 16) for l in open((os.environ.get('PD','tools/mame_ref/out') + '/%s_%s.txt') % (__import__('os').environ.get('PM','pmem'), n)).read().split()]
sys.path.insert(0, 'tools'); import gfxconv; gfxconv.write_gfx_txt(tiles, sprs, 'build/rt/gfx.txt')
open('build/rt/stim.txt', 'w').write('\n'.join('%02x' % b for b in tiles + sprs + lut.ljust(256, b'\0') + pal.ljust(32, b'\0')) + '\n')
ev = []
for i in range(2048): ev.append((0, i, mem[i]))
for i in range(16): ev.append((0, 0xFF0 + i, mem[2048 + i]))
for i in range(16): ev.append((1, i, mem[2064 + i]))
open('build/rt/pev.txt', 'w').write('\n'.join('%x %03x %02x' % e for e in ev) + '\n')
DISP = int(os.environ.get('DISP', '0'))
TBX = os.environ.get('TBX', 'tb_pac')
if TBX == 'tb_rp':
    subprocess.run([sys.executable, 'sim/mkpsram.py', sys.argv[1]], check=True)
extra = ['-g' + g for g in os.environ.get('TBG', '').split()]
rr = subprocess.run([__import__('os').path.abspath(os.environ.get('TBDIR', 'build/rt4') + '/' + TBX + '.exe'), '--ieee-asserts=disable', '--max-stack-alloc=0', '--stop-time=100ms', '-gDISP=%d' % DISP] + extra, check=True, capture_output=True, text=True)
print('desbordamientos (OVERRUN) tiles %d sprites %d' % ((rr.stdout + rr.stderr).count('OVERRUN tiles'), (rr.stdout + rr.stderr).count('OVERRUN sprites')))
raw = open(os.environ.get('PD','tools/mame_ref/out') + '/ppx_%s.bin' % n, 'rb').read()
W, H = 288, 224
def mpx(x, y):
    o = (y * W + x) * 4
    return (raw[o+2], raw[o+1], raw[o])
SC_NUM, SC_DEN = 3, 2
def nat(sx, sy):
    if DISP == 0: return un(sy), 223 - un(sx)
    if DISP == 1: return sy, 223 - sx
    if DISP == 2: return sx // 2, sy // 2
    return 287 - sx // 2, 223 - sy // 2
MODE = {0: (336, 432), 1: (224, 288), 2: (576, 448), 3: (576, 448)}[DISP]
RCP = (2**18 + SC_NUM - 1) // SC_NUM
un = lambda v: (v * SC_DEN * RCP) // 2**18
DST_W, DST_H = MODE
XO = (720 - DST_W) // 2; YO = (480 - DST_H) // 2
fr = [tuple(int(l[i:i+2], 16) for i in (0, 2, 4)) for l in open('build/rt/pframe.txt').read().split()][:720*480]
bad = tot = 0; first = []; cols = {}
for v in range(480):
    for h in range(720):
        sx = h - XO; sy = v - YO
        exp = (0, 0, 0)
        if 0 <= sx < DST_W and 0 <= sy < DST_H:
            x, y = nat(sx, sy)
            if x < 288: exp = mpx(x, y)
        got = fr[v*720 + h]; tot += 1
        if max(abs(a-b) for a, b in zip(got, exp)) > 6:
            bad += 1
            cols[(got, exp)] = cols.get((got, exp), 0) + 1
            if len(first) < 6: first.append((h, v, got, exp))
print('cuadro', n, 'pixeles', tot, 'distintos', bad, first)
print(sorted(cols.items(), key=lambda t: -t[1])[:6])
if len(sys.argv) > 3:
    pts = []
    for v in range(480):
        for h in range(720):
            sx = h - XO; sy = v - YO
            if 0 <= sx < DST_W and 0 <= sy < DST_H:
                x, y = nat(sx, sy)
                exp = mpx(x, y) if x < 288 else (0, 0, 0)
                got = fr[v*720 + h]
                if max(abs(a-b) for a, b in zip(got, exp)) > 6: pts.append((x, y))
    import collections
    c = collections.Counter(((x // 8) * 8, (y // 8) * 8) for x, y in pts)
    print('bloques (x,y de juego) con diferencias:', sorted(c.items()))
    print('xy', [hex(m) for m in mem[2064:2080]], 'attr', [hex(m) for m in mem[2048:2064]])
if len(sys.argv) > 3:
    # prueba de desplazamiento: ¿que (dx,dy) en pixeles de juego minimiza las diferencias en cada sprite?
    def gotg(x, y):   # pixel nuestro en coordenadas de juego (muestra central)
        h = XO + ((y_inv(y)) ); return None
    # reconstruye imagen nuestra en coordenadas de juego a partir de fr
    ours = {}
    for v in range(480):
        for h in range(720):
            sx = h - XO; sy = v - YO
            if 0 <= sx < DST_W and 0 <= sy < DST_H:
                x, y = nat(sx, sy)
                if x < 288 and (x, y) not in ours: ours[(x, y)] = fr[v*720 + h]
    for name, (x0, y0, x1, y1) in {'fantasmas': (100, 84, 156, 140), 'pacman': (196, 100, 224, 120)}.items():
        res = {}
        for dx in range(-3, 4):
            for dy in range(-3, 4):
                bad = 0
                for x in range(x0, x1):
                    for y in range(y0, y1):
                        o = ours.get((x, y)); m = mpx(x + dx, y + dy) if (0 <= x+dx < 288 and 0 <= y+dy < 224) else (0, 0, 0)
                        if o and max(abs(a-b) for a, b in zip(o, m)) > 6: bad += 1
                res[(dx, dy)] = bad
        print(name, sorted(res.items(), key=lambda t: t[1])[:4])
if len(sys.argv) > 4:
    import zlib, struct
    def png(path, rows):
        h = len(rows); w = len(rows[0])
        raw = b''.join(b'\x00' + bytes(c for px in r for c in px) for r in rows)
        ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
        open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))
    x0, y0, x1, y1 = 0, 0, 288, 224
    S = 1
    rows = []
    for y in range(y0, y1):
        r1 = []; r2 = []
        for x in range(x0, x1):
            o = ours.get((x, y), (0, 0, 0)); m = mpx(x, y)
            r1 += [o] * S; r2 += [m] * S
        for _ in range(S): rows.append(r1 + [(80, 80, 80)] * 8 + r2)
    png('build/rt/cmp_pac.png', rows)
if len(sys.argv) > 5:
    for y in range(100, 124):
        s = ''
        for x in range(100, 124):
            o = ours.get((x, y), (0, 0, 0)); m = mpx(x, y)
            d = max(abs(a-b) for a, b in zip(o, m)) > 6
            s += ('O' if (o != (0,0,0) and d) else 'M' if d else ('#' if o != (0,0,0) else '.'))
        print('%3d %s' % (y, s))
if len(sys.argv) > 6:
    xyr = mem[2064:2080]
    for k in range(1, 7):
        X, Yr = xyr[2*k], xyr[2*k+1]
        xp = 273 - X; yp = Yr - (30 if k < 3 else 31)
        xm0, ym0 = yp, 223 - xp - 15
        res = {}
        for dx in range(-2, 3):
            for dy in range(-2, 3):
                bad = 0
                for x in range(xm0, xm0 + 16):
                    for y in range(ym0, ym0 + 16):
                        o = ours.get((x, y)); m = mpx(x+dx, y+dy) if (0 <= x+dx < 288 and 0 <= y+dy < 224) else (0, 0, 0)
                        if o and max(abs(a-b) for a, b in zip(o, m)) > 6: bad += 1
                res[(dx, dy)] = bad
        print('sprite', k, 'X,Y', X, Yr, 'caja nativa', xm0, ym0, sorted(res.items(), key=lambda t: t[1])[:3])
