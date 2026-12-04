#!/usr/bin/env bash
set -euo pipefail

# Sync updated README.md / README_zh.md (without hardcoded per-release notes) and push to GitHub.
WORK_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$WORK_DIR/github-repo"
SELF="$WORK_DIR/scripts/sync-readme-and-push.sh"

cat << 'EOF' > "$REPO/README.md"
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
| Camera, Video & MediaCodec | Working | Dual-mono `ADC1` clean recording + delta `mediacodec.policy` (`eventfd`/`eventfd2`) |
| Speaker & External PA | Working | TLMM `GPIO 132` control + ACDB + zero shutdown pop (`libadm.so`) |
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
   - TLMM `GPIO 132` control (`odin_spk_pa.rc`, `libexthwplugin.so`, `libextspkr.so`) + `libadm.so` pre-close mute to eliminate shutdown pop.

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
EOF

cat << 'EOF' > "$REPO/README_zh.md"
# 坚果 Pro（Smartisan Nut Pro / OD105 / `odin`）LineageOS 20.0 (Android 13)

> **[English README](README.md)**

本项目归档了 **坚果 Pro（OD105，代号 `odin`，高通骁龙 625 / `msm8953`）** 移植 **LineageOS 20.0（Android 13）** 的设备树配置、底层硬件修复源码与维护构建脚本，已完成全面去小米化（`.smartisan_odin` HAL 命名）与 4096-bit 私有密钥签名（`dev-keys`）。

## 下载与版本更新说明

> **每个版本的详细更新日志、ROM 刷机包及 SHA-256 校验文件均统一放在 [GitHub Releases](https://github.com/neohob/smartisan-odin-lineage20/releases)**，README 仅保留架构与使用方法说明。

## 硬件适配状态

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| 屏幕显示与背光 | 正常 | 定制 Odin DTB + 4.9.337 内核 |
| 触摸屏（FocalTech FT8716） | 正常 | 移植坚果触控驱动固件并启用压力上报（`FTS_REPORT_PRESSURE_EN=1`） |
| 电池与电量计 | 正常 | 接入坚果 Pro 原厂 ATL / SCUD 3500mAh 4.4V 电池曲线 |
| Wi-Fi（Prima WCNSS） | 正常 | 修复 SELinux Enforcing 下 `vendor_init` 触发 `/dev/wcnss_wlan` 权限 |
| 蓝牙 | 正常 | QTI Bluetooth HIDL 1.0 + SAR + BT ConfigStore |
| SIM 卡 / 基带 / 4G LTE | 正常 | 完整 LineageOS 20 `qcrild` + `pm-service` + `rmt_storage` + `netmgrd` |
| GPS 定位 | 正常 | 补全专有 `libdataitems.so` 依赖 |
| 指纹与锁屏验证（Goodix / Gatekeeper） | 正常 | `gx_fpd` + `gxfp_wrap_v2.c` + 坚果原厂 `gatekeeper.msm8953.so` |
| Home 键亮屏与轻触返回 | 正常 | `OdinHomeWakeOverlay` + `gf3208.kl` / `gpio-keys.kl` |
| 相机、录像音频与硬解 | 正常 | 录像音频切为主麦 `ADC1`（去持续底噪）+ 增量 `mediacodec.policy` |
| 外置扬声器功放与消爆音 | 正常 | TLMM `GPIO 132` 控制 + ACDB 校准 + `libadm.so` 消除停播「啪」声 |
| 音效与马达震动 | 正常 | 清理 `audio_effects.xml` + 增强 `Effect::CLICK`（`0x7fff` 满幅 28ms） |
| SELinux 与系统签名 | Enforcing / `dev-keys` | 已清除 `XiaomiParts`/红外残留，使用独立 4096-bit 私有密钥签名 |

## 核心修复概要

1. **电池电量与触控压力修复**：在 `msm8953-qrd-sku3-odin.dts` 接入 ATL（10 kΩ）/ SCUD（100 kΩ）3500mAh 电池配置文件，开启 `FTS_REPORT_PRESSURE_EN`。
2. **Wi-Fi / 蓝牙 SELinux 强制模式修复（`device-configs/sepolicy/`）**：在 `vendor_init.te` 添加 `allow vendor_init wcnss_device:chr_file { open write };`，确保开机即在 Enforcing 模式下正确初始化 Pronto/Iris 射频。
3. **Gatekeeper / MediaCodec / 音效与电源键助手清理**：
   - 使用坚果原厂 `gatekeeper.msm8953.so` 并确保 `qseecomd` 具备 `tee_exec` 上下文。
   - `/vendor/etc/seccomp_policy/mediacodec.policy` 仅保留增量系统调用 `eventfd: 1` 与 `eventfd2: 1`，避免与系统策略重复定义冲突。
   - 清理失效的 `offload_bundle` 音效配置、精简 `media_codecs_8953_v1.xml` 并将 `config_longPressOnPowerForAssistantSettingAvailable` 设为 `false`。
4. **外放功放与录像录音修复（`fixes/audio-pa/`、`device-configs/audio/`）**：TLMM `GPIO 132` 功放驱动与预静音，录像双声道统一路由至干净的主麦 `ADC1`。
5. **256 MiB `/vendor` 分区控制与去小米化**：限定 `BOARD_VENDORIMAGE_EXTFS_INODE_COUNT := 4096`、`BOARD_USES_FULL_RECOVERY_IMAGE := false`，全部 HAL 命名统一为 `.smartisan_odin` / `libinit_odin`。

## 刷机注意事项（Fastboot / Recovery）

- **跨签名升级必须双清**：从早期 `test-keys` 公共密钥版本升级到私有签名 `dev-keys` 版本时，需格式化/清空 `userdata` 与 `cache`。
- **底层分区对应关系**：坚果 Pro 在 Fastboot 模式下 `/vendor` 对应的分区名为 **`oem`**（应执行 `fastboot flash oem vendor.img`，直接 `fastboot flash vendor` 会报 `partition table doesn't exist`）。
- **Boot / Recovery 验签要求**：通过 Fastboot 直接线刷的 `boot.img` 与 `recovery.img` 必须使用 `boot_signer` 附加 Verified Boot v1 `verity` 签名尾，否则 Bootloader 会拦截提示验证失败。

```bash
# Fastboot 线刷完整流程（boot/recovery 需经 verity 签名）
fastboot flash boot boot-signed.img
fastboot flash recovery recovery-signed.img
fastboot flash oem vendor.img
fastboot flash system system.img
fastboot -w
fastboot reboot
```

## 常用脚本（`scripts/`）

```bash
# 1. 将修复持久化同步到 LineageOS 20.0 源码树
bash scripts/persist-all-fixes.sh

# 2. 在 Linux 编译环境内执行增量编译
bash scripts/build-clean-bacon.sh

# 3. 打开实时双进度条监控面板
ODIN_LOG=/Volumes/OdinBuild/logs/clean-bacon.log bash scripts/odin-progress-panel.sh

# 4. 更新 README 并自动推送到 GitHub
bash scripts/sync-readme-and-push.sh
```

> 安全说明：仓库已配置 `.gitignore` 严格排除 `*.pk8`、`*.pem`、`private-keys/`、`keys/`，所有私有签名密钥均仅离线保存在本地工作目录之外的加密备份位置。
EOF

cp -f "$SELF" "$REPO/scripts/sync-readme-and-push.sh"
chmod +x "$SELF" "$REPO/scripts/sync-readme-and-push.sh"

# Security check: ensure zero key/cert files inside github-repo
KEY_MATCHES=$(find "$REPO" \( -iname "*.pk8" -o -iname "*.pem" -o -iname "*releasekey*" \) || true)
if [ -n "$KEY_MATCHES" ]; then
  echo "ERROR: Key files detected in repo: $KEY_MATCHES" >&2
  exit 1
fi
echo "KEY_CHECK_CLEAN"

cd "$REPO"
git add -A
git status -s
if ! git diff --cached --quiet; then
  MSG="${1:-Update README/README_zh: move changelogs to Releases and document fastboot oem/verity flow}"
  git commit -m "$MSG"
  git push origin main
  git rev-parse --short HEAD
else
  echo "No git changes to commit"
fi
