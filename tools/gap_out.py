import sys, subprocess, os, numpy as np
arc, pd = sys.argv[1], sys.argv[2]
env = dict(os.environ, PD=pd)
subprocess.run([sys.executable, 'sim/cmp_pac.py', arc, '1500'], env=env, capture_output=True)
fr = np.array([[int(l[i:i+2], 16) for i in (0, 2, 4)] for l in open('build/rt/pframe.txt').read().split()][:720*480], dtype=np.uint8).reshape(480, 720, 3)
yel = (fr[:, :, 0] > 200) & (fr[:, :, 1] > 200) & (fr[:, :, 2] < 60)
# el jugador esta en la parte baja/centro de la pantalla de salida; busca el mayor bloque amarillo en la region de juego
ys, xs = np.nonzero(yel[100:400, 200:520]); ys += 100; xs += 200
from scipy import ndimage
lab, n = ndimage.label(yel); sizes = ndimage.sum(yel, lab, range(1, n+1))
# elige el componente mas grande con 15 <= ancho <= 30 px (el jugador mide ~20x20 en pantalla)
best = None
for i in range(1, n+1):
    yy, xx = np.nonzero(lab == i)
    h, w = yy.max()-yy.min()+1, xx.max()-xx.min()+1
    if 14 <= h <= 30 and 14 <= w <= 30 and (best is None or len(yy) > best[0]): best = (len(yy), yy.min(), yy.max(), xx.min(), xx.max())
_, y0, y1, x0, x1 = best
print('jugador en salida (v,h): v', y0, y1, 'alto', y1-y0+1, ' h', x0, x1, 'ancho', x1-x0+1)
cx = (x0 + x1) // 2
def gap(direction):
    best = []
    for h in range(x0 + 3, x1 - 2):
        col = fr[:, h]
        v = y0 - 1 if direction < 0 else y1 + 1; d = 0
        while 0 <= v < 480 and not col[v].any() or (0 <= v < 480 and yel[v, h]):
            v += direction; d += 1
            if d > 60: break
        best.append(d)
    return int(np.median(best)), min(best)
print('espacio hasta el muro (pixeles de pantalla) ARRIBA mediana/min', gap(-1), ' ABAJO', gap(1))
