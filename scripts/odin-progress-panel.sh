#!/usr/bin/env bash
# odin-progress-panel.sh — read-only dual-bar dashboard for Odin A13 clean bootimage build.
# Never writes the source tree. Ctrl-C closes the panel only; tasks keep running.
set -uo pipefail

SRC=${ODIN_SRC:-/Volumes/OdinBuild/lineage-20.0}
LOG=${ODIN_LOG:-/Volumes/OdinBuild/logs/clean-bootimage.log}
BOOT=${ODIN_BOOT:-/Volumes/OdinBuild/logs/odin-boot.img}
VM=${ODIN_VM:-odin-build-amd64}
CALLBACK_PANE=${ODIN_CALLBACK_PANE:-wG:p26}
HERDR_BIN=${HERDR_BIN:-/Users/neo/.local/bin/herdr}
MODE=${ODIN_MODE:-auto}
if [[ "$MODE" == "auto" ]]; then
  case "$LOG" in
    *bacon*) MODE=bacon ;;
    *) MODE=bootimage ;;
  esac
fi

W=76
c_r=$'\033[0m'; c_b=$'\033[1m'; c_d=$'\033[2m'
c_red=$'\033[31m'; c_grn=$'\033[32m'; c_yel=$'\033[33m'
c_blu=$'\033[34m'; c_cyn=$'\033[36m'

fit() { local s=$1 n=$2; s=${s//$'\n'/ }; s=${s//$'\t'/ }; ((${#s} > n)) && s="${s:0:n-1}…"; printf '%s' "$s"; }

bar() { # bar <pct> <width>
  local pct=$1 w=$2 n i out=""
  ((pct < 0)) && pct=0; ((pct > 100)) && pct=100
  n=$(( pct * w / 100 ))
  for ((i = 0; i < w; i++)); do ((i < n)) && out+="█" || out+="░"; done
  printf '%s' "$out"
}

pulse_bar() { # pulse_bar <tick> <width> — sliding activity wave for stages without %
  local tick=$1 w=$2 pat="░▒▓█▓▒░" plen=7 pos i d ch out=""
  pos=$(( tick % (w + plen) - plen ))
  for ((i = 0; i < w; i++)); do
    d=$(( i - pos ))
    if (( d >= 0 && d < plen )); then
      ch="${pat:d:1}"
    else
      ch="░"
    fi
    out+="$ch"
  done
  printf '%s' "$out"
}

fmt_io() { # fmt_io <syscr> <rchar> -> e.g. "42k ops" or "1.2GB read"
  local syscr=${1:-0} rchar=${2:-0}
  if (( rchar >= 1073741824 )); then
    awk -v r="$rchar" 'BEGIN{printf "%.1fGB read", r/1073741824}'
  elif (( rchar >= 1048576 )); then
    awk -v r="$rchar" 'BEGIN{printf "%dMB read", r/1048576}'
  elif (( syscr >= 1000 )); then
    printf '%dk ops' $(( syscr / 1000 ))
  else
    printf '%d ops' "$syscr"
  fi
}

ODIN_DISK=$(diskutil info /Volumes/OdinBuild 2>/dev/null | awk -F': *' '
  /APFS Physical Store:/ { sub(/s[0-9]+$/, "", $2); found=1; print $2; exit }
  /Part of Whole:/ { val=$2 }
  END { if (val != "" && !found) { sub(/s[0-9]+$/, "", val); print val } }
' | head -1)
[[ -z "$ODIN_DISK" ]] && ODIN_DISK=disk10

tick=0
seen_running=0; last_cb_sig=""
rate_base_done=0; rate_base_ts=0
last_ph="… probing vm"; last_col=$c_d; last_bar_pct=0; last_tot_lbl="probe  "
last_sub_mode="pulse"; last_spct=0; last_sub_txt="connecting..."
last_s2pct=0; last_s2_txt="waiting for ninja targets..."
last_up="-"; last_cpu="CPU 0% · RAM 0%"; last_nin="no"

trap 'printf "\033[?25h"; exit 0' INT TERM
printf '\033[?25l'

while :; do
  now=$(date '+%H:%M:%S')
  tick=$((tick + 1))

  # ---- 0. Sample live external USB disk I/O (1s window) ----
  read -r _kbt disk_tps disk_mbs < <(iostat -d -c 2 -w 1 "$ODIN_DISK" 2>/dev/null | tail -1 || true)
  disk_tps=${disk_tps:-0}; disk_mbs=${disk_mbs:-0.00}
  if awk "BEGIN{exit !(${disk_tps:-0} > 0 || ${disk_mbs:-0} > 0.1)}" 2>/dev/null; then
    disk_col=$c_grn
  else
    disk_col=$c_d
  fi

  # ---- 1. Fast VM probe (no /proc/*/fd/* reads; 10s timeout; DEVNULL stdin) ----
  vm=$(python3 - "$VM" <<'PY'
import subprocess, sys
vm = sys.argv[1]
cmd = """
st=DEAD; pid=""; subcmd=""
nin=no; [ -f /home/neo/odin-out/soong/build.ninja ] && nin=yes
if p=$(pgrep -x soong_build | head -1); [ -n "$p" ]; then
  st=SOONG; pid="$p"; subcmd="soong_build"
elif p=$(pgrep -x ckati | head -1); [ -n "$p" ]; then
  st=KATI; pid="$p"; subcmd="ckati"
elif p=$(pgrep -x kati | head -1); [ -n "$p" ]; then
  st=KATI; pid="$p"; subcmd="kati"
elif p=$(pgrep -x ninja | head -1); [ -n "$p" ]; then
  pid="$p"
  if [ "$nin" = "yes" ]; then
    st=NINJA; subcmd="ninja"
  else
    st=LOAD; subcmd="bootstrap.ninja"
  fi
elif p=$(pgrep -x soong_ui | head -1); [ -n "$p" ]; then
  pid="$p"
  args=$(tr '\\0' ' ' < /proc/"$p"/cmdline 2>/dev/null || true)
  if [[ "$args" == *"--dumpvar-mode"* || "$args" == *"--dumpvars-mode"* ]]; then
    st=LUNCH; subcmd="soong_ui --dumpvar-mode"
  else
    st=LOAD; subcmd="soong_ui"
  fi
elif p=$(pgrep -f "build-clean-bacon\\.sh|build-clean-bootimage\\.sh|overnight-bootimage\\.sh" | head -1); [ -n "$p" ]; then
  st=LUNCH; pid="$p"; subcmd="envsetup"
fi
pcpu=0; pmem=0; petime=""; syscr=0; rchar=0
if [ -n "$pid" ]; then
  read pcpu pmem petime < <(ps -p "$pid" -o pcpu=,pmem=,etime= 2>/dev/null | head -1)
  if [ -r /proc/"$pid"/io ]; then
    syscr=$(awk '/^syscr:/{print $2}' /proc/"$pid"/io 2>/dev/null || echo 0)
    rchar=$(awk '/^rchar:/{print $2}' /proc/"$pid"/io 2>/dev/null || echo 0)
  fi
fi
wp=$(pgrep -f "build-clean-bacon\\.sh|build-clean-bootimage\\.sh|overnight-bootimage\\.sh" | head -1)
up=""; [ -n "$wp" ] && up=$(ps -o etime= -p "$wp" 2>/dev/null | tr -d " ")
echo "$st|${up:--}|$nin|${pcpu:-0}|${pmem:-0}|${petime:--}|${syscr:-0}|${rchar:-0}|$subcmd"
"""
try:
    out = subprocess.check_output(
        ["orb", "-m", vm, "bash", "-c", cmd],
        stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10, text=True
    ).strip()
    print(out)
except Exception:
    pass
PY
  )

  IFS='|' read -r state up nin pcpu pmem petime syscr rchar subcmd <<<"${vm:-PROBE|-|no|0|0|-|0|0|}"
  up=${up:--}; nin=${nin:-no}; pcpu=${pcpu:-0}; pmem=${pmem:-0}
  petime=${petime:--}; syscr=${syscr:-0}; rchar=${rchar:-0}
  [[ -z $state ]] && state=PROBE

  lerr=$(grep -aE '^(error:|FAILED:)' "$LOG" 2>/dev/null | tail -1)
  lerr=${lerr//$'\033'\[*m/}
  llog=$(tail -1 "$LOG" 2>/dev/null)
  nprog=$(awk '/^Starting ninja\.\.\./{p=1; last=""; next} p && /^\[ *[0-9]+% [0-9]+\/[0-9]+\]/{match($0, /^\[ *[0-9]+% [0-9]+\/[0-9]+\]/); last=substr($0, RSTART, RLENGTH)} END{print last}' "$LOG" 2>/dev/null)
  npct=""; ndone=0; ntot=0
  if [[ -n $nprog ]]; then
    npct=$(sed 's/^\[ *\([0-9]*\)%.*/\1/' <<<"$nprog")
    ndone=$(sed 's/^\[ *[0-9]*% *\([0-9]*\)\/\([0-9]*\)\].*/\1/' <<<"$nprog")
    ntot=$(sed 's/^\[ *[0-9]*% *\([0-9]*\)\/\([0-9]*\)\].*/\2/' <<<"$nprog")
    [[ "$ndone" =~ ^[0-9]+$ ]] || ndone=0
    [[ "$ntot" =~ ^[0-9]+$ ]] || ntot=0
  fi

  rom_zip=""
  if [[ "$MODE" == "bacon" ]]; then
    rom_zip=$(ls -t /Volumes/OdinBuild/logs/lineage-*-UNOFFICIAL-odin.zip 2>/dev/null | head -1 || true)
    target_lbl="rom.zip"
    if [[ -n "$rom_zip" && -f "$rom_zip" ]]; then
      done_ok=1
      bimg="✓ $(ls -lh "$rom_zip" 2>/dev/null | awk '{print $5}')"
    else
      done_ok=0
      bimg="not yet"
    fi
    title_str="ODIN A13 · FULL ROM BUILD (bacon)"
    ninja_ph="⑤ compiling full ROM (ninja)"
  else
    target_lbl="boot.img"
    if [[ -f $BOOT ]]; then
      done_ok=1
      bimg="✓ $(ls -lh "$BOOT" 2>/dev/null | awk '{print $5}')"
    else
      done_ok=0
      bimg="not yet"
    fi
    title_str="ODIN A13 · CLEAN BOOTIMAGE BUILD"
    ninja_ph="⑤ compiling bootimage (ninja)"
  fi

  if [[ "$state" == "PROBE" ]]; then
    ph="${last_ph} (vm busy)"
    col=$c_yel
    bar_pct=$last_bar_pct
    tot_lbl=$last_tot_lbl
    sub_mode=$last_sub_mode
    spct=$last_spct
    sub_txt=$last_sub_txt
    s2pct=$last_s2pct
    s2_txt=$last_s2_txt
    s2col=$c_d
    up=$last_up; cpu_info=$last_cpu; nin=$last_nin
  else
    cpu_info="CPU ${pcpu}% · RAM ${pmem}%"
    io_str=$(fmt_io "$syscr" "$rchar")
    sub_mode="pulse"; spct=0; s2pct=0; s2_txt="waiting for ninja targets..."; s2col=$c_d
    [[ "$state" =~ ^(LUNCH|LOAD|SOONG|KATI|NINJA)$ ]] && seen_running=1
    case "$state" in
      LUNCH)
        ph="① lunch / setup (${subcmd:-envsetup})"; col=$c_blu
        bar_pct=20; tot_lbl="stage 1/5"
        sub_txt="live · ${petime} · ${io_str}" ;;
      LOAD)
        ph="② soong_ui / config (${subcmd:-soong_ui})"; col=$c_blu
        bar_pct=40; tot_lbl="stage 2/5"
        sub_txt="live · ${petime} · ${io_str}" ;;
      SOONG)
        ph="③ blueprint analyze (soong_build)"; col=$c_cyn
        bar_pct=60; tot_lbl="stage 3/5"
        sub_txt="live · ${petime} · ${io_str}" ;;
      KATI)
        ph="④ Android.mk scan (${subcmd:-ckati})"; col=$c_cyn
        bar_pct=80; tot_lbl="stage 4/5"
        sub_txt="live · ${petime} · ${io_str}" ;;
      NINJA)
        ph="$ninja_ph"; col=$c_grn
        tot_lbl="stage 5/5"
        if (( ntot > 0 )); then
          sub_mode="pct"
          spct=${npct:-0}
          bar_pct=$(( 80 + spct * 20 / 100 ))
          sub_txt="${nprog}"
          lo=$(( spct * ntot / 100 ))
          hi=$(( (spct + 1) * ntot / 100 ))
          (( hi > ntot )) && hi=$ntot
          span=$(( hi - lo ))
          (( span < 1 )) && span=1
          in_slice=$(( ndone - lo ))
          (( in_slice < 0 )) && in_slice=0
          (( in_slice > span )) && in_slice=$span
          s2pct=$(( in_slice * 100 / span ))
          (( s2pct > 99 && ndone < ntot )) && s2pct=99
          next_pct=$(( spct + 1 ))
          (( next_pct > 100 )) && next_pct=100
          now_ts=$(date +%s)
          if (( rate_base_ts == 0 || ndone < rate_base_done )); then
            rate_base_ts=$now_ts; rate_base_done=$ndone
          fi
          dt=$(( now_ts - rate_base_ts ))
          dd=$(( ndone - rate_base_done ))
          rate_str=""
          if (( dt >= 10 && dd > 0 )); then
            rate_pm=$(( dd * 60 / dt ))
            if (( rate_pm > 0 )); then
              rem=$(( ntot - ndone ))
              rem_min=$(( rem / rate_pm ))
              if (( rem_min >= 60 )); then
                eta_str=$(awk -v m="$rem_min" 'BEGIN{printf "%.1fh", m/60}')
              else
                eta_str="${rem_min}m"
              fi
              rate_str=" · ${rate_pm}/m · ${eta_str}"
            fi
          fi
          s2_txt="→${next_pct}% ${in_slice}/${span}${rate_str}"
          s2col=$c_cyn
        else
          sub_mode="pulse"
          bar_pct=80
          sub_txt="loading graph · ${petime} · ${io_str}"
          s2pct=$(awk -v m="${pmem:-0}" 'BEGIN{p=int(m*100/28.5); if(p<0)p=0; if(p>99)p=99; print p}')
          s2_txt="graph load ~RAM ${pmem}/28.5%"
          s2col=$c_cyn
        fi ;;
      DEAD)
        sub_mode="pct"
        if (( done_ok == 1 )); then
          ph="✓ DONE — ${target_lbl} ready"; col=$c_grn; bar_pct=100; tot_lbl=" 100% done"; spct=100; sub_txt="complete"
          s2pct=100; s2_txt="all targets complete"; s2col=$c_grn
        else
          ph="✗ STOPPED — check log"; col=$c_red; bar_pct=0; tot_lbl="  stopped "; spct=0; sub_txt="exited"
          s2pct=0; s2_txt="—"; s2col=$c_d
        fi
        if (( seen_running == 1 )); then
          cb_sig="$(head -n 1 "$LOG" 2>/dev/null)|${done_ok}"
          if [[ "$cb_sig" != "$last_cb_sig" ]]; then
            last_cb_sig="$cb_sig"
            if (( done_ok == 1 )); then
              cb_msg="【自动回调】bacon 完整 ROM 编译已 DONE，请校验 /Volumes/OdinBuild/logs/ 下的 zip 成品并汇报。"
            else
              cb_msg="【自动回调】bacon 编译已 STOPPED，请自动检查 /Volumes/OdinBuild/logs/clean-bacon.log 修复问题并继续编译，不要停。"
            fi
            if [[ -x "$HERDR_BIN" && -n "$CALLBACK_PANE" ]]; then
              "$HERDR_BIN" pane send-text "$CALLBACK_PANE" "$cb_msg" >/dev/null 2>&1 || true
              sleep 0.3
              "$HERDR_BIN" pane send-keys "$CALLBACK_PANE" enter >/dev/null 2>&1 || true
            fi
          fi
        fi ;;
    esac
    last_ph="$ph"; last_col="$col"; last_bar_pct="$bar_pct"; last_tot_lbl="$tot_lbl"
    last_sub_mode="$sub_mode"; last_spct="$spct"; last_sub_txt="$sub_txt"
    last_s2pct="$s2pct"; last_s2_txt="$s2_txt"
    last_up="$up"; last_cpu="$cpu_info"; last_nin="$nin"
  fi

  # ---- draw (13 lines, fits 16-row pane tightly) ----
  printf '\033[H\033[2J'
  printf '%s\n' "${c_b}  ╔════════════════════════════════════════════════════════════════════════╗${c_r}"
  printf '%s\n' "${c_b}  ║         $(printf '%-36s' "$title_str")       ${c_d}${now}${c_r}${c_b}  ║${c_r}"
  printf '%s\n' "${c_b}  ╚════════════════════════════════════════════════════════════════════════╝${c_r}"
  printf '  phase      %s%s%s\n' "$col" "$(fit "$ph" $((W - 11)))" "$c_r"
  printf '  total      %s%s%s  %s\n' "$c_grn" "$(bar "$bar_pct" 34)" "$c_r" "$tot_lbl"
  if [[ "$sub_mode" == "pct" ]]; then
    printf '  sub        %s%s%s  %3d%%  %s%s%s\n' "$col" "$(bar "$spct" 24)" "$c_r" "$spct" "$c_d" "$(fit "${sub_txt:-}" 28)" "$c_r"
  else
    printf '  sub        %s%s%s  %s%s%s\n' "$col" "$(pulse_bar "$tick" 24)" "$c_r" "$c_d" "$(fit "${sub_txt:-}" 34)" "$c_r"
  fi
  printf '  sub2       %s%s%s  %3d%%  %s%s%s\n' "$s2col" "$(bar "$s2pct" 24)" "$c_r" "$s2pct" "$c_d" "$(fit "${s2_txt:-}" 31)" "$c_r"
  printf '  uptime     %s   %s   ninja %-3s   %s %s\n' "$up" "$cpu_info" "$nin" "$target_lbl" "$bimg"
  printf '  disk io    %s%s MB/s · %s IOPS (%s)%s\n' "$disk_col" "$disk_mbs" "$disk_tps" "$ODIN_DISK" "$c_r"
  printf '  %s\n' "$(printf '─%.0s' $(seq 1 $W))"
  printf '  last error %s%s%s\n' "$c_red" "$(fit "${lerr:-none}" $((W - 11)))" "$c_r"
  printf '  log line   %s%s%s\n' "$c_d" "$(fit "${llog:-—}" $((W - 11)))" "$c_r"
  printf '  %sCtrl-C closes this panel only · tasks keep running%s' "$c_d" "$c_r"

  if [[ "$sub_mode" == "pulse" ]]; then
    for ((f = 0; f < 20; f++)); do
      sleep 0.1 || break
      tick=$((tick + 1))
      printf '\033[6;1H\033[2K  sub        %s%s%s  %s%s%s' "$col" "$(pulse_bar "$tick" 24)" "$c_r" "$c_d" "$(fit "${sub_txt:-}" 34)" "$c_r"
    done
  else
    read -r -t 2 -n 1 _ 2>/dev/null || true
    [[ ${_:-} == $'\003' ]] && { printf '\033[?25h'; exit 0; }
  fi
done
