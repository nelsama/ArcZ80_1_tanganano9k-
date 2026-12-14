"""Extrae de las grabaciones de MAME (tools/mame_ref/out/inv_s.wav, snd_inv.lua) los trozos de sonido de Space Invaders
y los empaqueta como muestras de 8 bits (int16 / 256) para la PSRAM. Devuelve (blob, tabla de segmentos).
Segmentos (base, longitud, D): D = decimacion respecto a la muestra de 48 kHz."""
import sys, numpy as np
sys.path.insert(0, 'tools')
from snd_inv_an import loadw, seg, FPS

def first_nz(a, s0, n):
    x = a[s0:s0 + n]; i = np.flatnonzero(x != 0); return s0 + (i[0] if len(i) else 0)

def last_nz(a, s0, n, thr=64.0):
    # la salida es de 16 bits: el 8 bits (int16/256) se hace cero por debajo de 128
    x = a[s0:s0 + n]; i = np.flatnonzero(np.abs(x) >= thr); return s0 + (i[-1] if len(i) else 0)

def q8(x):
    return np.clip(np.round(np.asarray(x) / 256.0), -128, 127).astype(np.int8)

def decimate(x, D):
    """filtro de promedio de D muestras y toma una de cada D (cabecera de los datos grabados a 48 kHz)"""
    if D == 1: return x
    n = len(x) // D * D
    return x[:n].reshape(-1, D).mean(axis=1)

def build(verbose=True):
    a, sr, t0 = loadw('inv_s')
    ev = lambda f: int((t0 + f) / FPS * sr)
    S = {}      # nombre -> (datos int8, D)
    # UFO: lazo exacto de un periodo del barrido (autocorrelacion), D = 1
    u0 = ev(20) + int(1.0 * sr)
    best = (0, 0)
    for k in range(6000, 7500):
        c = np.dot(a[u0:u0 + 6000], a[u0 + k:u0 + k + 6000]) / np.sqrt(np.dot(a[u0:u0 + 6000], a[u0:u0 + 6000]) * np.dot(a[u0 + k:u0 + k + 6000], a[u0 + k:u0 + k + 6000]))
        if c > best[0]: best = (c, k)
    P = best[1]
    S['ufo'] = (q8(a[u0:u0 + P]), 1)
    # explosion: toda la grabacion (hold 60 cuadros), D = 8
    e0 = first_nz(a, ev(560), 4000); e1 = last_nz(a, e0, int(2.2 * sr))
    S['expl'] = (q8(decimate(a[e0:e1 + 8], 8)), 8)
    # invader hit: D = 2
    h0 = first_nz(a, ev(760), 4000); h1 = last_nz(a, h0, int(0.6 * sr))
    S['hit'] = (q8(decimate(a[h0:h1 + 2], 2)), 2)
    # fleet: 4 notas, D = 8
    for i, f in enumerate((1300, 1380, 1460, 1540)):
        f0 = first_nz(a, ev(f), 4000); f1 = last_nz(a, f0, int(0.5 * sr))
        S['fleet%d' % (i + 1)] = (q8(decimate(a[f0:f1 + 8], 8)), 8)
    # saucer hit: D = 3
    s0 = first_nz(a, ev(1640), 4000); s1 = last_nz(a, s0, int(2.5 * sr))
    S['saucer'] = (q8(decimate(a[s0:s1 + 3], 3)), 3)
    # disparo: lazo de unos 20 periodos (2824 Hz) del tramo estable, a partir de un flanco de bajada
    h0 = ev(450) + int(0.1 * sr)
    x = a[h0:h0 + 3000]
    st = int(np.flatnonzero((x[:-1] > 0) & (x[1:] < 0))[0]) + 1       # primer flanco de bajada
    best = None
    for L in range(300, 380):
        d = float(np.abs(x[st:st + 60] - x[st + L:st + L + 60]).sum())
        if best is None or d < best[0]: best = (d, L)
    S['shot'] = (q8(x[st:st + best[1]]), 1)
    # bonus (vida extra): lazo de 6500 muestras (0,1354 s), D = 2
    b0 = ev(840) + int(0.5 * sr)
    S['bonus'] = (q8(decimate(a[b0:b0 + 6500], 2)), 2)
    return S, a, sr, t0, ev

# orden de los segmentos (indice = valor de "seg" del hardware): nombre, es lazo
SEGS = [('ufo', 1), ('shot', 1), ('bonus', 1), ('expl', 0), ('hit', 0), ('saucer', 0),
        ('fleet1', 0), ('fleet2', 0), ('fleet3', 0), ('fleet4', 0)]
BASE0 = 0x2000

def layout():
    S, a, sr, t0, ev = build()
    blob = bytearray(); segs = []
    for name, loop in SEGS:
        d, D = S[name]
        segs.append((name, BASE0 + len(blob), len(d), D, loop))
        blob += d.astype(np.int8).tobytes()
    assert BASE0 + len(blob) <= 0x10000, len(blob)
    return bytes(blob), segs

def write_vhdl(path, segs):
    L = ['-- Generado por tools/mkinvsnd.py: segmentos de sonido de Space Invaders en la PSRAM (pagina 0, desde 0x2000)',
         'library ieee;', '  use ieee.std_logic_1164.all;', '  use ieee.numeric_std.all;', '',
         'package arc_inv_snd_tab is',
         '  constant NSEG : integer := %d;' % len(segs),
         '  type seg_u16_t is array (0 to NSEG - 1) of unsigned(15 downto 0);',
         '  type seg_u3_t  is array (0 to NSEG - 1) of unsigned(2 downto 0);',
         '  type seg_b_t   is array (0 to NSEG - 1) of std_logic;']
    L.append('  constant SEG_BASE : seg_u16_t := (' + ', '.join('x"%04X"' % s[1] for s in segs) + ');')
    L.append('  constant SEG_END  : seg_u16_t := (' + ', '.join('x"%04X"' % (s[1] + s[2]) for s in segs) + ');')
    L.append('  constant SEG_DIV  : seg_u3_t  := (' + ', '.join('"%s"' % format(s[3] - 1, '03b') for s in segs) + ');   -- D - 1')
    L.append('  constant SEG_LOOP : seg_b_t   := (' + ', '.join("'%d'" % s[4] for s in segs) + ');')
    L.append('end package;')
    open(path, 'w', newline='\r\n'.replace('\\r\\n', '\r\n')).write('\n'.join(L) + '\n')

if __name__ == '__main__':
    blob, segs = layout()
    for s in segs: print('%-7s base %04X  %6d bytes  D=%d  %s' % (s[0], s[1], s[2], s[3], 'lazo' if s[4] else 'una vez'))
    print('total', len(blob), 'bytes; fin en %04X' % (BASE0 + len(blob)))
    if len(sys.argv) > 1: write_vhdl(sys.argv[1], segs)

