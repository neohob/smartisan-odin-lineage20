#!/usr/bin/env bash
# Clean, non-destructive full ROM (bacon) builder for odin (LineageOS 20 / Android 13).
# Auto-mounts the 160G sparse ext4 OUT_DIR image on /home/neo/odin-out and enforces >=40G free.
set -euo pipefail

SRC="${SRC:-/Volumes/OdinBuild/lineage-20.0}"
OUT_DIR="${OUT_DIR:-/home/neo/odin-out}"
OUT_IMG="${OUT_IMG:-/Volumes/OdinBuild/odin-out.ext4.img}"
LOG_DIR="${LOG_DIR:-/Volumes/OdinBuild/logs}"
LOG="${LOG:-$LOG_DIR/clean-bacon.log}"
PROD_OUT="$OUT_DIR/target/product/odin"
KERNEL_IMG="${KERNEL_IMG:-$LOG_DIR/kernel-out/arch/arm64/boot/Image.gz-dtb}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export OUT_DIR SRC LOG_DIR

if [[ ! -f /proc/meminfo ]]; then
  echo "REFUSE: must run inside Linux VM" >&2
  exit 2
fi
case "$SRC" in
  /Volumes/OdinBuild/*) ;;
  *) echo "REFUSE: SRC must be under /Volumes/OdinBuild" >&2; exit 2 ;;
esac

mkdir -p "$LOG_DIR" "$OUT_DIR"
: > "$LOG"

ts() { date '+%F %T'; }
log() { printf '[%s] %s\n' "$(ts)" "$*" | tee -a "$LOG"; }

emit() {
  local ev="$1" sum="$2"
  LOG="$LOG" bash "$SCRIPT_DIR/odin-emit-event.sh" "$ev" "$sum" "$LOG" >/dev/null 2>&1 || true
}

if ! mountpoint -q "$OUT_DIR"; then
  if [[ -f "$OUT_IMG" ]]; then
    log "Mounting $OUT_IMG -> $OUT_DIR"
    sudo mount -o loop,noatime "$OUT_IMG" "$OUT_DIR"
    sudo chown neo:neo "$OUT_DIR"
  else
    log "FATAL: $OUT_DIR not mounted and $OUT_IMG missing"
    emit FATAL "$OUT_IMG missing — cannot run full bacon build"
    exit 2
  fi
fi

avail_g=$(df -BG --output=avail "$OUT_DIR" | tail -1 | tr -dc '0-9')
if (( ${avail_g:-0} < 40 )); then
  log "FATAL: only ${avail_g:-0}G free on $OUT_DIR (need >= 40G)"
  emit FATAL "insufficient space on $OUT_DIR (${avail_g:-0}G < 40G)"
  exit 2
fi

mkdir -p "$OUT_DIR/.tmp"

# Ensure prebuilt kernel is staged where BoardConfig.mk expects it
pre="$SRC/device/smartisan/odin/prebuilt/Image.gz-dtb"
if [[ ! -f "$pre" ]]; then
  if [[ -f "$KERNEL_IMG" ]]; then
    mkdir -p "$(dirname "$pre")"
    cp -f "$KERNEL_IMG" "$pre"
  else
    log "FATAL: missing prebuilt kernel $pre"
    emit FATAL "missing prebuilt kernel $pre"
    exit 3
  fi
fi

log "==== CLEAN BACON START host=$(uname -m) avail=${avail_g}G ===="
cd "$SRC"

set +u
# shellcheck disable=SC1091
source build/envsetup.sh
if ! lunch lineage_odin-userdebug >>"$LOG" 2>&1; then
  log "FATAL: lunch lineage_odin-userdebug failed"
  emit FATAL "lunch lineage_odin-userdebug failed — check $LOG"
  exit 4
fi
# Keep set +u active: AOSP's m / gettop functions in build/envsetup.sh reference unset $TOP
log "lunch OK — running m -j4 bacon"

export GOGC="${GOGC:-25}"
export GOMEMLIMIT="${GOMEMLIMIT:-16GiB}"
export GODEBUG="${GODEBUG:-asyncpreemptoff=1}"
export TMPDIR="$OUT_DIR/.tmp"

max_tries=3
for ((try = 1; try <= max_tries; try++)); do
  if m -j4 bacon >>"$LOG" 2>&1; then
    rom_zip=$(ls -t "$PROD_OUT"/lineage-*-UNOFFICIAL-odin.zip 2>/dev/null | head -1 || true)
    if [[ -n "$rom_zip" && -f "$rom_zip" ]]; then
      cp -f "$rom_zip" "$LOG_DIR/"
      [[ -f "${rom_zip}.sha256sum" ]] && cp -f "${rom_zip}.sha256sum" "$LOG_DIR/" || true
      [[ -f "$PROD_OUT/boot.img" ]] && cp -f "$PROD_OUT/boot.img" "$LOG_DIR/odin-boot.img" || true
      [[ -f "$PROD_OUT/recovery.img" ]] && cp -f "$PROD_OUT/recovery.img" "$LOG_DIR/odin-recovery.img" || true
      out_zip="$LOG_DIR/$(basename "$rom_zip")"
      log "==== BACON_DONE ==== ($out_zip)"
      emit DONE "BACON_DONE — $out_zip"
      exit 0
    fi
    log "ERROR: m -j4 bacon succeeded but zip missing in $PROD_OUT"
    emit ERROR "m bacon succeeded but ROM zip missing — check $LOG"
    exit 5
  fi
  if (( try < max_tries )) && tail -n 80 "$LOG" | grep -q 'unexpected signal during runtime execution'; then
    log "WARN: transient Rosetta/Go runtime crash on attempt $try/$max_tries — retrying m -j4 bacon"
    continue
  fi
  break
done

err_summary=$(grep -aE '^error:|FAILED:' "$LOG" | tail -n 3 | tr '\n' ' ' || true)
log "FAILED: m -j4 bacon exited non-zero — $err_summary"
emit ERROR "clean bacon failed — $err_summary"
exit 1
