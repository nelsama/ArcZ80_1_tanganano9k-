#!/usr/bin/env python3
"""Crea una imagen FAT32 de prueba (sin MBR) con los .ARC de sd/ en la raiz.

Uso: python sim/mkfatimg.py [salida=build/sd.img] [sectores_por_cluster=4] [fichero.ARC ...]
Es solo para la simulacion (el modelo de SD la lee); la SD real la formatea
y la llena el usuario.
"""
import os, struct, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, 'build', 'sd.img')
spc = int(sys.argv[2]) if len(sys.argv) > 2 else 4
files = sys.argv[3:] or [os.path.join(root, 'sd', n) for n in ('PACMAN.ARC', 'MSPACMAN.ARC', 'PENGO.ARC')]
files = [f for f in files if os.path.exists(f)]
RES, NFATS = 32, 2
# clusters necesarios
SUB = bool(os.environ.get('SUBDIR'))   # SUBDIR=1: los .ARC dentro de la carpeta JUEGOS
need = 1 + SUB + sum((os.path.getsize(f) + 512 * spc - 1) // (512 * spc) for f in files)
fat_sec = (need + 2 + 127) // 128
total = RES + NFATS * fat_sec + (need + 2) * spc + 8
img = bytearray(total * 512)
b = img
b[0:3] = b'\xEB\x58\x90'
b[3:11] = b'MSDOS5.0'
struct.pack_into('<H', b, 11, 512)
b[13] = spc
struct.pack_into('<H', b, 14, RES)
b[16] = NFATS
struct.pack_into('<H', b, 17, 0)
struct.pack_into('<H', b, 19, 0)
b[21] = 0xF8
struct.pack_into('<H', b, 22, 0)
struct.pack_into('<I', b, 32, total)
struct.pack_into('<I', b, 36, fat_sec)
struct.pack_into('<I', b, 44, 2)
b[510:512] = b'\x55\xAA'
fat = [0] * (fat_sec * 128)
fat[0] = 0x0FFFFFF8; fat[1] = 0x0FFFFFFF
fat[2] = 0x0FFFFFFF                      # raiz: 1 cluster
data0 = RES + NFATS * fat_sec
def csec(cl): return data0 + (cl - 2) * spc
fat[3] = 0x0FFFFFFF if SUB else 0
nxt = 4 if SUB else 3
ents = bytearray()
for f in files:
    d = open(f, 'rb').read()
    n = (len(d) + 512 * spc - 1) // (512 * spc)
    first = nxt
    for k in range(n):
        fat[nxt + k] = (nxt + k + 1) if k + 1 < n else 0x0FFFFFFF
        chunk = d[k * 512 * spc:(k + 1) * 512 * spc]
        img[csec(nxt + k) * 512: csec(nxt + k) * 512 + len(chunk)] = chunk
    nxt += n
    name, ext = os.path.splitext(os.path.basename(f))
    e = bytearray(32)
    e[0:11] = (name.upper()[:8].ljust(8) + ext[1:].upper().ljust(3)).encode()
    e[11] = 0x20
    struct.pack_into('<H', e, 20, first >> 16)
    struct.pack_into('<H', e, 26, first & 0xFFFF)
    struct.pack_into('<I', e, 28, len(d))
    ents += e
if SUB:
    img[csec(3) * 512: csec(3) * 512 + len(ents)] = ents
    ents = bytearray(32)
    ents[0:11] = b'JUEGOS     '
    ents[11] = 0x10
    struct.pack_into('<H', ents, 20, 0); struct.pack_into('<H', ents, 26, 3)
img[csec(2) * 512: csec(2) * 512 + len(ents)] = ents
fb = b''.join(struct.pack('<I', v) for v in fat)
for k in range(NFATS):
    img[(RES + k * fat_sec) * 512:(RES + (k + 1) * fat_sec) * 512] = fb
os.makedirs(os.path.dirname(out), exist_ok=True)
open(out, 'wb').write(img)
print('%s: %d sectores, %d archivos, spc=%d' % (out, total, len(files), spc))
