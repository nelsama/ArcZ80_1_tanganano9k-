# compara el modelo con MAME: python cmp.py caso [signo_scroll]
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import jrmodel as M
d = os.path.join('build', 'jr', sys.argv[1]); sign = int(sys.argv[2]) if len(sys.argv) > 2 else -1
mem = [int(l, 16) for l in open(os.path.join(d, 'mem_rand.txt')).read().split()]
vram, spr, spr2 = mem[:2048], mem[2048:2064], mem[2064:2080]
regs = tuple(int(l, 16) for l in open(os.path.join(d, 'rand_jr.txt')).read().split()[2080:2086])
R = M.load_roms()
img = M.render(vram, spr, spr2, regs, R, sign)
px = M.load_px(os.path.join(d, 'px_rand.bin'))
bad = 0; first = []
for y in range(224):
    for x in range(288):
        a, b = px(x, y), img[y][x]
        if max(abs(p-q) for p, q in zip(a, b)) > 6:
            bad += 1
            if len(first) < 8: first.append((x, y, a, b))
print('caso', sys.argv[1], 'regs', regs, 'signo', sign, '-> pixeles distintos', bad, 'de', 288*224)
print(first)
