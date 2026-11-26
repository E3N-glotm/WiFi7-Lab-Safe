#!/system/bin/sh
# READ-ONLY discriminator: is the MDT segment check a plain (recomputable) hash or a
# keyed HMAC? sha256+sha1 each PT_LOAD segment AND the reg-region spans, then search
# the full MDT metadata (file 288..11424) for each digest (normal + reversed byte
# order). If a segment's digest appears in MDT => plain hash => offline re-hash is
# possible and only the ECDSA re-sign is the remaining gate. If none appear => HMAC/
# CE keyed => re-signing needs the key. No reboot, no writes: pure reads.
F=/vendor/firmware_mnt/image/peach/amss20.bin
T=/data/local/tmp
# full MDT as hex, lower, no spaces (for substring search)
dd if=$F bs=1 skip=288 count=11136 2>/dev/null | od -An -tx1 | tr -d ' \n' > $T/mdt.hex
echo "mdt.hex len=$(wc -c <$T/mdt.hex) (expect 22272)"

# PT_LOAD segments (from program headers): off:size
segs="12288:88324 102400:46812 151552:38600 192512:11524 204800:5680"
# reg-region candidate spans (reg table sits at 4543556, blob is 4530912..~4543964 and beyond)
reg="4530912:13056 4542976:2048 4543360:768 210480:$(($(wc -c <$F)-210480))"

hunt() { # $1 off $2 len ; compute sha256+sha1, grep mdt.hex forward + reversed
  b=$(dd if=$F bs=1 skip=$1 count=$2 2>/dev/null | sha256sum | cut -c1-64)
  b1=$(dd if=$F bs=1 skip=$1 count=$2 2>/dev/null | sha1sum | cut -c1-40)
  revb=$(echo $b | sed 's/\(..\)/\1 /g'|tr -d ' '|fold -w2|tac|tr -d '\n')
  f256=$(grep -oc "$b" $T/mdt.hex 2>/dev/null); r256=$(grep -oc "$revb" $T/mdt.hex 2>/dev/null)
  f1=$(grep -oc "$b1" $T/mdt.hex 2>/dev/null)
  printf "  off=%-8s len=%-8s sha256=%s  MDT[sha256 fwd=%s rev=%s sha1=%s]\n" "$1" "$2" "$b" "${f256:-0}" "${r256:-0}" "${f1:-0}"
}
echo "=== PT_LOAD segments ==="; for s in $segs; do set -- $(echo $s|tr ':' ' '); hunt $1 $2; done
echo "=== reg-region spans ===";  for s in $reg; do  set -- $(echo $s|tr ':' ' '); hunt $1 $2; done
echo "=== whole-file & whole-blob(after PT_LOAD) ==="
hunt 0 $(wc -c <$F)
hunt 210480 $(($(wc -c <$F)-210480))
echo "ALLDONE"
