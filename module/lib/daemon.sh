# FreqForge lib/daemon.sh — 守护主循环、状态落盘、启停

write_status() {
  ws_tmp="$RUN/.status.$$"; ws_bat=""
  [ -r /sys/class/power_supply/battery/capacity ] && ws_bat=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null | tr -d ' \r\n')
  {
    printf 'alive=1\n'
    printf 'pid=%s\n' "$$"
    printf 'started=%s\n' "$(proc_start $$)"
    printf 'updated=%s\n' "$(date +%s 2>/dev/null)"
    printf 'enabled=%s\n' "$enabled"
    printf 'mode=%s\n' "$cfgmode"
    printf 'effective=%s\n' "$effective"
    printf 'reason=%s\n' "$reason"
    printf 'ai_game_paused=%s\n' "$ai_game_paused"
    printf 'ai_game_until=%s\n' "$ai_game_until"
    if [ "$effective" = ai ] && [ -n "$ai_sample_break" ]; then
      printf 'ai_sample_break=%s\n' "$ai_sample_break"
    fi
    printf 'thermal_level=%s\n' "${th_level:-off}"
    printf 'thermal_cooldown=%s\n' "${th_counters#*:}"
    printf 'fg=%s\n' "$fg"
    printf 'screen=%s\n' "$screen"
    printf 'governor=%s\n' "$(main_governor)"
    printf 'battery=%s\n' "$ws_bat"
  } > "$ws_tmp" 2>/dev/null && mv -f "$ws_tmp" "$RUN/status"
}

cleanup_daemon() {
  [ "$CLEANED" = "1" ] && return 0
  CLEANED=1
  trap - TERM INT EXIT
  restore_all
  rm -rf "$LOCKDIR"
  rm -f "$RUN/status" "$RUN/.status.$$"
  log "守护停止"
  exit 0
}

# 一轮决策：设置 enabled/cfgmode/screen/fg/effective/reason/now
daemon_decide() {
  if module_blocked; then
    enabled=0
    return 0
  fi
  cfg_cache_load
  mode_cache_load
  ff_log_scope=$(cfg_get LOG_SCOPE standard)
  enabled=$(cfg_get ENABLED 1)
  dd_interval=$(cfg_get INTERVAL 3); is_uint "$dd_interval" || dd_interval=3
  dd_interval=${dd_interval#"${dd_interval%%[!0]*}"}
  dd_interval=${dd_interval:-1}
  [ "$dd_interval" -ge 1 ] || dd_interval=1
  [ "$dd_interval" -le 60 ] || dd_interval=60
  dd_boot_grace=$(cfg_get BOOT_GRACE 45); is_uint "$dd_boot_grace" || dd_boot_grace=45
  screen=off
  screen_is_on && screen=on
  fg=""
  [ "$screen" = on ] && fg=$(fg_package 2>/dev/null)
  read -r dd_uptime dd_idle 2>/dev/null < /proc/uptime || dd_uptime=
  dd_up=${dd_uptime%%.*}; is_uint "$dd_up" || dd_up=999
  cfgmode=$(cfg_get MODE_CURRENT balance); mode_exists "$cfgmode" || cfgmode=balance
  now=$(date +%s 2>/dev/null); is_uint "$now" || now=0
  effective="$cfgmode"; reason=global
  if [ "$screen" = off ]; then
    dd_so=$(cfg_get SCREEN_OFF_MODE eco)
    if [ -n "$dd_so" ]; then
      if [ "$dd_so" = hold ] || [ "$dd_so" = none ]; then effective=hold; reason=screen_off_hold
      elif mode_exists "$dd_so"; then effective="$dd_so"; reason=screen_off
      fi
    fi
  elif [ -n "$fg" ]; then
    dd_pol=$(policy_for "$fg" 2>/dev/null)
    if [ -n "$dd_pol" ]; then
      effective="$dd_pol"; reason="app:$fg"
    elif is_game "$fg"; then
      effective=$(cfg_get GAME_MODE turbo); mode_exists "$effective" || effective=turbo
      reason="game:$fg"
      dd_grace=$(cfg_get GAME_GRACE 10); is_uint "$dd_grace" || dd_grace=10
      printf '%s\n' $((now + dd_grace)) > "$STATE/game_until" 2>/dev/null
    fi
  fi
  if [ "$reason" = global ] && [ "$screen" = on ]; then
    dd_gu=$(cat "$STATE/game_until" 2>/dev/null); is_uint "$dd_gu" || dd_gu=0
    if [ "$now" -lt "$dd_gu" ]; then
      effective=$(cfg_get GAME_MODE turbo); mode_exists "$effective" || effective=turbo
      reason=game_grace
    fi
  fi
  if [ "$dd_up" -lt "$dd_boot_grace" ]; then
    effective=boot; reason=boot_grace
  fi
  ai_game_guard
}

# 把 effective 落到节点；ai 模式在这里取模型一步，失败则冷回退
daemon_apply() {
  th_level=off
  if [ "$effective" = hold ] || [ "$effective" = boot ]; then
    restore_all
  elif [ "$effective" = ai ]; then
    if ai_available && ai_step daemon; then
      apply_ai
      if [ "$as_hint" = 1 ] && [ "$dd_interval" -lt 60 ]; then
        dd_interval=$((dd_interval + 1))
      fi
      ai_prev_uptime=$dd_up
      ai_deadline=$((dd_up + dd_interval + 3))
    else
      da_fb=$(cfg_get AI_COLD_FALLBACK balance); mode_exists "$da_fb" || da_fb=balance
      [ "$da_fb" = ai ] && da_fb=balance
      effective="$da_fb"; reason="ai_fallback"
      thermal_fixed
      apply_mode "$da_fb"
    fi
  else
    thermal_fixed
    apply_mode "$effective"
  fi
}

cmd_run() {
  module_blocked && exit 0
  [ "$(cfg_get ENABLED 1)" = "1" ] || { log "未启用，守护不启动"; exit 0; }
  mkdir -p "$RUN" "$STATE" 2>/dev/null
  if ! mkdir "$LOCKDIR" 2>/dev/null; then
    cr_p=""; cr_s=""
    [ -f "$LOCKDIR/owner" ] && read -r cr_p cr_s < "$LOCKDIR/owner"
    if is_uint "$cr_p" && [ -d "/proc/$cr_p" ]; then
      cr_cs=$(proc_start "$cr_p")
      if [ "$cr_cs" = "$cr_s" ]; then
        log "已有守护实例 pid=$cr_p，本次退出"
        exit 0
      fi
    fi
    rm -rf "$LOCKDIR"
    mkdir "$LOCKDIR" 2>/dev/null || exit 1
  fi
  printf '%s %s\n' "$$" "$(proc_start $$)" > "$LOCKDIR/owner"
  init_ledger
  hw_cache_load
  CLEANED=0
  trap 'cleanup_daemon; exit 0' TERM INT
  trap 'cleanup_daemon' EXIT
  log "守护启动 pid=$$ 模式=$(cfg_get MODE_CURRENT balance)"
  LAST_FG=""; LAST_EFFECTIVE=""; LAST_REASON=""; last_decision=""
  while :; do
    daemon_decide
    if [ "$enabled" != "1" ] || module_blocked; then
      log "已禁用，释放节点并退出"
      break
    fi
    daemon_apply
    debug_record
    write_status
    if [ "$ff_log_scope" = detail ] && [ "$effective" = ai ]; then
      decision="cpu=$AI_CPU gpu=$AI_GPU train=$as_train paused=$ai_game_paused"
      if [ "$decision" != "$last_decision" ]; then
        log "FreqMind $decision"
        last_decision=$decision
      fi
    else
      last_decision=""
    fi
    if [ "$effective" != "$LAST_EFFECTIVE" ] || [ "$reason" != "$LAST_REASON" ] || [ "$fg" != "$LAST_FG" ]; then
      log "状态 fg=${fg:-无} screen=$screen 模式=$effective 原因=$reason"
      LAST_EFFECTIVE="$effective"; LAST_REASON="$reason"; LAST_FG="$fg"
    fi
    sleep "$dd_interval"
  done
  cleanup_daemon
}

start_daemon() {
  if command -v setsid >/dev/null 2>&1; then
    setsid "$SELF" run </dev/null >/dev/null 2>&1 &
  else
    nohup "$SELF" run </dev/null >/dev/null 2>&1 &
  fi
}

cmd_stop() {
  cs_pid=$(daemon_pid 2>/dev/null) || cs_pid=""
  if [ -n "$cs_pid" ]; then
    kill -TERM "$cs_pid" 2>/dev/null
    cs_i=0
    while kill -0 "$cs_pid" 2>/dev/null && [ "$cs_i" -lt 80 ]; do
      sleep 0.1 2>/dev/null || sleep 1
      cs_i=$((cs_i + 1))
    done
    kill -KILL "$cs_pid" 2>/dev/null
  fi
  rm -rf "$LOCKDIR"
  restore_all
  rm -f "$RUN/status"
  echo OK
}
cmd_on() {
  cfg_lock; set_conf_raw ENABLED 1; cfg_unlock
  if ! daemon_pid >/dev/null 2>&1; then
    rm -rf "$LOCKDIR"
    start_daemon
    sleep 1
  fi
  echo OK
}
cmd_off() {
  cfg_lock; set_conf_raw ENABLED 0; cfg_unlock
  cmd_stop >/dev/null
  echo OK
}
cmd_restore() { restore_all; echo OK; }
