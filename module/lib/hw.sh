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
  for pf_f in $(cat "$1/scaling_available_frequencies" 2>/dev/null); do
    is_uint "$pf_f" || continue
    if [ "$pf_f" -le "$pf_cap" ] && [ "$pf_f" -gt "$pf_best" ]; then pf_best="$pf_f"; fi
  done
  if [ "$pf_best" -gt 0 ]; then printf '%s' "$pf_best"; else printf '%s' "$pf_cap"; fi
}
role_of() {
  ro_r=$(( $1 * 100 / $2 ))
  if [ "$ro_r" -ge 95 ]; then printf prime
  elif [ "$ro_r" -ge 70 ]; then printf big
  elif [ "$ro_r" -ge 50 ]; then printf mid
  else printf little; fi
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
  for gp_f in $(cat "$KGSL/gpu_available_frequencies" 2>/dev/null); do
    is_uint "$gp_f" || continue
    gp_m=$((gp_f / 1000000))
    [ "$gp_m" -le "$gp_c" ] && [ "$gp_m" -gt "$gp_b" ] && gp_b="$gp_m"
  done
  if [ "$gp_b" -gt 0 ]; then printf '%s' "$gp_b"; else printf '%s' "$gp_c"; fi
}

apply_pct() {
  ap_prime="$1"; ap_big="$2"; ap_mid="$3"; ap_little="$4"; ap_pgpu="$5"
  is_uint "$ap_prime" || ap_prime=100
  is_uint "$ap_big" || ap_big=100
  is_uint "$ap_mid" || ap_mid=100
  is_uint "$ap_little" || ap_little=100
  is_uint "$ap_pgpu" || ap_pgpu=100
  am_max=$(hw_max_all)
  am_walt=""
  for am_d in "$CPUFREQ"/policy*; do
    [ -d "$am_d" ] || continue
    am_hw=$(dir_max_freq "$am_d"); is_uint "$am_hw" || continue
    [ "$am_hw" -gt 0 ] || continue
    am_role=$(role_of "$am_hw" "$am_max")
    case "$am_role" in
      prime) am_pct="$ap_prime";;
      big)   am_pct="$ap_big";;
      mid)   am_pct="$ap_mid";;
      *)     am_pct="$ap_little";;
    esac
    am_cap=$((am_hw * am_pct / 100))
    am_ab=$(cfg_get MAX_CPU_KHZ 0); is_uint "$am_ab" || am_ab=0
    [ "$am_ab" -gt 0 ] && [ "$am_cap" -gt "$am_ab" ] && am_cap="$am_ab"
    am_min=$(cat "$am_d/scaling_min_freq" 2>/dev/null | tr -d ' \r\n')
    is_uint "$am_min" && [ "$am_cap" -lt "$am_min" ] && am_cap="$am_min"
    if [ "$am_cap" -ge "$am_hw" ]; then am_tgt="$am_hw"; else am_tgt=$(pick_freq "$am_d" "$am_cap"); fi
    cap_write "$am_d/scaling_max_freq" "$am_tgt"
    [ "$am_hw" = "$am_max" ] && am_walt="$am_tgt"
  done
  if [ "$(cfg_get GPU_CAP 1)" = "1" ]; then
    am_gmhz=$(gpu_hw_mhz)
    if is_uint "$am_gmhz" && [ "$am_gmhz" -gt 0 ]; then
      am_gcap=$((am_gmhz * ap_pgpu / 100))
      am_gab=$(cfg_get MAX_GPU_MHZ 0); is_uint "$am_gab" || am_gab=0
      [ "$am_gab" -gt 0 ] && [ "$am_gcap" -gt "$am_gab" ] && am_gcap="$am_gab"
      if [ "$am_gcap" -ge "$am_gmhz" ]; then am_gt="$am_gmhz"; else am_gt=$(gpu_pick "$am_gcap"); fi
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
  am_pgpu=$(mode_row_pct "$am_mode" 6); is_uint "$am_pgpu" || am_pgpu=100
  apply_pct "$(mode_row_pct "$am_mode" 2)" "$(mode_row_pct "$am_mode" 3)" \
            "$(mode_row_pct "$am_mode" 4)" "$(mode_row_pct "$am_mode" 5)" "$am_pgpu"
}
