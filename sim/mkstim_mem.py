# stim.bin para tb_gal con el estado real de MAME: uso mkstim_mem.py memfile [ARC]
import sys
sys.path.insert(0, 'tools'); import gfxconv
arc = open(sys.argv[2] if len(sys.argv) > 2 else 'sd/GALAXIAN.ARC', 'rb').read()
tiles, sprs, lut, _w, prom = gfxconv.arc_gfx(arc)
mem = bytes(int(l, 16) for l in open(sys.argv[1]).read().split())
open('build/rt/stim.bin', 'wb').write(tiles + sprs + lut + prom.ljust(32, b'\0') + mem[:1024] + mem[1024:1280])
