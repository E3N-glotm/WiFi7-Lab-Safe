#!/system/bin/sh
# DECISIVE regdb_xiaomi.bin boundary probe. Earlier regdb edits used regdb.bin
# (NOT the loaded file) or the power pool. regdb_xiaomi.bin IS the loaded file
# (proven) and CONTAINS the AR (5490-5590)+(5650-5730) records the self-managed
# table renders. The ko reg_rules_5g copy is ignored by the render, so the
# render source must be regdb_xiaomi.bin. Merge the (5490-5590) end -> 5730 to
# cover 5600/5620/5640 (ch120/124/128). Country stays AR (no country switch).
# End fields (the 5590 of each (5490,5590,...) 5-u16 record) are BYTE offsets
# 9168/9180/9192/9708 (the od "pair@N" printout is ALREADY a byte offset:
# 5490 at 9166 -> 5590 at 9168; first attempt wrongly used 18328=2x). 5730 =
# 0x1662 little-endian = 98,22. bind is non-persistent; reboot restores bac61efe.
F=/vendor/firmware_mnt/image/peach/regdb_xiaomi.bin
T=/data/local/tmp/peach_rdb.bin
R=/data/local/tmp/rd.txt
cp $F $T
{ echo "=== START $(date) ==="; echo "orig md5: $(md5sum $F) size=$(wc -c <$F)"; } > $R
for o in 9168 9180 9192 9708; do
  printf '\142\026' | dd of=$T bs=1 seek=$o count=2 conv=notrunc 2>/dev/null
done
{ echo "merged end-field check (want 5730 x4):"
  for o in 9168 9180 9192 9708; do
    printf "  %d=" $o; od -An -tu2 -j $o -N2 $T | tr -d ' \n'; echo; done
  echo "sanity: 5490 must still be at 9166/9178/9190/9706:"
  for o in 9166 9178 9190 9706; do
    printf "  %d=" $o; od -An -tu2 -j $o -N2 $T | tr -d ' \n'; echo; done
  echo "tfile md5: $(md5sum $T)"; } >> $R
{ echo "BEFORE mid:"; iw phy 2>/dev/null | grep -E '560[024]\.0 MHz \['
  echo "BEFORE 5G en=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}')"; } >> $R
mount -o bind $T $F && echo "BIND-OK" >> $R || { echo "BIND-FAIL" >> $R; exit 1; }
svc wifi disable; sleep 4
rmmod qca_cld3_peach_v2 2>>$R && echo "RMMOD-OK" >> $R || echo "RMMOD-FAIL" >> $R
insmod /vendor/lib/modules/qca_cld3_peach_v2.ko country_code=AR enable_11d=0 2>>$R && echo "INSMOD-OK" >> $R || echo "INSMOD-FAIL" >> $R
svc wifi enable
sleep 45
{ echo "=== AFTER (regdb_xiaomi 5590->5730, AR) ==="
  echo "country: $(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}')"
  echo "link: $(iw dev wlan0 link 2>/dev/null | head -1 | tr -s ' ')"
  echo "5G en=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band /{b=0}b&&/MHz \[/&&!/disabled/{c++}END{print c+0}')"
  echo "mid band:"; iw phy 2>/dev/null | grep -E '560[024]\.0 MHz \['
  echo "reg 5490/5650 rows:"; iw reg get 2>/dev/null | grep -E '5490 - 5|5650 - 5'
  echo "md5 AFTER: $(md5sum $F)"; echo -n "MOUNTS="; grep -cF regdb_xiaomi /proc/mounts
  echo ALLDONE; } >> $R 2>&1
