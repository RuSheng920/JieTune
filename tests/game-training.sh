#!/usr/bin/env sh
# 用临时配置、模拟的前台和时钟跑实际守护决策，避免接触调频节点。
cd "$(dirname "$0")/../module" || exit 1
for lib in common debug ai daemon commands; do . "./lib/$lib.sh" || exit 1; done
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
  [ "$*" = '-t 2 activity activities' ] || return 1
  printf '  topResumedActivity=ActivityRecord{abc u0 %s/.MainActivity t1}\n' "$foreground"
}
date() { printf '%s' "$clock"; }
main_governor() { :; }
proc_start() { echo 1; }
daemon_pid() { echo 1; }
hw_max_all() { echo 0; }
gpu_hw_mhz() { echo 0; }
CPUFREQ=$MODDIR; KGSL=$MODDIR
ai_available() { return 0; }
AIBIN=mock_ai
mock_ai() {
  [ "$1" = step ] || return 0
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
      '-t 2 activity activities') printf '%s\n' "$activity_dump" ;;
      '-t 2 window displays') printf '%s\n' "$display_dump" ;;
      '-t 2 window') printf '%s\n' "$window_dump" ;;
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
  : > "$KGSL/max_clock_mhz"
  : > "$WALT_NODE"
  before_ifs="$IFS"
  writes=""
  apply_mode balance
  check "$writes" ' policy0/scaling_max_freq=2000 max_clock_mhz=500 walt=2000'
  check "$IFS" "$before_ifs"
  printf '2500\n' > "$p0/scaling_min_freq"
  writes=""
  apply_mode balance
  check "$writes" ' policy0/scaling_max_freq=2500 max_clock_mhz=500 walt=2500'
  check "$HW_CACHE_LEFT" 28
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
echo 'game training OK'
