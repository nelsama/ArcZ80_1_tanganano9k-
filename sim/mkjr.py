# estimulos de Jr. Pac-Man para tb_jr: build/jr/stim.txt (lut 256, pal 32, vram 2048, spr 16, spr2 16, regs 6) y gfx.txt
import sys
sys.path.insert(0, 'tools'); sys.path.insert(0, 'tools/jr')
import gfxconv, jrmodel
name = sys.argv[1]
R = jrmodel.load_roms()
vram, spr, spr2, regs = jrmodel.load_case('build/jr/%s/rand_jr.txt' % name)
m = bytes(R['lut']) + bytes(R['pal']) + bytes(vram) + bytes(spr) + bytes(spr2) + bytes(regs)
open('build/jr/stim.txt', 'w').write('\n'.join('%02x' % b for b in m) + '\n')
gfxconv.write_gfx_txt(R['tiles'], R['sprs'], 'build/jr/gfx.txt')
