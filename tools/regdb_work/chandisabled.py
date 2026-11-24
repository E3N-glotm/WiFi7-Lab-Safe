"""For every built-in reg_dmn_pair, report which of the 8 currently-disabled
channels on this device would be ENABLED, and what that domain costs.

The disabled set (AR profile, live): 2.4G ch14; 5G ch120/124/128/169/173/177;
6G ch2/ch233. A channel is enabled iff some rendered rule's [start,end] covers
its centre frequency. This is the same model already validated row-for-row
against live AR/US readbacks (see render.py / chancov.py).
"""
import hosttables as H

# channel -> centre frequency in MHz
DIS = [
    ("2.4", 14, 2484),
    ("5", 120, 5600), ("5", 124, 5620), ("5", 128, 5640),
    ("5", 169, 5845), ("5", 173, 5865), ("5", 177, 5885),
    ("6", 2, 5965), ("6", 233, 7115),
]


def rows_of(sym):
    p = H.PAIRS.get(sym)
    if not p:
        return []
    out = []
    for dmn in (p.get("dmn2"), p.get("dmn5")):
        for n in H.DOMAINS.get(dmn, {}).get("rules", []):
            r = H.RULES.get(n)
            if r:
                out.append(r)
    return out


def covered(rows, band, freq):
    for r in rows:
        if r["start"] <= freq <= r["end"]:
            f = r["flags"]
            flags = []
            if "RADAR" in f:
                flags.append("DFS")
            if "NO_IR" in f or "NO-IR" in f:
                flags.append("NO-IR")
            if "NO_OUTDOOR" in f or "NO-OUTDOOR" in f:
                flags.append("NO-OUTDOOR")
            return r["pwr"], flags
    return None, []


# which pairs cover each disabled channel
cover = {i: [] for i in range(len(DIS))}
for sym in sorted(H.PAIRS):
    rows = rows_of(sym)
    if not rows:
        continue
    dfs = sum(1 for r in rows if "RADAR" in r["flags"])
    nir = sum(1 for r in rows if "NO_IR" in r["flags"] or "NO-IR" in r["flags"])
    has6 = any(r["start"] >= 5925 for r in rows)
    maxp = max((r["pwr"] for r in rows), default=0)
    for i, (band, num, freq) in enumerate(DIS):
        pwr, fl = covered(rows, band, freq)
        if pwr is not None:
            cover[i].append((sym, H.PAIR_IDS.get(sym), pwr, ",".join(fl) or "-",
                             dfs, nir, has6, maxp))

print("=== which built-in domains enable each currently-disabled channel ===")
for i, (band, num, freq) in enumerate(DIS):
    hits = cover[i]
    print("\n-- %s ch%d (%d MHz): %d built-in pairs cover it" % (band, num, freq, len(hits)))
    for sym, pid, pwr, fl, dfs, nir, has6, maxp in sorted(hits, key=lambda x: (x[4]+x[5], -x[2]))[:6]:
        print("   %-16s id=%-4s pwr=%-3d %-22s DFS=%-2d NO-IR=%d 6G=%s max=%d"
              % (sym, pid, pwr, fl, dfs, nir, has6, maxp))
    if not hits:
        print("   NONE -> not reachable by ANY built-in domain")

# the global question: is there one pair that enables the most of the 8 while
# keeping the AR guarantees (DFS=0, NO-IR=0, 6G present)?
print("\n=== best single domains by (# of the 8 enabled) ===")
score = []
for sym in sorted(H.PAIRS):
    rows = rows_of(sym)
    if not rows:
        continue
    n = sum(1 for i, (band, num, freq) in enumerate(DIS) if covered(rows, band, freq)[0] is not None)
    dfs = sum(1 for r in rows if "RADAR" in r["flags"])
    nir = sum(1 for r in rows if "NO_IR" in r["flags"] or "NO-IR" in r["flags"])
    cov24 = sum(1 for c in range(1, 15) if covered(rows, "2.4", 2412 + 5 * (c - 1) if c < 14 else 2484)[0] is not None)
    has6 = any(r["start"] >= 5925 for r in rows)
    maxp = max((r["pwr"] for r in rows), default=0)
    score.append((n, dfs, nir, has6, cov24, maxp, sym, H.PAIR_IDS.get(sym)))
score.sort(reverse=True)
print(" #of8 DFS NO-IR 6G ch24 max  domain id")
for n, dfs, nir, has6, cov24, maxp, sym, pid in score[:12]:
    print("  %-3d %-3d %-5d %-3s %-4d %-3d %-16s %s"
          % (n, dfs, nir, "y" if has6 else "n", cov24, maxp, sym, pid))
