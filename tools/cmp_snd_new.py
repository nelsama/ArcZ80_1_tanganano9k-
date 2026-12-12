# Compara el sonido refactorizado (n*.txt) con la referencia (r*.txt) de sim/tb_snd_cmp.vhd
import numpy as np, sys
names = {0: 'tono', 1: 'fondo', 2: 'golpe', 3: 'disparo', 4: 'reposo', 5: 'mezcla'}
ok = True
for sc in range(6):
    try:
        n = np.loadtxt('build/snd4/n%d.txt' % sc); r = np.loadtxt('build/snd4/r%d.txt' % sc)
    except Exception as e:
        print(sc, names[sc], 'sin datos'); continue
    k = min(len(n), len(r)); n, r = n[:k], r[:k]
    skip = int(0.02 * 48000)               # arranque (continua) fuera
    n, r = n[skip:], r[skip:]
    dn, dr = n - n.mean(), r - r.mean()
    rr = np.sqrt(np.mean(dr**2)); rd = np.sqrt(np.mean((dn - dr)**2))
    maxd = np.abs(n - r).max()
    bands = []
    for lo, hi in ((20, 100), (100, 300), (300, 1000), (1000, 4000), (4000, 12000)):
        def be(x):
            F = np.abs(np.fft.rfft((x - x.mean()) * np.hanning(len(x)))) / len(x) * 2; f = np.fft.rfftfreq(len(x), 1/48000)
            return np.sqrt(np.sum(F[(f >= lo) & (f < hi)]**2) / 2)
        bands.append((round(be(n), 3), round(be(r), 3)))
    rel = rd / rr * 100 if rr > 1e-9 else (0 if rd < 1e-9 else 999)
    print('%d %-8s rms ref %.3f  rms dif %.3f (%.2f %%)  max |dif| %.2f  media n/r %.2f/%.2f' % (sc, names[sc], rr, rd, rel, maxd, n.mean(), r.mean()))
    print('   bandas (nuevo, ref):', bands)
