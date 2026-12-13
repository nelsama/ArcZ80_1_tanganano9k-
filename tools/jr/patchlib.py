import sys
def patch(path, edits, enc='utf-8'):
    t = open(path, encoding=enc, newline='').read()
    crlf = '\r\n' in t
    t = t.replace('\r\n', '\n')
    for i, (o, n) in enumerate(edits):
        c = t.count(o)
        if c != 1:
            print('EDIT %d: %d coincidencias:\n%s' % (i, c, o[:200])); sys.exit(1)
        t = t.replace(o, n)
    if crlf: t = t.replace('\n', '\r\n')
    open(path, 'w', encoding=enc, newline='').write(t)
    print('ok', path, len(edits))

