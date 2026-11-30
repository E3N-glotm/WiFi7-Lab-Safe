import base64, struct, sys, re
# Premise-nailing decoder for the QCA regdb.bin (the file the firmware loads).
# Goal: stop guessing byte offsets by eye on base64; let python find the real
# record stride and the AR block, so the ch177 (5885) upper-bound edit is exact.
raw = open('regdb_stock.b64').read()
raw = ''.join(raw.split())  # strip newlines/spaces
# tolerate a stray leading token if present
try:
    data = base64.b64decode(raw)
except Exception:
    m = re.search(r'[A-Za-z0-9+/=]{40,}', raw)
    data = base64.b64decode(m.group(0))
print('bytes', len(data))
def u16(o): return struct.unpack_from('<H', data, o)[0]

# 1) country index table: 2-letter ASCII codes (two copies per 16-byte record)
codes = [(m.start(), m.group(1).decode()) for m in re.finditer(rb'([A-Z]{2})\x00\1\x00', data)]
print('index codes found:', len(codes))
ar_off = [o for o,c in codes if c == 'AR']
print('AR index entries at:', ar_off)

# 2) stride-agnostic freq-pair map: even offsets where u16,u16 both look like
#    channel freqs (2400..7200) and start<end
pairs = []
for off in range(0, len(data)-1, 2):
    s = u16(off); e = u16(off+2)
    if 2400 <= s <= 7200 and 2400 <= e <= 7200 and s < e and (e-s) < 1500:
        pairs.append((off, s, e))
print('freq-pair candidates:', len(pairs))
# cluster by region to reveal record stride
regions = {}
for off, s, e in pairs:
    key = off // 512
    regions.setdefault(key, []).append((off, s, e))
for k in sorted(regions):
    rp = regions[k]
    if len(rp) >= 3:
        gaps = sorted({rp[i+1][0]-rp[i][0] for i in range(len(rp)-1)})
        print('  region 0x%04x  n=%d  stride-gaps=%s' % (k*512, len(rp), gaps[:6]))

# 3) dump the AR block: index record is 16 bytes; the pointer to its rules is a
#    u32 inside it. Print the AR index record hex + every u32 that looks like an
#    in-file offset, then walk that offset as freq pairs.
for a in ar_off:
    rec = data[a:a+16]
    print('AR index record @%d:' % a, rec.hex())
    for o in range(0, 16, 4):
        ptr = struct.unpack_from('<I', rec, o)[0]
        if 0 < ptr < len(data):
            print('   field+%d ptr=%d' % (o, ptr))
            # walk from ptr
            for j in range(ptr, min(ptr+240, len(data)-1), 2):
                s = u16(j); e = u16(j+2)
                if 2400 <= s <= 7200 and 2400 <= e <= 7200 and s < e:
                    print('     @%d  %d-%d' % (j, s, e))
                    j += 4
