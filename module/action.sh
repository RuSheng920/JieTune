#!/system/bin/sh
# KernelSU 操作按钮：拉起守护（若未运行）并打开 JieTune · 洁律 APP。
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
BIN="$MODDIR/bin/freqforge"
APP="$MODDIR/app/FreqForge.apk"
PKG=com.freqforge
ACT=com.freqforge/.MainActivity
[ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || exit 0

if [ -x "$BIN" ]; then
  START=$("$BIN" status 2>/dev/null | awk '/^alive=0$/ {idle=1} /^enabled=1$/ {enabled=1} END {print (idle && enabled)}')
  if [ "$START" = 1 ]; then
    if command -v setsid >/dev/null 2>&1; then
      setsid "$BIN" run </dev/null >/dev/null 2>&1 &
    else
      nohup "$BIN" run </dev/null >/dev/null 2>&1 &
    fi
    sleep 1
  fi
fi

if ! pm list packages "$PKG" 2>/dev/null | grep -q "^package:$PKG$"; then
  [ -f "$APP" ] && pm install -r "$APP" >/dev/null 2>&1
fi

if am start --user 0 -n "$ACT" >/dev/null 2>&1; then
  echo "已打开 JieTune · 洁律"
elif cmd activity start-activity --user 0 -n "$ACT" >/dev/null 2>&1; then
  echo "已打开 JieTune · 洁律"
elif monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; then
  echo "已打开 JieTune · 洁律"
else
  echo "无法自动打开，请到桌面点击 JieTune · 洁律 图标"
fi
exit 0
