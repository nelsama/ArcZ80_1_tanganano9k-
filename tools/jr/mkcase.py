# genera build/jr/<caso>/rand_jr.txt con RAM aleatoria: python mkcase.py caso seed scroll pb ctb bgp cb sb
import sys, random, os
name, seed = sys.argv[1], int(sys.argv[2]); regs = [int(a, 0) for a in sys.argv[3:9]]
random.seed(seed)
d = os.path.join('build', 'jr', name); os.makedirs(d, exist_ok=True)
vram = [random.randrange(256) for _ in range(2048)]
spr = [random.randrange(256) for _ in range(16)]
spr2 = [random.randrange(256) for _ in range(16)]
spr2[0] = 0; spr2[14] = 0; spr[0] = spr[1] = 0; spr[14] = spr[15] = 0     # sprites 0 y 7 no existen en la placa: fuera de pantalla
spr2[1] = 255; spr2[15] = 255
open(os.path.join(d, 'rand_jr.txt'), 'w').write('\n'.join('%02x' % v for v in vram + spr + spr2 + regs) + '\n')
