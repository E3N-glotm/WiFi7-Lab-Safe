#!/system/bin/sh
# Decisive, country-code-independent test of whether the self-managed PHY
# reads the ko reg_rules table. Patch ALL 29 records covering 5745 (the
# contiguous run 2216378..2216658, power byte at +6 => 2216384+10k, k=0..28)
# DOWN to 20 dBm. Lowering cannot be masked by a clamp (D raised to 40, which
# a 36 cap would have hidden). Bind the patched ko, reload the driver with the
# AR self-lock, reconnect, and read back the 5735 ceiling. bind is not
# persistent; reboot restores stock. vendor ko md5 4ffae371 never touched.
K=/vendor/lib/modules/qca_cld3_peach_v2.ko
T=/data/local/tmp/peach_tko.ko
R=/data/local/tmp/rko.txt
cp $K $T
{ echo "=== START $(date) ==="; echo "vendor md5: $(md5sum $K)"; } > $R
# write 20 (octal 024) into all 29 covering power bytes
off=2216384
i=0
while [ $i -lt 29 ]; do
  printf '\024' | dd of=$T bs=1 seek=$off count=1 conv=notrunc 2>/dev/null
  off=$((off+10)); i=$((i+1))
done
{ echo "patched spot-checks (must all be 20):"
  for p in 2216384 2216444 2216664; do
    printf "  %d=" $p; od -An -tu1 -j $p -N1 $T | tr -d ' \n'; echo; done
  echo "tcap md5: $(md5sum $T)"; } >> $R
# BEFORE
{ echo "BEFORE link/tx:"; iw dev wlan0 link 2>/dev/null | sed -n '1,2p;/freq/p'
  echo "BEFORE 5745 phy:"; iw phy 2>/dev/null | grep -F '5745.0 MHz ['
  echo "BEFORE reg 5735:"; iw reg get 2>/dev/null | grep -E '5735 - 58'; } >> $R
mount -o bind $T $K && echo "BIND-OK" >> $R || { echo "BIND-FAIL" >> $R; exit 1; }
svc wifi disable; sleep 4
rmmod qca_cld3_peach_v2 2>>$R && echo "RMMOD-OK" >> $R || echo "RMMOD-FAIL" >> $R
insmod "$K" country_code=AR enable_11d=0 2>>$R && echo "INSMOD-PATCH-OK" >> $R || echo "INSMOD-PATCH-FAIL" >> $R
svc wifi enable
sleep 45
{ echo "=== AFTER (patched ko, country AR) ==="
  echo "country: $(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}')"
  echo "link: $(iw dev wlan0 link 2>/dev/null | head -1 | tr -s ' ')"
  echo "5745 phy: $(iw phy 2>/dev/null | grep -F '5745.0 MHz [')"
  echo "reg 5735 rows:"; iw reg get 2>/dev/null | grep -E '5735 - 58'
  echo "5G en=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}') ch14=$(iw phy 2>/dev/null | grep -cF '2484.0 MHz [')"
  echo "vendor md5 AFTER: $(md5sum $K)"
  echo -n "MOUNTS="; grep -cF peach_v2.ko /proc/mounts
  echo ALLDONE; } >> $R 2>&1
