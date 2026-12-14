import sys
n = sys.argv[1]
d = bytes.fromhex(open('build/inv/mame/imem_%s.txt' % n).read().strip())
open('build/inv/stim.txt', 'w').write('\n'.join('%02x' % b for b in d) + '\n')
