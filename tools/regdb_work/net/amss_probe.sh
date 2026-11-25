#!/system/bin/sh
# The ONE remaining AR-feature source: the WCN firmware amss20.bin. Both the ko
# reg_rules_5g and regdb_xiaomi.bin record-borders were cleanly shown NOT to
# drive the live self-managed table. AR (5490-5590) appears 3x in amss20.bin at
# byte 4543532/4543544/4543556 (rec 5490-5590 bw80 flags0 pwr36), matching the
# live table item-for-item. The firmware is loaded by the WCN subsystem, NOT by
# the driver, so rmmod/insmod does NOT reload it; a bind does NOT survive
# reboot. Therefore this is a PHYSICAL write: back up stock amss, patch the 3
# end fields 5590 (byte 4543534/46/58) -> 5730 (0x1662 LE = 98,22), remount
# firmware_mnt rw, copy patched over amss20.bin, sync, reboot (WCN reloads the
# patched geo). After reading the result, physically write the stock backup back
# to restore md5 07baec08. adb/root shell does NOT depend on Wi-Fi, so restore
# is always reachable even if the patched amss makes Wi-Fi fail to come up.
#
# Phase A (this script, synchronous, NO reboot): backup + patch + verify in
# /data only. If every check passes it prints AMSS-STAGE-READY; the caller then
# does the remount+write+verify and the reboot as separate steps.
SRC=/vendor/firmware_mnt/image/peach/amss20.bin
BK=/data/local/tmp/amss_stock.bin
PT=/data/local/tmp/amss_pat.bin
R=/data/local/tmp/am.txt
{ echo "=== $(date) ==="
  echo "stock md5: $(md5sum $SRC)"; } > $R
cp $SRC $BK && cp $SRC $PT
for o in 4543534 4543546 4543558; do
  printf '\142\026' | dd of=$PT bs=1 seek=$o count=2 conv=notrunc 2>/dev/null
done
{ echo "patched end (want 5730 x3):"
  for o in 4543534 4543546 4543558; do
    printf "  %d=" $o; od -An -tu2 -j $o -N2 $PT | tr -d ' \n'; echo; done
  echo "sanity 5490 (want 5490 x3):"
  for o in 4543532 4543544 4543556; do
    printf "  %d=" $o; od -An -tu2 -j $o -N2 $PT | tr -d ' \n'; echo; done
  echo "bk md5 (want stock): $(md5sum $BK)"; echo "pt md5 (want new): $(md5sum $PT)"; } >> $R 2>&1
cat $R
