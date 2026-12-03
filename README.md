# LineageOS 20.0 (Android 13) for Smartisan Nut Pro (OD105 / `odin`)

> **[中文说明 / Chinese README](README_zh.md)**

An unofficial LineageOS 20.0 (Android 13) bring-up and hardware fix collection for the **Smartisan Nut Pro (`odin`, OD105, Qualcomm Snapdragon 625 / `msm8953`)**, ported from the `msm8953` (`mido`) base tree with full daily-driver hardware support.

## Hardware Status

| Subsystem | Status | Notes |
| --- | --- | --- |
| Display & Backlight | Working | Custom Odin DTB + 4.9.337 kernel |
| Touchscreen (FocalTech FT8716) | Working | Ported Smartisan 3.18 driver & Sharp/Smartisan FW |
| Wi-Fi (Prima WLAN) | Working | Removed incompatible `wcnss_service`, updated `init.target.rc` |
| Bluetooth | Working | QTI Bluetooth HIDL 1.0 + SAR + BT ConfigStore |
| Cellular / Dual-SIM / LTE | Working | LineageOS 20 `qcrild` + `pm-service` + `rmt_storage` + `netmgrd` |
| Fingerprint (Goodix) | Working | `gx_fpd` + custom wrapper `gxfp_wrap_v2.c` + patched `fingerprint.goodix.so` |
| Home Button Wake | Working | `OdinHomeWakeOverlay` RRO + `gf3208.kl` / `gpio-keys.kl` |
| Camera (Photo & Video) | Working | Clean stereo recording via dual-mono `ADC1` (`acdb_id=1`) |
| Speaker & External PA | Working | TLMM `GPIO 132` control + 5x ACDB + zero shutdown pop (`libadm.so`) |
| Haptic Vibrator | Working | Boosted `Effect::CLICK` (`0x7fff`, 28ms `FF_CONSTANT`) |

## Key Technical Fixes Included

1. **External Speaker PA & Zero Shutdown Pop (`fixes/audio-pa/`)**
   - The OD105 drives its external speaker PA via **TLMM GPIO 132** fed by PM8953 `LINE_OUT`.
   - `odin_spk_pa.rc` exports `gpio132` with `audioserver:audio` permissions.
   - `libexthwplugin.so` / `libextspkr.so` enable `gpio132` 15ms after `LINE_OUT` settles.
   - `libadm.so` hooks `adm_deregister_stream()` inside `out_standby()` **before** `pcm_close()`, muting `gpio132` 25ms before kernel DAPM powers down `LINEOUT PA` — completely eliminating the shutdown pop.
   - Restored 32-bit & 64-bit QCOM ACDB libraries (`libacdb-fts`, `libacdbloader`, `libacdbrtac`, `libadiertac`, `libaudcal`) and enabled `RX3 HPF Switch` + 16-bit speaker backend.

2. **Camera Video Recording Noise Fix (`device-configs/audio/`)**
   - Routed `handset-stereo-dmic-ef` to dual-mono clean main mic (`DEC1 MUX=ADC1`, `DEC2 MUX=ADC1`, `DEC1/2 Volume=88`), bypassing noisy `ADC3`/`INP3`.
   - Fixed device name mismatch in `audio_platform_info_intcodec.xml`: `SND_DEVICE_IN_HANDSET_STEREO_DMIC` → `SND_DEVICE_IN_HANDSET_DMIC_STEREO` so `acdb_id="1"` and `interface="TERT_MI2S_TX"` apply properly.

3. **Cellular / SIM / Modem Bring-up**
   - Integrated LineageOS 20 `msm8953` RIL stack (`qcrild`, `pm-service`, `pm-proxy`, `rmt_storage`, `tftp_server`, `netmgrd`, `irsc_util`, `qti`, `libril-qc-hal-qmi.so` and transitive libs).
   - Trimmed unused stock camera beauty blobs to stay within OD105's 256 MiB `/vendor` (`mmcblk0p30`) partition budget.

4. **Goodix Fingerprint & Home Wake (`fixes/fingerprint/`, `fixes/home-wake/`)**
   - Custom `gxfp_wrap_v2.c` shim + `OdinHomeWakeOverlay` RRO + `gf3208.kl` / `gpio-keys.kl`.

5. **Haptic Vibrator Boost (`fixes/vibrator/vibrator-boost.patch`)**
   - Patches QTI AIDL Vibrator `InputFFDevice::playEffect` to drive `Effect::CLICK` + `EffectStrength::STRONG` at full `0x7fff` amplitude for 28ms.

## Verified Build & 256 MiB `/vendor` Packaging Fixes

- **Verified ROM build**: `lineage-20.0-20261203-UNOFFICIAL-odin.zip` (`728 MB`, SHA256: `eb9f4fad50abc977c1c6ec449c18134af18c71f351f208fb7f11beb8def07982`).
- **Prebuilt RRO & HAL collision fixes**:
  - Moved `OdinHomeWakeOverlay.apk` out of `PRODUCT_COPY_FILES` into `BUILD_PREBUILT` (`device-configs/vendor/odin-vendor.mk` and `device-configs/vendor/Android.mk`).
  - Guarded upstream `libexthwplugin` in `qcom-caf/audio/hal/audio_extn/Android.mk` with `ifneq ($(TARGET_DEVICE),odin)` (`fixes/audio-pa/disable-upstream-libexthwplugin.note.txt`) so the custom GPIO 132 PA `libexthwplugin.so` is used without target collision.
- **Staying within 256 MiB `/vendor` (`245 MB` built)**:
  - `BoardConfig.mk`: set `BOARD_VENDORIMAGE_EXTFS_INODE_COUNT := 4096` and `BOARD_USES_FULL_RECOVERY_IMAGE := false`.
  - `device.mk`: pinned single-arch `:32` / `:64` HAL packages and dropped unused `libprotobuf-cpp-full`.
  - Trimmed unused camera tuning/test/SCVE blobs from `proprietary/vendor/`.

## Repository Structure

```text
device-configs/   # Audio XMLs, init/fstab, keylayouts, vendor mk, BoardConfig/device.mk/props
fixes/
  audio-pa/       # libadm.c, libexthwplugin.c, libextspkr.c, odin_spk_pa.rc
  fingerprint/    # gxfp_wrap_v2.c
  home-wake/      # OdinHomeWakeOverlay RRO source
  vibrator/       # vibrator-boost.patch
scripts/          # Persistence, incremental ROM build, live progress HUD, GitHub publish
```

## Build & Usage

```bash
# 1. Persist all fixes into the LineageOS 20.0 tree
bash scripts/persist-all-fixes.sh

# 2. Incremental ROM build (inside Linux VM / OrbStack)
bash scripts/build-clean-bacon.sh

# 3. Optional: live dual-bar build dashboard in another terminal pane
ODIN_LOG=/Volumes/OdinBuild/logs/clean-bacon.log bash scripts/odin-progress-panel.sh
```

> Note: Proprietary vendor blobs and compiled ROM `.zip` images are not committed to Git due to size and licensing; attach release ROM zips via GitHub Releases.
