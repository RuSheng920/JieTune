#!/system/bin/sh
# JieTune · 洁律 卸载钩子：停止守护并按账本恢复节点。
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
BIN="$MODDIR/bin/freqforge"
[ -x "$BIN" ] || exit 0

"$BIN" stop >/dev/null 2>&1

# 若账本仍有记录说明恢复未确认，保留账本供下次安装继续。
if [ -f "$MODDIR/state/ledger" ] && grep -q '|' "$MODDIR/state/ledger" 2>/dev/null; then
  exit 1
fi
rm -rf "$MODDIR/run" "$MODDIR/state" "$MODDIR/freqforge.log" "$MODDIR/freqforge.log.tmp" 2>/dev/null
exit 0
