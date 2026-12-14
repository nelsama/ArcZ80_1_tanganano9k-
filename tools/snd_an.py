import wave, numpy as np, sys
def load(name):
    w=wave.open('tools/mame_ref/out/%s.wav'%name); n=w.getnframes(); sr=w.getframerate()
    a=np.frombuffer(w.readframes(n),dtype=np.int16).astype(float)
    t0=float(open('tools/mame_ref/out/%s.ev.t0'%name).read().replace(',','.'))
    return a, sr, t0
def zc_freq(seg, sr):
    s=np.sign(seg-seg.mean()); z=np.sum(s[1:]*s[:-1]<0)
    return z/2/(len(seg)/sr)
