#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")/../module"
base=$(cd "${TMPDIR:-/tmp}" && pwd -P)
root=$(mktemp -d "$base/jietune-profile.XXXXXXXX")
cleanup() {
  [ "$(cd "$root" && pwd -P)" = "$root" ] || return 1
  case "$root" in "$base"/jietune-profile.????????) rm -rf "$root" ;; esac
}
trap cleanup EXIT
sed -n '/^if \[ -n "\$OLD" \]; then$/,/^fi$/p' customize.sh > "$root/migrate.sh"
[ -s "$root/migrate.sh" ]
[ "$(tail -n 1 "$root/migrate.sh")" = fi ]
if grep -Eq '/data/adb|set_perm|pm install|getprop' "$root/migrate.sh"; then exit 1; fi
ui_print() { :; }
abort() { echo "$*" >&2; exit 1; }

OLD="$root/old"
mkdir -p "$OLD/ai" "$OLD/state/ai" "$OLD/state/ai-previous"
printf 'v1\n' > "$OLD/ai/policy.txt"
printf 'current\000profile\n' > "$OLD/state/ai/profiles.bin"
printf 'previous\000profile\n' > "$OLD/state/ai-previous/profiles.bin"
printf 'stable' > "$OLD/state/ai/stable.bin"
printf 'v0\n' > "$OLD/state/ai-previous/policy.txt"

MODPATH="$root/same"
mkdir -p "$MODPATH/ai"
cp "$OLD/ai/policy.txt" "$MODPATH/ai/policy.txt"
. "$root/migrate.sh"
cmp "$OLD/state/ai/profiles.bin" "$MODPATH/state/ai/profiles.bin"
cmp "$OLD/state/ai-previous/profiles.bin" "$MODPATH/state/ai-previous/profiles.bin"
cmp "$OLD/state/ai-previous/policy.txt" "$MODPATH/state/ai-previous/policy.txt"

cmp "$OLD/state/ai/stable.bin" "$MODPATH/state/ai/stable.bin"
MODPATH="$root/changed"
mkdir -p "$MODPATH/ai"
printf 'v2\n' > "$MODPATH/ai/policy.txt"
. "$root/migrate.sh"
[ ! -e "$MODPATH/state/ai/profiles.bin" ]
cmp "$OLD/state/ai/profiles.bin" "$MODPATH/state/ai-previous/profiles.bin"
cmp "$OLD/ai/policy.txt" "$MODPATH/state/ai-previous/policy.txt"

cmp "$OLD/state/ai/stable.bin" "$MODPATH/state/ai-previous/stable.bin"
MODPATH="$root/legacy"
mkdir -p "$MODPATH/ai"
cp "$OLD/ai/policy.txt" "$MODPATH/ai/policy.txt"
rm "$OLD/state/ai/profiles.bin"
printf 'steps 8\n' > "$OLD/state/ai/state.txt"
. "$root/migrate.sh"
cmp "$OLD/state/ai/state.txt" "$MODPATH/state/ai/state.txt"
[ ! -e "$MODPATH/state/ai/profiles.bin" ]
cmp "$OLD/state/ai-previous/profiles.bin" "$MODPATH/state/ai-previous/profiles.bin"
echo 'profile migration OK'
