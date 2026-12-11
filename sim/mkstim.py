import random, sys
random.seed(7)
arc = open('sd/GALAXIAN.ARC', 'rb').read()
tiles = arc[512 + 65536: 512 + 65536 + 8192]
sprs = arc[512 + 65536 + 8192: 512 + 65536 + 16384]
lut = arc[512 + 65536 + 16384: 512 + 65536 + 16384 + 256]
prom = arc[512 + 65536 + 16384 + 512: 512 + 65536 + 16384 + 512 + 32]
vram = bytes(random.randrange(0, 256) for _ in range(1024))
obj = bytearray(256)
for c in range(32):
    obj[2 * c] = random.choice([0, 0, 0, 5, 13, 200])      # scroll Y
    obj[2 * c + 1] = random.randrange(8)                     # color
for s in range(8):
    obj[0x40 + 4 * s + 0] = random.randrange(256)            # Y
    obj[0x40 + 4 * s + 1] = random.randrange(256)            # codigo/flip
    obj[0x40 + 4 * s + 2] = random.randrange(8)              # color
    obj[0x40 + 4 * s + 3] = random.randrange(256)            # X
for b in range(8):
    obj[0x60 + 4 * b + 1] = random.randrange(256)
    obj[0x60 + 4 * b + 3] = random.randrange(256)
open('build/rt/stim.bin', 'wb').write(tiles + sprs + lut + prom.ljust(32, b'\0') + vram + bytes(obj))
print('stim', len(tiles + sprs + lut + prom + vram + obj))
