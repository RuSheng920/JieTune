#!/usr/bin/env sh
# 用临时配置、模拟的前台和时钟跑实际守护决策，避免接触调频节点。
cd "$(dirname "$0")/../module" || exit 1
for lib in common debug ledger thermal ai daemon commands; do . "./lib/$lib.sh" || exit 1; done
MODDIR=$(mktemp -d) || exit 1
trap 'rm -f "$CONF" "$GAMES" "$POLICIES" "$STATE/ai.last" "$STATE/game_until" "$RUN/status" "$RUN/train"; rmdir "$MODDIR"' EXIT
RUN=$MODDIR; STATE=$MODDIR
CONF=$MODDIR/config.conf; GAMES=$MODDIR/games.txt; POLICIES=$MODDIR/apps.policy
MODES=./modes.conf
cp config.conf "$CONF" || exit 1
printf 'com.example.game\n' > "$GAMES"
printf 'com.example.other|ai\n' > "$POLICIES"
screen_is_on() { return 0; }
dumpsys() {
  [ "$*" = '-t 1 activity activities' ] || return 1
  printf '  topResumedActivity=ActivityRecord{abc u0 %s/.MainActivity t1}\n' "$foreground"
}
date() { printf '%s' "$clock"; }
main_governor() { :; }
proc_start() { echo 1; }
daemon_pid() { echo 1; }
hw_cache_load() { GPU_PEAK=0; HW_CACHE_ROWS=; }
CPUFREQ=$MODDIR; KGSL=$MODDIR; DEVFREQ="$MODDIR/devfreq"
LEDGER="$STATE/ledger"; BOOT_ID=mock
ai_available() { return 0; }
AIBIN=mock_ai
mock_ai() {
  [ "$1" = step ] || return 0
  [ "$FREQFORGE_TRAIN_TEMP_C" = "${expected_temp:-80}" ] || return 1
  printf '%s/%s/%s' "$FREQFORGE_TRAIN" "${FREQFORGE_NEW_SESSION:-0}" "${FREQFORGE_APP-unset}" > "$RUN/train"
  if [ "$reason" = manual ]; then
    [ -z "${FREQFORGE_HINTS+x}" ] || return 1
  elif [ -n "${mock_hint:-}" ]; then
    [ "${FREQFORGE_HINTS:-}" = 1 ] || return 1
  fi
  printf '70 90%s\n' "${mock_hint:+ $mock_hint}"
}
apply_pct() { applied="$*"; }
apply_mode() { applied="$1"; }
check() {
  [ "$1" = "$2" ] || { echo "expected '$2', got '$1' at t=$clock" >&2; exit 1; }
}
(
  clock=foreground-probe
  dumpsys() {
    case "$*" in
      '-t 1 activity activities') printf '%s\n' "$activity_dump"; return "${activity_result:-0}" ;;
      '-t 1 window displays') printf '%s\n' "$display_dump"; return "${display_result:-0}" ;;
      '-t 1 window') printf '%s\n' "$window_dump" ;;
      *) return 1 ;;
    esac
  }
  display_dump=; window_dump=
  activity_dump='  mResumedActivity: ActivityRecord{abc u0 com.example.other/.Main t1}
  topResumedActivity=null
  mTopResumedActivity: null
  ResumedActivity: null
  topResumedActivity=ActivityRecord{def u10 com.example.top_app/.Main$Inner t2}'
  check "$(cmd_fg)" com.example.top_app

  activity_dump='  mResumedActivity: ActivityRecord{abc u0 com.example.legacy/.Main t1}'
  check "$(cmd_fg)" com.example.legacy
  display_dump='  mCurrentFocus=Window{def u0 com.example.window/.Main}
  mFocusedApp=ActivityRecord{abc u0 com.example.window/.Main t1}'
  check "$(cmd_fg)" com.example.window
  display_result=1
  check "$(cmd_fg)" com.example.legacy
  activity_result=1
  check "$(cmd_fg)" ''
  unset activity_result display_result
  activity_dump="$activity_dump
*** SERVICE DUMP TIMEOUT"
  display_dump=
  check "$(cmd_fg)" ''

  activity_dump='  mLastResumedActivity: ActivityRecord{abc u0 com.example.stale/.Main t1}
  topResumedActivity=ActivityRecord{def u0 com..invalid/.Main t2}'
  display_dump='  mFocusedApp=ActivityRecord{abc u0 com.example.fallback/.Main t1}
  mCurrentFocus=Window{def u0 com.example.focused/.Main}'
  check "$(cmd_fg)" com.example.focused

  display_dump='  mCurrentFocus=Window{def u0 NotificationShade}
  mFocusedApp=ActivityRecord{abc u0 com.example.fallback/.Main t1}'
  check "$(cmd_fg)" com.example.fallback

  display_dump='  mCurrentFocus=null'
  window_dump='  mCurrentFocus=Window{abc u0 com.example.window/.Main}'
  check "$(cmd_fg)" com.example.window

  window_dump='  mFocusedApp=null'
  check "$(cmd_fg)" ''
  fg_package && exit 1
  exit 0
) || exit 1
tick() {
  clock=$1; foreground=com.example.$2
  daemon_decide
  daemon_apply
  check "$reason" "$3"
  check "$ai_game_paused" "$4"
  if [ "$effective" = ai ]; then
    check "$applied" '70 65 60 55 90'
    check "$(cat "$RUN/train")" "$5/$foreground"
  else
    check "$applied" "$5"
  fi
  LAST_EFFECTIVE=$effective
  LAST_FG=$fg
}
check "$(cfg_get AI_PAUSE_ON_GAME missing)" 0
(
  clock=disabled
  trap 'rm -f "$MODDIR/disable" "$MODDIR/remove"' EXIT
  for flag in disable remove; do
    : > "$MODDIR/$flag"
    enabled=1
    daemon_decide
    check "$enabled" 0
    (cmd_run; exit 1) || exit 1
    rm -f "$MODDIR/$flag"
  done
) || exit 1
(
  clock=training-temperature
  CONF="$MODDIR/thermal.conf"; CFGLOCK="$MODDIR/cfg.lock"
  trap 'rm -f "$CONF"' EXIT
  unset CFG_CACHE_TEXT
  reason=global; screen=on; fg=com.example.other; ai_game_paused=0
  ai_step daemon || exit 1
  check "$(cmd_status | grep '^ai_train_thermal=')" ai_train_thermal=1
  check "$(cmd_ai status | grep '^ai_train_temp_c=')" ai_train_temp_c=80
  for expected_temp in 40 92 100 119 120 73; do
    check "$(cmd_set AI_TRAIN_TEMP_C "$expected_temp")" OK
    ai_step daemon || exit 1
  done
  for bad in '' off 39 121 075 68.5 70x; do
    (cmd_set AI_TRAIN_TEMP_C "$bad") 2>/dev/null && exit 1
  done
  (cmd_set AI_TRAIN_THERMAL 2) 2>/dev/null && exit 1
  check "$(cmd_set AI_TRAIN_THERMAL 0)" OK
  expected_temp=off
  ai_step daemon || exit 1
  check "$(cmd_ai step)" '70 90'
  check "$(cmd_status | grep '^ai_train_thermal=')" ai_train_thermal=0
  check "$(cmd_ai status | grep '^ai_train_temp_c=')" ai_train_temp_c=73
  check "$(cmd_set AI_TRAIN_THERMAL 1)" OK
  expected_temp=73
  ai_step daemon || exit 1
  set_conf_raw AI_TRAIN_TEMP_C off
  set_conf_raw AI_TRAIN_THERMAL invalid
  expected_temp=80
  ai_step daemon || exit 1
) || exit 1
set_conf_raw BOOT_GRACE 0
set_conf_raw GAME_MODE ai
LAST_EFFECTIVE=ai
tick 100 game game:com.example.game 0 1/1
# 旧配置缺少新键时也默认关闭。
sed -i '/^AI_PAUSE_ON_GAME=/d' "$CONF"
tick 101 game game:com.example.game 0 1/0
set_conf_raw AI_PAUSE_ON_GAME 1
tick 102 game game:com.example.game 1 0/0
write_status
cmd_status > "$RUN/train"
check "$(grep '^fg=' "$RUN/train")" 'fg=com.example.game'
check "$(grep '^ai_.*=1$' "$RUN/train" | grep -cE '^ai_(train|pause_on_game|game_paused)=')" 3
tick 103 home game_grace 1 0/1
tick 104 other app:com.example.other 1 0/1
tick 112 home global 0 1/1
printf 'com.example.game|ai\n' >> "$POLICIES"
set_conf_raw GAME_MODE turbo
tick 120 game app:com.example.game 1 0/1
tick 124 home global 1 0/1
tick 130 home global 0 1/0
set_conf_raw AI_TRAIN 0
tick 135 game app:com.example.game 1 0/1
tick 145 home global 0 0/1
check "$(cfg_get AI_TRAIN 1)" 0
set_conf_raw AI_TRAIN 1
set_conf_raw GAME_GRACE 0
: > "$POLICIES"
tick 150 game game:com.example.game 1 turbo
tick 151 home global 0 1/1
tick 152 home global 0 1/0
check "$dd_interval" 3
(
  clock=learning-continuity
  trap 'rm -f "$MODDIR/scaling_max_freq" "$MODDIR/gpu-limit"' EXIT
  echo 2400 > "$MODDIR/scaling_max_freq"
  echo 700 > "$MODDIR/gpu-limit"
  ai_expected_caps="$MODDIR/scaling_max_freq|2400
$MODDIR/gpu-limit|700"
  ai_prev_uptime=300; ai_deadline=306
  dd_up=306
  ai_step daemon || exit 1
  check "$(cat "$RUN/train")" '1/0/com.example.home'
  for dd_up in 307 299; do
    ai_step daemon || exit 1
    check "$(cat "$RUN/train")" '1/1/com.example.home'
    check "$ai_sample_break" interval
  done
  dd_up=304
  for node in scaling_max_freq gpu-limit; do
    saved=$(cat "$MODDIR/$node")
    expected_axis=gpu
    [ "$node" = scaling_max_freq ] && expected_axis=cpu
    echo 500 > "$MODDIR/$node"
    ai_step daemon || exit 1
    check "$(cat "$RUN/train")" '1/1/com.example.home'
    check "$ai_sample_break" "${expected_axis}_lower"
    echo 5000 > "$MODDIR/$node"
    ai_step daemon || exit 1
    check "$ai_sample_break" "${expected_axis}_higher"
    echo "$saved" > "$MODDIR/$node"
  done
  ai_caps_issue=no_opp
  ai_step daemon || exit 1
  write_status
  check "$(cmd_status | grep '^ai_sample_break=')" ai_sample_break=no_opp
  ai_caps_issue=
  ai_step daemon || exit 1
  check "$(cat "$RUN/train")" '1/0/com.example.home'
  check "$ai_sample_break" ''
) || exit 1
mock_hint=1
tick 153 home global 0 1/0
check "$dd_interval" 4
tick 154 home global 0 1/0
check "$dd_interval" 4
mock_hint=0
tick 155 home global 0 1/0
check "$dd_interval" 3
mock_hint=1
set_conf_raw INTERVAL 08
tick 156 home global 0 1/0
check "$dd_interval" 9
set_conf_raw INTERVAL 60
tick 157 home global 0 1/0
check "$dd_interval" 60
unset mock_hint
(
  screen=off
  ai_step || exit 1
  check "$(cat "$RUN/train")" '1/1/'
  screen=on
  for fg in 'invalid' 'com.example;bad' 'com.example..bad' 'com.example.game
bad'; do
    ai_step || exit 1
    check "$(cat "$RUN/train")" '1/1/'
  done
  fg=com.example.home
  as_last_app=$fg
  mock_hint=1
  check "$(cmd_ai step)" '70 90'
  check "$(cat "$RUN/train")" '1/1/'
) || exit 1
(
  . ./lib/hw.sh || exit 1
  apply_pct() { applied="$*"; }
  CONF="$MODDIR/walls.conf"; CFGLOCK="$MODDIR/cfg.lock"
  trap 'rm -f "$CONF"' EXIT
  unset CFG_CACHE_TEXT
  for key in THERMAL_HARD_C THERMAL_SOFT_C THERMAL_BATTERY_C THERMAL_ASSIST_C; do
    check "$(cmd_set "$key" 120)" OK
    (cmd_set "$key" 121) 2>/dev/null && exit 1
  done
  check "$(cmd_status | grep -c '^thermal_.*_c=120$')" 4
  for pair in THERMAL_CUSTOM=1 THERMAL_SOFT_C=65 THERMAL_HARD_C=76 THERMAL_BATTERY_C=38 THERMAL_ASSIST_C=55; do
    check "$(cmd_set "${pair%=*}" "${pair#*=}")" OK
  done
  for pair in THERMAL_SOFT_C=76 THERMAL_HARD_C=65 THERMAL_CUSTOM=2 THERMAL_ASSIST_C=34 THERMAL_BATTERY_C=29 THERMAL_HARD_C=40; do
    (cmd_set "${pair%=*}" "${pair#*=}") 2>/dev/null && exit 1
  done
  cfg_cache_load
  check "$(cmd_status | grep '^thermal_soft_c=')" thermal_soft_c=65
  check "$(cmd_ai status | grep '^thermal_hard_c=')" thermal_hard_c=76
  AIBIN=mock_walls
  mock_walls() {
    [ "$FREQFORGE_SOFT_C/$FREQFORGE_HARD_C/$FREQFORGE_BATTERY_C/$FREQFORGE_ASSIST_C" = 65/76/38/55 ] || return 1
    [ "$FREQFORGE_THERMAL_STATE" = "$expected_counters" ] || return 1
    if [ "$1" = step ]; then echo "30 30 0 $wall"; else echo "$wall"; fi
  }
  effective=turbo; wall=soft:0:0; expected_counters=
  daemon_apply
  check "$applied" '75 75 75 75 70'
  write_status
  check "$(cmd_status | grep '^thermal_level=')" thermal_level=soft
  effective=eco; wall=battery:0:0; expected_counters=0:0
  daemon_apply
  check "$applied" '45 40 35 30 35'
  effective=max; wall=hard:2:0
  daemon_apply
  check "$applied" '30 30 30 30 30'
  effective=ai; wall=hard:0:9; expected_counters=2:0
  daemon_apply
  check "$th_counters" '0:9'
  effective=turbo; wall=hard:0:8; expected_counters=0:9
  daemon_apply
  check "$applied" '30 30 30 30 30'
  set_conf_raw THERMAL_CUSTOM 0
  daemon_apply
  check "$applied" '90 85 80 75 90'
  check "$th_counters" ''
) || exit 1
(
  . ./lib/hw.sh || exit 1
  WALT_NODE="$MODDIR/walt"
  p0="$CPUFREQ/policy0"; p1="$CPUFREQ/policy1"
  cleanup_policy() {
    [ -d "$1" ] || return 0
    rm -f "$1/scaling_governor" "$1/cpuinfo_max_freq" "$1/scaling_available_frequencies" "$1/scaling_min_freq"
    rmdir "$1"
  }
  trap 'rm -f "$WALT_NODE" "$KGSL/max_clock_mhz" "$KGSL/gpu_available_frequencies"; cleanup_policy "$p0"; cleanup_policy "$p1"' EXIT
  cap_write() { writes="$writes ${1#"$MODDIR"/}=$2"; }
  restore_path() { echo "unexpected restore $1" >&2; exit 1; }
  cfg_get() {
    case "$1" in
      WALT_CAP|GPU_CAP) echo 1;;
      MAX_CPU_KHZ) echo "${limit:-0}";;
      *) echo "$2";;
    esac
  }
  mkdir "$p0" || exit 1
  printf 'walt\n' > "$p0/scaling_governor"
  printf '3000\n' > "$p0/cpuinfo_max_freq"
  printf '3000 2500 2000 1500\n' > "$p0/scaling_available_frequencies"
  printf '1500\n' > "$p0/scaling_min_freq"
  printf '900000000 700000000 500000000\n' > "$KGSL/gpu_available_frequencies"
  printf '900\n' > "$KGSL/max_clock_mhz"
  : > "$WALT_NODE"
  before_ifs="$IFS"
  writes=""
  apply_mode balance
  check "$writes" ' policy0/scaling_max_freq=2000 max_clock_mhz=500 walt=2000'
  check "$IFS" "$before_ifs"
  printf '2500\n' > "$p0/scaling_min_freq"
  writes=""
  apply_mode balance
  check "$writes" ' max_clock_mhz=500'
  check "$HW_CACHE_LEFT" 28
  printf '1500\n' > "$p0/scaling_min_freq"
  mkdir "$p1" || exit 1
  printf '4000\n' > "$p1/cpuinfo_max_freq"
  printf '4000 2700 2100\n' > "$p1/scaling_available_frequencies"
  limit=2650
  writes=""
  apply_mode max
  check "$writes" ' policy0/scaling_max_freq=2500 policy1/scaling_max_freq=2100 max_clock_mhz=900 walt=2100'
  cleanup_policy "$p1" || exit 1
  writes=""
  apply_mode max
  check "$writes" ' policy0/scaling_max_freq=2500 max_clock_mhz=900 walt=2500'
) || exit 1
sh ../tests/config-cache.sh || exit 1
sh ../tests/cap-control.sh || exit 1
echo 'game training OK'
