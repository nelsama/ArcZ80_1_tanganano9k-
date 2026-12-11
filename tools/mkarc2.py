#!/usr/bin/env python3
"""Empaqueta juegos de otras familias de hardware como paquetes ARC2 (en bruto).

Todavia no hay maquina que los ejecute: el menu los ignora (magia ARC2 y tamano
< 163 sectores). Sirven para tener ya en la SD las ROMs de los juegos candidatos y no
tener que sacarla cada vez que se anade uno. Cuando se implemente una familia se
leeran tal cual (o se regenerara el paquete con mkarc.py, ya con su formato final).

Uso:
    python tools/mkarc2.py all [--src DIR_CON_ZIPS] [--out sd]
    python tools/mkarc2.py galaxian

Formato ARC2 (sector 0 = cabecera, luego los ficheros de la ROM tal cual salen del zip
de MAME, cada uno rellenado a multiplo de 512 bytes, en el orden de la cabecera):
    0   "ARC2"
    4   familia de hardware (ID PROVISIONAL, se reasigna al implementar)
    5   version del formato (1)
    6   numero de ficheros (max. 29)
    8   titulo, 32 bytes ASCII
    40  por fichero: nombre 12 bytes (relleno con NUL), tamano u32 little-endian
"""
import argparse
import os
import struct
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = r'D:\Emuladores\mame\Arcade - Mame 2003 Plus'
SECTOR = 512

# nombre del zip: (familia provisional, titulo)
GAMES = {
    'frogger':  (4, 'FROGGER'),
    'amidar':   (4, 'AMIDAR'),
    'dkongo':   (5, 'DONKEY KONG'),
    'dkongjr':  (5, 'DONKEY KONG JR.'),
    'mario':    (6, 'MARIO BROS.'),
    'invaders': (7, 'SPACE INVADERS'),
    'mrdo':     (8, 'MR. DO!'),
    'cclimber': (9, 'CRAZY CLIMBER'),
    'pooyan':   (10, 'POOYAN'),
    'timeplt':  (10, 'TIME PILOT'),
}


def pack(name, fam, title, files):
    assert len(files) <= 29
    hdr = bytearray(SECTOR)
    hdr[0:4] = b'ARC2'
    hdr[4] = fam
    hdr[5] = 1
    hdr[6] = len(files)
    hdr[8:40] = title.encode('ascii').ljust(32, b' ')
    out = b''
    for i, (fn, data) in enumerate(files):
        n = os.path.basename(fn).encode('ascii')
        if len(n) > 12:
            sys.exit('%s: nombre demasiado largo: %s' % (name, fn))
        struct.pack_into('<12sI', hdr, 40 + 16 * i, n, len(data))
        out += data + bytes(-len(data) % SECTOR)
    return bytes(hdr) + out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('game', choices=sorted(GAMES) + ['all'])
    ap.add_argument('--src', default=SRC)
    ap.add_argument('--out', default=os.path.join(ROOT, 'sd'))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    for g in (sorted(GAMES) if a.game == 'all' else [a.game]):
        fam, title = GAMES[g]
        zp = os.path.join(a.src, g + '.zip')
        z = zipfile.ZipFile(zp)
        files = [(i.filename, z.read(i)) for i in z.infolist() if not i.is_dir()]
        data = pack(g, fam, title, files)
        outname = {'dkongo': 'DKONG', 'timeplt': 'TIMEPLT'}.get(g, g).upper()[:8] + '.ARC'
        open(os.path.join(a.out, outname), 'wb').write(data)
        print('%-9s -> %-13s familia %2d, %2d ficheros, %6d bytes' % (g, outname, fam, len(files), len(data)))


if __name__ == '__main__':
    main()
