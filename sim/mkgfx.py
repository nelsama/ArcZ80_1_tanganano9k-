# gfx.txt a partir de build/rt/stim.bin (mkstim.py: tiles 8 KB + sprites 8 KB + ...)
import sys
sys.path.insert(0, 'tools'); import gfxconv
d = open('build/rt/stim.bin', 'rb').read()
gfxconv.write_gfx_txt(d[:8192], d[8192:16384], 'build/rt/gfx.txt')
