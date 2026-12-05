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
| 相机、录像音频与硬解 | 正常 | 录像走主麦 `ADC1`；AVC 上限改为 `1920x1920`，竖屏视频留在硬解；`libshim.so` 补上相机统计库的依赖 |
| 外置扬声器功放与消爆音 | 正常 | GPIO 132 由 init 驱动。`libadm` 等脚拉低后再 `pcm_close`，关机时再拉低一次 |
| 音效与马达震动 | 正常 | 清理 `audio_effects.xml` + 增强 `Effect::CLICK`（`0x7fff` 满幅 28ms） |
| SELinux 与系统签名 | Enforcing / `dev-keys` | 已清除 `XiaomiParts`/红外残留，使用独立 4096-bit 私有密钥签名 |

## 核心修复概要

1. **电池电量与触控压力修复**：在 `msm8953-qrd-sku3-odin.dts` 接入 ATL（10 kΩ）/ SCUD（100 kΩ）3500mAh 电池配置文件，开启 `FTS_REPORT_PRESSURE_EN`。
2. **Wi-Fi / 蓝牙 SELinux 强制模式修复（`device-configs/sepolicy/`）**：在 `vendor_init.te` 添加 `allow vendor_init wcnss_device:chr_file { open write };`，确保开机即在 Enforcing 模式下正确初始化 Pronto/Iris 射频。
3. **Gatekeeper / MediaCodec / 音效与电源键助手清理**：
   - 使用坚果原厂 `gatekeeper.msm8953.so` 并确保 `qseecomd` 具备 `tee_exec` 上下文。
   - `/vendor/etc/seccomp_policy/mediacodec.policy` 仅保留增量系统调用 `eventfd: 1` 与 `eventfd2: 1`，避免与系统策略重复定义冲突。
   - 清理失效的 `offload_bundle` 音效配置、精简 `media_codecs_8953_v1.xml` 并将 `config_longPressOnPowerForAssistantSettingAvailable` 设为 `false`。
4. **外放功放与录像录音修复（`fixes/audio-pa/`、`device-configs/audio/`）**：音频 HAL 在 SELinux Enforcing 下写不了 GPIO 132，改为设置 `audio.dirac.pa`，由 init 拉脚。播放结束先确认脚为低再关流；关机时再拉低一次。指纹解锁震动见 `fixes/fingerprint/auth-vibrate.patch`（Goodix 驱动本身不震动）。Google 框架不在本仓库内。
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
