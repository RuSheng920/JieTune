debug_status() {
  if [ -f "$STATE/debug/enabled" ]; then
    printf 'debug_enabled=1\n'
  else
    printf 'debug_enabled=0\n'
  fi
}

cmd_debug() (
  umask 077
  db_dir="$STATE/debug"
  db_log="$db_dir/trace.log"
  case "$1" in
    status) debug_status; exit 0 ;;
    tail)
      db_n=${2:-50}
      is_uint "$db_n" && [ "${#db_n}" -le 4 ] && [ "$db_n" -ge 1 ] && [ "$db_n" -le 1000 ] ||
        err "行数范围为 1 到 1000"
      {
        [ ! -f "$db_log.1" ] || tail -n "$db_n" "$db_log.1"
        [ ! -f "$db_log" ] || tail -n "$db_n" "$db_log"
      } | tail -n "$db_n"
      exit $? ;;
    on|off|clear) ;;
    *) err "用法: freqforge debug <on|off|status|tail [n]|clear>" ;;
  esac
  cfg_lock
  trap 'cfg_unlock' EXIT
  case "$1" in
    on)
      mkdir -p "$db_dir" && chmod 700 "$db_dir" && : > "$db_dir/enabled" ||
        err "无法开启调度采集" ;;
    off) rm -f "$db_dir/enabled" || err "无法关闭调度采集" ;;
    clear) rm -f "$db_log" "$db_log.1" || err "无法清空调度记录" ;;
  esac
  echo OK
)

debug_record() {
  [ -f "$STATE/debug/enabled" ] || return 0
  (
    umask 077
    mkdir "$CFGLOCK" || exit 0
    trap 'cfg_unlock' EXIT
    printf '%s\n' "$$" > "$CFGLOCK/pid" || exit 0
    [ -f "$STATE/debug/enabled" ] || exit 0
    db_log="$STATE/debug/trace.log"
    db_reason=${reason%%:*}
    case "$db_reason" in
      app|game|game_grace|global|screen_off|screen_off_hold|boot_grace|ai_fallback) ;;
      *) db_reason=other ;;
    esac
    db_mode=$effective
    case "$db_mode" in ''|*[!a-zA-Z0-9_-]*) db_mode=custom ;; esac
    db_switch=0
    [ "${LAST_FG:-}" = "$fg" ] || db_switch=1
    db_row="ts=$now screen=$screen mode=$db_mode reason=$db_reason app_changed=$db_switch interval_s=$dd_interval"
    if [ "$effective" = ai ]; then
      db_row="$db_row cpu_pct=$AI_CPU gpu_pct=$AI_GPU train_requested=$as_train game_paused=$ai_game_paused"
      set -f
      for db_pair in $as_rest; do
        db_key=${db_pair%%=*}
        db_val=${db_pair#*=}
        case "$db_key" in
          cpu_util_pct|gpu_util_pct|cpu_temp_decic|gpu_temp_decic|battery_pct|battery_temp_decic|charging|mem_pressure|io_pressure|cpu_pressure|raw_cpu|raw_gpu|train|train_samples|adam_t|profile_samples|context_deferred|hot_streak|cooldown|scene|invalid_samples|explorations|rollbacks|lr_nano|eps_ppm|td_milli|reward_milli|prev_cpu_pct|prev_gpu_pct|cpu_ratio_pct|gpu_ratio_pct) ;;
          *) continue ;;
        esac
        is_uint "${db_val#-}" || continue
        db_row="$db_row $db_key=$db_val"
      done
      set +f
    fi
    for db_policy in "${CPUFREQ:-/nonexistent}"/policy*; do
      [ -d "$db_policy" ] || continue
      db_num=${db_policy##*/policy}
      is_uint "$db_num" || continue
      for db_node in cur max; do
        db_v=
        read -r db_v < "$db_policy/scaling_${db_node}_freq" || :
        is_uint "$db_v" && db_row="$db_row cpu${db_num}_${db_node}_khz=$db_v"
      done
    done
    # Battery readings are whole-device observations. Keep the raw sign.
    for db_node in current_now voltage_now; do
      db_v=
      if [ -r "/sys/class/power_supply/battery/$db_node" ]; then
        read -r db_v < "/sys/class/power_supply/battery/$db_node" || :
        is_uint "${db_v#-}" && db_row="$db_row battery_$db_node=$db_v"
      fi
    done
    db_v=
    read -r db_v < "${GPU_CUR:-${KGSL:-/nonexistent}/gpuclk}" || :
    is_uint "$db_v" && db_row="$db_row gpu_cur_hz=$db_v"
    [ "${#db_row}" -lt 4096 ] || exit 0
    db_bytes=0
    if [ -f "$db_log" ]; then
      db_bytes=$(wc -c < "$db_log") || exit 0
      db_bytes=${db_bytes##* }
      is_uint "$db_bytes" || exit 0
    fi
    if [ $((db_bytes + ${#db_row} + 1)) -gt 262144 ]; then
      mv -f "$db_log" "$db_log.1" || exit 0
    fi
    printf '%s\n' "$db_row" >> "$db_log"
  ) 2>/dev/null || :
}
