# Imagen inicial de la PSRAM para sim/tb_rp (build/psram_init.bin): programa (pagina 0) + paginas de graficos 1-4
# desde un .ARC (ARC3): uso mkpsram.py X.ARC [salida]
import sys
a = open(sys.argv[1], 'rb').read()
out = bytearray(0x50000)
out[0:0x10000] = a[512:512 + 0x10000]
g = a[512 + 0x10000: 512 + 0x10000 + 0x8000]
for k in range(4):
    out[0x10000 * (k + 1): 0x10000 * (k + 1) + 0x2000] = g[0x2000 * k: 0x2000 * (k + 1)]
open(sys.argv[2] if len(sys.argv) > 2 else 'build/psram_init.bin', 'wb').write(out)
