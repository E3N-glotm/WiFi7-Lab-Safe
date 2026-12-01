# World-max TX ceiling per band across every genuine vendor database we hold.
# Answers the product question directly: what is the highest regulatory ceiling
# any country actually grants per band, i.e. the target if we ever lift a cap.
import struct, os

FILES = ['r1.bin', 'r2.bin', 'r3.bin', 'net/giulia_kiwi.bin', 'net/oplus_kiwi.bin']

def u16(d, o):
    return struct.unpack_from('<H', d, o)[0]

def band(f):
    return '2.4G' if f < 2500 else ('5G' if f < 5925 else '6G')

best = {}
hist = {}
for fn in FILES:
    if not os.path.exists(fn):
        continue
    d = open(fn, 'rb').read()
    if len(d) != 24278:
        continue                      # skip Git LFS pointer stubs
    for o in range(4, len(d) - 11, 2):
        s, e, bw = u16(d, o), u16(d, o + 2), u16(d, o + 4)
        if not (2400 <= s <= 7200 and s < e <= 7200):
            continue
        if bw not in (5, 10, 20, 40, 80, 160, 320):
            continue
        for f in (o + 6, o + 8, o + 10):
            v = u16(d, f) % 256
            if not (1 <= v <= 60):
                continue
            # power must sit next to a plausible band, skip index-table noise
            if v > 45 and bw < 160:
                continue
            b = band(s)
            hist.setdefault((b, v), 0)
            hist[(b, v)] += 1
            if b not in best or v > best[b][0]:
                best[b] = (v, fn, o, s, e, bw)

print('world-max regulatory ceiling per band (genuine vendor dbs only):')
for b in ('2.4G', '5G', '6G'):
    if b in best:
        v, fn, o, s, e, bw = best[b]
        print('  %-4s max=%2d dBm   e.g. %s @%d (%d-%d @%d)' % (b, v, fn, o, s, e, bw))
print()
print('distinct ceiling values seen per band:')
for b in ('2.4G', '5G', '6G'):
    vals = sorted(v for (bb, v) in hist if bb == b)
    print('  %-4s %s' % (b, vals))
