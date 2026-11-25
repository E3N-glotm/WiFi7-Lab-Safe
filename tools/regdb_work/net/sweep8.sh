#!/system/bin/sh
# Live sweep: for candidate alpha2 codes, report whether each of the 8
# currently-disabled channels becomes ENABLED, and its power/DFS state.
# Output is appended to /data/local/tmp/r8.txt so the run survives the
# network-backed MCP channel dropping when a code reloads the driver.
# Restores AR (the known-good locked code) at the end.
R=/data/local/tmp/r8.txt
# the 8 disabled channel centre frequencies (MHz), plus ch14
CH="2484 5600 5620 5640 5845 5865 5885 5965 7115"

probe() {
  # $1 = freq ; print "freq STATE [dfs] power"
  line=$(iw phy 2>/dev/null | grep -F "$1.0 MHz [")
  if [ -z "$line" ]; then echo "  $1 ABSENT"; return; fi
  st=ENABLED; echo "$line" | grep -qF 'disabled' && st=DISABLED
  d=""; echo "$line" | grep -qiF 'radar' && d="[DFS]"
  n=""; echo "$line" | grep -qiF 'no IR' && n="[NO-IR]"
  p=$(echo "$line" | sed -n 's/.*(\([0-9.]*\) dBm).*/\1/p')
  [ -z "$p" ] && p=$(echo "$line" | sed -n 's/.*(\([a-zA-Z]*\)).*/\1/p')
  echo "  $1 $st $d$n ${p}dBm"
}

# control baseline AR, then the alpha2 codes that carry APL25_ETSIC(117) /
# APL26_ETSIC(114) in the reference dumps (offline lead; live decides), plus
# US as the known 5835-5895 reference for ch169/173/177.
for cc in AR AU CX HM NF CK NU NZ US; do
  cmd wifi force-country-code enabled "$cc" >/dev/null 2>&1
  sleep 9
  {
    echo "===== $cc : $(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}') ====="
    echo "  2.4 en=$(iw phy 2>/dev/null | awk '/Band 1:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}') \
5G en=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}') \
6G en=$(iw phy 2>/dev/null | awk '/Band 4:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}') \
DFSrows=$(iw phy 2>/dev/null | grep -ciF 'radar detection')"
    for f in $CH; do probe "$f"; done
  } >> $R 2>&1
done

# restore the locked known-good code
cmd wifi force-country-code enabled AR >/dev/null 2>&1; sleep 6
echo "ALLDONE restored=$(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}')" >> $R
echo ALLDONE >> $R
