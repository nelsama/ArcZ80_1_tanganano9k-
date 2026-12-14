import sys, zlib, struct
def png(path, w, h, rows):   # rows: lista de bytes RGB por fila
    raw = b''.join(b'\x00' + r for r in rows)
    def ch(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b''))
def bitmap(d):
    """d = 7168 bytes -> matriz [y][x] 224 x 256 de 0/1"""
    return [[(d[y*32 + (x >> 3)] >> (x & 7)) & 1 for x in range(256)] for y in range(224)]
if __name__ == '__main__':
    t = open(sys.argv[1]).read().split('\n')
    d = bytes.fromhex([l for l in t if l.startswith('V ')][0][2:].strip())
    m = bitmap(d)
    # ROT270: pantalla (X = y, Y = 255 - x)
    rows = []
    for Y in range(256):
        x = 255 - Y
        rows.append(b''.join(b'\xff\xff\xff' if m[y][x] else b'\0\0\0' for y in range(224)))
    png(sys.argv[2], 224, 256, rows)
    print('nonzero bytes:', sum(1 for b in d if b))
