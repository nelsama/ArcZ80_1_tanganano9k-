# Compara build/isnd/out.txt (salida del VHDL, muestras a ~48 kHz desde t=5 ms) con el modelo de reproduccion.
import sys, numpy as np
sys.path.insert(0, 'tools')
import mkinvsnd
blob, segs = mkinvsnd.layout()
out = np.array([int(x) for x in open('build/isnd/out.txt').read().split()]) - 128
def seg(name):
    for s in segs:
        if s[0] == name:
            d = np.frombuffer(blob[s[1]-mkinvsnd.BASE0:s[1]-mkinvsnd.BASE0+s[2]], dtype=np.int8).astype(int)
            return d, s[3]
ufo, _ = seg('ufo')
# la salida i corresponde a t = 5 ms + 20.83 us * (i+1); el UFO empieza en el primer tick tras warm-up (255 ticks = 5.32 ms)
# buscar la alineacion del UFO: correlacion con una ventana de 200 muestras en la zona 6..20 ms
w = out[400:600]
best = None
for k in range(len(ufo)):
    seq = np.take(ufo, np.arange(k, k + 200) % len(ufo))
    e = int(np.abs(seq - w).sum())
    if best is None or e < best[0]: best = (e, k)
print('UFO: error abs total en 200 muestras', best[0], 'desfase', best[1])
n = 600
seq = np.take(ufo, np.arange(best[1] - 400, best[1] - 400 + 600) % len(ufo))
print('diferencias UFO 0..600:', int((seq[5:] != out[5:600]).sum()))
print('maximo/minimo de la salida:', out.min(), out.max(), 'silencio final', out[-50:].tolist()[:10])
