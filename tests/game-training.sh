#!/usr/bin/env sh
# 用临时配置、模拟的前台和时钟跑实际守护决策，避免接触调频节点。
cd "$(dirname "$0")/../module" || exit 1
for lib in common ai daemon commands; do . "./lib/$lib.sh" || exit 1; done
MODDIR=$(mktemp -d) || exit 1
trap 'rm -f "$CONF" "$GAMES" "$POLICIES" "$STATE/ai.last" "$STATE/game_until" "$RUN/status" "$RUN/train"; rmdir "$MODDIR"' EXIT
RUN=$MODDIR; STATE=$MODDIR
CONF=$MODDIR/config.conf; GAMES=$MODDIR/games.txt; POLICIES=$MODDIR/apps.policy
MODES=./modes.conf
cp config.conf "$CONF" || exit 1
printf 'com.example.game\n' > "$GAMES"
printf 'com.example.other|ai\n' > "$POLICIES"
screen_is_on() { return 0; }
fg_package() { printf '%s' "$foreground"; }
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
  printf '%s/%s' "$FREQFORGE_TRAIN" "${FREQFORGE_NEW_SESSION:-0}" > "$RUN/train"
  echo '70 90'
}
apply_pct() { applied="$*"; }
apply_mode() { applied="$1"; }
check() {
  [ "$1" = "$2" ] || { echo "expected '$2', got '$1' at t=$clock" >&2; exit 1; }
}
tick() {
  clock=$1; foreground=com.example.$2
  daemon_decide
  daemon_apply
  check "$reason" "$3"
  check "$ai_game_paused" "$4"
  if [ "$effective" = ai ]; then
    check "$applied" '70 65 60 55 90'
    check "$(cat "$RUN/train")" "$5"
  else
    check "$applied" "$5"
  fi
  LAST_EFFECTIVE=$effective
}
check "$(cfg_get AI_PAUSE_ON_GAME missing)" 0
set_conf_raw BOOT_GRACE 0
set_conf_raw GAME_MODE ai
LAST_EFFECTIVE=ai
tick 100 game game:com.example.game 0 1/0
# 旧配置缺少新键时也默认关闭。
sed -i '/^AI_PAUSE_ON_GAME=/d' "$CONF"
tick 101 game game:com.example.game 0 1/0
set_conf_raw AI_PAUSE_ON_GAME 1
tick 102 game game:com.example.game 1 0/0
write_status
cmd_status > "$RUN/train"
check "$(grep '^ai_.*=1$' "$RUN/train" | grep -cE '^ai_(train|pause_on_game|game_paused)=')" 3
tick 103 home game_grace 1 0/0
tick 104 other app:com.example.other 1 0/0
tick 112 home global 0 1/0
printf 'com.example.game|ai\n' >> "$POLICIES"
set_conf_raw GAME_MODE turbo
tick 120 game app:com.example.game 1 0/0
tick 124 home global 1 0/0
tick 130 home global 0 1/0
set_conf_raw AI_TRAIN 0
tick 135 game app:com.example.game 1 0/0
tick 145 home global 0 0/0
check "$(cfg_get AI_TRAIN 1)" 0
set_conf_raw AI_TRAIN 1
set_conf_raw GAME_GRACE 0
: > "$POLICIES"
tick 150 game game:com.example.game 1 turbo
tick 151 home global 0 1/1
tick 152 home global 0 1/0
echo 'game training OK'
