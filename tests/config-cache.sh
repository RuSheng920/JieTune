#!/usr/bin/env sh
set -e
cd "$(dirname "$0")/../module"
. ./lib/common.sh
. ./lib/ai.sh
MODDIR=$(mktemp -d)
CONF=$MODDIR/config.conf
MODES=$MODDIR/modes.conf
trap 'rm -f "$CONF" "$MODES"; rmdir "$MODDIR"' EXIT
expect() {
  [ "$1" = "$2" ] || { printf "expected '%s', got '%s'\n" "$2" "$1" >&2; exit 1; }
}
cfg_cache_load
expect "$(cfg_get AI_ENABLED 0)" 0
expect "$(cfg_get AI_ENABLED missing)" missing
cat > "$CONF" <<'EOF'
 # AI_ENABLED=1
 AI_TRAIN = "0"  # disabled
AI_TRAIN=1
EMPTY=""
LITERAL=" a=b * $(echo x) "
AI_SHAPE_MODE=custom
EOF
printf 'GAME_MODE=turbo' >> "$CONF"
cat > "$MODES" <<'EOF'
  # comment
balance 70 65 60 55 65
custom 010 08 0 009 80
custom 100 100 100 100 100
* 20 30 40 50 60
EOF
cfg_cache_load
mode_cache_load
expect "$(cfg_get AI_ENABLED 0)" 0
expect "$(cfg_get AI_TRAIN 1)" 0
expect "$(cfg_get EMPTY missing)" ''
expect "$(cfg_get LITERAL missing)" ' a=b * $(echo x) '
expect "$(cfg_get GAME_MODE missing)" turbo
expect "$(mode_row_pct '*' 2)" 20
expect "$(mode_row_pct custom 6)" 80
expect "$(ai_shape 80)" '80 64 0 72'
printf 'AI_TRAIN=1\nAI_SHAPE_MODE=missing\n' > "$CONF"
printf 'balance 90 45 36 09 65\n' > "$MODES"
(
  PATH=/nonexistent
  expect "$(cfg_get AI_TRAIN 1)" 0
  expect "$(ai_shape 80)" '80 64 0 72'
)
cfg_cache_load
mode_cache_load
expect "$(cfg_get AI_TRAIN 0)" 1
expect "$(ai_shape 90)" '90 45 36 9'
set_conf_raw AI_TRAIN 0
expect "$(cfg_get AI_TRAIN 1)" 0
printf 'config cache OK\n'
