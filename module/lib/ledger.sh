# FreqForge lib/ledger.sh — 节点账本与恢复（谁改的、原值、本模块写入值）

ledger_lookup() {
  ledger_orig=; ledger_last=
  [ -f "$LEDGER" ] || return 0
  while IFS='|' read -r lookup_path lookup_orig lookup_last; do
    case "$lookup_path" in
      "#boot=$BOOT_ID") continue ;;
      '#boot='*) return 0 ;;
    esac
    [ "$lookup_path" = "$1" ] || continue
    ledger_orig=$lookup_orig; ledger_last=$lookup_last
    break
  done < "$LEDGER"
}
ledger_set() {
  ls_p="$1"; ls_o="$2"; ls_l="$3"
  mkdir -p "$STATE" 2>/dev/null
  ls_tmp="$STATE/.ledger.$$"
  {
    printf '#boot=%s\n' "$BOOT_ID"
    if [ -f "$LEDGER" ]; then
      while IFS='|' read -r la lb lc; do
        case "$la" in ''|'#'*) continue;; esac
        [ "$la" = "$ls_p" ] && continue
        printf '%s|%s|%s\n' "$la" "$lb" "$lc"
      done < "$LEDGER"
    fi
    printf '%s|%s|%s\n' "$ls_p" "$ls_o" "$ls_l"
  } > "$ls_tmp" 2>/dev/null && mv -f "$ls_tmp" "$LEDGER"
}
ledger_del() {
  ld_p="$1"
  [ -f "$LEDGER" ] || return 0
  ld_tmp="$STATE/.ledger.$$"
  : > "$ld_tmp"
  while IFS='|' read -r la lb lc; do
    case "$la" in
      '#'*) printf '%s\n' "$la" >> "$ld_tmp" ;;
      '') ;;
      *) [ "$la" = "$ld_p" ] || printf '%s|%s|%s\n' "$la" "$lb" "$lc" >> "$ld_tmp" ;;
    esac
  done < "$LEDGER"
  mv -f "$ld_tmp" "$LEDGER" 2>/dev/null
}
init_ledger() {
  mkdir -p "$RUN" "$STATE" 2>/dev/null
  if [ -f "$LEDGER" ]; then
    il_boot=$(sed -n '1s/^#boot=//p' "$LEDGER" 2>/dev/null)
    [ "$il_boot" = "$BOOT_ID" ] && return 0
  fi
  printf '#boot=%s\n' "$BOOT_ID" > "$LEDGER"
}

read_cap() {
  cap_value=
  IFS= read -r cap_value 2>/dev/null < "$1" || [ -n "$cap_value" ] || return 1
  is_uint "$cap_value"
}

write_cap() {
  printf '%s\n' "$2" 2>/dev/null > "$1" || return 1
  read_cap "$1" && [ "$cap_value" = "$2" ]
}

floor_allows() {
  case "$1" in
    */scaling_max_freq) floor_node="${1%/*}/scaling_min_freq" ;;
    */max_freq) floor_node="${1%/*}/min_freq" ;;
    *) return 0 ;;
  esac
  [ "$2" = 0 ] && return 0
  [ -e "$floor_node" ] || return 0
  read_cap "$floor_node" && [ "$cap_value" -lt "$2" ]
}

restore_entry() {
  read_cap "$1" || { log "无法读取 $1，保留恢复记录"; return 1; }
  [ "$cap_value" = "$2" ] && return 0
  if [ "$cap_value" != "$3" ]; then
    log "跳过 $1：当前 $cap_value 已被外部修改（原值 $2 / 本模块 $3）"
    return 0
  fi
  if floor_allows "$1" "$2" && read_cap "$1" && [ "$cap_value" = "$3" ] && write_cap "$1" "$2"; then
    log "已恢复 $1 -> $2"
    return 0
  fi
  log "恢复未确认 $1（目标 $2）"
  return 1
}

restore_path() {
  ledger_lookup "$1"
  [ -n "$ledger_orig" ] || return 0
  restore_entry "$1" "$ledger_orig" "$ledger_last" && ledger_del "$1"
}

restore_all() {
  [ -f "$LEDGER" ] || return 0
  IFS= read -r ra_boot < "$LEDGER" || return 0
  [ "$ra_boot" = "#boot=$BOOT_ID" ] || return 0
  grep -q '|' "$LEDGER" 2>/dev/null || return 0
  ra_tmp="$STATE/.ledger.$$"
  printf '#boot=%s\n' "$BOOT_ID" > "$ra_tmp" || return 1
  ra_fail=0
  while IFS='|' read -r ra_p ra_o ra_l; do
    case "$ra_p" in ''|'#'*) continue;; esac
    if ! restore_entry "$ra_p" "$ra_o" "$ra_l"; then
      printf '%s|%s|%s\n' "$ra_p" "$ra_o" "$ra_l" >> "$ra_tmp" || return 1
      ra_fail=1
    fi
  done < "$LEDGER"
  mv -f "$ra_tmp" "$LEDGER" 2>/dev/null || return 1
  return "$ra_fail"
}

cap_write() {
  module_blocked && return 0
  cw_p="$1"; cw_t="$2"
  is_uint "$cw_t" && [ "$cw_t" -gt 0 ] && [ -e "$cw_p" ] || return 1
  read_cap "$cw_p" || { log "无法读取 $cw_p"; return 1; }
  cw_cur=$cap_value
  [ "$cw_cur" != "$cw_t" ] || return 0
  ledger_lookup "$cw_p"
  if [ "$cw_cur" = "$ledger_last" ]; then
    cw_orig=$ledger_orig
    if [ "$cw_orig" -gt 0 ] && [ "$cw_t" -ge "$cw_orig" ]; then
      restore_path "$cw_p"
      return
    fi
  else
    if [ "$cw_cur" = 0 ]; then
      case "$cw_p" in */max_freq|"$WALT_NODE") ;; *) return 0 ;; esac
    elif [ "$cw_cur" -lt "$cw_t" ]; then
      return 0
    fi
    if [ -n "$ledger_last" ]; then
      [ "$(cfg_get FIGHT_EXTERNAL 1)" = 1 ] || return 0
      log "外部改写 $cw_p: 本模块 $ledger_last -> 当前 $cw_cur"
    fi
    cw_orig=$cw_cur
  fi
  floor_allows "$cw_p" "$cw_t" || return 0
  read_cap "$cw_p" && [ "$cap_value" = "$cw_cur" ] || return 0
  write_cap "$cw_p" "$cw_t" || { log "写入未确认 $cw_p（目标 $cw_t）"; return 1; }
  ledger_set "$cw_p" "$cw_orig" "$cw_t"
}
