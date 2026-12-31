#!/usr/bin/env sh
set -e
cd "$(dirname "$0")/../module"
debug_tmp=$(mktemp -d)
trap 'rm -rf "${debug_tmp:?}"' EXIT
MODDIR=$debug_tmp/module
STATE=$MODDIR/state
RUN=$MODDIR/run
CONF=$MODDIR/config.conf
CFGLOCK=$RUN/cfg.lock
mkdir -p "$STATE" "$RUN"
cp -R bin lib config.conf "$MODDIR/"
. "$MODDIR/lib/common.sh"
. "$MODDIR/lib/debug.sh"
. "$MODDIR/lib/thermal.sh"
. "$MODDIR/lib/ai.sh"
trace=$STATE/debug/trace.log
debug_cli() { sh "$MODDIR/bin/freqforge" debug "$@"; }
expect_status() { debug_cli status | grep -qx "debug_enabled=$1"; }
check_logs() {
  for file in "$trace" "$trace.1"; do
    [ -s "$file" ]
    [ "$(wc -c < "$file")" -le 262144 ]
    if grep -Fq "$fg" "$file"; then
      echo 'foreground package leaked into debug log' >&2
      exit 1
    fi
  done
}

now=1700000000
screen=on
effective=ai
fg=com.example.privategame
reason=app:$fg
dd_interval=3
AI_CPU=80
AI_GPU=75
as_train=1
ai_game_paused=0
CPUFREQ=$MODDIR/mock-cpu
KGSL=$MODDIR/mock-gpu
mkdir -p "$CPUFREQ/policy4" "$KGSL"
printf '1600000\n' > "$CPUFREQ/policy4/scaling_cur_freq"
printf '2100000\n' > "$CPUFREQ/policy4/scaling_max_freq"
printf '400000000\n' > "$KGSL/gpuclk"
AIBIN=debug_mock_model
debug_mock_model() {
  [ "${FREQFORGE_HINTS:-}" = 1 ] || return 1
  case "${FREQFORGE_DEBUG:-0}" in
    1) echo "80 75 0 cpu_util_pct=70 gpu_util_pct=42 app=$fg battery_pct=85 charging=0 train=1 io_pressure=-1 lr_nano=2000 td_milli=170 prev_cpu_pct=75 scene=2" ;;
    *) echo '80 75 0' ;;
  esac
}
export FREQFORGE_DEBUG=1
expect_status 0
ai_step daemon
[ -z "$as_rest" ]
debug_record
[ ! -s "$trace" ]
debug_cli on >/dev/null
expect_status 1
ai_step daemon
debug_record
for expected in cpu_util_pct=70 gpu_util_pct=42 cpu4_cur_khz=1600000 cpu4_max_khz=2100000 gpu_cur_hz=400000000 io_pressure=-1 lr_nano=2000 td_milli=170 prev_cpu_pct=75 scene=2; do
  grep -Fq "$expected" "$trace"
done
if grep -Fq "$fg" "$trace"; then exit 1; fi
now=1700000003
reason=game:$fg
as_rest='cpu_util_pct=81 gpu_util_pct=63'
debug_record
[ "$(debug_cli tail 1)" = "$(tail -n 1 "$trace")" ]
[ "$(debug_cli tail 2)" = "$(tail -n 2 "$trace")" ]
debug_cli tail 1 | grep -Fq 'cpu_util_pct=81'
if grep -Fq "$fg" "$trace"; then exit 1; fi

printf '%262142s\n' '' > "$trace"
debug_record
check_logs
printf '%262143s\n' '' > "$trace"
debug_record
check_logs
[ ! -e "$trace.2" ]
debug_cli off >/dev/null
expect_status 0
ai_step daemon
[ -z "$as_rest" ]
before=$(cat "$trace")
now=1700000006
debug_record
[ "$(cat "$trace")" = "$before" ]
debug_cli clear >/dev/null
[ ! -s "$trace" ] && [ ! -s "$trace.1" ] || exit 1
expect_status 0
debug_cli on >/dev/null
debug_record
[ -s "$trace" ]
debug_cli clear >/dev/null
expect_status 1
[ ! -s "$trace" ]
debug_record
[ -s "$trace" ]
effective=turbo
as_rest='cpu_util_pct=99'
debug_record
if debug_cli tail 1 | grep -Fq 'cpu_util_pct='; then exit 1; fi
printf 'debug log OK\n'
