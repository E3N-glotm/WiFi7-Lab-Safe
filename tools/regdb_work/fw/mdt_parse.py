import base64, struct, sys, re
import base64, struct, sys, re
# Offline decode of the Qualcomm ELF-MDT metadata (amss20 file 288..11424).
# Writes its answer to ans.txt via open().write() (python stdout is NOT captured
# by this Windows exec channel, but file writes are reliable).
# Goal: read hash_seg_info -> hash_algo (plain SHA vs keyed HMAC) and the
# per-segment hash entries (segment_type, dest, source_addr, size,
# sw_hash_result offset) so we can tell WHICH entry covers the reg region
# (file 0x4543556) and HOW it is hashed -- WITHOUT a device, 0 reboots.
M = base64.b64decode(open(sys.argv[1]).read().strip())
FOFF = 288
print("len(M)=", len(M), "(full MDT seg = 11136; this copy may be truncated)")
qidx = [m.start() for m in re.finditer(rb'Qualcomm', M)]
certs = min(qidx) if qidx else len(M)
print("cert/PKI area starts at file", FOFF+certs)
def u32(i):
    return struct.unpack_from('<I', M, i)[0] if i+4 <= len(M) else 0
print("\n== metadata header u32 walk (labelled) ==")
for i in range(0, 272, 4):
    v = u32(i); g=''
    if i==0 and v==0: g='qstart=0'
    if 0<v<=16: g+=' small(count/algo?)'
    if 0x40200000 <= v <= 0x4040ffff: g+=' SECTION-type?'
    if 1000000 <= v <= 9500000: g+=' addr-ish?'
    if 4096<=v<=8000000 and v%4==0: g+=' size?'
    if v and g: print("  M+%-4d (file %-6d) = %-12d %s" % (i, FOFF+i, v, g))
def ent(b): return len(set(b))/len(b)
print("\n== hash-table entries: descriptor window before each high-entropy blob ==")
for L in (20,32,64):
    i=0; shown=0
    while i+L < certs and shown<3:
        w=M[i:i+L]
        if ent(w)>0.92:
            print("  blob %2dB @file %-7d = %s" % (L, FOFF+i, w.hex()))
            s=i-40
            print("     back-u32:", " ".join("%d"%u32(j) for j in range(max(0,s), i, 4)))
            shown+=1
        i+=L
print("\n== possible section-table entries (type,ver,off,size) ==")
for i in range(0, certs-16, 4):
    t=u32(i)
    if 0x40200000 <= t <= 0x4040ffff:
        print("  @M+%d type=0x%08x ver=%d off=%d size=%d" % (i, t, u32(i+4), u32(i+8), u32(i+12)))
print("DONE")
