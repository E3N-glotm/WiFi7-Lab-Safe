# WiFi7-Lab — Wi-Fi 7 Full-Capability Lab Module

**Language: [简体中文](README.md) | English (current)**

**Current version: v1.6.5.** KernelSU / Magisk module for **Xiaomi pudding / Qualcomm peach_v2**: a full-capability laboratory where the regulatory domain (any ISO country / 00 world), transmit power (auto / fixed), WCNSS driver-config override and regdb replacement are all configurable, modifiable and reversible. Nothing is locked to a single parameter or power level.

## v1.6.x measured results (Xiaomi pudding / qca_cld3_peach_v2, every row verified on device)

The default is now **AR** (`COUNTRY_PROFILE=CUSTOM` + `COUNTRY_CODE=AR`): measured to be the only domain on this board with no DFS, no NO-IR and 6 GHz fully open. Live readback after an installed-module reboot:

| Band | Enabled | DFS | NO-IR | Notes |
| --- | --- | --- | --- | --- |
| 2.4 GHz | **13** / 14 | 0 | 0 | ch14 exists only in the Japanese MKKA domain, which is lower-powered and has no 6 GHz |
| 5 GHz | **27** / 28 | 0 | 0 | ch120-144 and ch149-173 all open, ceiling **36 dBm** |
| 6 GHz | **58** / 60 | 0 | 0 | 320 MHz within domain; regulatory ceiling 24 dBm (hardware capability is 36 dBm) |

- **Unlocked without swapping a country code at runtime.** Since v1.6.3 the module only sets a framework `force-country-code` and **no longer rmmod/insmod-reloads the driver**. That also fixed "after installing the module, saved Wi-Fi stops auto-connecting on reboot": recreating the interface invalidates the framework's saved-network autojoin (verified recovered across 4 cold boots).
- **Physical regdb rewriting is off by default** (`REGDB_UNLOCK=0`). Cold-boot A/B showed the firmware loads **`regdb_xiaomi.bin`**, not `regdb.bin`, and validates its content: **any naive byte edit keeps WLAN from powering up** (reproduced with two unrelated single-purpose edits). So the table above comes from the built-in database the driver renders for the active alpha2, not from editing a file. The checksum is still unbroken — see `notes/v1.6-regdb-anomaly-findings.md`.
- **Known unsolved**: 5 GHz ch177 (5885 MHz) is record-flag suppressed (still disabled after widening the frequency bound), not bound-limited.
- **Power semantics**: `TX_POWER_MODE=auto` means *ceilings wide open, actual transmit left to the driver* (8 dBm and 23 dBm were both read on one static ch36/80 MHz link) rather than permanent full power. This self-managed PHY rejects the nl80211 `set txpower` verb (I/O error -5) for both `auto` and `fixed`; since v1.6.5 the module only attempts a restore when it really applied a fixed value, and on refusal it reports the power **mode as unverifiable through that interface** instead of claiming success or spamming a misleading boot-time error.
- `iw reg get` shows an odd `(5490 - 13313 @ 50)` rule from stock firmware. It is **load-bearing** (ch120/124/128 are covered only by it) and harmless (5 GHz still reports 160 MHz support), so it is kept as-is.

> **For learning, research, and laboratory reference only.**
>
> This project is provided solely for educational, research, interoperability, and controlled-laboratory testing. It is not advice or authorization to operate radio equipment outside the rules applicable to your location. Users are responsible for complying with local spectrum, DFS/AFC, channel, indoor/outdoor, and transmit-power requirements.

## v1.5 capability layer (all configurable, all reversible)

| Control | Config key | Notes |
| --- | --- | --- |
| Regulatory domain / country | `COUNTRY_PROFILE` | `SYSTEM` / `US` / `CA` / `CN` / `JP` / `00` (world) / `CUSTOM` + `COUNTRY_CODE`. The channel/power table for the selected country comes from the regulatory database (see regdb below) |
| TX power | `TX_POWER_MODE` / `TX_POWER_MBM` | `auto` = regulatory domain controls power; `fixed` = force nl80211 power (millibel, 100 = 1 dB, 24000 = 24 dBm). Self-managed PHY may clamp or refuse; live readback is always reported |
| WCNSS driver config | `WCNSS_INJECT` | Merges `$MODDIR/wcnss/*.ini` on top of the vendor config into `/data/vendor/wifi/` (read by qcacld ahead of the vendor path). Override individual keys without rebuilding the whole file; keys are inserted **before the vendor file's `END` marker** (qcacld ignores anything after END) |
| regdb replacement | `REGDB_MOUNT` + `$MODDIR/regdb.bin` (bind mount); `REGDB_UNLOCK` + `regdb_unlock.sh` (in-place edit) | Bind mount never touches the vendor partition and disappears on uninstall; in-place editing is off by default because this firmware validates the `regdb_xiaomi.bin` it loads and a naive edit keeps WLAN down |
| Driver reload without reboot | `FORCE_WIFI_TOGGLE` | Toggles Wi-Fi off/on after deployment so the driver re-reads its config (brief Wi-Fi drop only; no reboot, no cellular/ethernet impact) |
| EHT / MLO / 6 GHz vendor flags | `KEEP_EHT` / `KEEP_MLO` | Applied only when the ROM exposes the property; never invented |

The default configuration is the measured most-open baseline for this board (`COUNTRY_CODE=AR`: no DFS, no NO-IR, 6 GHz fully open; `TX_POWER_MODE=auto`, `FORCE_WIFI_TOGGLE=0`, `DRIVER_COUNTRY_LOCK=0`). Edit `/data/adb/wifi7_lab_safe.conf` or use `profile.sh`, then run `action.sh`.

```ini
COUNTRY_PROFILE=CUSTOM
COUNTRY_CODE=AR            # measured most-open no-DFS / no-NO-IR domain here
TX_POWER_MODE=auto         # ceilings open, driver chooses actual power per link
REGDB_MOUNT=1              # bind mount only acts if $MODDIR/regdb.bin exists
REGDB_UNLOCK=0             # in-place edit off: firmware validates regdb_xiaomi.bin
DRIVER_COUNTRY_LOCK=0      # 1 = extra rmmod/insmod pin (recreates the interface)
DRIVER_LOCK_PREFER_FRAMEWORK=1
```

## v1.5.1 fixes (each one reproduced on the validation device first)

- **TX power was silently skipped**: this device prints `Wiphy phy0` from `iw phy`, not `phy#0`, so the PHY index was never detected and fixed/auto power never reached the driver. Both spellings are now handled, and an nl80211 refusal (I/O error -5 on this self-managed PHY) is logged with the live readback instead of being reported as success.
- Switching `TX_POWER_MODE` back to `auto` now actually calls `iw phy <phy> set txpower auto` (it previously returned success without touching the driver).
- **WCNSS overrides were appended after the `END` marker and ignored by the parser**; keys are now inserted before END so they reach the driver.
- regdb target detection now covers this device's board directory layout (`/vendor/firmware_mnt/image/<board>/regdb.bin`).
- The channel summary matched `* NNNN MHz` and counted nothing on the real decimal dump (`* 2412.0 MHz`); counts are now correct.
- `ENABLE_DIAGNOSTICS=0` now really skips the export.
- `REQUEST_DISABLE_DFS_AFC=1` is no longer inert: it deploys the vendor-verified DFS keys into the injected WCNSS ini (the driver keeps final discretion; verify the exported table).
- The diagnostics export now includes a **live per-band regulatory power ceiling table** from `iw reg get`, with DFS / NO-IR / NO-OUTDOOR / PASSIVE flags, so 00 vs US vs CN power and restriction differences are readable at a glance.

## Features (v1.4 and earlier, retained)

- EHT (802.11be) capability keeper — property is touched only if the ROM exposes it
- MLO capability keeper
- 6 GHz / 320 MHz / TWT / NAN / Wi-Fi Aware / TDLS / Fast Roam / SU Beamforming / MLO link-count audit
- Android Framework + Qualcomm self-managed PHY country readback with retry handling
- 2.4 / 5 / 6 GHz enabled / disabled / DFS channel summaries and full PHY frequency-table export
- Magisk module description shows live driver country, framework country, requested profile, TX power readback, and consistency state; read-only refresh every 300 s (configurable to off)

## Usage

```sh
# country / regulatory domain
sh /data/adb/modules/wifi7_lab_safe/profile.sh US
sh /data/adb/modules/wifi7_lab_safe/profile.sh 00
sh /data/adb/modules/wifi7_lab_safe/profile.sh CUSTOM US

# TX power
sh /data/adb/modules/wifi7_lab_safe/profile.sh tx auto
sh /data/adb/modules/wifi7_lab_safe/profile.sh tx fixed 27000    # 27 dBm

# WCNSS override / regdb replacement
sh /data/adb/modules/wifi7_lab_safe/profile.sh wcnss /sdcard/Download/my_keys.ini
sh /data/adb/modules/wifi7_lab_safe/profile.sh regdb /sdcard/Download/regdb.bin

# driver reload switch
sh /data/adb/modules/wifi7_lab_safe/profile.sh toggle 1

# revert TX power / WCNSS / regdb
sh /data/adb/modules/wifi7_lab_safe/profile.sh reset

# show active capability controls
sh /data/adb/modules/wifi7_lab_safe/profile.sh show

# apply and export diagnostics
sh /data/adb/modules/wifi7_lab_safe/action.sh
```

## Limits and rollback

v1.5 hands over full control of the parameters above; every control is reversible:

- `profile.sh reset` reverts TX power / WCNSS overrides / regdb mount
- `uninstall.sh` (runs on module removal) reverts all controls and clears the country override
- vendor partition files (WCNSS, regdb.bin) are never written directly; overrides go through `/data/vendor/wifi/` and bind mounts, and disappear on uninstall

A displayed country is not a channel/power authorization: verify the exported PHY frequency table and local regulations before relying on any band.

> The important v1.6 correction is about **where the limit actually lives**: on this board the reachable regulatory capability is decided by *which alpha2 the driver renders*, not by whether a regdb file can be edited. Enabling `REGDB_UNLOCK` and editing bytes here does not unlock anything — it stops WLAN from coming up (measured; the stock backup is kept and the change is revertible).
