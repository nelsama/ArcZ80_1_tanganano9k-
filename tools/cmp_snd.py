import sys, numpy as np
from scipy.io import wavfile
def hdl(n):
    return np.loadtxt(f'build/snd2/a{n}.txt')-128
def mame(name):
    sr,x=wavfile.read(f'tools/mame_ref/out/{name}.wav'); x=x.astype(float)
    if x.ndim>1: x=x[:,0]
    return sr,x
def rms(x): return float(np.sqrt(np.mean(x**2)))
for n,name in ((0,'tn_1_128'),(1,'lf_1'),(2,'hit'),(3,'fire')):
    try: h=hdl(n)
    except Exception as e: print(n,'sin datos',e); continue
    try: sr,m=mame(name)
    except Exception as e: print(name,'sin wav',e); h_only=1; print(' hdl rms',rms(h)); continue
    t0=0
    try: t0=float(open(f'tools/mame_ref/out/{name}.ev.t0').read().split()[0])
    except: pass
    print(name,'sr',sr,'t0',t0,'hdl rms',rms(h),'hdl pk',h.min(),h.max(),'mame rms(norm int16)',rms(m),'pk',m.min(),m.max())
