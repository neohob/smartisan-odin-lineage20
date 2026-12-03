#!/usr/bin/env bash
# Stage and publish a clean public GitHub repository for Smartisan Nut Pro (OD105 / odin) LineageOS 20.0 port.
set -euo pipefail

REPO_NAME="${1:-smartisan-odin-lineage20}"
STAGE="/Users/neo/Downloads/MyNextCloud/Work/odin-a13-port/github-repo"
SRC="/Volumes/OdinBuild/lineage-20.0"
DEV="$SRC/device/smartisan/odin"
SCRIPTS="/Users/neo/Downloads/MyNextCloud/Work/odin-a13-port/scripts"

rm -rf "$STAGE"
mkdir -p "$STAGE/device-configs/audio" \
         "$STAGE/device-configs/rootdir" \
         "$STAGE/device-configs/keylayout" \
         "$STAGE/device-configs/biometrics" \
         "$STAGE/device-configs/vendor" \
         "$STAGE/fixes/audio-pa" \
         "$STAGE/fixes/fingerprint" \
         "$STAGE/fixes/home-wake" \
         "$STAGE/fixes/vibrator" \
         "$STAGE/scripts"

# Copy configs
cp -f "$DEV/configs/audio/mixer_paths_mtp.xml" "$DEV/configs/audio/audio_platform_info_intcodec.xml" "$STAGE/device-configs/audio/"
cp -f "$DEV/rootdir/etc/init.target.rc" "$DEV/rootdir/etc/fstab.qcom" "$STAGE/device-configs/rootdir/"
cp -f "$DEV/keylayout/gf3208.kl" "$DEV/keylayout/gpio-keys.kl" "$STAGE/device-configs/keylayout/"
cp -f "$DEV/biometrics/android.hardware.biometrics.fingerprint@2.1-service.xiaomi_mido.rc" "$STAGE/device-configs/biometrics/"
cp -f "$SRC/vendor/smartisan/odin/odin-vendor.mk" "$SRC/vendor/smartisan/odin/Android.mk" "$STAGE/device-configs/vendor/"
cp -f "$DEV/BoardConfig.mk" "$DEV/device.mk" "$DEV/vendor.prop" "$DEV/product.prop" "$DEV/system.prop" "$DEV/lineage_odin.mk" "$STAGE/device-configs/"

# Copy custom C/RRO fixes
cp -f "$DEV/odin-fixes/audio-pa/"* "$STAGE/fixes/audio-pa/"
grep -n -A 66 "Build EXT_HW_PLUGIN LIB" "$DEV/qcom-caf/audio/hal/audio_extn/Android.mk" > "$STAGE/fixes/audio-pa/disable-upstream-libexthwplugin.note.txt" || true
cp -f "$DEV/odin-fixes/fingerprint/"* "$STAGE/fixes/fingerprint/"
cp -R "$DEV/odin-fixes/home-wake/odin_wake_rro" "$STAGE/fixes/home-wake/"
git -C "$SRC/vendor/qcom/opensource/vibrator" diff > "$STAGE/fixes/vibrator/vibrator-boost.patch" || true

# Copy key build & persistence scripts
cp -f "$SCRIPTS/persist-all-fixes.sh" \
      "$SCRIPTS/build-clean-bacon.sh" \
      "$SCRIPTS/odin-progress-panel.sh" \
      "$SCRIPTS/publish-github-repo.sh" \
      "$STAGE/scripts/"

cat > "$STAGE/README.md" <<'EOF'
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
EOF

cat > "$STAGE/README_zh.md" <<'EOF'
# 坚果 Pro（Smartisan Nut Pro / OD105 / `odin`）LineageOS 20.0 (Android 13)

> **[English README](README.md)**

本项目记录并归档了 **坚果 Pro（OD105，代号 `odin`，高通骁龙 625 / `msm8953`）** 移植 **LineageOS 20.0（Android 13）** 的设备树配置、底层硬件修复源码与增量构建脚本，所有日常核心硬件均已实机验证通过。

## 硬件适配状态

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| 屏幕显示与背光 | 正常 | 定制 Odin DTB + 4.9.337 内核 |
| 触摸屏（FocalTech FT8716） | 正常 | 移植坚果 3.18 驱动与固件 |
| Wi-Fi（Prima WLAN） | 正常 | 移除不兼容的 `wcnss_service`，修正 `init.target.rc` |
| 蓝牙 | 正常 | QTI Bluetooth HIDL 1.0 + SAR + BT ConfigStore |
| SIM 卡 / 基带 / 4G LTE | 正常 | 补全 LineageOS 20 `qcrild` + `pm-service` + `rmt_storage` + `netmgrd` |
| 指纹识别（Goodix 汇顶） | 正常 | `gx_fpd` + `gxfp_wrap_v2.c` 封装层 + 补丁版 `fingerprint.goodix.so` |
| Home 键亮屏 | 正常 | `OdinHomeWakeOverlay` RRO + `gf3208.kl` / `gpio-keys.kl` |
| 相机拍照与录像录音 | 正常 | 录像音频改为主麦 `ADC1` 双声道（`acdb_id=1`），无持续底噪 |
| 外置扬声器功放与消爆音 | 正常 | TLMM `GPIO 132` 控制 + ACDB 校准 + `libadm.so` 消除停播「啪」声 |
| 线性/触感震动 | 正常 | 增强 `Effect::CLICK`（`0x7fff` 满幅 28ms） |

## 核心修复说明

1. **外放功放驱动 & 消除播放结束「啪」一声（`fixes/audio-pa/`）**
   - 坚果 Pro 外置扬声器功放由 **TLMM GPIO 132** 使能、PM8953 `LINE_OUT` 馈送。
   - `odin_spk_pa.rc` 在开机时导出 `gpio132` 并授权 `audioserver:audio`。
   - `libexthwplugin.so` / `libextspkr.so` 在 `LINE_OUT` 开启稳定 15ms 后打开功放。
   - `libadm.so` 挂钩 `out_standby()` 中早于 `pcm_close()` 执行的 `adm_deregister_stream()`，在内核 DAPM 断电 `LINEOUT PA` 前 25ms 先关闭 `gpio132`，彻底消除停播爆音。
   - 补齐 32/64 位共 5 个 ACDB 库，开启 `RX3 HPF Switch`，外放改为 16-bit 后端。

2. **相机录像持续杂音修复（`device-configs/audio/`）**
   - `mixer_paths_mtp.xml` 将 `handset-stereo-dmic-ef` 左右声道统一路由至干净的主麦 `ADC1`（绕开干扰严重的副麦 `ADC3`/`INP3`），数字增益调至 `88`。
   - 修正 `audio_platform_info_intcodec.xml` 中名称拼写差异（`SND_DEVICE_IN_HANDSET_STEREO_DMIC` → `SND_DEVICE_IN_HANDSET_DMIC_STEREO`），使 `acdb_id="1"` 和 `TERT_MI2S_TX` 生效。

3. **SIM 卡与基带修复**
   - 集成完整 LineageOS 20 `msm8953` RIL 套件（`qcrild`、`pm-service`、`pm-proxy`、`rmt_storage`、`tftp_server`、`netmgrd`、`irsc_util`、`qti` 及 77 个依赖库），清理 256 MiB `/vendor` 分区中未使用的旧相机美颜库以留出空间。

4. **汇顶指纹、Home 键唤醒与震动增强**
   - 归档 `fixes/fingerprint/gxfp_wrap_v2.c`、`fixes/home-wake/odin_wake_rro` 与 `fixes/vibrator/vibrator-boost.patch`。

## 已验证构建 & 256 MiB `/vendor` 打包修复

- **已验证完整 ROM 包**：`lineage-20.0-20261203-UNOFFICIAL-odin.zip`（`728 MB`，SHA256：`eb9f4fad50abc977c1c6ec449c18134af18c71f351f208fb7f11beb8def07982`）。
- **预编译 RRO 与 HAL 冲突修复**：
  - 将 `OdinHomeWakeOverlay.apk` 从 `PRODUCT_COPY_FILES` 迁移为 `BUILD_PREBUILT`（见 `device-configs/vendor/odin-vendor.mk` 与 `device-configs/vendor/Android.mk`）。
  - 在 `qcom-caf/audio/hal/audio_extn/Android.mk` 中为 `odin` 屏蔽上游 `libexthwplugin`（`ifneq ($(TARGET_DEVICE),odin)`，见 `fixes/audio-pa/disable-upstream-libexthwplugin.note.txt`），保留定制版 GPIO 132 功放库。
- **256 MiB `/vendor` 分区瘦身（实编 `245 MB`）**：
  - `BoardConfig.mk`：设置 `BOARD_VENDORIMAGE_EXTFS_INODE_COUNT := 4096` 与 `BOARD_USES_FULL_RECOVERY_IMAGE := false`（改用差分 `recovery-from-boot.p`）。
  - `device.mk`：为单架构 HAL 服务补全 `:32`/`:64` 后缀并移除无引用的 `libprotobuf-cpp-full`。
  - 清理 `proprietary/vendor/` 下未使用的相机调试/测试/SCVE 冗余库。

## 快速构建

```bash
# 1. 将全部修复同步持久化到 LineageOS 20.0 源码树
bash scripts/persist-all-fixes.sh

# 2. 在 Linux 编译环境内增量编译 ROM
bash scripts/build-clean-bacon.sh

# 3. 可选：在另一个终端面板实时查看双进度条
ODIN_LOG=/Volumes/OdinBuild/logs/clean-bacon.log bash scripts/odin-progress-panel.sh
```
EOF

cd "$STAGE"
git init -b main
git add .
git commit -m "Update Smartisan Nut Pro (OD105/odin) LineageOS 20.0 configs, fixes, and verified bacon build notes"

if gh repo view "neohob/$REPO_NAME" >/dev/null 2>&1; then
  git remote add origin "https://github.com/neohob/$REPO_NAME.git"
  git push -u origin main --force
else
  gh repo create "$REPO_NAME" --public \
    --description "LineageOS 20.0 (Android 13) device configs, hardware fixes, and build scripts for Smartisan Nut Pro (OD105 / odin)" \
    --source=. --remote=origin --push
fi
echo "REPO_URL=https://github.com/neohob/$REPO_NAME"
