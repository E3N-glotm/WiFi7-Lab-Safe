#!/system/bin/sh
# Scan candidate alpha2 codes for coverage of the 8 still-disabled channels on
# this device. Temporarily reloads the driver WITHOUT country_code so the
# framework force-country-code push is not blocked by the enable_11d=0 lock,
# then probes each code. Results land in /data/local/tmp/ccscan.txt so the run
# survives the MCP channel dropping during Wi-Fi reloads.
#
# Disabled-channel frequencies on this PHY (from iw phy): 2.4G ch14=2484;
# 5G ch120/124/128=5600/5620/5640, ch169/173/177=5845/5865/5885;
# 6G ch2/ch233=5960/7115.
R=/data/local/tmp/ccscan.txt
> "$R"
TARGETS="2484 5600 5620 5640 5845 5865 5885 5960 7115"
svc wifi disable; sleep 3
rmmod qca_cld3_peach_v2 2>>"$R"
insmod /vendor/lib/modules/qca_cld3_peach_v2.ko 2>>"$R" \
  && echo INSMOD-UNLOCKED-OK >> "$R" || echo INSMOD-FAIL >> "$R"
svc wifi enable
i=0
while [ $i -lt 30 ]; do
  cmd wifi get-country-code >/dev/null 2>&1 && break
  sleep 2; i=$((i+1))
done
probe() {
  cc=$1
  cmd wifi force-country-code enabled "$cc" >/dev/null 2>&1
  sleep 9
  c=$(iw reg get 2>/dev/null | sed -n '/self-managed/{n;p}')
  e24=$(iw phy 2>/dev/null | awk '/Band 1:/{b=1;next}/Band [0-9]/{b=0} b&&/MHz \[/{if($0!~/disabled/)c++} END{print c+0}')
  e5=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band [0-9]/{b=0} b&&/MHz \[/{if($0!~/disabled/)c++} END{print c+0}')
  e6=$(iw phy 2>/dev/null | awk '/Band 4:/{b=1;next}/Band [0-9]/{b=0} b&&/MHz \[/{if($0!~/disabled/)c++} END{print c+0}')
  p5=$(iw phy 2>/dev/null | awk '/Band 2:/{b=1;next}/Band [0-9]/{b=0} b&&/\(([0-9.]+) dBm\)/{if(match($0,/\(([0-9.]+) dBm\)/)){v=substr($0,RSTART+1,RLENGTH-6)+0; if(v>m)m=v}} END{printf "%s",m+0}')
  { printf '=== %s [%s] en24=%s en5=%s en6=%s p5max=%s\n' "$cc" "$c" "$e24" "$e5" "$e6" "$p5"
    printf '   '
    for f in $TARGETS; do
      st=$(iw phy 2>/dev/null | grep -F "$f.0 MHz" | sed "s/.*MHz //")
      [ -n "$st" ] && printf '%s=%s ' "$f" "$st"
    done
    printf '\n'
  } >> "$R" 2>&1
}
for cc in NZ AU NF HM CX CK PA NI TW XA US; do probe "$cc"; done
echo ALLDONE >> "$R"
