# FreqForge lib/hw.sh — 硬件节点探测、角色判定、百分比封顶与写入

pick_freq() {
  pf_cap="$1"; pf_best=0
  for pf_f in $2; do
    is_uint "$pf_f" || continue
    if [ "$pf_f" -le "$pf_cap" ] && [ "$pf_f" -gt "$pf_best" ]; then pf_best="$pf_f"; fi
  done
  return 0
}
cpu_target() {
  ct_cap=$(( $1 * $2 / 100 ))
  [ "$3" -gt 0 ] && [ "$ct_cap" -gt "$3" ] && ct_cap="$3"
  if [ "$ct_cap" -ge "$1" ]; then
    ct_target="$1"
  else
    pick_freq "$ct_cap" "$4"
    ct_target=$pf_best
  fi
}
resolve_role() {
  ro_r=$(( $1 * 100 / $2 ))
  if [ "$ro_r" -ge 95 ]; then ro_role=prime
  elif [ "$ro_r" -ge 70 ]; then ro_role=big
  elif [ "$ro_r" -ge 50 ]; then ro_role=mid
  else ro_role=little; fi
}
gov_is_walt() {
  for gw_d in "$CPUFREQ"/policy*; do
    [ -d "$gw_d" ] || continue
    gw_g=$(cat "$gw_d/scaling_governor" 2>/dev/null | tr -d ' \r\n')
    case "$gw_g" in *walt*) return 0;; esac
  done
  return 1
}
main_governor() {
  for mg_d in "$CPUFREQ"/policy*; do
    [ -d "$mg_d" ] || continue
    cat "$mg_d/scaling_governor" 2>/dev/null | tr -d ' \r\n'
    return
  done
}

gpu_mhz_path() { [ -e "$KGSL/max_clock_mhz" ] && printf '%s' "$KGSL/max_clock_mhz"; }
gpu_frequencies() {
  awk '
    BEGIN { FS="[ ,\\t]+" }
    {
      for (idx=1; idx<=NF; idx++) {
        if ($idx == "") continue
        if ($idx !~ /^[0-9]+$/) exit 1
        scale = ($idx >= 1 && $idx <= 2000) ? 1000000 : 1
        hz = $idx * scale
        if (hz < 1000000 || hz > 2000000000 || (unit && scale != unit)) exit 1
        unit = scale
        printf "%.0f ", hz
      }
    }
    END { if (!unit) exit 1 }
  ' "$1" 2>/dev/null
}

gpu_held_path() {
  [ -f "$LEDGER" ] || return 0
  {
    IFS= read -r gh_boot || return 0
    [ "$gh_boot" = "#boot=$BOOT_ID" ] || return 0
    while IFS='|' read -r gh_path gh_rest; do
      case "$gh_path" in
        "$KGSL/max_clock_mhz"|"$KGSL/max_gpuclk"|"$KGSL/devfreq/max_freq"|"$DEVFREQ"/*/max_freq)
          printf '%s' "$gh_path"
          return 0 ;;
      esac
    done
  } < "$LEDGER"
}

gpu_probe() {
  GPU_PATH=; GPU_FREQS=; GPU_PEAK=0; GPU_CUR=
  gp_held=$(gpu_held_path)
  for gp_dir in "$KGSL" "$KGSL/devfreq" "$DEVFREQ"/*; do
    [ -d "$gp_dir" ] || continue
    case "$gp_dir" in
      "$KGSL") set -- "$gp_dir/max_clock_mhz" "$gp_dir/max_gpuclk" ;;
      "$KGSL/devfreq"|*/kgsl-3d0|*/qcom,kgsl-3d0|*/*.qcom,kgsl-3d0|*/gpu|*/*.gpu|*/mali|*/*.mali)
        set -- "$gp_dir/max_freq" ;;
      */mali[0-9]*)
        is_uint "${gp_dir##*/mali}" || continue
        set -- "$gp_dir/max_freq" ;;
      *) continue ;;
    esac
    for gp_path in "$@"; do
      [ -z "$gp_held" ] || [ "$gp_path" = "$gp_held" ] || continue
      [ -r "$gp_path" ] || continue
      [ -w "$gp_path" ] || [ -n "$gp_held" ] || continue
      read_cap "$gp_path" || continue
      case "$gp_path" in
        */max_clock_mhz) [ "$cap_value" -gt 0 ] && [ "$cap_value" -le 2000 ] || continue ;;
        */max_freq)
          if [ "$cap_value" = 0 ]; then
            read_cap "$gp_dir/cur_freq" && [ "$cap_value" -ge 1000000 ] || continue
          else
            [ "$cap_value" -ge 1000000 ] || continue
          fi ;;
        *) [ "$cap_value" -ge 1000000 ] || continue ;;
      esac
      if [ "$gp_dir" = "$KGSL" ]; then
        gp_list=$(gpu_frequencies "$KGSL/gpu_available_frequencies") ||
          gp_list=$(gpu_frequencies "$KGSL/freq_table_mhz") ||
          gp_list=$(gpu_frequencies "$KGSL/devfreq/available_frequencies") || continue
        GPU_CUR="$KGSL/gpuclk"
        [ -r "$GPU_CUR" ] || GPU_CUR="$KGSL/devfreq/cur_freq"
      else
        gp_list=$(gpu_frequencies "$gp_dir/available_frequencies") || continue
        GPU_CUR="$gp_dir/cur_freq"
      fi
      GPU_PATH=$gp_path
      GPU_FREQS=$gp_list
      for gp_hz in $GPU_FREQS; do
        [ "$gp_hz" -gt "$GPU_PEAK" ] && GPU_PEAK=$gp_hz
      done
      return 0
    done
  done
  return 0
}

gpu_pick() {
  gp_limit=$((GPU_PEAK / 100 * $1 + GPU_PEAK % 100 * $1 / 100))
  gp_absolute=$(cfg_get MAX_GPU_MHZ 0)
  if is_uint "$gp_absolute" && [ "$gp_absolute" -gt 0 ] && [ "$gp_absolute" -le 2000 ] && [ "$gp_limit" -gt $((gp_absolute * 1000000)) ]; then
    gp_limit=$((gp_absolute * 1000000))
  fi
  pick_freq "$gp_limit" "$GPU_FREQS"
  gp_target=$pf_best
  case "$GPU_PATH" in
    */max_clock_mhz)
      [ $((gp_target % 1000000)) -eq 0 ] || gp_target=0
      gp_target=$((gp_target / 1000000)) ;;
  esac
}

gpu_mhz() {
  case "$1" in
    */max_clock_mhz) printf '%s' "$2" ;;
    *) printf '%s' $(($2 / 1000000)) ;;
  esac
}

unset HW_CACHE_LEFT
hw_topology() {
  hc_paths=""
  for hc_path in "$CPUFREQ"/policy*; do
    [ -d "$hc_path" ] && hc_paths="$hc_paths|$hc_path"
  done
  for hc_path in "$KGSL/max_clock_mhz" "$KGSL/max_gpuclk" "$KGSL/devfreq/max_freq" "$DEVFREQ"/*gpu*/max_freq "$DEVFREQ"/*mali*/max_freq "$DEVFREQ"/*kgsl*/max_freq; do
    [ -e "$hc_path" ] && hc_paths="$hc_paths|$hc_path"
  done
  return 0
}

hw_cache_load() {
  hw_topology
  HW_CACHE_PATHS="$hc_paths"
  HW_CACHE_LEFT=30
  HW_CACHE_MAX=0
  HW_CACHE_ROWS=""
  for hc_d in "$CPUFREQ"/policy*; do
    [ -d "$hc_d" ] || continue
    hc_freqs=
    if [ -r "$hc_d/scaling_available_frequencies" ]; then
      while IFS= read -r hc_line || [ -n "$hc_line" ]; do
        hc_freqs="$hc_freqs $hc_line"
      done < "$hc_d/scaling_available_frequencies"
    fi
    if read_cap "$hc_d/cpuinfo_max_freq" && [ "$cap_value" -gt 0 ]; then
      hc_hw=$cap_value
    else
      pick_freq 2147483647 "$hc_freqs"
      hc_hw=$pf_best
      if [ "$hc_hw" -eq 0 ] && read_cap "$hc_d/scaling_max_freq"; then hc_hw=$cap_value; fi
    fi
    if [ "$hc_hw" -le 0 ]; then
      HW_CACHE_LEFT=0
      continue
    fi
    [ "$hc_hw" -gt "$HW_CACHE_MAX" ] && HW_CACHE_MAX="$hc_hw"
    HW_CACHE_ROWS="$HW_CACHE_ROWS$hc_d|$hc_hw|$hc_freqs
"
  done
  gpu_probe
}

apply_checked_cap() {
  if [ "$2" -le 0 ]; then
    ai_caps_issue=no_opp
    return 1
  fi
  if ! floor_allows "$1" "$2"; then
    if read_cap "$1" && [ "$cap_value" = "$2" ]; then
      :
    else
      ai_caps_issue=floor
      return 1
    fi
  elif ! cap_write "$1" "$2"; then
    ai_caps_issue=unconfirmed
    return 1
  fi
  ai_expected_caps="$ai_expected_caps$1|$2
"
}

apply_cpu_policy() {
  ac_d="$1"; ac_hw="$2"; ac_role="$3"; ac_freqs="$4"
  case "$ac_role" in
    prime) ac_pct="$ap_prime";;
    big) ac_pct="$ap_big";;
    mid) ac_pct="$ap_mid";;
    *) ac_pct="$ap_little";;
  esac
  cpu_target "$ac_hw" "$ac_pct" "$ac_ab" "$ac_freqs"
  apply_checked_cap "$ac_d/scaling_max_freq" "$ct_target" || return 0
  [ "$ac_hw" = "$HW_CACHE_MAX" ] && am_walt="$ct_target"
}

apply_pct() {
  ap_prime="$1"; ap_big="$2"; ap_mid="$3"; ap_little="$4"; ap_pgpu="$5"
  is_uint "$ap_prime" || ap_prime=100
  is_uint "$ap_big" || ap_big=100
  is_uint "$ap_mid" || ap_mid=100
  is_uint "$ap_little" || ap_little=100
  is_uint "$ap_pgpu" || ap_pgpu=100
  hw_topology
  if [ "${HW_CACHE_LEFT:-0}" -le 0 ] || [ "$hc_paths" != "$HW_CACHE_PATHS" ]; then
    hw_cache_load
  fi
  HW_CACHE_LEFT=$((HW_CACHE_LEFT - 1))
  ai_expected_caps=
  ai_caps_issue=
  [ "$HW_CACHE_MAX" -gt 0 ] || ai_caps_issue=unconfirmed
  am_walt=""
  ac_ab=$(cfg_get MAX_CPU_KHZ 0); is_uint "$ac_ab" || ac_ab=0
  while IFS='|' read -r am_d am_hw am_freqs; do
    [ -d "$am_d" ] || continue
    resolve_role "$am_hw" "$HW_CACHE_MAX"
    apply_cpu_policy "$am_d" "$am_hw" "$ro_role" "$am_freqs"
  done <<EOF
$HW_CACHE_ROWS
EOF
  if [ "$(cfg_get GPU_CAP 1)" = 1 ]; then
    if [ -n "$GPU_PATH" ]; then
      gpu_pick "$ap_pgpu"
      apply_checked_cap "$GPU_PATH" "$gp_target"
    elif [ -n "$gp_held" ]; then
      ai_caps_issue=unconfirmed
    fi
  else
    am_held=$(gpu_held_path)
    [ -z "$am_held" ] || restore_path "$am_held"
  fi
  if [ -f "$WALT_NODE" ] && [ "$(cfg_get WALT_CAP 0)" = 1 ] && gov_is_walt; then
    is_uint "$am_walt" && cap_write "$WALT_NODE" "$am_walt"
  elif [ -e "$WALT_NODE" ]; then
    restore_path "$WALT_NODE"
  fi
}

apply_mode() {
  am_mode="$1"
  if [ "$am_mode" = ai ]; then
    apply_ai
    return
  fi
  mode_lookup "$am_mode"
  thermal_cap "$mr_prime" "${th_level:-off}" cpu; mr_prime=$th_pct
  thermal_cap "$mr_big" "${th_level:-off}" cpu; mr_big=$th_pct
  thermal_cap "$mr_mid" "${th_level:-off}" cpu; mr_mid=$th_pct
  thermal_cap "$mr_little" "${th_level:-off}" cpu; mr_little=$th_pct
  thermal_cap "$mr_gpu" "${th_level:-off}" gpu; mr_gpu=$th_pct
  apply_pct "$mr_prime" "$mr_big" "$mr_mid" "$mr_little" "$mr_gpu"
}
