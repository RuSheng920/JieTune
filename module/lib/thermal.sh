# 各模式共用温控配置。只接受整数摄氏度，保护上限与 freqmindd 保持一致。
thermal_valid() {
  case "$1" in
    THERMAL_CUSTOM|AI_TRAIN_THERMAL) [ "$2" = 0 ] || [ "$2" = 1 ]; return ;;
    THERMAL_SOFT_C|AI_TRAIN_TEMP_C) th_min=40 ;;
    THERMAL_HARD_C) th_min=41 ;;
    THERMAL_BATTERY_C) th_min=30 ;;
    THERMAL_ASSIST_C) th_min=35 ;;
    *) return 1 ;;
  esac
  case "$2" in [1-9][0-9]|1[01][0-9]|120) [ "$2" -ge "$th_min" ] ;; *) return 1 ;; esac
}

thermal_ordered() {
  [ "$1" -lt "$2" ] || { [ "$1" = 120 ] && [ "$2" = 120 ]; }
}

thermal_load() {
  th_soft=$(cfg_get THERMAL_SOFT_C 80)
  th_hard=$(cfg_get THERMAL_HARD_C 92)
  th_battery=$(cfg_get THERMAL_BATTERY_C 42)
  th_assist=$(cfg_get THERMAL_ASSIST_C 75)
  thermal_valid THERMAL_SOFT_C "$th_soft" || th_soft=80
  thermal_valid THERMAL_HARD_C "$th_hard" || th_hard=92
  if ! thermal_ordered "$th_soft" "$th_hard"; then th_soft=80; th_hard=92; fi
  thermal_valid THERMAL_BATTERY_C "$th_battery" || th_battery=42
  thermal_valid THERMAL_ASSIST_C "$th_assist" || th_assist=75
}

thermal_status() {
  thermal_load
  if [ "$(cfg_get THERMAL_CUSTOM 0)" = 1 ]; then echo thermal_custom=1; else echo thermal_custom=0; fi
  printf 'thermal_soft_c=%s\nthermal_hard_c=%s\n' "$th_soft" "$th_hard"
  printf 'thermal_battery_c=%s\nthermal_assist_c=%s\n' "$th_battery" "$th_assist"
}

# 只在调用子进程的子 shell 中导出，关闭自定义后不残留旧值。
thermal_env() {
  unset FREQFORGE_SOFT_C FREQFORGE_HARD_C FREQFORGE_BATTERY_C FREQFORGE_ASSIST_C FREQFORGE_THERMAL_STATE
  [ "$(cfg_get THERMAL_CUSTOM 0)" = 1 ] || return 0
  thermal_load
  export FREQFORGE_SOFT_C="$th_soft" FREQFORGE_HARD_C="$th_hard"
  export FREQFORGE_BATTERY_C="$th_battery" FREQFORGE_ASSIST_C="$th_assist"
  export FREQFORGE_THERMAL_STATE="${th_counters:-}"
}

# 解析温控级别、连续过热次数和剩余冷却步数，跨 AI/固定模式传递。
thermal_result() {
  case "$1" in
    *:[0-2]:[0-9]) ;;
    *) return 1 ;;
  esac
  case "${1%%:*}" in
    normal|unknown|soft|hard|battery) ;;
    *) return 1 ;;
  esac
  th_level=${1%%:*}
  th_counters=${1#*:}
}

thermal_fixed() {
  th_level=off
  if [ "$(cfg_get THERMAL_CUSTOM 0)" != 1 ]; then th_counters=; return 0; fi
  th_level=unknown
  th_result=$(thermal_env; "$AIBIN" thermal 2>/dev/null) || return 0
  thermal_result "$th_result" || return 0
}

# 只收紧原模式的上限，省电模式中更低的档位保持不变。
thermal_cap() {
  th_pct=$1
  case "$2" in
    hard) th_limit=30 ;;
    soft|battery) if [ "$3" = gpu ]; then th_limit=70; else th_limit=75; fi ;;
    *) return 0 ;;
  esac
  if ! is_uint "$th_pct" || [ "$th_pct" -gt "$th_limit" ]; then th_pct=$th_limit; fi
}
