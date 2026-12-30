# FreqForge lib/ledger.sh — 节点账本与恢复（谁改的、原值、本模块写入值）

ledger_get() {
  [ -f "$LEDGER" ] || return 1
  awk -F'|' -v p="$1" -v n="$2" '$1==p { print $n; exit }' "$LEDGER" 2>/dev/null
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
    [ "$il_boot" = "$BOOT_ID" ] || : > "$LEDGER"
  fi
  [ -f "$LEDGER" ] || printf '#boot=%s\n' "$BOOT_ID" > "$LEDGER"
}

restore_path() {
  rp="$1"
  [ -f "$LEDGER" ] || return 0
  rp_o=$(ledger_get "$rp" 2); rp_l=$(ledger_get "$rp" 3)
  [ -n "$rp_o" ] || return 0
  rp_cur=$(cat "$rp" 2>/dev/null | tr -d ' \r\n')
  if [ "$rp_cur" = "$rp_l" ]; then
    printf '%s\n' "$rp_o" > "$rp" 2>/dev/null
  fi
  ledger_del "$rp"
}
restore_all() {
  [ -f "$LEDGER" ] || return 0
  grep -q '|' "$LEDGER" 2>/dev/null || return 0
  ra_tmp="$STATE/.ledger.$$"
  printf '#boot=%s\n' "$BOOT_ID" > "$ra_tmp"
  ra_fail=0
  while IFS='|' read -r ra_p ra_o ra_l; do
    case "$ra_p" in ''|'#'*) continue;; esac
    ra_cur=$(cat "$ra_p" 2>/dev/null | tr -d ' \r\n')
    if [ "$ra_cur" = "$ra_l" ]; then
      printf '%s\n' "$ra_o" > "$ra_p" 2>/dev/null
      ra_now=$(cat "$ra_p" 2>/dev/null | tr -d ' \r\n')
      if [ "$ra_now" = "$ra_o" ]; then
        log "已恢复 $ra_p -> $ra_o"
        continue
      fi
      log "恢复未确认 $ra_p（当前 $ra_now，目标 $ra_o）"
      printf '%s|%s|%s\n' "$ra_p" "$ra_o" "$ra_l" >> "$ra_tmp"
      ra_fail=1
    elif [ "$ra_cur" = "$ra_o" ]; then
      continue
    else
      log "跳过 $ra_p：当前 $ra_cur 已被外部修改（原值 $ra_o / 本模块 $ra_l）"
      continue
    fi
  done < "$LEDGER"
  mv -f "$ra_tmp" "$LEDGER" 2>/dev/null
  return $ra_fail
}

cap_write() {
  cw_p="$1"; cw_t="$2"
  [ -n "$cw_p" ] && [ -n "$cw_t" ] || return 0
  [ -e "$cw_p" ] || return 0
  cw_cur=$(cat "$cw_p" 2>/dev/null | tr -d ' \r\n')
  is_uint "$cw_cur" || { log "无法读取 $cw_p"; return 1; }
  cw_o=$(ledger_get "$cw_p" 2); cw_l=$(ledger_get "$cw_p" 3)
  if [ "$cw_cur" = "$cw_t" ]; then
    if [ -n "$cw_o" ] && [ -n "$cw_l" ] && [ "$cw_l" != "$cw_t" ]; then
      ledger_set "$cw_p" "$cw_o" "$cw_t"
    fi
    return 0
  fi
  if [ -n "$cw_l" ] && [ "$cw_cur" != "$cw_l" ] && [ "$cw_cur" != "$cw_o" ]; then
    log "外部改写 $cw_p: 本模块 $cw_l -> 当前 $cw_cur"
    [ "$(cfg_get FIGHT_EXTERNAL 1)" = "1" ] || return 0
  fi
  cw_orig="$cw_o"; [ -n "$cw_orig" ] || cw_orig="$cw_cur"
  printf '%s\n' "$cw_t" > "$cw_p" 2>/dev/null || { log "写入失败 $cw_p"; return 1; }
  cw_rb=$(cat "$cw_p" 2>/dev/null | tr -d ' \r\n')
  if [ "$cw_rb" = "$cw_t" ]; then
    ledger_set "$cw_p" "$cw_orig" "$cw_t"
  elif is_uint "$cw_rb"; then
    ledger_set "$cw_p" "$cw_orig" "$cw_rb"
  else
    log "回读异常 $cw_p: $cw_rb"
    return 1
  fi
}
