import base64, struct, sys, re
# M = file[288:11424] = the amss20 MDT metadata segment (hash tables + PMU + ECDSA sig + certs)
raw = open(sys.argv[1]).read().strip()
M = base64.b64decode(raw)
FOFF = 288  # file offset of M[0]
print("len(M)=", len(M))

# 1) locate the certificate area by ASCII 'Qualcomm'
qidx = [m.start() for m in re.finditer(rb'Qualcomm', M)]
certs_off = min(qidx) if qidx else len(M)
print("first 'Qualcomm' at file", FOFF+certs_off, " (cert/PKI area)")

# 2) the metadata/hash-table area = M[0:certs_off]. dump non-zero u32 descriptors
print("\n== u32 descriptor table M[0:256] (file 288..544) ==")
for i in range(0, 256, 4):
    v = struct.unpack_from('<I', M, i)[0]
    if v: print("  file %-6d off-in-M %-4d u32=%-12d" % (FOFF+i, i, v))

# 3) candidate hash blobs: high-entropy 20B(SHA1) and 32B(SHA256) windows in metadata area
def ent(b):
    return len(set(b))/len(b)
print("\n== candidate hash blobs in metadata (file 288..%d) ==" % (FOFF+certs_off))
for L in (20, 32, 64):
    found = 0
    for i in range(0, certs_off-L):
        w = M[i:i+L]
        if ent(w) > 0.92:  # near-random => hash-like
            # skip all-zero runs adjacency
            print("  %2dB @ file %-7d  %s" % (L, FOFF+i, w.hex()))
            found += 1
            if found >= 14: break

# 4) the ECDSA signatures: DER '30 45 02' / '30 46 02' (secp384 sig ~ 0x30 0x45/0x46)
print("\n== ECDSA-384 DER signature starts (30 44/45/46 02) ==")
for i in range(len(M)-4):
    if M[i]==0x30 and M[i+1] in (0x44,0x45,0x46,0x47) and M[i+2]==0x02:
        print("  sig @ file", FOFF+i)
