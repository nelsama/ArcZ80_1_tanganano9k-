import sys, os
# uso: DISP=n python sim/cmp_inv.py N   (N = cuadro de MAME: build/inv/mame/imem_N.txt, ipx_N.bin)
n = sys.argv[1]; DISP = int(os.environ.get('DISP', '0'))
D = os.environ.get('INVD', 'build/inv/mame')
raw = open('%s/ipx_%s.bin' % (D, n), 'rb').read()
def mp(x, y):
    return raw[(y * 260 + x) * 4 + 2] != 0     # R
SC_NUM, SC_DEN = 3, 2
RCP = (2**18 + SC_NUM - 1) // SC_NUM
un = lambda v: (v * SC_DEN * RCP) // 2**18
DST_W, DST_H = {0: ((224*SC_NUM+SC_DEN-1)//SC_DEN, (288*SC_NUM+SC_DEN-1)//SC_DEN), 1: (224, 288), 2: (576, 448), 3: (576, 448)}[DISP]
XO = (720 - DST_W)//2; YO = (480 - DST_H)//2
fr = [tuple(int(l[i:i+2], 16) for i in (0, 2, 4)) for l in open('build/inv/frame.txt').read().split()][:720*480]
bad = 0; first = []; lit = 0
for v in range(480):
    for h in range(720):
        sx, sy = h - XO, v - YO
        exp = (0, 0, 0)
        if 0 <= sx < DST_W and 0 <= sy < DST_H:
            if DISP == 0: x = un(sy); y = 223 - un(sx)
            elif DISP == 1: x = sy; y = 223 - sx
            elif DISP == 2: x = sx // 2; y = sy // 2
            else: x = 287 - sx // 2; y = 223 - sy // 2
            if 0 <= x < 288 and 0 <= y < 224:
                k = 269 - x; yb = 223 - y
                if 0 <= k <= 255 and 0 <= yb <= 223 and mp(k + 4, yb):
                    exp = (255, 255, 255)
                    if 194 <= k <= 223: exp = (255, 32, 32)
                    if k <= 71 and (k >= 16 or 16 <= yb < 134): exp = (32, 255, 32)
        if exp != (0, 0, 0): lit += 1
        got = fr[v*720+h]
        if got != exp:
            bad += 1
            if len(first) < 10: first.append((h, v, got, exp))
print('pixeles', 720*480, 'encendidos', lit, 'distintos', bad, first)
