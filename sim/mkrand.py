# ROMs aleatorias para sim/tb_render: build/rt/rom_rand.txt (tiles, sprites, lookup, paleta) y la imagen gfx.txt equivalente
import random, sys
sys.path.insert(0, 'tools'); import gfxconv
random.seed(5)
t = bytes(random.randrange(256) for _ in range(8192))
sp = bytes(random.randrange(256) for _ in range(8192))
lut = bytes(random.randrange(16) for _ in range(256))
pal = bytes(random.randrange(256) for _ in range(32))
open('build/rt/rom_rand.txt', 'w').write('\n'.join('%02x' % b for b in t + sp + lut + pal) + '\n')
gfxconv.write_gfx_txt(t, sp, 'build/rt/gfx_rand.txt')
