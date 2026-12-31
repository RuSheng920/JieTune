#!/usr/bin/env sh
cd "$(dirname "$0")/../module" || exit 1
for lib in common ledger hw debug thermal ai commands; do . "./lib/$lib.sh" || exit 1; done
MODDIR=$(mktemp -d) || exit 1
trap 'rm -rf "$MODDIR"' EXIT
RUN=$MODDIR/run; STATE=$MODDIR/state
LEDGER=$STATE/ledger; BOOT_ID=mock
CONF=$MODDIR/config.conf; MODES=./modes.conf
CPUFREQ=$MODDIR/cpu; KGSL=$MODDIR/kgsl; DEVFREQ=$MODDIR/devfreq
WALT_NODE=$MODDIR/walt
policy=$CPUFREQ/policy0
maximum=$policy/scaling_max_freq; minimum=$policy/scaling_min_freq
mkdir -p "$policy" "$KGSL" "$DEVFREQ" || exit 1
init_ledger || exit 1
log() { :; }
daemon_pid() { echo 1; }
check() {
  [ "$1" = "$2" ] || { echo "$3: expected '$2', got '$1'" >&2; exit 1; }
}
check_entry() {
  ledger_lookup "$1"
  check "$ledger_orig/$ledger_last" "$2" "ledger $1"
}
echo 3000 > "$policy/cpuinfo_max_freq"
printf '3000 2400\n2000 1800 1000\n' > "$policy/scaling_available_frequencies"
echo 1000 > "$minimum"
echo 1800 > "$maximum"
cap_write "$maximum" 2400 || exit 1
check "$(cat "$maximum")" 1800 'external limit on first use'
check_entry "$maximum" /
echo 3000 > "$maximum"
: > "$MODDIR/disable"
cap_write "$maximum" 2000 || exit 1
check "$(cat "$maximum")" 3000 'disabled during a decision'
rm -f "$MODDIR/disable"
cap_write "$maximum" 2000 || exit 1
cap_write "$maximum" 2400 || exit 1
check_entry "$maximum" 3000/2400
echo 1800 > "$maximum"
cap_write "$maximum" 2000 || exit 1
cap_write "$maximum" 1800 || exit 1
check_entry "$maximum" 3000/2400
restore_all || exit 1
check "$(cat "$maximum")" 1800 'external value matching new target'
check_entry "$maximum" /
echo 2400 > "$maximum"
cap_write "$maximum" 2000 || exit 1
cap_write "$maximum" 3000 || exit 1
check "$(cat "$maximum")" 2400 'do not relax beyond baseline'
check_entry "$maximum" /
cap_write "$maximum" 1800 || exit 1
echo 3000 > "$maximum"
echo FIGHT_EXTERNAL=0 > "$CONF"
cfg_cache_load
cap_write "$maximum" 2000 || exit 1
check "$(cat "$maximum")" 3000 'opt out of reapply'
echo FIGHT_EXTERNAL=1 > "$CONF"
cfg_cache_load
cap_write "$maximum" 2000 || exit 1
check_entry "$maximum" 3000/2000
(
  write_cap() { echo 1700 > "$1"; return 1; }
  cap_write "$maximum" 1800 && exit 1
  check_entry "$maximum" 3000/2000
) || exit 1
restore_path "$maximum" || exit 1
check "$(cat "$maximum")" 1700 'unconfirmed write'
echo 3000 > "$maximum"
cap_write "$maximum" 2000 || exit 1
echo 3000 > "$minimum"
restore_path "$maximum" && exit 1
check_entry "$maximum" 3000/2000
echo 1000 > "$minimum"
(
  write_cap() { return 1; }
  restore_all && exit 1
  restore_path "$maximum" && exit 1
  check_entry "$maximum" 3000/2000
) || exit 1
(BOOT_ID=other; restore_all) || exit 1
check "$(cat "$maximum")" 2000 'stale boot'
restore_path "$maximum" || exit 1
check "$(cat "$maximum")" 3000 'retry restore'
check_entry "$maximum" /
echo 2100 > "$minimum"
apply_mode balance
check "$(cat "$maximum")" 3000 'blocked after snapping'
check "$ai_caps_issue" floor 'floor blocks learning'
echo 1000 > "$minimum"
apply_pct 10 10 10 10 10
check "$ai_caps_issue" no_opp 'no valid frequency'
ai_continuous && exit 1
check "$ai_sample_break" no_opp 'skip invalid action'
echo '900, 600 300' > "$KGSL/gpu_available_frequencies"
echo 900 > "$KGSL/max_clock_mhz"
echo 600000000 > "$KGSL/gpuclk"
echo 900000000 > "$KGSL/max_gpuclk"
apply_pct 100 100 100 100 70
check "$(cat "$KGSL/max_clock_mhz")" 600 'MHz frequency table'
check "$(cat "$KGSL/max_gpuclk")" 900000000 'only one GPU node'
check_entry "$KGSL/max_clock_mhz" 900/600
ai_continuous || exit 1
echo 1800 > "$maximum"
ai_continuous && exit 1
check "$ai_sample_break" cpu_lower 'CPU was limited externally'
echo 3000 > "$maximum"
mv "$KGSL/max_clock_mhz" "$KGSL/missing"
apply_pct 100 100 100 100 40
check "$(cat "$KGSL/max_gpuclk")" 900000000 'held path missing'
check "$ai_caps_issue" unconfirmed 'missing GPU path'
mv "$KGSL/missing" "$KGSL/max_clock_mhz"
echo GPU_CAP=0 > "$CONF"
cfg_cache_load
apply_mode max
check "$(cat "$KGSL/max_clock_mhz")" 900 'GPU switch release'
rm -f "$KGSL/max_clock_mhz"
echo '900000000 600500000 300000000' > "$KGSL/gpu_available_frequencies"
echo GPU_CAP=1 > "$CONF"
cfg_cache_load
apply_pct 100 100 100 100 70
check "$(cat "$KGSL/max_gpuclk")" 600500000 'preserve exact Hz'
restore_all || exit 1
rm -f "$KGSL/max_gpuclk"
gpu=$DEVFREQ/1234.mali
mkdir "$gpu" "$DEVFREQ/gpu-bus" || exit 1
echo '400000000, 1000000000 700000000' > "$gpu/available_frequencies"
echo 0 > "$gpu/max_freq"
echo 800000000 > "$gpu/min_freq"
echo 400000000 > "$gpu/cur_freq"
echo 0 > "$DEVFREQ/gpu-bus/max_freq"
apply_pct 100 100 100 100 75
check "$(cat "$gpu/max_freq")" 0 'GPU floor'
echo 0 > "$gpu/min_freq"
apply_pct 100 100 100 100 75
check_entry "$gpu/max_freq" 0/700000000
echo 'effective=balance' > "$RUN/status"
cmd_status > "$RUN/report"
check "$(grep '^gpu|' "$RUN/report")" 'gpu|1000|400|400|65' 'target and current'
check "$(grep '^gpu_max_mhz=' "$RUN/report")" gpu_max_mhz=700 'readback'
check "$(grep '^cpu|' "$RUN/report")" 'cpu|policy0|prime|3000|2000|0|70|3000' 'CPU target and upper bound'
restore_all || exit 1
check "$(cat "$gpu/max_freq")" 0 'restore unlimited'
check "$(cat "$DEVFREQ/gpu-bus/max_freq")" 0 'ignore bus'
echo 400 > "$gpu/cur_freq"
hw_cache_load
apply_pct 100 100 100 100 75
check "$(cat "$gpu/max_freq")" 0 'unconfirmed devfreq units'
echo 400000000 > "$gpu/cur_freq"
echo '400000000 700' > "$gpu/available_frequencies"
hw_cache_load
apply_pct 100 100 100 100 75
check "$(cat "$gpu/max_freq")" 0 'mixed units'
echo 'cap control OK'
