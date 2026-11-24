#!/system/bin/sh
# Decisive test: does the firmware regdb pool bind actual connected TX?
#
# iw shows a 36 dBm ceiling on ch149/5745 but the connected interface sits at
# 20.00 dBm at -40 dBm signal, so power control - not regulation - may be what
# sets 20. Cap EVERY pool power byte covering 5745 (40 of them, one per shared
# country plan, so whichever the firmware selects gets capped) to 10 dBm and
# reconnect. TX falling to <=10 proves regdb binds TX (route B viable); TX
# staying ~20 proves the ceiling is set below regdb and only route A (pin the
# domain independent of Android) can change what the firmware enforces.
#
# Offsets were computed offline by txprobe.py against r2.bin, which is this
# file (md5 bac61efe...), and byte-checked on-device (0x245a=23, 0x2466=30,
# 0x2472=20 all match). All 40 are currently 20-36.
X=/vendor/firmware_mnt/image/peach/regdb_xiaomi.bin
T=/data/local/tmp/tcap.bin
R=/data/local/tmp/rD.txt
OFFS="9306 9318 9330 9342 9354 9366 9378 9390 9402 9414 9426 9438 9450 9462 9474 9486 9498 9510 9522 9594 9654 9690 9702 9822 9834 9858 9918 9930 9978 10026 10086 10134 10194 10242 10278 10374 10422 10530 10614 10626"
cp /data/local/tmp/xiaomi_live_backup.bin $T
for p in $OFFS; do printf '\012' | dd of=$T bs=1 seek=$p count=1 conv=notrunc 2>/dev/null; done
{ echo "=== START $(date) ==="
  echo "tcap md5: $(md5sum $T)"
  echo "spot-check (all must be 10):"
  for p in 9306 9318 9330 10626; do printf '  %d=' $p; od -An -tu1 -j $p -N1 $T | tr -d ' \n'; echo; done
} > $R
echo "--- BEFORE: actual TX on link ---" >> $R
iw dev wlan0 info 2>/dev/null | grep -iE 'channel|txpower' >> $R
mount -o bind $T $X && echo BIND-OK >> $R || echo BIND-FAIL >> $R
svc wifi disable; sleep 3; svc wifi enable; sleep 40
{ echo "=== TEST: all 5745 pool power bytes capped to 10 dBm ==="
  echo "link:"; iw dev wlan0 link 2>/dev/null | sed -n '1,2p;/freq/p'
  echo "interface (ACTUAL TX):"; iw dev wlan0 info 2>/dev/null | grep -iE 'channel|txpower'
  echo "visible reg row for 5735-5835:"; iw reg get 2>/dev/null | grep -E '57[0-9]{2} - 58'
  echo "country: $(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}')"
} >> $R 2>&1
umount $X
{ echo "=== END $(date) ==="; echo "vendor md5 AFTER:"; md5sum $X
  echo -n "MOUNTS="; grep -cF regdb /proc/mounts; echo ALLDONE; } >> $R 2>&1
