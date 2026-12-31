#!/system/bin/sh
# JieTune · 洁律 开机入口：等系统启动完成 -> 后台安装/更新内置 APP -> exec 成守护进程。
MODDIR=${0%/*}
[ "$MODDIR" = "$0" ] && MODDIR=.
BIN="$MODDIR/bin/freqforge"
[ -x "$BIN" ] || exit 0
[ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || exit 0

mkdir -p "$MODDIR/run" "$MODDIR/state" 2>/dev/null

i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 90 ]; do
  sleep 2
  i=$((i + 1))
done
sleep 2
[ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || exit 0

# ---- 安装 / 更新内置 APP（版本变化或未安装时） ----
APP="$MODDIR/app/FreqForge.apk"
STAMP="$MODDIR/state/app.stamp"
if [ -f "$APP" ] && command -v pm >/dev/null 2>&1; then
  (
    HASH=$(sha256sum "$APP" 2>/dev/null | cut -d' ' -f1)
    OLD=$(cat "$STAMP" 2>/dev/null)
    INSTALLED=$(pm list packages com.freqforge 2>/dev/null | grep -c '^package:com.freqforge$')
    if [ -n "$HASH" ] && { [ "$HASH" != "$OLD" ] || [ "$INSTALLED" = "0" ]; }; then
      if pm install -r "$APP" >/dev/null 2>&1; then
        echo "$HASH" > "$STAMP"
      fi
    fi
  ) &
fi

if command -v nice >/dev/null 2>&1; then
  exec nice -n 10 "$BIN" run
fi
exec "$BIN" run
