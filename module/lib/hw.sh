# FreqForge lib/hw.sh — 硬件节点探测、角色判定、百分比封顶与写入

dir_max_freq() {
  dm_hw=$(cat "$1/cpuinfo_max_freq" 2>/dev/null | tr -d ' \r\n')
  if ! is_uint "$dm_hw" || [ "$dm_hw" -le 0 ]; then
    dm_hw=$(cat "$1/scaling_available_frequencies" 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | tail -n1)
  fi
  if ! is_uint "$dm_hw" || [ "$dm_hw" -le 0 ]; then
    dm_hw=$(cat "$1/scaling_max_freq" 2>/dev/null | tr -d ' \r\n')
  fi
  printf '%s' "$dm_hw"
}
pick_freq() {
  pf_cap="$2"; pf_best=0
  pf_list=${3-$(cat "$1/scaling_available_frequencies" 2>/dev/null)}
  for pf_f in $pf_list; do
    is_uint "$pf_f" || continue
    if [ "$pf_f" -le "$pf_cap" ] && [ "$pf_f" -gt "$pf_best" ]; then pf_best="$pf_f"; fi
  done
  if [ "$pf_best" -gt 0 ]; then printf '%s' "$pf_best"; else printf '%s' "$pf_cap"; fi
}
resolve_role() {
  ro_r=$(( $1 * 100 / $2 ))
  if [ "$ro_r" -ge 95 ]; then ro_role=prime
  elif [ "$ro_r" -ge 70 ]; then ro_role=big
  elif [ "$ro_r" -ge 50 ]; then ro_role=mid
  else ro_role=little; fi
}
role_of() {
  resolve_role "$1" "$2"
  printf '%s' "$ro_role"
}
hw_max_all() {
  hm=0
  for hm_d in "$CPUFREQ"/policy*; do
    [ -d "$hm_d" ] || continue
    hm_f=$(dir_max_freq "$hm_d"); is_uint "$hm_f" || continue
    [ "$hm_f" -gt "$hm" ] && hm="$hm_f"
  done
  printf '%s' "$hm"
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
gpu_alt_path() { [ -e "$KGSL/max_gpuclk" ] && printf '%s' "$KGSL/max_gpuclk"; }
gpu_hw_mhz() {
  gh=$(cat "$KGSL/gpu_available_frequencies" 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | tail -n1)
  if is_uint "$gh" && [ "$gh" -gt 0 ]; then printf '%s' $((gh / 1000000)); return; fi
  gh=$(cat "$KGSL/max_clock_mhz" 2>/dev/null | tr -d ' \r\n')
  is_uint "$gh" && printf '%s' "$gh"
}
gpu_pick() {
  gp_c="$1"; gp_b=0
  gp_list=${2-$(cat "$KGSL/gpu_available_frequencies" 2>/dev/null)}
  for gp_f in $gp_list; do
    is_uint "$gp_f" || continue
    gp_m=$((gp_f / 1000000))
    [ "$gp_m" -le "$gp_c" ] && [ "$gp_m" -gt "$gp_b" ] && gp_b="$gp_m"
  done
  if [ "$gp_b" -gt 0 ]; then printf '%s' "$gp_b"; else printf '%s' "$gp_c"; fi
}

unset HW_CACHE_LEFT
hw_topology() {
  hc_paths=""
  for hc_path in "$CPUFREQ"/policy*; do
    [ -d "$hc_path" ] && hc_paths="$hc_paths|$hc_path"
  done
  [ -r "$KGSL/gpu_available_frequencies" ] && hc_paths="$hc_paths|gpu"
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
    hc_hw=$(dir_max_freq "$hc_d")
    if ! is_uint "$hc_hw" || [ "$hc_hw" -le 0 ]; then
      HW_CACHE_LEFT=0
      continue
    fi
    [ "$hc_hw" -gt "$HW_CACHE_MAX" ] && HW_CACHE_MAX="$hc_hw"
    hc_freqs=$(tr '\n' ' ' 2>/dev/null < "$hc_d/scaling_available_frequencies")
    HW_CACHE_ROWS="$HW_CACHE_ROWS$hc_d|$hc_hw|$hc_freqs
"
  done
  HW_CACHE_GPU_MHZ=$(gpu_hw_mhz)
  HW_CACHE_GPU_FREQS=$(tr '\n' ' ' 2>/dev/null < "$KGSL/gpu_available_frequencies")
}

apply_cpu_policy() {
  ac_d="$1"; ac_hw="$2"; ac_role="$3"; ac_freqs="$4"
  case "$ac_role" in
    prime) ac_pct="$ap_prime";;
    big) ac_pct="$ap_big";;
    mid) ac_pct="$ap_mid";;
    *) ac_pct="$ap_little";;
  esac
  ac_cap=$((ac_hw * ac_pct / 100))
  [ "$ac_ab" -gt 0 ] && [ "$ac_cap" -gt "$ac_ab" ] && ac_cap="$ac_ab"
  ac_min=""
  read -r ac_min 2>/dev/null < "$ac_d/scaling_min_freq"
  is_uint "$ac_min" && [ "$ac_cap" -lt "$ac_min" ] && ac_cap="$ac_min"
  if [ "$ac_cap" -ge "$ac_hw" ]; then
    ac_target="$ac_hw"
  else
    ac_target=$(pick_freq "$ac_d" "$ac_cap" "$ac_freqs")
  fi
  cap_write "$ac_d/scaling_max_freq" "$ac_target"
  [ "$ac_hw" = "$HW_CACHE_MAX" ] && am_walt="$ac_target"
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
  am_walt=""
  ac_ab=$(cfg_get MAX_CPU_KHZ 0); is_uint "$ac_ab" || ac_ab=0
  while IFS='|' read -r am_d am_hw am_freqs; do
    [ -d "$am_d" ] || continue
    resolve_role "$am_hw" "$HW_CACHE_MAX"
    apply_cpu_policy "$am_d" "$am_hw" "$ro_role" "$am_freqs"
  done <<EOF
$HW_CACHE_ROWS
EOF
  if [ "$(cfg_get GPU_CAP 1)" = "1" ]; then
    am_gmhz="$HW_CACHE_GPU_MHZ"
    if is_uint "$am_gmhz" && [ "$am_gmhz" -gt 0 ]; then
      am_gcap=$((am_gmhz * ap_pgpu / 100))
      am_gab=$(cfg_get MAX_GPU_MHZ 0); is_uint "$am_gab" || am_gab=0
      [ "$am_gab" -gt 0 ] && [ "$am_gcap" -gt "$am_gab" ] && am_gcap="$am_gab"
      if [ "$am_gcap" -ge "$am_gmhz" ]; then
        am_gt="$am_gmhz"
      else
        am_gt=$(gpu_pick "$am_gcap" "$HW_CACHE_GPU_FREQS")
      fi
      am_gmp=$(gpu_mhz_path)
      if [ -n "$am_gmp" ]; then
        cap_write "$am_gmp" "$am_gt"
      else
        am_gap=$(gpu_alt_path)
        [ -n "$am_gap" ] && cap_write "$am_gap" $((am_gt * 1000000))
      fi
    fi
  else
    am_gmp=$(gpu_mhz_path); [ -n "$am_gmp" ] && restore_path "$am_gmp"
    am_gap=$(gpu_alt_path); [ -n "$am_gap" ] && restore_path "$am_gap"
  fi
  if [ -f "$WALT_NODE" ] && [ "$(cfg_get WALT_CAP 0)" = "1" ] && gov_is_walt && is_uint "$am_walt"; then
    cap_write "$WALT_NODE" "$am_walt"
  else
    [ -e "$WALT_NODE" ] && restore_path "$WALT_NODE"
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
