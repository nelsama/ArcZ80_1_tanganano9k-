# Compara el renderizador VHDL con una escena del core ORIGINAL de MikeJ (pacman_arcade/sim/spr/scene_N.txt).
# Uso: python sim/cmp_scene.py ARC escena.txt
import sys, os, subprocess
arc = open(sys.argv[1], 'rb').read()
G = 512 + 65536
tiles, sprs = arc[G:G+8192], arc[G+8192:G+16384]
lut, pal = arc[G+16384:G+16640], arc[G+16384+512:G+16384+544]
sc = {}; img = []
for l in open(sys.argv[2]):
    t = l.split()
    if t[0] == 'I': img.append(t[1])
    else: sc[t[0]] = t[1] if len(t) > 1 else ''
V = bytes.fromhex(sc['V']); C = bytes.fromhex(sc['C']); A = bytes.fromhex(sc['A']); X = bytes.fromhex(sc['X'])
open('build/rt/stim.txt', 'w').write('\n'.join('%02x' % b for b in tiles + sprs + lut.ljust(256, b'\0') + pal.ljust(32, b'\0')) + '\n')
ev = [(0, i, V[i]) for i in range(1024)] + [(0, 1024 + i, C[i]) for i in range(1024)]
ev += [(0, 0xFF0 + i, A[i]) for i in range(16)] + [(1, i, X[i]) for i in range(16)]
open('build/rt/pev.txt', 'w').write('\n'.join('%x %03x %02x' % e for e in ev) + '\n')
subprocess.run([os.path.abspath('build/rt3/tb_pac.exe'), '--ieee-asserts=disable', '--stop-time=100ms'], check=True, capture_output=True)
def rgb(c):
    r = sum(w for b, w in ((0, 0x21), (1, 0x47), (2, 0x97)) if c >> b & 1)
    g = sum(w for b, w in ((3, 0x21), (4, 0x47), (5, 0x97)) if c >> b & 1)
    b = sum(w for b, w in ((6, 0x51), (7, 0xAE)) if c >> b & 1)
    return (min(r, 255), min(g, 255), min(b, 255))
def mpx(x, y): return rgb(pal[int(img[y][x], 16)])
SC_NUM, SC_DEN = 3, 2
RCP = (2**18 + SC_NUM - 1) // SC_NUM
un = lambda v: (v * SC_DEN * RCP) // 2**18
DST_W = (224 * SC_NUM + SC_DEN - 1) // SC_DEN; DST_H = (288 * SC_NUM + SC_DEN - 1) // SC_DEN
XO = (720 - DST_W) // 2; YO = (480 - DST_H) // 2
fr = [tuple(int(l[i:i+2], 16) for i in (0, 2, 4)) for l in open('build/rt/pframe.txt').read().split()][:720*480]
ours = {}
for v in range(480):
    for h in range(720):
        sx = h - XO; sy = v - YO
        if 0 <= sx < DST_W and 0 <= sy < DST_H:
            x = un(sy); y = 223 - un(sx)
            if x < 288 and (x, y) not in ours: ours[(x, y)] = fr[v*720 + h]
bad = tot = 0; first = []
for y in range(224):
    for x in range(288):
        tot += 1
        o = ours.get((x, y), (0, 0, 0)); m = mpx(x, y)
        if max(abs(a-b) for a, b in zip(o, m)) > 6:
            bad += 1
            if len(first) < 5: first.append((x, y, o, m))
print(os.path.basename(sys.argv[2]), 'pixeles nativos', tot, 'distintos', bad, first)
