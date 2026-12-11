import sys, numpy as np
from scipy.io import wavfile
def mame(name):
    sr, x = wavfile.read(f'tools/mame_ref/out/{name}.wav'); x = x.astype(float)
    if x.ndim > 1: x = x[:, 0]
    t0 = float(open(f'tools/mame_ref/out/{name}.ev.t0').read().replace(',', '.').split()[0]) if False else None
    return sr, x
def t0of(name):
    s = open(f'tools/mame_ref/out/{name}.ev.t0').read().strip().replace(',', '.')
    return float(s)
def env(x, sr, w=0.05, n=None):
    k = int(w * sr); m = len(x) // k
    return np.array([np.sqrt(np.mean((x[i*k:(i+1)*k] - x[i*k:(i+1)*k].mean())**2)) for i in range(m)])
def dom(x, sr):
    x = x - x.mean(); F = np.abs(np.fft.rfft(x * np.hanning(len(x)))); return (F[1:].argmax() + 1) * sr / len(x)
for n, name in ((1, 'bgB'), (2, 'hitB'), (3, 'fireB')):
    try: h = (np.loadtxt(f'build/snd3/a{n}.txt') - 128) * 128.0
    except Exception as e: print(name, 'sin hdl', e); continue
    sr, m = mame(name); t0 = t0of(name); m = m[int(t0 * sr):]
    eh = env(h, 48000); em = env(m, sr)
    k = min(len(eh), len(em), 12)
    print(name, 'rms por 50 ms  HDL :', np.round(eh[:k]).astype(int).tolist())
    print(name, '               MAME:', np.round(em[:k]).astype(int).tolist())
    seg = slice(int(0.05 * 48000), int(0.25 * 48000)); segm = slice(int(0.05 * sr), int(0.25 * sr))
    print(name, 'rms global 0.1-0.6 s HDL %.0f MAME %.0f   freq dominante HDL %.0f Hz MAME %.0f Hz' % (
        np.sqrt(np.mean((h[seg]-h[seg].mean())**2)), np.sqrt(np.mean((m[segm]-m[segm].mean())**2)), dom(h[seg], 48000), dom(m[segm], sr)))
print('--- energia por bandas (rms en cada banda)')
for n, name in ((1, 'bgB'), (2, 'hitB'), (3, 'fireB')):
    try: h = (np.loadtxt(f'build/snd3/a{n}.txt') - 128) * 128.0
    except Exception: continue
    sr, m = mame(name); t0 = t0of(name); m = m[int(t0 * sr):]
    def bands(x, sr):
        x = x[int(0.05*sr):int(0.25*sr)]; x = x - x.mean(); F = np.abs(np.fft.rfft(x * np.hanning(len(x)))) / len(x) * 2
        f = np.fft.rfftfreq(len(x), 1/sr); out = []
        for lo, hi in ((20, 100), (100, 300), (300, 1000), (1000, 4000), (4000, 12000)):
            out.append(int(np.sqrt(np.sum(F[(f >= lo) & (f < hi)] ** 2) / 2)))
        return out
    print(name, 'HDL ', bands(h, 48000)); print(name, 'MAME', bands(m, sr))
