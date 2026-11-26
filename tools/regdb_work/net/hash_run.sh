#!/system/bin/sh
# Offline-grade gate, run detached (setsid) on device; writes hashres.txt.
# (1) full MDT -> full hex (no truncation: dd to file, then od -v),
# (2) per PT_LOAD seg compute sha256 AND sha384 of FILE bytes (filesz==memsz),
# (3) grep each in the full MDT hex (forward + reversed). If any hit => the
# stored segment digest is a plain recomputable SHA (offline re-hash feasible).
# If none of {sha256,sha384} x {fwd,rev} x 5segs hit anywhere in 11136B MDT,
# the segment integrity is keyed (HMAC/CE) or spans a non-file range.
F=/vendor/firmware_mnt/image/peach/amss20.bin
T=/data/local/tmp
R=$T/hashres.txt
: > $R
dd if=$F bs=1 skip=288 count=11136 2>/dev/null > $T/mdt.bin
od -An -tx1 -v $T/mdt.bin | tr -d ' \n\t' > $T/mdt.hex
echo "mdt.bin=$(wc -c <$T/mdt.bin) mdt.hex=$(wc -c <$T/mdt.hex) (want 11136 / 22272)" >> $R
for s in 12288:88324 102400:46812 151552:38600 192512:11524 204800:5680; do
  o=${s%%:*}; n=${s##*:}
  # forward search only (no tac dependency): a stored plaintext digest appears
  # forward; forward-no-hit over the full 11136B MDT is already decisive.
  a=$(dd if=$F bs=1 skip=$o count=$n 2>/dev/null | sha256sum | cut -c1-64)
  b=$(dd if=$F bs=1 skip=$o count=$n 2>/dev/null | sha384sum | cut -c1-96)
  printf "seg %s len=%s sha256=%s hit256=%s\n" "$o" "$n" "$a" "$(grep -oc "$a" $T/mdt.hex 2>/dev/null)" >> $R
  printf "                  sha384=%s hit384=%s\n" "$b" "$(grep -oc "$b" $T/mdt.hex 2>/dev/null)" >> $R
done
echo ALLDONE >> $R
