#!/system/bin/sh
# Frequency-edge probe (the decisive ko test, country-code-independent):
# reg_rules_5g is a MIXED pool of every country's rules. AR renders
# 5490-5590 and 5650-5730 (the mid gap 5600-5640 = ch120/124/128 is skipped)
# from the (5490-5590) records. The down-power test only touched records
# >=2216378 (high band) and proved power does NOT come from this table; the
# mid-band FREQUENCY structure was never probed. Here merge the 4 (5490-5590)
# records' end field 5590 -> 5730 (offset = rec start +2), making 5490-5730.
# 5730 = 0x1662 little-endian = 98,22. If ch120/124/128 then ENABLE, the
# self-managed render DOES read this table's freq edges (power is capped
# elsewhere). If they stay disabled, the render source is another copy.
K=/vendor/lib/modules/qca_cld3_peach_v2.ko
T=/data/local/tmp/peach_fko.ko
R=/data/local/tmp/rf.txt
cp $K $T
{ echo "=== START $(date) ==="; echo "vendor md5: $(md5sum $K)"; } > $R
# 4 end-field offsets currently holding 5590 (rec starts 2216248/58/68/78)
for o in 2216250 2216260 2216270 2216280; do
  printf '\142\026' | dd of=$T bs=1 seek=$o count=2 conv=notrunc 2>/dev/null
done
{ echo "merged end-field check (want 5730 x4):"
  for o in 2216250 2216260 2216270 2216280; do
    printf "  %d=" $o; od -An -tu2 -j $o -N2 $T | tr -d ' \n'; echo; done
  echo "tko md5: $(md5sum $T)"; } >> $R
{ echo "BEFORE mid band:"; iw phy 2>/dev/null | grep -E '560[024]\.0 MHz \['
  echo "BEFORE 5G en=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}')"; } >> $R
mount -o bind $T $K && echo "BIND-OK" >> $R || { echo "BIND-FAIL" >> $R; exit 1; }
svc wifi disable; sleep 4
rmmod qca_cld3_peach_v2 2>>$R && echo "RMMOD-OK" >> $R || echo "RMMOD-FAIL" >> $R
insmod "$K" country_code=AR enable_11d=0 2>>$R && echo "INSMOD-OK" >> $R || echo "INSMOD-FAIL" >> $R
svc wifi enable
sleep 45
{ echo "=== AFTER (5590->5730 merged, country AR) ==="
  echo "country: $(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}')"
  echo "link: $(iw dev wlan0 link 2>/dev/null | head -1 | tr -s ' ')"
  echo "5G en=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}')"
  echo "mid band:"; iw phy 2>/dev/null | grep -E '560[024]\.0 MHz \['
  echo "reg 5490/5650 rows:"; iw reg get 2>/dev/null | grep -E '5490 - 5|5650 - 5'
  echo "vendor md5 AFTER: $(md5sum $K)"; echo -n "MOUNTS="; grep -cF peach_v2.ko /proc/mounts
  echo ALLDONE; } >> $R 2>&1
