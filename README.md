# LineageOS 20.0 (Android 13) for Smartisan Nut Pro (OD105 / `odin`)

> **[中文说明 / Chinese README](README_zh.md)**

An unofficial LineageOS 20.0 (Android 13) bring-up and hardware fix collection for the **Smartisan Nut Pro (`odin`, OD105, Qualcomm Snapdragon 625 / `msm8953`)**, built with dedicated **Smartisan Odin (`smartisan_odin`)** HAL naming and private 4096-bit RSA release signing (`dev-keys`).

## Downloads & Version Changelogs

> Per-build changelogs, ROM zip archives, and SHA-256 checksums are published in **[GitHub Releases](https://github.com/neohob/smartisan-odin-lineage20/releases)** rather than tracked here.

## Hardware Status

| Subsystem | Status | Notes |
| --- | --- | --- |
| Display & Backlight | Working | Custom Odin DTB + 4.9.337 kernel |
| Touchscreen (FocalTech FT8716) | Working | Ported Smartisan driver/FW + `FTS_REPORT_PRESSURE_EN=1` |
| Battery & Fuel Gauge | Working | Official Smartisan ATL / SCUD 3500mAh (4.4V) DTB profiles |
| Wi-Fi (Prima WCNSS) | Working | SELinux Enforcing `vendor_init` -> `wcnss_device` trigger |
| Bluetooth | Working | QTI Bluetooth HIDL 1.0 + SAR + BT ConfigStore |
| Cellular / Dual-SIM / LTE | Working | LineageOS 20 `qcrild` + `pm-service` + `rmt_storage` + `netmgrd` |
| GPS / GNSS | Working | Includes proprietary `libdataitems.so` |
| Fingerprint (Goodix) & Lockscreen | Working | `gx_fpd` + `gxfp_wrap_v2.c` + Smartisan `gatekeeper.msm8953.so` |
| Home Button Wake & Tap-Back | Working | `OdinHomeWakeOverlay` + `gf3208.kl` / `gpio-keys.kl` |
| Camera, Video & MediaCodec | Working | Dual-mono `ADC1` clean recording; AVC size limit `1920x1920` so portrait video stays on the hardware decoder; `libshim.so` satisfies the camera stats blob |
| Speaker & External PA | Working | GPIO 132 is driven by init. `libadm` waits for the pin to drop before `pcm_close`, and shutdown drops it again |
| AudioFX & Haptic Vibrator | Working | Clean AOSP `audio_effects.xml` + boosted `Effect::CLICK` (`0x7fff`, 28ms) |
| SELinux & Signing | Enforcing / `dev-keys` | Full de-Xiaomi cleanup (`smartisan_odin` HALs, no `XiaomiParts`) |

## Key Technical Fixes Included

1. **Battery & Touch (`arch/arm64/boot/dts/qcom/odin/`, `focaltech_config.h`)**
   - Wired Smartisan ATL (`10 kOhm`) and SCUD (`100 kOhm`) 3500mAh 4.4V battery profiles into `qpnp_fg` / `qpnp_smbcharger` (fixes 50% stuck readout).
   - Enabled `FTS_REPORT_PRESSURE_EN` for accurate touch/gesture pressure reporting.

2. **Wi-Fi, Bluetooth & SELinux Enforcing (`device-configs/sepolicy/`)**
   - Added `allow vendor_init wcnss_device:chr_file { open write };` in `vendor_init.te` so `/dev/wcnss_wlan` triggers Pronto/Iris power-up cleanly under SELinux Enforcing.
   - Added `dontaudit gx_fpd system_prop:file read;` in `gx_fpd.te`.

3. **Gatekeeper, MediaCodec, AudioFX & GPS**
   - Uses Smartisan proprietary `gatekeeper.msm8953.so` (`68 KB`) and `libdataitems.so`.
   - Delta `/vendor/etc/seccomp_policy/mediacodec.policy` supplies only `eventfd: 1` and `eventfd2: 1` (appended by `main_codecservice` after system policy).
   - Clean AOSP `audio_effects.xml`, trimmed unsupported `media_codecs_8953_v1.xml` entries, and removed non-functional `config_longPressOnPowerForAssistantSettingAvailable`.

4. **External Speaker PA & Zero Shutdown Pop (`fixes/audio-pa/`)**
   - The audio HAL cannot write GPIO 132 under enforcing SELinux. It sets `audio.dirac.pa`; system init forwards that to vendor init, which owns the pin.
   - `libadm` waits until the pin reads back as off, waits 25ms, then `pcm_close` runs. Shutdown sets the same property and vendor init drives the pin low again.
   - Fingerprint unlock haptics: `fixes/fingerprint/auth-vibrate.patch` turns on `shouldVibrate` in the HIDL authentication client. The Goodix blob itself does not vibrate.

5. **256 MiB `/vendor` Partition Fit & De-Xiaomi Cleanup**
   - `BoardConfig.mk`: `BOARD_VENDORIMAGE_EXTFS_INODE_COUNT := 4096`, `BOARD_USES_FULL_RECOVERY_IMAGE := false`, `TARGET_INIT_VENDOR_LIB := //$(DEVICE_PATH):libinit_odin`.
   - Renamed HAL services to `.smartisan_odin` and removed `XiaomiParts` / IR / Dolby leftovers.

## Flashing Notes (Fastboot & Recovery)

- **Clean flash required** when migrating from `test-keys` builds to private-signed `dev-keys` builds (wipe `userdata` and `cache`).
- OD105 maps `/vendor` to GPT partition **`oem`** (`fastboot flash oem vendor.img`; legacy `aboot` does not recognize `fastboot flash vendor`).
- `boot.img` and `recovery.img` flashed directly via Fastboot must carry the Verified Boot v1 `boot_signer` footer (`verity.{pk8,x509.pem}`) to pass bootloader verification.

```bash
# Direct Fastboot sequence (with verity-signed boot & recovery)
fastboot flash boot boot-signed.img
fastboot flash recovery recovery-signed.img
fastboot flash oem vendor.img
fastboot flash system system.img
fastboot -w
fastboot reboot
```

## Build & Maintenance Scripts (`scripts/`)

```bash
# 1. Persist all fixes into the LineageOS 20.0 source tree
bash scripts/persist-all-fixes.sh

# 2. Incremental ROM build (inside Linux VM / OrbStack)
bash scripts/build-clean-bacon.sh

# 3. Live dual-bar build dashboard in another terminal pane
ODIN_LOG=/Volumes/OdinBuild/logs/clean-bacon.log bash scripts/odin-progress-panel.sh

# 4. Sync README changes and push to GitHub
bash scripts/sync-readme-and-push.sh
```

> Security note: Private signing keys (`*.pk8`, `*.pem`) and compiled ROM archives are excluded via `.gitignore` and never committed to Git.
