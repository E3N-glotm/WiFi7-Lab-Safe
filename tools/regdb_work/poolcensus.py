"""Census the firmware power pool so route B is reasoned from data, not guess.

The loaded regdb (regdb_xiaomi.bin = r2.bin) carries, after 0x2032, a long
stream of 12-byte band-power records. iw never shows these. Each band repeats
the same frequency range many times with DIFFERENT power values - one entry per
vendor/regulatory plan the firmware can select. This census measures how many
covering variants each working band has and the power spread across them, which
is what makes "cap every covering byte" the safe way to test whether the pool
binds TX (you do not have to guess which plan is live).
"""
import struct

d = open('r2.bin', 'rb').read()
BASE = 0x2032


def looks(i):
    if i + 12 > len(d):
        return False
    s, e, bw, fl, p = struct.unpack_from('<HHHHB', d, i)
    return ((2400 <= s <= 2500 or 4900 <= s <= 7200) and s < e <= 7200 and
            (e - s) < 1400 and bw in (20, 40, 80, 160, 320) and p <= 63)


def covering(f):
    out, i = [], BASE
    while i + 12 <= len(d):
        s, e, bw, fl, p = struct.unpack_from('<HHHHB', d, i)
        if looks(i) and s <= f <= e:
            out.append((s, e, bw, fl, p))
        i += 12
    return out


total = sum(1 for i in range(BASE, len(d) - 11, 12) if looks(i))
lines = []
lines.append('file r2.bin len=%d  pool base=0x%x  plausible records=%d'
             % (len(d), BASE, total))
for label, f in [('2.4G ch6 2437', 2437), ('5G ch36 5180', 5180),
                 ('5G ch149 5745 (working)', 5745), ('6G 5955', 5955)]:
    rows = covering(f)
    pw = sorted(r[4] for r in rows)
    lines.append('%-26s covering=%-3d power set=%s' % (label, len(rows), pw))
    lines.append('   -> max=%d  min=%d  (iw showed 36 dBm on 5745, device TX=20)'
                 % (max(pw), min(pw)) if pw else '   -> none')
out = '\n'.join(lines)
print(out)
open('poolcensus_out.txt', 'w').write(out + '\n')
