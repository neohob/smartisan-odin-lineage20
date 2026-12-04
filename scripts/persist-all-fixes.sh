#!/usr/bin/env bash
# Persist all Smartisan Nut Pro (OD105 / odin) LineageOS 20.0 hardware fixes
# from /tmp and donor vendor trees into /Volumes/OdinBuild/lineage-20.0/
set -euo pipefail

SRC="/Volumes/OdinBuild/lineage-20.0"
DEV="$SRC/device/smartisan/odin"
VEND="$SRC/vendor/smartisan/odin/proprietary/vendor"
SCOM="/Volumes/OdinBuild/vendor-smartisan-common/proprietary/vendor"
MIDO="/Volumes/OdinBuild/vendor-mido-lineage20/mido/proprietary/vendor"

echo "=== 1. Persisting custom sources to $DEV/odin-fixes/ ==="
mkdir -p "$DEV/odin-fixes/audio-pa" "$DEV/odin-fixes/fingerprint" "$DEV/odin-fixes/home-wake"
cp -f /tmp/libadm.c /tmp/libexthwplugin.c /tmp/libextspkr.c "$DEV/odin-fixes/audio-pa/"
cp -f /tmp/gxfp_wrap_v2.c "$DEV/odin-fixes/fingerprint/"
rm -rf "$DEV/odin-fixes/home-wake/odin_wake_rro"
cp -R /tmp/odin_wake_rro "$DEV/odin-fixes/home-wake/odin_wake_rro"

cat > "$DEV/odin-fixes/audio-pa/odin_spk_pa.rc" <<'EOF'
on boot
    write /sys/class/gpio/export 132
    write /sys/class/gpio/gpio132/direction out
    write /sys/class/gpio/gpio132/value 0
    chown audioserver audio /sys/class/gpio/gpio132/value
    chmod 0660 /sys/class/gpio/gpio132/value
EOF

echo "=== 2. Installing audio PA, anti-pop, ACDB, fingerprint, home-wake into $VEND ==="
mkdir -p "$VEND/bin/hw" "$VEND/lib" "$VEND/lib64/hw" "$VEND/etc/init" "$VEND/etc/data" "$VEND/overlay"

# Speaker PA + anti-pop
cp -f /tmp/libadm.so /tmp/libexthwplugin.so /tmp/libextspkr.so "$VEND/lib/"
cp -f "$DEV/odin-fixes/audio-pa/odin_spk_pa.rc" "$VEND/etc/init/odin_spk_pa.rc"

# 5x ACDB libs (32-bit & 64-bit) + audio/camera helpers from vendor-smartisan-common
for f in libacdb-fts.so libacdbloader.so libacdbrtac.so libadiertac.so libaudcal.so; do
  cp -f "$SCOM/lib/$f" "$VEND/lib/$f"
  cp -f "$SCOM/lib64/$f" "$VEND/lib64/$f"
done
for f in libOpenCL.so libfastcvopt.so libmdmdetect.so libdsutils.so libidl.so \
         libqmi.so libqmi_cci.so libqmi_client_helper.so libqmi_client_qmux.so \
         libqmi_common_so.so libqmi_csi.so libqmi_encdec.so libqmiservices.so libsensor1.so; do
  [[ -f "$SCOM/lib/$f" ]] && cp -f "$SCOM/lib/$f" "$VEND/lib/$f"
done

# Bluetooth HAL + SAR + BT configstore + QMI
cp -f "$MIDO/bin/hw/android.hardware.bluetooth@1.0-service-qti" "$VEND/bin/hw/"
cp -f "$MIDO/etc/init/android.hardware.bluetooth@1.0-service-qti.rc" "$VEND/etc/init/"
cp -f "$SCOM/lib64/hw/android.hardware.bluetooth@1.0-impl-qti.so" "$VEND/lib64/hw/"
cp -f "$SCOM/lib64/libbt-hidlclient.so" "$SCOM/lib64/libbtnv.so" "$SCOM/lib64/libtinyxml2_1.so" "$VEND/lib64/"
for f in hw/vendor.qti.hardware.bluetooth_sar@1.1-impl.so \
         hw/vendor.qti.hardware.btconfigstore@1.0-impl.so \
         hw/vendor.qti.hardware.btconfigstore@2.0-impl.so \
         vendor.qti.hardware.bluetooth_sar@1.0.so \
         vendor.qti.hardware.bluetooth_sar@1.1.so \
         libsoc_helper.so libfpnav.so; do
  cp -f "$MIDO/lib64/$f" "$VEND/lib64/$f"
done

# Goodix Fingerprint wrapper & patched HAL
cp -f /tmp/gxfingerprint.odin.so "$VEND/lib64/hw/gxfingerprint.odin.so"
cp -f /tmp/gxfingerprint.default.v2.so "$VEND/lib64/hw/gxfingerprint.default.so"
cp -f /tmp/fingerprint.goodix.patched.so "$VEND/lib64/hw/fingerprint.goodix.so"

# Smartisan Gatekeeper HAL & GPS libdataitems
cp -f "$SCOM/lib64/hw/gatekeeper.msm8953.so" "$VEND/lib64/hw/gatekeeper.msm8953.so"
cp -f "$SCOM/lib64/libdataitems.so" "$VEND/lib64/libdataitems.so"

# Home button wake RRO
cp -f /tmp/OdinHomeWakeOverlay.apk "$VEND/overlay/OdinHomeWakeOverlay.apk"

echo "=== 3. Installing LineageOS 20 RIL/Modem stack (qcrild + pm-service + rmt_storage + netmgrd) ==="
for b in bin/hw/qcrild bin/pm-service bin/pm-proxy bin/rmt_storage bin/tftp_server bin/netmgrd bin/irsc_util bin/qti; do
  cp -f "$MIDO/$b" "$VEND/$b"
  chmod 0755 "$VEND/$b"
done
for rc in qcrild.rc vendor.qti.rmt_storage.rc vendor.qti.tftp.rc netmgrd.rc dataqti.rc init-qcril-data.rc; do
  [[ -f "$MIDO/etc/init/$rc" ]] && cp -f "$MIDO/etc/init/$rc" "$VEND/etc/init/$rc"
done
cp -f "$MIDO/etc/sec_config" "$VEND/etc/sec_config"
cp -f "$MIDO/etc/data/dsi_config.xml" "$MIDO/etc/data/netmgr_config.xml" "$VEND/etc/data/"
cp -f "$MIDO/lib64/libril-qc-hal-qmi.so" "$VEND/lib64/"
cp -f /tmp/odin_ril_stage/lib64/*.so "$VEND/lib64/"

echo "=== 4. Removing unused stock camera beauty blobs to keep vendor.img <= 256MB ==="
rm -f "$VEND/lib/libarcsoft_beautyshot.so" \
      "$VEND/lib/libalSDE2.so" \
      "$VEND/lib/libtrueportrait.so" \
      "$VEND/lib/libchromaflash.so" \
      "$VEND/lib/libseemore.so" \
      "$VEND/lib/liboptizoom.so" \
      "$VEND/lib/libubifocus.so" \
      "$VEND/lib/libalColorMono.so" \
      "$VEND/bin/wcnss_service"

echo "=== 5. Updating vendor.prop & product.prop ==="
python3 - <<'PYEOF'
vp = "/Volumes/OdinBuild/lineage-20.0/device/smartisan/odin/vendor.prop"
with open(vp, "r") as f:
    s = f.read()
s = s.replace("vendor.audio.feature.spkr_prot.enable=true", "vendor.audio.feature.spkr_prot.enable=false")
for prop in [
    "vendor.audio.feature.external_speaker.enable=true",
    "vendor.audio.feature.ext_hw_plugin.enable=true",
]:
    if prop not in s:
        s = s.rstrip() + "\n" + prop + "\n"
with open(vp, "w") as f:
    f.write(s)

pp = "/Volumes/OdinBuild/lineage-20.0/device/smartisan/odin/product.prop"
with open(pp, "r") as f:
    p = f.read()
p = p.replace("bluetooth.device.default_name=Redmi Note 4", "bluetooth.device.default_name=Smartisan Nut Pro")
with open(pp, "w") as f:
    f.write(p)
PYEOF

echo "=== DONE: Total vendor proprietary size ==="
du -sh "$VEND"
