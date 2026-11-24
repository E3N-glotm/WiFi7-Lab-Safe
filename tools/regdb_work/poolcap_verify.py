"""Pre-flight for cap5745.sh: apply the cap offline and prove regdb stays valid.

If capping broke the regdb structure the firmware would reject the file and the
on-device Wi-Fi reload would come back up on the ORIGINAL ceiling, silently
making the binding test read as "TX unchanged" for the wrong reason. So before
spending a reload, verify offline that writing 10 into every covering power byte
leaves the 12-byte record chain intact, every covering record still decodes and
still spans 5745, and the total plausible-record count is unchanged.
"""
import shutil
import struct
import sys

SRC, DST = 'r2.bin', 'tcap_local.bin'
shutil.copyfile(SRC, DST)
d = bytearray(open(DST, 'rb').read())
offs = [int(x) for x in open('cap_offsets_5745.txt').read().strip().split(',')]


def looks(x, i):
    if i + 12 > len(x):
        return False
    s, e, bw, fl, p = struct.unpack_from('<HHHHB', x, i)
    return ((2400 <= s <= 2500 or 4900 <= s <= 7200) and s < e <= 7200 and
            (e - s) < 1400 and bw in (20, 40, 80, 160, 320) and p <= 63)


def total(x):
    c, i = 0, 0x2032
    while i + 12 <= len(x):
        if looks(x, i):
            c += 1
        i += 12
    return c


orig = bytes(d)
for o in offs:
    d[o] = 10
patched = bytes(d)

broken = [o for o in offs if not (looks(patched, o - 8) and
                                  struct.unpack_from('<H', patched, o - 8)[0] <= 5745 <=
                                  struct.unpack_from('<H', patched, o - 7)[0])]
powers = {struct.unpack_from('<HHHHB', patched, o - 8)[4] for o in offs}

print('covering offsets applied:', len(offs))
print('after cap, all covering records still decode & span 5745:', not broken)
print('covering power set after cap:', sorted(powers))
print('plausible records before/after:', total(orig), total(patched))
print('file length before/after:', len(orig), len(patched))
print('only power bytes changed (all other bytes identical):',
      all((orig[i] == patched[i]) or (i in set(offs)) for i in range(len(orig))))
ok = (not broken and powers == {10} and total(orig) == total(patched)
      and len(orig) == len(patched))
print('\nPRE-FLIGHT', 'PASS' if ok else 'FAIL')
sys.exit(0 if ok else 1)
