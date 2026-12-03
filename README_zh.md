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
