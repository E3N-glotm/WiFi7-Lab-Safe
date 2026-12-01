# Offline differential study over every real regdb dump we hold.
#
# Why: two independent single-purpose byte edits to the LOADED database
# (regdb_xiaomi.bin) each kept WLAN from powering up, so the firmware validates
# what it loads. Before spending more reboots we need to know (a) whether the
# u16 at offset 0-1 behaves like a checksum at all, (b) whether it is additively
# correctable, and (c) whether the values we tried (6G 36 dBm, AR end 5925) even
# occur in vendor-built databases - a value no vendor uses is a strong hint the
# rejection is semantic, not checksum-driven.
import struct, sys, os, itertools, zlib

FILES = [
    'r1.bin', 'r2.bin', 'r3.bin', 'r00clone.bin',
    'net/giulia_kiwi.bin', 'net/kiwi_nuwa.bin', 'net/kiwi_rokid.bin',
    'net/oplus_kiwi.bin',
]

def load(p):
    if not os.path.exists(p):
        return None
    return open(p, 'rb').read()

def u16(d, o):
    return struct.unpack_from('<H', d, o)[0]

def rules(d):
    # 12-byte records anywhere: (start,end,bw) then three more u16 fields
    out = []
    for o in range(0, len(d) - 11, 2):
        s, e, bw = u16(d, o), u16(d, o + 2), u16(d, o + 4)
        if 2400 <= s <= 7200 and s < e <= 7200 and bw in (5, 10, 20, 40, 80, 160, 320):
            out.append((o, s, e, bw, u16(d, o + 6), u16(d, o + 8), u16(d, o + 10)))
    return out

data = {}
for f in FILES:
    d = load(f)
    if d is None:
        print('missing', f); continue
    data[f] = d
    print('%-24s size=%6d head=%04x ver=%04x' % (f, len(d), u16(d, 0), u16(d, 2)))

print()
print('=== does any vendor db use these values? ===')
six_pwr = {}
wide_end = {}
for f, d in data.items():
    for o, s, e, bw, a, b, c in rules(d):
        if s >= 5925 and e > 5925:
            for cand in (a, b, c):
                v = cand % 256
                if 1 <= v <= 60:
                    six_pwr.setdefault(v, []).append((f, o, s, e, bw, cand))
        if 5150 <= s < 5925 and e > 5925:
            wide_end.setdefault(e, []).append((f, o, s, bw))

print('6 GHz rule power bytes seen across vendor dbs:')
for v in sorted(six_pwr):
    print('  %2d dBm  x%d   e.g. %s' % (v, len(six_pwr[v]), six_pwr[v][0][:4]))
print('5 GHz-start rules whose end crosses 5925 (i.e. wide/anomalous windows):')
for v in sorted(wide_end):
    print('  end=%5d x%d  e.g. %s' % (v, len(wide_end[v]), wide_end[v][0]))

print()
print('=== pairwise: is the head field explained by payload-only diffs? ===')
def crc16_range(d, poly, init, lo, hi, rev=True):
    crc = init
    for b in d[lo:hi]:
        if rev:
            b = int('{:08b}'.format(b)[::-1], 2)
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ poly) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc

names = list(data)
for a, b in itertools.combinations(names, 2):
    da, db = data[a], data[b]
    if len(da) != len(db):
        continue
    diffs = [i for i in range(4, len(da)) if da[i] != db[i]]  # skip head/ver
    if len(diffs) == 0:
        continue
    ha, hb = u16(da, 0), u16(db, 0)
    if len(diffs) > 40:
        print('%s vs %s : %d payload diffs, head %04x->%04x (too many to be informative)'
              % (a, b, len(diffs), ha, hb))
        continue
    dsum = sum(db[i] - da[i] for i in diffs) & 0xFFFF
    dxor = 0
    for i in diffs:
        dxor ^= (db[i] ^ da[i]) & 0xFFFF
    print('%s vs %s : diffs=%d @%s head %04x->%04x (d=%+d)  sum-delta=%04x xor-delta=%04x  match_sum=%s'
          % (a, b, len(diffs), diffs[:8], ha, hb, (hb - ha) & 0xFFFF, dsum, dxor,
             ((ha + dsum) & 0xFFFF) == hb))

print()
print('=== CRC32 (full / folded) sanity: any coverage that matches all files? ===')
for lo, hi, label in [(4, None, 'payload after 4B head'), (2, None, 'after version'),
                      (0, None, 'whole file minus stored?'), (4, 0x1000, 'index table only')]:
    vals = [zlib.crc32(d[lo:hi]) & 0xFFFF for d in data.values()]
    print('  crc32&0xFFFF %s -> %s' % (label, ' '.join('%04x' % v for v in vals)))
    print('     fold32->16 %s -> %s' % (label, ' '.join(
        '%04x' % ((zlib.crc32(d[lo:hi]) >> 16) ^ (zlib.crc32(d[lo:hi]) & 0xFFFF)) for d in data.values())))
print('  stored heads            -> %s' % ' '.join('%04x' % u16(d, 0) for d in data.values()))
