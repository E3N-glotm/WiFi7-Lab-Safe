import base64, sys
OUT = []
def P(*a):
    OUT.append(' '.join(str(x) for x in a))
# Offline gate: does the FULL MDT (amss20 file 288..11424) contain, as plaintext,
# the sha256 of each PT_LOAD segment's FILE bytes? For every PT_LOAD here
# filesz==memsz, so file bytes == loaded bytes (no padding ambiguity) -> a plain
# per-segment SHA-256 WOULD appear verbatim (forward, maybe reverse). If NONE of
# the 5 appear anywhere in the 11136-byte MDT, the stored segment digests are
# either keyed (HMAC/CE) or cover a non-obvious range -- i.e. NOT a recomputable
# plain file-byte SHA-256. No device, 0 reboots.
mdt = base64.b64decode(open('mdt_full.b64').read().strip())
P('MDT bytes =', len(mdt), '(want 11136)')
hexp = mdt.hex()
# sha256 of file[off:off+size] for the 5 PT_LOAD segments (computed on-device)
segs = [
 (12288, 88324, '7242bbd8bb6220eee2082468b2c3583b1c0985d2cd222a8fe44147b39a666f54'),
 (102400,46812,'e4960a7cafe16ca28be4d8c375bac9241184210686ce25e48fd86662e5de26a8'),
 (151552,38600,'a8f409b405f6db0ad6af529c23c934d1a1799c900476ed2ef991bb63cfe93a1c'),
 (192512,11524,'576de426d295c614b64c35842e1d31382b12685555dd60a07b3cc5091268030b'),
 (204800,5680, 'd2f9d4171c6df1c4dfbdf560ad6f9cae122e2b992c483de7a2577ed4e57635ec'),
]
def rsearch(hexstr, needle):
    rev = bytes.fromhex(needle)[::-1].hex()
    return hexstr.count(needle), hexstr.count(rev)
total=0
for off,size,h in segs:
    f,r = rsearch(hexp, h)
    total += f+r
    P('  seg off=%-7d size=%-6d sha256 fwd=%d rev=%d' % (off,size,f,r))
P('TOTAL sha256-of-file-bytes found in MDT =', total)
P('=>', 'PLAIN per-segment SHA-256 present (offline re-hash feasible)'
      if total>0 else 'NO plain file-byte SHA-256 anywhere -> keyed (HMAC/CE) or non-file range')
# also scan MDT for any 20/32/48/64-byte high-entropy runs to map what IS stored
def ent(b): return len(set(b))/max(1,len(b))
runs=[]; i=0; n=len(mdt)
while i<n:
    if mdt[i]!=0:
        j=i
        while j<n and mdt[j]!=0: j+=1
        if j-i>=16: runs.append((i,j-i))
        i=j
    else: i+=1
P('nonzero MDT runs (offset,len) first 20:', runs[:20])
open('hashans.txt','w').write('\n'.join(OUT))
