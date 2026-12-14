import wave, numpy as np
FPS = 19968000/4/320/262
def loadw(name):
    w = wave.open('tools/mame_ref/out/%s.wav' % name); n = w.getnframes(); sr = w.getframerate()
    a = np.frombuffer(w.readframes(n), dtype=np.int16).astype(float)
    t0 = int(open('tools/mame_ref/out/%s.ev.t0' % name).read())
    return a, sr, t0
def seg(a, sr, t0, f, secs):
    s = int((t0 + f) / FPS * sr)
    return a[s: s + int(secs * sr)]
def env(x, sr, ms=20):
    b = int(sr * ms / 1000); return [x[i*b:(i+1)*b].std() for i in range(len(x)//b)]
