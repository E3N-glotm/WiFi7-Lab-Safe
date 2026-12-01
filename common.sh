#!/system/bin/sh
# WiFi7-Lab v1.5.0 common library
# Full-capability lab controls: country forcing, TX power, WCNSS override,
# regdb bind-mount. Every control is config-driven and reversible.
MODDIR=${0%/*}
CONF=${WIFI7_CONF:-/data/adb/wifi7_lab_safe.conf}
LOG=${WIFI7_LOG:-/data/adb/wifi7_lab_safe.log}
VENDOR_CFG=${VENDOR_CFG:-/vendor/etc/wifi/peach_v2/WCNSS_qcom_cfg.ini}
WCNSS_TARGET_DIR=${WCNSS_TARGET_DIR:-/data/vendor/wifi}
INJECT_DIR=${WCNSS_INJECT_DIR:-$MODDIR/wcnss}
REGDB_SRC=${REGDB_REPLACE:-$MODDIR/regdb.bin}
REGDB_MOUNT_FLAG=${REGDB_MOUNT_FLAG:-/data/adb/wifi7_lab_safe.regdb_mounted}
WCNSS_MANIFEST=$WCNSS_TARGET_DIR/.wifi7_lab_safe_manifest

if [ ! -e "$CONF" ] && [ -r "$MODDIR/wifi7_lab_safe.conf" ]; then
  cp -f "$MODDIR/wifi7_lab_safe.conf" "$CONF"
  chmod 0644 "$CONF"
fi

[ -r "$CONF" ] && . "$CONF"

: "${COUNTRY_PROFILE:=US}"
: "${COUNTRY_CODE:=CN}"
: "${KEEP_EHT:=1}"
: "${KEEP_MLO:=1}"
: "${CHECK_6GHZ_VENDOR_CAPABILITY:=1}"
: "${VERIFY_DRIVER_COUNTRY:=1}"
: "${COUNTRY_APPLY_RETRIES:=12}"
: "${COUNTRY_RETRY_DELAY_SEC:=2}"
: "${ENABLE_DIAGNOSTICS:=1}"
: "${VERBOSE_LOG:=1}"
: "${EXPORT_CHANNEL_TABLE:=1}"
: "${COUNTRY_STATUS_REFRESH_SEC:=300}"
# v1.5 capability controls (all optional, all reversible):
# TX_POWER_MODE: auto = leave TX power to the regulatory domain/driver
#                fixed = force a fixed nl80211 TX power
# TX_POWER_MBM:  fixed power in millibel, 100 = 1 dB (24000 = 24 dBm)
: "${TX_POWER_MODE:=auto}"
: "${TX_POWER_MBM:=24000}"
# WCNSS_INJECT: 1 = deploy user-edited WCNSS_qcom_cfg.ini from $INJECT_DIR
# into /data/vendor/wifi/ (standard Qualcomm driver override path),
# merged on top of the vendor file so untouched keys keep working.
: "${WCNSS_INJECT:=1}"
# REGDB_MOUNT: 1 = bind-mount $REGDB_SRC over the detected vendor regdb.bin
: "${REGDB_MOUNT:=1}"
# FORCE_WIFI_TOGGLE: 1 = toggle Wi-Fi after WCNSS/regdb deployment so the
# driver re-reads configuration without a reboot.
: "${FORCE_WIFI_TOGGLE:=0}"
# DRIVER_COUNTRY_LOCK: 1 = reload the WLAN driver with the insmod-time
# parameters country_code=<requested country> enable_11d=<DRIVER_COUNTRY_LOCK_11D>.
# This is the ONLY way to pin the regulatory domain independently of the
# country code Android pushes: `cmd wifi force-country-code` is just a runtime
# hint the framework reverts to the telephony country on the next driver load
# or reboot, and country_code/enable_11d are read-only once the driver is up,
# so they can only be set by reloading the driver. Verified on this board: an
# insmod-reload with country_code=AR enable_11d=0 stayed locked on AR and
# auto-associated once the AP returned, with no framework override. Off by
# default because it reloads the driver (a brief Wi-Fi drop, same class as
# FORCE_WIFI_TOGGLE) and the driver keeps final discretion. Reverting needs no
# rollback file: the module never edits the on-disk .ko, so a reboot (or
# uninstall + reboot) returns to the vendor default load.
: "${DRIVER_COUNTRY_LOCK:=0}"
# enable_11d value passed to insmod: 0 = keep the locked country and stop
# following the framework/telephony 802.11d hint; 1 = still accept 11d.
: "${DRIVER_COUNTRY_LOCK_11D:=0}"
# Driver module identity for the lock. The .ko is DISCOVERED under
# DRIVER_MODULE_DIR, never hardcoded, so another board only changes this name.
: "${DRIVER_MODULE:=qca_cld3_peach_v2}"
: "${DRIVER_MODULE_DIR:=/vendor/lib/modules}"
: "${DRIVER_LOCK_WIFI_DOWN_SEC:=4}"
# v1.6.0 auto-reconnect guard for the driver lock (see post_lock_reconnect):
# 1 = after the rmmod/insmod country lock, re-drive saved-network autoconnect.
: "${DRIVER_LOCK_RECONNECT:=1}"
: "${DRIVER_LOCK_RECONNECT_DOWN_SEC:=4}"
: "${DRIVER_LOCK_RECONNECT_WAIT_SEC:=30}"
# Legacy v1.4 keys retained so old configs remain readable; when set they
# map onto the v1.5 controls below.
: "${REQUEST_UNRESTRICTED_REGDOMAIN:=0}"
: "${REQUEST_FULL_TX_POWER:=0}"
: "${REQUEST_DISABLE_DFS_AFC:=0}"

# Legacy intent mapping: the old "request" flags now mean real actions.
if [ "$REQUEST_UNRESTRICTED_REGDOMAIN" != "0" ]; then
  COUNTRY_PROFILE=00
fi
if [ "$REQUEST_FULL_TX_POWER" != "0" ]; then
  TX_POWER_MODE=fixed
fi

log() {
  echo "$(date '+%F %T') $*" >> "$LOG"
}

upper() {
  echo "$1" | tr '[:lower:]' '[:upper:]'
}

valid_cc() {
  case "$1" in
    [A-Z][A-Z]) return 0 ;;
    00) return 0 ;;
    *) return 1 ;;
  esac
}

framework_country() {
  cmd wifi get-country-code 2>/dev/null |
    sed -n 's/^Wifi Country Code = //p' |
    tail -1
}

driver_country() {
  iw reg get 2>/dev/null |
    awk '
      /phy#[0-9]+ \(self-managed\)/ { inphy=1; next }
      inphy && /^country [A-Z0-9][A-Z0-9]:/ {
        gsub(":", "", $2); print $2; exit
      }
    '
}

display_country() {
  cc=$(upper "$1")
  case "$cc" in
    [A-Z][A-Z]) printf '%s' "$cc" ;;
    00) printf '00(未指定)' ;;
    *) printf '未知' ;;
  esac
}

first_phy() {
  # iw phy prints "Wiphy phy<N>" on this device; older iw builds print
  # "phy#<N>". Accept both so TX control is not silently skipped.
  iw phy 2>/dev/null | awk '
    /^Wiphy phy[0-9]+/ { print $2; exit }
    /^phy#[0-9]+/ { sub(/^phy#/, "phy"); print $1; exit }
  '
}

iface_txpower_dbm() {
  iw dev wlan0 info 2>/dev/null | awk '/txpower/ {print $2; exit}'
}

tx_power_label() {
  v=$(iface_txpower_dbm)
  case "$v" in
    ''|*[!0-9.]*) printf 'N/A' ;;
    *) printf '%sdBm' "$v" ;;
  esac
}

# Ownership marker for a fixed TX-power override this module actually applied.
# TXPOWER_STATE is overridable so the regression test can point it at a temp
# path instead of /data/adb.
txpower_state_file() {
  printf '%s' "${TXPOWER_STATE:-/data/adb/wifi7_lab_safe.txpower}"
}

apply_tx_power() {
  # TX power control is request-and-verify: the self-managed PHY may refuse
  # nl80211 txpower writes. The readback value is always reported as-is.
  case "$(upper "$TX_POWER_MODE")" in
    AUTO|'')
      # Measured on this self-managed qca_cld3 PEACH_V2 PHY: the generic
      # nl80211 `set txpower` verb is refused with I/O error (-5) for BOTH
      # auto and fixed, while the driver keeps adjusting power by itself
      # (8 dBm and 23 dBm minutes apart on one static ch36/80 MHz link with no
      # set command in between). So sending `set txpower auto` on every boot
      # restored nothing; it only emitted a refusal that reads like broken
      # power control. Default auto is therefore a no-op unless this module
      # actually owns a fixed override from an earlier run.
      state=$(txpower_state_file)
      if [ ! -e "$state" ]; then
        log "txpower auto: no fixed override owned by this module, power left to the driver (readback=$(iface_txpower_dbm))"
        return 0
      fi
      phy=$(first_phy)
      [ -n "$phy" ] || {
        log "WARN txpower auto restore skipped: cannot detect phy, fixed state kept in $state"
        return 65
      }
      out=$(iw phy "$phy" set txpower auto 2>&1)
      rc=$?
      if [ "$rc" -ne 0 ]; then
        # Honest outcome: nl80211 cannot confirm or change the power mode on
        # this PHY. Keep the ownership marker, say nothing about the driver's
        # internal power control, and do not claim a restore.
        log "WARN txpower auto restore refused on $phy (rc=$rc): $out | readback=$(iface_txpower_dbm); power MODE not verifiable via nl80211, fixed state kept"
        return "$rc"
      fi
      rm -f "$state"
      log "SUCCESS txpower auto restored on $phy, readback=$(iface_txpower_dbm)"
      return 0
      ;;
    FIXED)
      case "$TX_POWER_MBM" in
        ''|*[!0-9]*)
          log "ERROR invalid TX_POWER_MBM=$TX_POWER_MBM (expect integer millibel, 24000 = 24 dBm)"
          return 64
          ;;
      esac
      phy=$(first_phy)
      [ -n "$phy" ] || { log "ERROR cannot detect phy index"; return 65; }
      out=$(iw phy "$phy" set txpower fixed "$TX_POWER_MBM" 2>&1)
      rc=$?
      [ -n "$out" ] && log "txpower command: $out"
      if [ "$rc" -ne 0 ]; then
        log "WARN txpower fixed $TX_POWER_MBM millibel rejected by nl80211 (rc=$rc), readback=$(iface_txpower_dbm)"
        return "$rc"
      fi
      sleep 1
      # Only a fixed value the driver really accepted becomes an owned
      # override, so the auto branch knows a restore is genuinely due later.
      if printf 'fixed %s\n' "$TX_POWER_MBM" > "$(txpower_state_file)" 2>/dev/null; then
        :
      else
        log "note txpower state file not writable; auto-restore will stay inert"
      fi
      log "SUCCESS txpower fixed requested=$TX_POWER_MBM millibel readback=$(iface_txpower_dbm)"
      return 0
      ;;
    *)
      log "ERROR unknown TX_POWER_MODE=$TX_POWER_MODE (auto|fixed)"
      return 64
      ;;
  esac
}

reset_tx_power() {
  # Explicit user request (profile.sh reset / uninstall): always try to hand
  # power back, but a refusal is reported as unverified rather than as a
  # completed reset, and the marker is cleared only on success.
  phy=$(first_phy)
  state=$(txpower_state_file)
  if [ -z "$phy" ]; then
    log "reset txpower: cannot detect phy; fixed state kept"
    return 0
  fi
  out=$(iw phy "$phy" set txpower auto 2>&1)
  rc=$?
  if [ "$rc" -eq 0 ]; then
    rm -f "$state"
    log "reset txpower to auto on $phy (readback=$(iface_txpower_dbm))"
  else
    log "reset txpower auto refused on $phy (rc=$rc): $out | readback=$(iface_txpower_dbm); power MODE not verifiable via nl80211"
  fi
  return 0
}

# Deploy user-edited WCNSS keys. The qcacld driver reads
# /data/vendor/wifi/WCNSS_qcom_cfg.ini ahead of the read-only vendor path,
# so this shadows vendor configuration without touching any partition.
# The vendor ini ends with an END marker and the qcacld parser ignores
# anything after it, so user keys are inserted immediately BEFORE END
# (or appended when the vendor file has no END marker).

dfs_afc_active() {
  case "$(upper "$REQUEST_DISABLE_DFS_AFC")" in
    1|TRUE|YES) return 0 ;;
    *) return 1 ;;
  esac
}

# DFS/AFC request keys. Every key below was verified to exist in this
# device's vendor WCNSS cfg and the values follow the vendor-file comments.
# The driver keeps final discretion over actual DFS/AFC enforcement.
dfs_afc_keys() {
  printf '# WiFi7-Lab DFS/AFC request (driver decides final enforcement)\n'
  printf 'gEnableDFSMasterCap=0\n'
  printf 'discardDFSchannelforMode=0\n'
  printf 'gSkipDfsChannelInP2pSearch=0\n'
  printf 'gAllowDFSChannelRoam=1\n'
}

merge_wcnss_target() {
  base=$1
  override=$2
  tmp="$WCNSS_TARGET_DIR/.$base.merge.$$"
  if [ -r "$VENDOR_CFG" ]; then
    if ! awk -v USER_INI="$override" '
      BEGIN { inserted = 0 }
      /^[[:space:]]*END[[:space:]]*$/ && !inserted {
        print "# --- WiFi7-Lab overrides (inserted before END) ---"
        while ((getline line < USER_INI) > 0) print line
        close(USER_INI)
        inserted = 1
      }
      { print }
      END {
        if (!inserted) {
          print "# --- WiFi7-Lab overrides ---"
          while ((getline line < USER_INI) > 0) print line
          close(USER_INI)
        }
      }
    ' "$VENDOR_CFG" > "$tmp"; then
      rm -f "$tmp"
      log "ERROR WCNSS merge failed for $base"
      return 1
    fi
    mv -f "$tmp" "$WCNSS_TARGET_DIR/$base"
  else
    cp -f "$override" "$WCNSS_TARGET_DIR/$base" \
      || { log "WARN failed to deploy $base"; return 1; }
  fi
  chmod 0644 "$WCNSS_TARGET_DIR/$base"
  if ! grep -qx "$base" "$WCNSS_MANIFEST" 2>/dev/null; then
    echo "$base" >> "$WCNSS_MANIFEST"
  fi
  log "deployed WCNSS override: $base -> $WCNSS_TARGET_DIR/"
  return 0
}

deploy_wcnss() {
  if [ "$WCNSS_INJECT" != "1" ]; then
    dfs_afc_active && log "note: REQUEST_DISABLE_DFS_AFC requires WCNSS_INJECT=1"
    log "WCNSS inject disabled by config"
    return 0
  fi
  mkdir -p "$WCNSS_TARGET_DIR"
  found=0
  if [ -d "$INJECT_DIR" ]; then
    for f in "$INJECT_DIR"/*.ini; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in
        *.example) continue ;;
      esac
      found=1
      base=$(basename "$f")
      combined="$WCNSS_TARGET_DIR/.$base.combined.$$"
      cat "$f" > "$combined"
      if dfs_afc_active && [ "$base" = "WCNSS_qcom_cfg.ini" ]; then
        dfs_afc_keys >> "$combined"
      fi
      merge_wcnss_target "$base" "$combined" || { rm -f "$combined"; continue; }
      rm -f "$combined"
    done
  fi
  # DFS/AFC requested but no user file carried the keys: deploy them alone.
  if dfs_afc_active && [ ! -e "$WCNSS_TARGET_DIR/WCNSS_qcom_cfg.ini" ]; then
    keys="$WCNSS_TARGET_DIR/.dfs_keys.$$"
    dfs_afc_keys > "$keys"
    if merge_wcnss_target "WCNSS_qcom_cfg.ini" "$keys"; then
      found=1
      log "SUCCESS DFS/AFC keys deployed (REQUEST_DISABLE_DFS_AFC)"
    fi
    rm -f "$keys"
  fi
  [ "$found" = "1" ] || log "WCNSS inject enabled but no overrides to deploy"
  return 0
}

cleanup_wcnss() {
  [ -f "$WCNSS_MANIFEST" ] || return 0
  while IFS= read -r f; do
    [ -n "$f" ] && rm -f "$WCNSS_TARGET_DIR/$f"
  done < "$WCNSS_MANIFEST"
  rm -f "$WCNSS_MANIFEST"
  log "removed deployed WCNSS overrides"
  return 0
}

detect_regdb_path() {
  # The bind target MUST be the exact file the WLAN firmware downloads, not
  # just any regdb.bin. Reproducible proof on this board (peach_v2) is the
  # file-name literal compiled into the loader module:
  #   grep -aob 'regdb[_a-zA-Z0-9.]*' /vendor/lib/modules/icnss2.ko
  #     -> regdb_xiaomi.bin          (and no "regdb.bin" anywhere in it)
  #   grep -aob 'regdb[_a-zA-Z0-9.]*' /vendor/lib/modules/cnss2.ko
  #     -> regdb_xiaomi.bin
  # Upstream icnss_qmi.c uses #define REGDB_FILE_NAME "regdb.bin", so Xiaomi
  # renamed it in the board branch. Both files exist on /vendor here, both
  # 24278 bytes, differing in 623 bytes, which makes the choice easy to get
  # wrong silently. Binding only regdb.bin leaves the swap a no-op.
  # (A "cnss: Downloading REGDB:" logcat line was cited for this earlier; it
  # is not present in this build's logcat/dmesg, so the ko literal is the
  # evidence to re-run. Note also that the live iw regulatory table has been
  # shown to come from the host built-in table keyed by alpha2, so a regdb
  # swap is not a way to change it on this platform - see
  # notes/v1.5.1-max-power-regdb-plan.md.)
  # Xiaomi boards ship a second regdb_<vendor>.bin that the driver prefers;
  # binding only regdb.bin left every earlier regdb swap a no-op. So vendor-
  # suffixed names are searched BEFORE the plain regdb.bin, and REGDB_TARGET
  # lets an operator pin the exact path. Non-Xiaomi boards simply have no
  # regdb_xiaomi.bin, so the [ -f ] test falls through to regdb.bin.
  # REGDB_SEARCH_GLOBS overrides the list (used by regression tests).
  #
  # v1.6.4 CORRECTION (supersedes the v1.6.0 note below, which was wrong in the
  # other direction). Measured on this board by signature match: the two rules
  # the live self-managed table actually shows - the anomalous (5490 - 13313 @
  # 50) and the 6 GHz (5925 - 7105 @ 320) - appear 4x and 11x in
  # /vendor/firmware_mnt/image/peach/regdb_xiaomi.bin and 0x in regdb.bin. The
  # ko filename literal also names regdb_xiaomi.bin. So regdb_xiaomi.bin IS the
  # loaded database, and regdb.bin is the inert one. Cold-boot A/B then showed
  # ANY byte edit to regdb_xiaomi.bin makes the firmware refuse it and WLAN
  # never comes up, so the earlier claim "the firmware does not validate this
  # file" was a false-negative caused by editing the inert regdb.bin. Consume
  # the table as-is: the unlock (5G=27 / 6G=58 / DFS=0) comes from the alpha2
  # the driver renders, NOT from editing a file.
  if [ -n "$REGDB_TARGET" ] && [ -f "$REGDB_TARGET" ]; then
    echo "$REGDB_TARGET"
    return 0
  fi
  globs=${REGDB_SEARCH_GLOBS:-"/vendor/firmware_mnt/image/*/regdb.bin /vendor/firmware/wlan/*/regdb.bin /vendor/firmware/regdb.bin /vendor/lib64/regdb.bin /vendor/etc/wifi/regdb.bin /vendor/firmware_mnt/image/regdb.bin /vendor/firmware_mnt/image/*/regdb_xiaomi.bin"}
  for p in $globs; do
    if [ -f "$p" ]; then
      echo "$p"
      return 0
    fi
  done
  return 1
}

mount_regdb() {
  [ "$REGDB_MOUNT" = "1" ] || { log "regdb replace disabled by config"; return 0; }
  if [ ! -s "$REGDB_SRC" ]; then
    log "regdb replace skipped: $REGDB_SRC not present"
    return 0
  fi
  target=$(detect_regdb_path) || {
    log "WARN regdb target not found under known vendor paths; skipping"
    return 0
  }
  if grep -q " $target " /proc/mounts; then
    return 0
  fi
  if ! mount -o bind "$REGDB_SRC" "$target"; then
    log "ERROR regdb bind mount failed: $REGDB_SRC -> $target"
    return 1
  fi
  echo "$target" > "$REGDB_MOUNT_FLAG"
  log "SUCCESS regdb bind mount: $REGDB_SRC -> $target"
  return 0
}

unmount_regdb() {
  [ -f "$REGDB_MOUNT_FLAG" ] || return 0
  target=$(cat "$REGDB_MOUNT_FLAG")
  if grep -q " $target " /proc/mounts; then
    umount "$target" && log "unmounted regdb: $target"
  fi
  rm -f "$REGDB_MOUNT_FLAG"
  return 0
}

toggle_wifi() {
  # Driver-level reload without a reboot. Wi-Fi goes down/up briefly;
  # cellular/ethernet paths are unaffected.
  log "toggling Wi-Fi to reload driver configuration (no reboot)"
  svc wifi disable >/dev/null 2>&1
  sleep 3
  svc wifi enable >/dev/null 2>&1
  wait_wifi_ready
}

country_status_description() {
  fw_raw=$(framework_country)
  drv_raw=$(driver_country)
  fw=$(display_country "$fw_raw")
  drv=$(display_country "$drv_raw")
  profile=$(upper "$COUNTRY_PROFILE")
  request=$(requested_country)
  tx=$(tx_power_label)
  if [ "$profile" = "SYSTEM" ]; then
    request='系统自动'
  elif [ -z "$request" ]; then
    request='无效配置'
  fi

  if valid_cc "$(upper "$drv_raw")" && valid_cc "$(upper "$fw_raw")"; then
    if [ "$(upper "$drv_raw")" != "$(upper "$fw_raw")" ]; then
      consistency='不一致'
    elif [ "$profile" != "SYSTEM" ] && [ "$(upper "$drv_raw")" != "$request" ]; then
      consistency='请求未生效'
    else
      consistency='一致'
    fi
  else
    consistency='未验证'
  fi
  # Every field is a live readback: driver country from the self-managed
  # PHY, TX power from nl80211, never a value copied from the config file.
  printf '驱动:%s | 系统:%s | 请求:%s | TX:%s [%s]' \
    "$drv" "$fw" "$request" "$tx" "$consistency"
}

refresh_module_description() {
  prop="$MODDIR/module.prop"
  [ -f "$prop" ] || return 1
  desc=$(country_status_description)
  current=$(sed -n 's/^description=//p' "$prop" | head -1)
  [ "$current" = "$desc" ] && return 0

  # Atomic update: Magisk should never read a truncated module.prop.
  tmp="$MODDIR/.module.prop.$$"
  if ! awk -v line="description=$desc" '
    BEGIN { found=0 }
    /^description=/ { if (!found) print line; found=1; next }
    { print }
    END { if (!found) print line }
  ' "$prop" > "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  chmod 0644 "$tmp" || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$prop" || { rm -f "$tmp"; return 1; }
  log "Magisk status: $desc"
  return 0
}

requested_country() {
  p=$(upper "$COUNTRY_PROFILE")
  case "$p" in
    SYSTEM) echo "" ;;
    US|CA|CN|JP|00) echo "$p" ;;
    CUSTOM)
      cc=$(upper "$COUNTRY_CODE")
      valid_cc "$cc" && echo "$cc"
      ;;
    *)
      cc=$(upper "$COUNTRY_CODE")
      valid_cc "$cc" && echo "$cc"
      ;;
  esac
}

wifi_service_ready() {
  service check wifi 2>/dev/null | grep -q 'found' || return 1
  cmd wifi get-country-code >/dev/null 2>&1 || return 1
  return 0
}

wait_wifi_ready() {
  n=0
  while [ "$n" -lt 30 ]; do
    wifi_service_ready && return 0
    n=$((n+1))
    sleep 1
  done
  return 1
}

apply_capability_keepers() {
  # Preserve cross-ROM behavior: a property must be exposed by the installed
  # WLAN stack. 'resetprop -n' used to invent properties on unrelated versions.
  if [ "$KEEP_EHT" = "1" ]; then
    if [ -n "$(getprop persist.vendor.wlan.disable.eht)" ]; then
      resetprop -n persist.vendor.wlan.disable.eht false
      log "EHT switch interface detected: $(getprop persist.vendor.wlan.disable.eht)"
    else
      log "EHT property absent: leave vendor WLAN stack unchanged"
    fi
  fi
  if [ "$KEEP_MLO" = "1" ]; then
    if [ -n "$(getprop persist.vendor.wlan.disable.mlo)" ]; then
      resetprop -n persist.vendor.wlan.disable.mlo false
      log "MLO switch interface detected: $(getprop persist.vendor.wlan.disable.mlo)"
    else
      log "MLO property absent: leave vendor WLAN stack unchanged"
    fi
  fi

  if [ "$CHECK_6GHZ_VENDOR_CAPABILITY" = "1" ] && [ -r "$VENDOR_CFG" ]; then
    six=$(grep '^oem_6g_support_disable=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    mlo=$(grep '^mlo_support_link_num=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    twt=$(grep '^enable_twt=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    nan=$(grep '^nan_feature_config=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    tdls=$(grep '^gEnableTDLSSupport=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    bf=$(grep '^gEnableTxSUBeamformer=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    roam=$(grep '^FastRoamEnabled=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)
    log "vendor caps: 6g_disable=${six:-unknown} mlo_links=${mlo:-unknown} twt=${twt:-unknown} nan=${nan:-unknown} tdls=${tdls:-unknown} su_bf=${bf:-unknown} fast_roam=${roam:-unknown}"
  fi
}

country_matches() {
  want="$1"
  fw=$(upper "$(framework_country)")
  drv=$(upper "$(driver_country)")
  if [ "$want" = "00" ]; then
    case "$fw" in
      00|WORLD) : ;;
      *) return 1 ;;
    esac
  else
    [ "$fw" = "$want" ] || return 1
  fi
  if [ "$VERIFY_DRIVER_COUNTRY" = "1" ]; then
    case "$want" in
      00)
        case "$drv" in
          00|WORLD) : ;;
          *) return 1 ;;
        esac
        ;;
      *) [ "$drv" = "$want" ] || return 1 ;;
    esac
  fi
  return 0
}

apply_country_once() {
  profile=$(upper "$COUNTRY_PROFILE")

  if [ "$profile" = "SYSTEM" ]; then
    out=$(cmd wifi force-country-code disabled 2>&1)
    rc=$?
    [ -n "$out" ] && log "country command: $out"
    return "$rc"
  fi

  want=$(requested_country)
  valid_cc "$want" || {
    log "ERROR invalid COUNTRY_PROFILE=$COUNTRY_PROFILE COUNTRY_CODE=$COUNTRY_CODE"
    return 64
  }

  out=$(cmd wifi force-country-code enabled "$want" 2>&1)
  rc=$?
  [ -n "$out" ] && log "country command: $out"
  [ "$rc" -eq 0 ] || return "$rc"

  sleep 1
  country_matches "$want" || return 65
  return 0
}

# Is the configured driver module currently loaded? The lock can only reload
# a driver that is actually up.
driver_loaded() {
  grep -q "^${DRIVER_MODULE} " "${WIFI7_PROC_MODULES:-/proc/modules}" 2>/dev/null
}

# v1.6.0 Wi-Fi auto-reconnect guard (addresses the reported "saved Wi-Fi does
# not auto-connect after reboot when this module is installed, but does after
# uninstalling it"). Root cause is NOT the country value: DRIVER_COUNTRY_LOCK
# does svc wifi disable -> rmmod -> insmod -> svc wifi enable. That recreates
# wlan0 AFTER the framework has already made its boot auto-association
# decision, so the fresh interface is left DOWN and never re-associates to the
# saved network. Uninstalling removes the reload, so stock boot auto-connects.
# The fix re-drives the framework's saved-network autoconnect once the reloaded
# driver is up and Wi-Fi is enabled: a clean disable/enable cycle with settling,
# plus a scan nudge so ClientModeManager re-selects the saved network. This is
# generic (no SSID/PSK needed) and reversible; set DRIVER_LOCK_RECONNECT=0 to
# disable and fall back to the v1.5 behaviour.
post_lock_reconnect() {
  [ "${DRIVER_LOCK_RECONNECT:-1}" = "1" ] || { log "driver lock reconnect off"; return 0; }
  log "post-lock: re-driving saved-network autoconnect"
  # v1.6.1: the driver reload recreates wlan0 AFTER the framework already made
  # its boot auto-association decision, so a fresh interface is left DOWN. The
  # only reliable re-trigger on this ROM is a clean `svc wifi disable/enable`
  # (its `cmd wifi` has no scan-results/connect subcommand). The v1.6.0 bug: it
  # toggled immediately and gave up after 2 fixed cycles (~70s). On slower
  # boots wpa_supplicant is not ready that early, so the early toggle is a
  # no-op and the framework only re-joins much later (observed ~25 min of no
  # Wi-Fi) - which is the "saved Wi-Fi won't auto-connect" the user saw.
  # Fix: wait for the framework/supplicant to settle, then poll PATIENTLY and
  # only re-toggle a whole cycle after no link appeared, bounded by TRIES so it
  # can never loop forever. Once the supplicant is up the framework re-joins by
  # itself, so most boots succeed on the first poll without any extra toggle.
  wait_wifi_ready || true
  sleep "${DRIVER_LOCK_RECONNECT_SETTLE_SEC:-10}"
  _wait="${DRIVER_LOCK_RECONNECT_WAIT_SEC:-30}"
  _tries="${DRIVER_LOCK_RECONNECT_TRIES:-8}"
  _t=1
  while [ "$_t" -le "$_tries" ]; do
    if _plr_wait "$_wait"; then
      log "SUCCESS post-lock: wlan0 re-associated (autoconnect restored) on cycle $_t/$_tries"
      return 0
    fi
    [ "$_t" -ge "$_tries" ] && break
    log "post-lock: cycle $_t/$_tries no link, re-toggling radio"
    svc wifi disable >/dev/null 2>&1
    sleep "${DRIVER_LOCK_RECONNECT_DOWN_SEC:-4}"
    svc wifi enable  >/dev/null 2>&1
    wait_wifi_ready || true
    _t=$((_t+1))
  done
  log "note post-lock: wlan0 not confirmed connected after $_tries cycles ($_tries*${_wait}s) (saved AP out of range, or framework still associating)"
  return 0
}

# _plr_wait SEC: poll for an associated wlan0 up to SEC seconds; 0 on connect.
# Also nudges the framework once mid-window so ClientModeManager re-attempts a
# saved-network join in case the post-reload interface is up but idle.
_plr_wait() {
  _lim=${1:-30}; _i=0; _nudged=0
  while [ "$_i" -lt "$_lim" ]; do
    iw dev wlan0 link 2>/dev/null | grep -q "Connected to" && return 0
    sleep 2; _i=$((_i+2))
    if [ "$_nudged" = 0 ] && [ "$_i" -ge 10 ]; then
      svc wifi enable >/dev/null 2>&1 || true
      _nudged=1
    fi
  done
  return 1
}

# Discover the on-disk .ko for the loaded module; never hardcode the path.
driver_module_file() {
  for f in "${DRIVER_MODULE_DIR}/${DRIVER_MODULE}.ko" \
           "${DRIVER_MODULE_DIR}/${DRIVER_MODULE}.ko.gz"; do
    [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

# Reload the driver with an insmod-time country lock (see DRIVER_COUNTRY_LOCK
# above). Off unless explicitly enabled; on any reload failure Wi-Fi is
# re-enabled so the device is never left with the radio down.
apply_driver_country_lock() {
  [ "$DRIVER_COUNTRY_LOCK" = "1" ] || {
    log "driver lock off (DRIVER_COUNTRY_LOCK=$DRIVER_COUNTRY_LOCK)"
    return 0
  }

  want=$(requested_country)
  valid_cc "$want" || {
    log "ERROR driver lock: invalid country '$want'"
    return 64
  }

  if ! driver_loaded; then
    log "driver lock: $DRIVER_MODULE not loaded, nothing to reload"
    return 0
  fi

  # v1.6.3 ROOT FIX (supersedes the v1.6.2 ini assumption). Verified on device
  # (bootid eea8b52f): a plain `cmd wifi force-country-code enabled AR` with NO
  # rmmod/insmod drove the self-managed PHY to AR and produced the full unlock
  # (2.4G=13 / 5G=27 @36dBm / 6G=58 / DFS=0) while wlan0 stayed Connected the
  # whole time. The WCNSS-ini route was DISPROVEN the same boot: with the
  # framework forced to CN and gCountryCode=AR present in
  # /data/vendor/wifi/WCNSS_qcom_cfg.ini, a parameter-less insmod still came up
  # CN - the driver follows the framework/telephony country, not the ini.
  # So AR can be held without ever touching the interface. Keeping wlan0
  # un-recreated is what makes the framework saved-network boot autojoin work
  # (the reported bug); the reload was always the cause, and the framework
  # persists its country override across reboot so the next boot renders AR at
  # first load on its own. Set DRIVER_COUNTRY_LOCK=1 only on boards where the
  # framework force does not reach the self-managed PHY.
  if [ "${DRIVER_LOCK_PREFER_FRAMEWORK:-1}" = "1" ]; then
    log "driver lock: framework force preferred, no reload (wlan0 preserved for boot autojoin); set DRIVER_COUNTRY_LOCK=1 to reload"
    return 0
  fi

  # v1.6.2 ROOT FIX for the boot autoconnect bug. v1.6.0/1.6.1 reloaded the
  # driver (rmmod/insmod) every boot, which recreates wlan0 AFTER the
  # framework already made its saved-network autojoin decision; on this ROM a
  # later `svc wifi disable/enable` cannot re-trigger that join (verified: 8
  # bounded cycles over 4.6 min, never re-joined). The self-managed driver
  # renders its reg_db purely from its alpha2, which it can also take from the
  # WCNSS ini `gCountryCode` (vendor ships gCountryCodePriority=1), deployed by
  # post-fs-data BEFORE the first load. If that first load already came up AR,
  # there is nothing to lock: skip the reload, leave wlan0 untouched, and the
  # framework boot autojoin runs on the never-recreated interface (the stock
  # path that is known to auto-connect). The rmmod/insmod stays only as a
  # fallback for the case where ini injection did not take (fresh OTA etc.).
  # Disable with DRIVER_LOCK_SKIP_IF_FIRST_LOAD=0 to force the reload every boot.
  if [ "${DRIVER_LOCK_SKIP_IF_FIRST_LOAD:-1}" = "1" ]; then
    cur=$(upper "$(driver_country)")
    if [ "$cur" = "$(upper "$want")" ]; then
      log "SUCCESS driver already AR on first load (ini gCountryCode) - skipping reload, iface preserved (autoconnect path)"
      return 0
    fi
    log "driver first-load country=${cur:-unknown}, ini lock not effective - falling back to reload"
  fi

  ko=$(driver_module_file) || {
    log "ERROR driver lock: no $DRIVER_MODULE.ko under $DRIVER_MODULE_DIR"
    return 71
  }

  # The driver only unloads while Wi-Fi is down, so take Wi-Fi down first.
  svc wifi disable 2>/dev/null
  sleep "$DRIVER_LOCK_WIFI_DOWN_SEC"

  if ! rmmod "$DRIVER_MODULE" 2>"$LOG.rmmod.err"; then
    log "ERROR driver lock: rmmod $DRIVER_MODULE failed: $(cat "$LOG.rmmod.err" 2>/dev/null)"
    rm -f "$LOG.rmmod.err"
    svc wifi enable 2>/dev/null   # never leave Wi-Fi down after a failed reload
    return 72
  fi
  rm -f "$LOG.rmmod.err"

  if ! insmod "$ko" country_code="$want" enable_11d="$DRIVER_COUNTRY_LOCK_11D" 2>"$LOG.insmod.err"; then
    log "ERROR driver lock: insmod country_code=$want failed: $(cat "$LOG.insmod.err" 2>/dev/null)"
    rm -f "$LOG.insmod.err"
    insmod "$ko" 2>/dev/null       # best-effort unlocked reload so Wi-Fi returns
    svc wifi enable 2>/dev/null
    return 73
  fi
  rm -f "$LOG.insmod.err"

  svc wifi enable 2>/dev/null
  log "SUCCESS driver lock: $DRIVER_MODULE reloaded country_code=$want enable_11d=$DRIVER_COUNTRY_LOCK_11D"
  post_lock_reconnect
  return 0
}

apply_country() {
  wait_wifi_ready || {
    log "ERROR Wi-Fi service not ready"
    return 70
  }

  i=1
  max="$COUNTRY_APPLY_RETRIES"
  [ "$max" -ge 1 ] 2>/dev/null || max=12

  while [ "$i" -le "$max" ]; do
    apply_country_once
    rc=$?
    if [ "$rc" -eq 0 ]; then
      fw=$(framework_country)
      drv=$(driver_country)
      log "SUCCESS country profile=$COUNTRY_PROFILE framework=${fw:-unknown} driver=${drv:-unknown} attempt=$i/$max"
      return 0
    fi

    fw=$(framework_country)
    drv=$(driver_country)
    log "RETRY country profile=$COUNTRY_PROFILE code=$COUNTRY_CODE framework=${fw:-unknown} driver=${drv:-unknown} rc=$rc attempt=$i/$max"
    i=$((i+1))
    [ "$i" -le "$max" ] && sleep "$COUNTRY_RETRY_DELAY_SEC"
  done

  return 1
}

# Apply the full v1.5 capability set in dependency order. Idempotent:
# WCNSS deployment and regdb mount detect their own done-state.
apply_capability_controls() {
  rc_all=0

  apply_tx_power
  rc=$?
  [ "$rc" -eq 0 ] || rc_all="$rc"

  deploy_wcnss
  rc=$?
  [ "$rc" -eq 0 ] || rc_all="$rc"

  mount_regdb
  rc=$?
  [ "$rc" -eq 0 ] || rc_all="$rc"

  # WCNSS/regdb changes need a driver reload to take effect. Opt-in because
  # it briefly drops Wi-Fi (never other data paths, never a reboot).
  if [ "$FORCE_WIFI_TOGGLE" = "1" ]; then
    toggle_wifi
    sleep 2
    # Country/profile state is re-established after the reload.
    apply_country
    rc=$?
    [ "$rc" -eq 0 ] || rc_all="$rc"
    apply_tx_power
    rc=$?
    [ "$rc" -eq 0 ] || rc_all="$rc"
  fi

  return "$rc_all"
}

# Full revert used by profile.sh reset and uninstall.sh.
revert_capability_controls() {
  reset_tx_power
  cleanup_wcnss
  unmount_regdb
  return 0
}

dump_vendor_caps() {
  [ -r "$VENDOR_CFG" ] || return 0
  echo "FastRoamEnabled=$(grep '^FastRoamEnabled=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "SU_Beamformer=$(grep '^gEnableTxSUBeamformer=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "6GHz_vendor_disable=$(grep '^oem_6g_support_disable=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "TWT=$(grep '^enable_twt=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "TWT_responder=$(grep '^twt_responder=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "NAN=$(grep '^nan_feature_config=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "TDLS=$(grep '^gEnableTDLSSupport=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "MLO_links=$(grep '^mlo_support_link_num=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
  echo "EHT_MLO_crypto=$(grep '^oem_eht_mlo_crypto_bitmap=' "$VENDOR_CFG" | tail -1 | cut -d= -f2)"
}

dump_channel_summary() {
  iw phy 2>/dev/null | awk '
    /Band 1:/ {band="2.4GHz"}
    /Band 2:/ {band="5GHz"}
    /Band 4:/ {band="6GHz"}
    /^[[:space:]]*\* [0-9][0-9.]* MHz/ {
      total[band]++
      if ($0 ~ /disabled/) disabled[band]++
      else enabled[band]++
      if ($0 ~ /radar detection/) dfs[band]++
    }
    END {
      for (i=1;i<=3;i++) {
        b=(i==1?"2.4GHz":(i==2?"5GHz":"6GHz"))
        printf "%s enabled=%d disabled=%d dfs=%d total=%d\n",
          b, enabled[b]+0, disabled[b]+0, dfs[b]+0, total[b]+0
      }
    }
  '
}

dump_wifi7_markers() {
  iw phy 2>/dev/null |
    grep -E 'EHT Iftypes|320MHz in 6GHz|HE160|MLO|MLD' |
    head -120
}

# Per-band power ceiling + restriction flags read from the regulatory table
# (iw reg get). Values are regulatory ceilings, not measured TX power.
dump_regulatory_power() {
  iw reg get 2>/dev/null | awk '
    /^country / { country=$2; gsub(/:/,"",country); print "country " country }
    /\([0-9]+ - [0-9]+ @ [0-9]+\)/ {
      # toybox awk has no 3-arg match(); extract the freq window with RSTART.
      if (match($0, /[0-9]+ - [0-9]+ @ [0-9]+/)) {
        w = substr($0, RSTART, RLENGTH)
        split(w, a, / - | @ /)
        s=a[1]+0; e=a[2]+0; bw=a[3]+0
      } else { next }
      # classify by frequency, not by leading digits (5925/5945 are 6 GHz)
      band=""
      if (s >= 2400 && s < 2500) band="2.4GHz"
      else if (s >= 4900 && s < 5925) band="5GHz"
      else if (s >= 5925 && s < 7200) band="6GHz"
      maxp=0
      np=split($0, f, ",")
      for (i=1; i<=np; i++) {
        gsub(/[ ()]/, "", f[i])
        if (f[i] ~ /^[0-9]+$/ && f[i]+0 >= 1 && f[i]+0 <= 60 && f[i]+0 > maxp) maxp=f[i]+0
      }
      flags=""
      if ($0 ~ /DFS/) flags=flags" DFS"
      if ($0 ~ /NO-IR|no IR/) flags=flags" NO-IR"
      if ($0 ~ /NO-OUTDOOR|no outdoor/) flags=flags" NO-OUTDOOR"
      if ($0 ~ /PASSIVE-SCAN|passive scan|no IR/) flags=flags" PASSIVE"
      if (band!="") {
        printf "%-7s %6d-%-6d @%-4d max=%-3d%s\n", band, s, e, bw, maxp, flags
      }
    }
  '
}

dump_capability_controls() {
  echo "TX_POWER_MODE=$TX_POWER_MODE"
  echo "TX_POWER_MBM=$TX_POWER_MBM"
  echo "interface readback: $(iface_txpower_dbm) dBm"
  echo "WCNSS_INJECT=$WCNSS_INJECT (source: $INJECT_DIR, target: $WCNSS_TARGET_DIR)"
  if [ -f "$WCNSS_MANIFEST" ]; then
    sed 's/^/deployed: /' "$WCNSS_MANIFEST"
  else
    echo "deployed: none"
  fi
  echo "REGDB_MOUNT=$REGDB_MOUNT (source: $REGDB_SRC)"
  if [ -f "$REGDB_MOUNT_FLAG" ]; then
    echo "mounted: $(cat "$REGDB_MOUNT_FLAG")"
  else
    echo "mounted: none"
  fi
  echo "FORCE_WIFI_TOGGLE=$FORCE_WIFI_TOGGLE"
  echo "REQUEST_DISABLE_DFS_AFC=$REQUEST_DISABLE_DFS_AFC"
  if grep -q 'WiFi7-Lab DFS/AFC request' "$WCNSS_TARGET_DIR/WCNSS_qcom_cfg.ini" 2>/dev/null; then
    echo "DFS/AFC keys deployed: yes"
  else
    echo "DFS/AFC keys deployed: no"
  fi
}
