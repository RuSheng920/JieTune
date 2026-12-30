# JieTune · 洁律 lib/commands.sh — CLI 命令（状态、模式、策略、白名单、日志、节点）

cmd_modes() {
  awk '$1 !~ /^#/ && NF>=6 {print $1"|"$2"|"$3"|"$4"|"$5"|"$6}' "$MODES" 2>/dev/null
}
cmd_policies() {
  [ -f "$POLICIES" ] || return 0
  awk -F'|' '$1 !~ /^#/ && $1 != "" && $2 != "" {print $1"|"$2}' "$POLICIES" 2>/dev/null
}
cmd_policy_set() {
  [ $# -ge 2 ] || err "用法: freqforge policy-set <包名> <模式>"
  valid_pkg "$1" || err "包名非法"
  mode_exists "$2" || err "未知模式"
  cfg_lock
  [ -f "$POLICIES" ] || : > "$POLICIES"
  cp_tmp="$MODDIR/.policies.$$"
  awk -F'|' -v p="$1" '$1!=p' "$POLICIES" > "$cp_tmp" || { rm -f "$cp_tmp"; cfg_unlock; err "写入失败"; }
  printf '%s|%s\n' "$1" "$2" >> "$cp_tmp"
  mv -f "$cp_tmp" "$POLICIES" || { rm -f "$cp_tmp"; cfg_unlock; err "保存失败"; }
  cfg_unlock
  echo OK
}
cmd_policy_del() {
  [ -n "$1" ] || err "用法: freqforge policy-del <包名>"
  cfg_lock
  if [ -f "$POLICIES" ]; then
    cd_tmp="$MODDIR/.policies.$$"
    awk -F'|' -v p="$1" '$1!=p' "$POLICIES" > "$cd_tmp" && mv -f "$cd_tmp" "$POLICIES"
    rm -f "$cd_tmp" 2>/dev/null
  fi
  cfg_unlock
  echo OK
}
cmd_games() {
  [ -f "$GAMES" ] || return 0
  awk '$1 !~ /^#/ && $1 != "" {print $1}' "$GAMES" 2>/dev/null
}
cmd_game_add() {
  [ -n "$1" ] || err "用法: freqforge game-add <包名>"
  valid_pkg "$1" || err "包名非法"
  [ -f "$GAMES" ] || : > "$GAMES"
  grep -Fqx "$1" "$GAMES" && { echo OK; return 0; }
  cfg_lock
  printf '%s\n' "$1" >> "$GAMES"
  cfg_unlock
  echo OK
}
cmd_game_del() {
  [ -n "$1" ] || err "用法: freqforge game-del <包名>"
  cfg_lock
  if [ -f "$GAMES" ]; then
    gd_tmp="$MODDIR/.games.$$"
    awk -v p="$1" '$0 != p {print}' "$GAMES" > "$gd_tmp" && mv -f "$gd_tmp" "$GAMES"
    rm -f "$gd_tmp" 2>/dev/null
  fi
  cfg_unlock
  echo OK
}
cmd_apps() {
  pm list packages 2>/dev/null | sed 's/^package://' | tr -d '\r' | grep -E '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$' | sort -u
}
cmd_log() {
  [ -f "$LOG" ] || return 0
  cmd_n="${1:-200}"; is_uint "$cmd_n" || cmd_n=200
  [ "$cmd_n" -le 1000 ] || cmd_n=1000
  tail -n "$cmd_n" "$LOG" 2>/dev/null
}
cmd_fg() { fg_package 2>/dev/null || true; }
cmd_nodes() {
  for cn_d in "$CPUFREQ"/policy*; do
    [ -d "$cn_d" ] || continue
    printf '%s cur=%s max=%s min=%s gov=%s\n' "${cn_d##*/}" \
      "$(cat "$cn_d/scaling_cur_freq" 2>/dev/null | tr -d ' \r\n')" \
      "$(cat "$cn_d/scaling_max_freq" 2>/dev/null | tr -d ' \r\n')" \
      "$(cat "$cn_d/scaling_min_freq" 2>/dev/null | tr -d ' \r\n')" \
      "$(cat "$cn_d/scaling_governor" 2>/dev/null | tr -d ' \r\n')"
  done
  cn_g=$(gpu_mhz_path); [ -n "$cn_g" ] && printf 'gpu max_clock_mhz=%s\n' "$(cat "$cn_g" 2>/dev/null | tr -d ' \r\n')"
  [ -e "$WALT_NODE" ] && printf 'walt cap=%s\n' "$(cat "$WALT_NODE" 2>/dev/null | tr -d ' \r\n')"
}

cmd_set_mode() {
  [ -n "$1" ] || err "用法: freqforge mode <模式>"
  mode_exists "$1" || err "未知模式: $1"
  cfg_lock; set_conf_raw MODE_CURRENT "$1"; cfg_unlock
  echo OK
}
cmd_set() {
  if [ "$1" = LOG_SCOPE ]; then
    case "$2" in warnings|standard|detail) ;; *) err "未知日志范围" ;; esac
  fi
  [ -n "$1" ] || err "用法: freqforge set <键> <值>"
  case "$1" in *[!A-Za-z0-9_]*) err "键名非法" ;; esac
  cfg_lock; set_conf_raw "$1" "${2:-}"; cfg_unlock
  echo OK
}

cmd_status() {
  cfg_cache_load
  mode_cache_load
  st_pid=$(daemon_pid 2>/dev/null) || st_pid=""
  st_alive=0; [ -n "$st_pid" ] && st_alive=1
  st_enabled=$(cfg_get ENABLED 1)
  st_mode=$(cfg_get MODE_CURRENT balance); mode_exists "$st_mode" || st_mode=balance
  st_eff=""; st_reason=""; st_fg=""; st_screen=""
  st_game_paused=0
  if [ "$st_alive" = 1 ] && [ -f "$RUN/status" ]; then
    while IFS='=' read -r sk sv; do
      case "$sk" in
        effective) st_eff="$sv" ;;
        reason) st_reason="$sv" ;;
        ai_game_paused) st_game_paused="$sv" ;;
        fg) st_fg="$sv" ;;
        screen) st_screen="$sv" ;;
      esac
    done < "$RUN/status"
  fi
  if [ -z "$st_eff" ]; then
    if [ "$st_enabled" = 1 ]; then st_eff="$st_mode"; else st_eff=off; fi
  fi
  [ -n "$st_reason" ] || st_reason=idle
  st_bat=""; [ -r /sys/class/power_supply/battery/capacity ] && st_bat=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null | tr -d ' \r\n')
  printf 'alive=%s\n' "$st_alive"
  printf 'pid=%s\n' "$st_pid"
  printf 'enabled=%s\n' "$st_enabled"
  printf 'mode=%s\n' "$st_mode"
  printf 'effective=%s\n' "$st_eff"
  printf 'reason=%s\n' "$st_reason"
  printf 'fg=%s\n' "$st_fg"
  printf 'screen=%s\n' "$st_screen"
  printf 'governor=%s\n' "$(main_governor)"
  printf 'battery=%s\n' "$st_bat"
  printf 'ai_enabled=%s\n' "$(cfg_get AI_ENABLED 0)"
  printf 'ai_train=%s\n' "$(cfg_get AI_TRAIN 1)"
  printf 'ai_pause_on_game=%s\n' "$(cfg_get AI_PAUSE_ON_GAME 0)"
  printf 'ai_game_paused=%s\n' "$st_game_paused"
  printf 'version=%s\n' "$VERSION"
  printf 'log_scope=%s\n' "$(cfg_get LOG_SCOPE standard)"
  debug_status
  [ -x "$AIBIN" ] && "$AIBIN" status 2>/dev/null
  st_ai=""; st_ai_gpu=""
  if [ -r "$STATE/ai.last" ]; then read -r st_ai st_ai_gpu < "$STATE/ai.last"; fi
  printf 'ai_last=%s\n' "$st_ai${st_ai_gpu:+ $st_ai_gpu}"
  st_max=$(hw_max_all)
  if [ "$st_eff" = ai ]; then
    is_uint "$st_ai" || st_ai=100
    read -r st_prime st_big st_mid st_little <<EOF
$(ai_shape "$st_ai")
EOF
  fi
  for st_d in "$CPUFREQ"/policy*; do
    [ -d "$st_d" ] || continue
    st_pol=${st_d##*/}
    st_hw=$(dir_max_freq "$st_d"); is_uint "$st_hw" || continue
    [ "$st_hw" -gt 0 ] || continue
    st_role=$(role_of "$st_hw" "$st_max")
    st_cur=$(cat "$st_d/scaling_cur_freq" 2>/dev/null | tr -d ' \r\n'); is_uint "$st_cur" || st_cur=0
    st_cmax=$(cat "$st_d/scaling_max_freq" 2>/dev/null | tr -d ' \r\n'); is_uint "$st_cmax" || st_cmax=0
    if [ "$st_eff" = off ] || [ "$st_eff" = hold ] || [ "$st_eff" = boot ] || [ -z "$st_eff" ]; then
      st_pct=100; st_tgt="$st_hw"
    else
      case "$st_role" in
        prime) st_col=2; st_pct=$st_prime ;;
        big) st_col=3; st_pct=$st_big ;;
        mid) st_col=4; st_pct=$st_mid ;;
        *) st_col=5; st_pct=$st_little ;;
      esac
      if [ "$st_eff" != ai ]; then
        st_pct=$(mode_row_pct "$st_eff" "$st_col")
      fi
      is_uint "$st_pct" || st_pct=100
      st_cap=$((st_hw * st_pct / 100))
      st_ab=$(cfg_get MAX_CPU_KHZ 0); is_uint "$st_ab" || st_ab=0
      [ "$st_ab" -gt 0 ] && [ "$st_cap" -gt "$st_ab" ] && st_cap="$st_ab"
      st_min=$(cat "$st_d/scaling_min_freq" 2>/dev/null | tr -d ' \r\n')
      is_uint "$st_min" && [ "$st_cap" -lt "$st_min" ] && st_cap="$st_min"
      if [ "$st_cap" -ge "$st_hw" ]; then st_tgt="$st_hw"; else st_tgt=$(pick_freq "$st_d" "$st_cap"); fi
    fi
    printf 'cpu|%s|%s|%s|%s|%s|%s|%s\n' "$st_pol" "$st_role" "$st_hw" "$st_tgt" "$st_cur" "$st_pct" "$st_cmax"
  done
  st_gh=$(gpu_hw_mhz); is_uint "$st_gh" || st_gh=0
  st_gcur=0
  [ -r "$KGSL/gpuclk" ] && st_gcur=$(cat "$KGSL/gpuclk" 2>/dev/null | tr -d ' \r\n')
  is_uint "$st_gcur" || st_gcur=0
  if [ "$st_gh" -gt 0 ]; then
    st_gcur=$((st_gcur / 1000000))
    if [ "$st_eff" = ai ]; then
      st_gpct="$st_ai_gpu"; is_uint "$st_gpct" || st_gpct=100
    else
      st_gpct=$(mode_row_pct "$st_eff" 6); is_uint "$st_gpct" || st_gpct=100
    fi
    if [ "$st_eff" = off ] || [ "$st_eff" = hold ] || [ "$st_eff" = boot ]; then st_gpct=100; st_gt="$st_gh"; else
      st_gcap=$((st_gh * st_gpct / 100))
      st_gab=$(cfg_get MAX_GPU_MHZ 0); is_uint "$st_gab" || st_gab=0
      [ "$st_gab" -gt 0 ] && [ "$st_gcap" -gt "$st_gab" ] && st_gcap="$st_gab"
      if [ "$st_gcap" -ge "$st_gh" ]; then st_gt="$st_gh"; else st_gt=$(gpu_pick "$st_gcap"); fi
    fi
    printf 'gpu|%s|%s|%s|%s\n' "$st_gh" "$st_gt" "$st_gcur" "$st_gpct"
  fi
}

usage() {
  cat <<'USAGE'
JieTune · 洁律 v1.0
用法: freqforge <命令> [参数]
  run                         前台运行守护进程
  stop                        停止守护并恢复节点
  status                      key=value 状态 + cpu|gpu 行
  modes                       列出模式表
  mode <模式>                 切换当前模式
  on | off                    启用 / 关闭限频
  policies                    列出应用策略
  policy-set <包> <模式>       设置应用策略
  policy-del <包>             删除应用策略
  games                       列出游戏白名单
  game-add <包>               添加游戏
  game-del <包>               删除游戏
  apps                        列出已安装应用
  fg                          输出前台包名
  nodes                       输出 sysfs 节点当前值
  log [n]                     查看日志尾部
  debug on|off|status         开关调度数据采集或查询状态
  debug tail [n] | clear      查看最近的调度记录或清空记录
  set <键> <值>               修改 config.conf
  set AI_PAUSE_ON_GAME 1|0    白名单游戏期间自动暂停训练（默认关闭）
  restore                     立即按账本恢复节点
  ai <status|info|check|on|off|reset|step>
                              D3QN 小模型：状态 / 模型卡 / 校验 / 开关 / 重置 / 取一步动作
  version                     版本号
USAGE
}
