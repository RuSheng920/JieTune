# FreqForge lib/common.sh — 配置、日志、锁、进程与前台探测
# 由 bin/freqforge 载入；依赖其中定义的全局路径变量（MODDIR/CONF/MODES/GAMES/POLICIES/RUN/STATE/LEDGER/LOG/LOCKDIR/CFGLOCK/BOOT_ID）。

err() { printf 'ERR: %s\n' "$*" >&2; exit 1; }
is_uint() { case "$1" in ''|*[!0-9]*) return 1;; esac; return 0; }
module_blocked() { [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]; }

unset CFG_CACHE_TEXT MODE_CACHE_TEXT
cfg_cache_load() {
  CFG_CACHE_TEXT=
  if [ -f "$CONF" ]; then
    CFG_CACHE_TEXT=$(awk '
      index($0,"=") {
        key=substr($0,1,index($0,"=")-1); gsub(/^[ \t]+|[ \t]+$/,"",key)
        if (key !~ /^[A-Za-z_][A-Za-z0-9_]*$/ || seen[key]++) next
        v=substr($0,index($0,"=")+1)
        sub(/[ \t]*#.*$/,"",v); gsub(/^[ \t]+|[ \t]+$/,"",v)
        if (length(v)>=2 && substr(v,1,1)=="\"" && substr(v,length(v),1)=="\"") v=substr(v,2,length(v)-2)
        print key "=" v
      }' "$CONF" 2>/dev/null) || CFG_CACHE_TEXT=
  fi
  CFG_CACHE_TEXT="
$CFG_CACHE_TEXT"
}

cfg_get() {
  [ "${CFG_CACHE_TEXT+x}" = x ] || cfg_cache_load
  cg_nl='
'
  cg_prefix="$cg_nl$1="
  case "$CFG_CACHE_TEXT" in
    *"$cg_prefix"*)
      cg_val=${CFG_CACHE_TEXT#*"$cg_prefix"}
      printf '%s' "${cg_val%%"$cg_nl"*}" ;;
    *) printf '%s' "$2" ;;
  esac
}

mode_cache_load() {
  MODE_CACHE_TEXT=$(cat "$MODES" 2>/dev/null) || MODE_CACHE_TEXT=
}

mode_lookup() {
  [ "${MODE_CACHE_TEXT+x}" = x ] || mode_cache_load
  while IFS=' 	' read -r mr_name mr_prime mr_big mr_mid mr_little mr_gpu mr_rest; do
    case "$mr_name" in ''|'#'*) continue;; esac
    [ "$mr_name" = "$1" ] && return 0
  done <<EOF
$MODE_CACHE_TEXT
EOF
  mr_prime=; mr_big=; mr_mid=; mr_little=; mr_gpu=
  return 1
}

mode_row_pct() {
  mode_lookup "$1" || return 0
  case "$2" in
    2) printf '%s' "$mr_prime";; 3) printf '%s' "$mr_big";; 4) printf '%s' "$mr_mid";;
    5) printf '%s' "$mr_little";; 6) printf '%s' "$mr_gpu";;
  esac
}
mode_exists() { mode_lookup "$1" && [ -n "$mr_prime" ]; }

valid_pkg() {
  [ -n "$1" ] && [ "${#1}" -le 255 ] || return 1
  printf '%s\n' "$1" | grep -Eq '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$'
}

log() {
  [ -d "$MODDIR" ] || return 0
  case "${ff_log_scope:-$(cfg_get LOG_SCOPE standard)}" in
    warnings)
      case "$*" in
        *失败*|*异常*|*未确认*|*无法*|*外部*|*ai_fallback*) ;;
        *) return 0 ;;
      esac ;;
  esac
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$LOG" 2>/dev/null
  LOG_LINES=$((LOG_LINES + 1))
  if [ "$LOG_LINES" -ge 200 ]; then
    LOG_LINES=0
    rotate_log
  fi
}
rotate_log() {
  [ -f "$LOG" ] || return 0
  rl_sz=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
  is_uint "$rl_sz" || return 0
  rl_kb=$(cfg_get LOG_MAX_KB 256); is_uint "$rl_kb" || rl_kb=256
  [ "$rl_kb" -ge 16 ] || rl_kb=16
  if [ "$rl_sz" -gt $((rl_kb * 1024)) ]; then
    tail -c $((rl_kb * 512)) "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
  fi
}

proc_start() {
  [ -r "/proc/$1/stat" ] || return 1
  awk '{print $22}' "/proc/$1/stat" 2>/dev/null
}
daemon_pid() {
  [ -f "$LOCKDIR/owner" ] || return 1
  dp_p=""; dp_s=""
  read -r dp_p dp_s < "$LOCKDIR/owner" 2>/dev/null || return 1
  is_uint "$dp_p" || return 1
  [ -d "/proc/$dp_p" ] || return 1
  dp_cs=$(proc_start "$dp_p")
  [ "$dp_cs" = "$dp_s" ] || return 1
  printf '%s' "$dp_p"
}

screen_is_on() {
  for sc_f in /sys/class/drm/card0-DSI-1/dpms /sys/class/drm/card0-eDP-1/dpms; do
    if [ -r "$sc_f" ]; then
      sc_v=$(cat "$sc_f" 2>/dev/null | tr -d ' \r\n')
      case "$sc_v" in On) return 0;; Off) return 1;; esac
    fi
  done
  if [ -r /sys/kernel/oplus_display/power_status ]; then
    sc_v=$(cat /sys/kernel/oplus_display/power_status 2>/dev/null | tr -d ' \r\n')
    case "$sc_v" in 0) return 1;; 1) return 0;; esac
  fi
  for sc_b in /sys/class/backlight/*/bl_power; do
    [ -r "$sc_b" ] || continue
    sc_v=$(cat "$sc_b" 2>/dev/null | tr -d ' \r\n')
    [ "$sc_v" = 0 ] && return 0
    [ "$sc_v" = 1 ] && return 1
  done
  if command -v dumpsys >/dev/null 2>&1; then
    sc_v=$(timeout 2 dumpsys power 2>/dev/null | grep -m1 'mWakefulness=' | sed 's/.*mWakefulness=//;s/[^A-Za-z].*//')
    case "$sc_v" in Awake) return 0;; Asleep|Dozing) return 1;; esac
  fi
  return 0
}
fg_query() {
  {
    dumpsys -t 1 "$@" 2>/dev/null
    printf '\n__fg_result__ %s\n' "$?"
  } | awk '
    /^__fg_result__ / { ok = ($2 == "0"); next }
    /DUMP TIMEOUT/ { timed_out = 1; next }
    /^[ \t]*(m?[Tt]opResumedActivity|m?ResumedActivity|mCurrentFocus|mFocusedApp)[ \t]*[:=]/ {
      key = $0
      sub(/^[ \t]*/, "", key)
      sub(/[ \t:=].*/, "", key)
      sub(/^[^:=]*[:=][ \t]*/, "")
      if (!match($0, /(^|[ \t{])[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+\/[^\/ \t{}]+/)) next
      pkg = substr($0, RSTART, RLENGTH)
      sub(/^[ \t{]/, "", pkg)
      sub(/\/.*/, "", pkg)
      if (length(pkg) > 255) next
      if (key ~ /[Tt]opResumedActivity$/ && !top) top = pkg
      else if (key == "mCurrentFocus" && !focus) focus = pkg
      else if (!fallback) fallback = pkg
    }
    END {
      if (!ok || timed_out) exit 1
      if (top) print top
      else if (focus) print focus, fallback
      else if (fallback) print fallback
      else exit 1
    }'
}

fg_package() {
  fg_window=$(fg_query window displays) || fg_window=
  fg_focus=${fg_window%% *}
  if [ -n "$fg_focus" ] && [ "$fg_window" = "$fg_focus $fg_focus" ]; then
    printf '%s' "$fg_focus"
  elif fg_activity=$(fg_query activity activities); then
    printf '%s' "${fg_activity%% *}"
  elif [ -n "$fg_focus" ]; then
    printf '%s' "$fg_focus"
  elif fg_window=$(fg_query window); then
    printf '%s' "${fg_window%% *}"
  else
    return 1
  fi
}

policy_for() {
  [ -n "$1" ] && [ -f "$POLICIES" ] || return 1
  po_m=$(awk -F'|' -v p="$1" '$1==p {print $2; exit}' "$POLICIES" 2>/dev/null)
  [ -n "$po_m" ] && mode_exists "$po_m" || return 1
  printf '%s' "$po_m"
}
is_game() {
  [ -n "$1" ] && [ -f "$GAMES" ] || return 1
  grep -Fqx "$1" "$GAMES" 2>/dev/null
}

set_conf_raw() {
  sc_key="$1"; sc_val="$2"
  [ -f "$CONF" ] || : > "$CONF"
  sc_tmp="$MODDIR/.config.$$"
  awk -v k="$sc_key" -v v="$sc_val" '
    BEGIN { done=0 }
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { print; next }
    {
      line=$0; sub(/=.*/,"",line); gsub(/^[ \t]+|[ \t]+$/,"",line)
      if (line==k) { if (!done) { print k "=" v; done=1 }; next }
      print
    }
    END { if (!done) print k "=" v }
  ' "$CONF" > "$sc_tmp" 2>/dev/null && mv -f "$sc_tmp" "$CONF"
  rm -f "$sc_tmp" 2>/dev/null
  unset CFG_CACHE_TEXT
}
cfg_lock() {
  mkdir -p "$RUN" 2>/dev/null
  cl_n=0
  while ! mkdir "$CFGLOCK" 2>/dev/null; do
    cl_n=$((cl_n + 1))
    if [ "$cl_n" -ge 50 ]; then
      cl_old=$(cat "$CFGLOCK/pid" 2>/dev/null)
      if ! is_uint "$cl_old" || [ ! -d "/proc/$cl_old" ]; then
        rm -rf "$CFGLOCK"
        mkdir "$CFGLOCK" 2>/dev/null && break
      fi
      err "配置忙，请稍后重试"
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done
  printf '%s\n' "$$" > "$CFGLOCK/pid" 2>/dev/null
}
cfg_unlock() { rm -rf "$CFGLOCK"; }
