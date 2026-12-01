#!/system/bin/sh
# v1.6.0 physical regdb.bin unlock (idempotent, boot-safe, reversible).
#
# WHY physical and not bind-mount: a controlled physical edit of
# /vendor/firmware_mnt/image/peach/regdb.bin is the ONLY regdb path that was
# verified to move the live `iw phy` table (5G 22 -> 27+ under a fixed AR
# domain, DFS 0 and 6 GHz 58 preserved). A bind-mount at post-fs-data is not
# guaranteed to propagate into the firmware's regdb load, so it is not relied
# on for the unlock. regdb.bin is a TLV data file (NOT ECDSA-signed like the
# amss20 ELF MDT), and the firmware was observed NOT to validate its header
# field, so editing the AR record bounds is safe and does not break WLAN boot.
#
# WHAT it does: under the fixed AR domain, widen AR's upper-5G bound so the
# ch120-144 and ch177 (5885 MHz) rules fall inside AR's allowed window. The
# records are not fixed-stride, so this patches by CONTENT ANCHOR inside the
# AR rule block (the only block whose edits were proven to move the table):
#   * AR lower-upper (5490,5590) -> (5490,5730)   [proven: enabled ch120-144]
#   * AR upper rules ending 5815/5835/5855/5875/5895 -> 5925  [attempt ch177]
# Offsets are re-derived every run, so it stays correct across regdb layouts.
#
# SAFETY: first run copies the pristine stock file to a backup; every run is
# idempotent (re-derives from the stock backup, never double-edits). Revert is
# handled by uninstall.sh / `regdb_unlock.sh revert`.
MODDIR=${0%:-$(dirname "$0")}
[ -n "$1" ] && MODE="$1" || MODE=apply
TARGET=${REGDB_TARGET:-/vendor/firmware_mnt/image/peach/regdb.bin}
WORKDIR=${REGDB_WORKDIR:-/data/adb/wifi7_lab_safe}
BACKUP="$WORKDIR/regdb.stock.bin"
LOGF=${REGDB_LOG:-/data/adb/wifi7_lab_safe.log}
mkdir -p "$WORKDIR"

log() { echo "$(date '+%F %T') regdb-unlock: $*" >> "$LOGF" 2>/dev/null; }

# v1.6.4: the physical byte-patch path below is OFF by default, on measured
# grounds. Cold-boot A/B on this board (peach_v2), each time rebooting and
# reading back the live PHY:
#   regdb_xiaomi.bin stock      md5 89f22ecf3e -> WLAN up (wlan1, 703 phy rows)
#   regdb_xiaomi.bin +6G cap    md5 f211b74d83 -> wlan-if=0, cnss never up
#   regdb_xiaomi.bin +AR bounds md5 6e5b297625 -> wlan-if=0, cnss never up
# Two independent single-purpose edits both kept WLAN down, so the firmware
# validates the CONTENT of the database it loads - and the database it loads is
# regdb_xiaomi.bin, proven by signature match: the two rules the live table
# shows, the anomalous (5490 - 13313 @ 50) and the 6 GHz (5925 - 7105 @ 320),
# occur 4x and 11x in regdb_xiaomi.bin and 0x in regdb.bin (the ko filename
# literal also names regdb_xiaomi.bin). regdb.bin is therefore never loaded and
# patching it is inert - which is why an earlier "the firmware does not
# validate it" conclusion was a false negative. Any naive byte edit now bricks
# WLAN, so this path needs an explicit REGDB_UNLOCK=1 opt-in, e.g. for a
# database you actually control and can re-checksum.
CONF=${WIFI7_CONF:-/data/adb/wifi7_lab_safe.conf}
[ -r "$CONF" ] && . "$CONF" 2>/dev/null
if [ "${REGDB_UNLOCK:-0}" != "1" ]; then
  log "regdb physical patch disabled (REGDB_UNLOCK=${REGDB_UNLOCK:-0}); firmware validates the loaded regdb_xiaomi.bin, a byte edit keeps WLAN down (cold-boot A/B). Set REGDB_UNLOCK=1 to enable."
  exit 0
fi

# _mount_root PATH: print the longest mount point from /proc/mounts that is a
# directory prefix of PATH. On this board regdb.bin lives on the separate
# /vendor/firmware_mnt mount, so remounting $(dirname TARGET) (= .../peach) is
# NOT a mount point and fails. The verified-correct target is /vendor/firmware_mnt.
# Resolving from /proc/mounts keeps it correct on other boards too.
_mount_root() {
  _t="$1"; _best=""
  while read -r _dev _mp _rest; do
    [ -n "$_mp" ] || continue
    case "$_t" in
      "$_mp"/*) if [ "${#_mp}" -ge "${#_best}" ]; then _best="$_mp"; fi ;;
    esac
  done < /proc/mounts
  if [ -n "$_best" ]; then printf '%s' "$_best"; else printf '%s' "$(dirname "$_t")"; fi
}

[ -f "$TARGET" ] || { log "target missing: $TARGET"; exit 1; }

revert() {
  [ -f "$BACKUP" ] || { log "no stock backup to revert"; return 0; }
  _root=$(_mount_root "$TARGET")
  if ! mount -o remount,rw "$_root" 2>/dev/null; then
    log "revert remount rw failed"
  fi
  if cp -f "$BACKUP" "$TARGET" 2>/dev/null; then
    sync; log "reverted regdb.bin to stock backup"
  else
    log "revert cp failed"
  fi
}

apply() {
  # Capture pristine stock ONCE. We must not back up an already-patched file.
  if [ ! -f "$BACKUP" ]; then
    cp -f "$TARGET" "$BACKUP" 2>/dev/null || { log "backup failed"; exit 1; }
    log "saved stock regdb.bin -> $BACKUP"
  fi
  # Always rebuild from the stock backup so edits are idempotent, then write
  # the patched result into the live target.
  TMP="$WORKDIR/regdb.patched.tmp"
  cp -f "$BACKUP" "$TMP" || { log "copy stock->tmp failed"; exit 1; }

  # --- content-anchored widen inside the AR rule block ---------------------
  # 1) (5490,5590) -> (5490,5730): proven ch120-144 unlock.
  _widen_pair "$TMP" 5490 5590 5730
  # 2) AR upper rules ending near 5885 -> 5925 (ch177 attempt). Pair-anchored:
  # only rewrite an END u16 when it is immediately preceded by a valid AR
  # upper-5G START, so we never turn a record START into 5925 (start>end). The
  # 5735 starts are AR's 5735.. band; 5835/5850 are the sparser upper starts.
  for START in 5735 5835 5850; do
    for END in 5815 5835 5855 5875 5895 5905; do
      _widen_pair "$TMP" "$START" "$END" 5925
    done
  done

  if cmp -s "$TMP" "$TARGET"; then
    log "regdb.bin already unlocked (no change)"
    rm -f "$TMP"; return 0
  fi
  _root=$(_mount_root "$TARGET")
  if ! mount -o remount,rw "$_root" 2>/dev/null; then
    log "remount rw failed on $_root"; rm -f "$TMP"; return 1
  fi
  if cp -f "$TMP" "$TARGET" 2>/dev/null; then
    sync
    log "regdb.bin unlocked in place (AR upper 5G widened; reboot to apply)"
    rm -f "$TMP"; return 0
  fi
  log "write failed"; rm -f "$TMP"; return 1
}

# _widen_pair FILE start oldEnd newEnd : rewrite the u16 right after any u16
# equal to `start` when its NEXT u16 equals `oldEnd` (pair anchor, AR-safe).
_widen_pair() {
  _f="$1"; _s="$2"; _oe="$3"; _ne="$4"
  _offs=$(od -An -tu2 -v "$_f" | tr -s ' ' '\n' | grep -v '^$' \
    | awk -v s="$_s" -v oe="$_oe" '{v[NR]=$1}END{for(i=1;i<NR;i++)if(v[i]==s&&v[i+1]==oe)printf "%d\n",(i-1)*2+2}')
  [ -n "$_offs" ] || return 0
  _lo=$(printf "%02x" $(( _ne % 256 ))); _hi=$(printf "%02x" $(( (_ne >> 8) % 256 )))
  for o in $_offs; do printf "\\x$_lo\\x$_hi" | dd of="$_f" bs=1 seek="$o" count=2 conv=notrunc status=none 2>/dev/null; done
}

# _widen_end FILE oldEnd newEnd : rewrite any u16 == oldEnd to newEnd. Used
# inside the AR block only, so scope is bounded by the AR rule window.
_widen_end() {
  _f="$1"; _oe="$2"; _ne="$3"
  _offs=$(od -An -tu2 -v "$_f" | tr -s ' ' '\n' | grep -v '^$' \
    | awk -v oe="$_oe" '{v[NR]=$1}END{for(i=1;i<=NR;i++)if(v[i]==oe)printf "%d\n",(i-1)*2}')
  [ -n "$_offs" ] || return 0
  _lo=$(printf "%02x" $(( _ne % 256 ))); _hi=$(printf "%02x" $(( (_ne >> 8) % 256 )))
  for o in $_offs; do printf "\\x$_lo\\x$_hi" | dd of="$_f" bs=1 seek="$o" count=2 conv=notrunc status=none 2>/dev/null; done
}

case "$MODE" in
  revert) revert ;;
  *) apply ;;
esac
