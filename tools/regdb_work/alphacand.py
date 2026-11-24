"""Which alpha2 codes are worth a live sweep to open the 8 disabled channels?

The live self-managed table is rendered from the host alpha2 table, but the
source tree on disk is NOT this firmware's exact version, so alpha2->pair here
is only a CANDIDATE GENERATOR; every result still needs a live force sweep.
For each alpha2 we score the domain it selects by (channels-of-the-8 opened,
DFS=0, NO-IR=0, 6G kept, max power) so the sweep tests the best first.
"""
import re
import chandisabled as C
import hosttables as H

C_ = open('net/mi_reg_db.c', encoding='utf-8', errors='replace').read()


def tables():
    for m in re.finditer(r'g_all_countries\[\] = \{(.*?)\n\};', C_, re.S):
        for row in re.finditer(r'CE\(([^)]*)\)', m.group(1)):
            t = [x.strip() for x in row.group(1).split(',')]
            if len(t) < 4:
                continue
            yield t[3], t[1]  # alpha2, pair_sym


seen = {}
for alpha, psym in tables():
    seen.setdefault(alpha, set()).add(psym)

rows = []
for alpha, syms in seen.items():
    best = None
    for sym in syms:
        if sym not in H.PAIRS:
            continue
        rws = C.rows_of(sym)
        if not rws:
            continue
        n = sum(1 for band, num, f in C.DIS if C.covered(rws, band, f)[0] is not None)
        dfs = sum(1 for r in rws if 'RADAR' in r['flags'])
        nir = sum(1 for r in rws if 'NO_IR' in r['flags'] or 'NO-IR' in r['flags'])
        has6 = any(r['start'] >= 5925 for r in rws)
        p5hi = max((r['pwr'] for r in rws if 5700 <= r['start'] < 5925), default=0)
        # prefer: open many of the 8, keep DFS=0/NO-IR=0/6G, high 5G-upper power
        key = (n, 1 if dfs == 0 else 0, 1 if nir == 0 else 0,
               1 if has6 else 0, p5hi)
        if best is None or key > best[0]:
            best = (key, sym, n, dfs, nir, has6, p5hi)
    if best:
        rows.append((best[0], alpha, best[1], best[2], best[3], best[4],
                     best[5], best[6]))

rows.sort(reverse=True)
print('alpha2  pair            of8 DFS NO-IR 6G 5Ghi   (offline candidate, MUST verify live)')
for key, alpha, sym, n, dfs, nir, has6, p5hi in rows[:40]:
    print('%-7s %-16s %-3d %-3d %-5d %-2s %-4d' % (alpha, sym, n, dfs, nir,
                                                    'y' if has6 else 'n', p5hi))
