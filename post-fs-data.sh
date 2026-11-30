#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/common.sh"
log "post-fs-data v1.5.2"
# Deploy file-level overrides before the WLAN driver starts so the first
# boot after install/update already sees them without any Wi-Fi reload:
#  - WCNSS_qcom_cfg.ini user override into /data/vendor/wifi/
#  - regdb.bin bind mount
# Country profile and TX power are applied in service.sh after boot
# completion, when the framework and nl80211 stack are up.
# v1.6.0: physically patch regdb.bin BEFORE the WLAN driver/firmware first
# reads it. The firmware only loads regdb.bin at cold boot (a later rmmod/
# insmod does NOT re-read it), so this is the one place that makes the AR
# upper-5G unlock effective without an extra reboot. Idempotent (cmp -s guard)
# and it saves the pristine stock file to /data/adb/wifi7_lab_safe on first run.
if [ -f "$MODDIR/regdb_unlock.sh" ]; then
  sh "$MODDIR/regdb_unlock.sh" 2>/dev/null || log "regdb_unlock: non-zero (may need rw remount / next boot)"
fi
apply_capability_keepers
deploy_wcnss
mount_regdb
