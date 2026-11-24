"""Locate the loaded regdb's pool power byte for the currently working band.

r2.bin IS /vendor/.../regdb_xiaomi.bin, the file the ko downloads. iw shows a
36 dBm ceiling on ch149/5745 while the connected interface transmits 20 dBm,
so any binding below the host table lives here. Pool record (seen at 0x2032,
stride 12): +0 u16 start | +2 u16 end | +4 u16 bw | +6 u16 flags | +8 u8 power.
"""
import struct
import sys

name = sys.argv[1] if len(sys.argv) > 1 else 'r2.bin'
d = open(name, 'rb').read()


def looks(i):
    if i + 12 > len(d):
        return False
    s, e, bw, fl, p = struct.unpack_from('<HHHHB', d, i)
    return ((2400 <= s <= 2500 or 4900 <= s <= 7200) and s < e <= 7200 and
            (e - s) < 1400 and bw in (20, 40, 80, 160, 320) and p <= 63)


base = None
for i in range(0x1000, len(d) - 96, 2):
    if all(looks(i + 12 * k) for k in range(8)):
        base = i
        break
print('file', name, 'len', len(d), 'head', d[:2].hex(),
      'pool base', hex(base) if base is not None else None)
if base is None:
    sys.exit('no plausible 12-byte chain')

anchors = {'5745 (ch149 working)': 5745, '5180 (ch36)': 5180,
           '2437 (ch6 2.4G)': 2437, '5955 (6G)': 5955}
for label, f in anchors.items():
    print('== %s' % label)
    n, i = 0, base
    while i + 12 <= len(d) and n < 6:
        s, e, bw, fl, p = struct.unpack_from('<HHHHB', d, i)
        if looks(i) and s <= f <= e:
            print('   @0x%05x %5d-%-5d @%-4d fl=0x%04x PWR=%-3d byte=0x%05x'
                  % (i, s, e, bw, fl, p, i + 8))
            n += 1
        i += 12
    if not n:
        print('   no rule covers %d' % f)


# --offsets <freq>: every pool power-byte offset covering <freq>, any width,
# for the decisive firmware-binding test (cap them low, reconnect, read real TX).
if len(sys.argv) >= 3 and sys.argv[2] == '--offsets':
    f = int(sys.argv[3])
    offs, i = [], base
    while i + 12 <= len(d):
        s, e, bw, fl, p = struct.unpack_from('<HHHHB', d, i)
        if looks(i) and s <= f <= e:
            offs.append(str(i + 8))
        i += 12
    print('\nOFFSETS covering %d (%d power-bytes to cap): %s'
          % (f, len(offs), ','.join(offs)))
    open('cap_offsets_%d.txt' % f, 'w').write(','.join(offs))
    sys.exit(0)
print('\n=== full 2.4G + 5725-5745 window (power-byte offsets) ===')
i = base
while i + 12 <= len(d):
    s, e, bw, fl, p = struct.unpack_from('<HHHHB', d, i)
    if looks(i) and (2400 <= s <= 2500 or 5700 <= s <= 5750):
        print('  @0x%05x %5d-%-5d @%-4d fl=0x%04x PWR=%-3d byte=0x%05x'
              % (i, s, e, bw, fl, p, i + 8))
    i += 12
