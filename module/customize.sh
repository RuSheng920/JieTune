#!/system/bin/sh
# JieTune · 洁律 安装脚本：权限、升级保留配置、刷入后安装内置 APP。
ui_print "*******************************"
ui_print " JieTune · 洁律 自适应调频"
ui_print "*******************************"

SDK=$(getprop ro.build.version.sdk)
if [ "$SDK" -lt 26 ] 2>/dev/null; then
  rm -f "$MODPATH/app/FreqForge.apk"
  ui_print "! Android 8 以下请使用 WebUI"
elif [ "$SDK" -lt 31 ] 2>/dev/null; then
  mv -f "$MODPATH/app/FreqForge-legacy.apk" "$MODPATH/app/FreqForge.apk" || abort "! 缺少兼容版应用"
  ui_print "  使用 Android 8–11 兼容版应用"
fi
rm -f "$MODPATH/app/FreqForge-legacy.apk"

OLD=""
for _d in "/data/adb/modules/freqforge" "/data/adb/modules_update/freqforge"; do
  if [ -d "$_d" ] && [ "$_d" != "$MODPATH" ]; then OLD="$_d"; break; fi
done
if [ -n "$OLD" ]; then
  # 旧权重加载后会覆盖新策略。只复用同一基础模型的状态，另存上一版用于回退。
  if [ -f "$OLD/state/ai/live.bin" ] || [ -f "$OLD/state/ai/state.txt" ] ||
     [ -f "$OLD/state/ai/profiles.bin" ] || [ -f "$OLD/state/ai/stable.bin" ]; then
    _same_model=1
    cmp -s "$OLD/ai/policy.txt" "$MODPATH/ai/policy.txt" || _same_model=0
    if [ -f "$OLD/ai/model.bin" ] && [ -f "$MODPATH/ai/model.bin" ]; then
      cmp -s "$OLD/ai/model.bin" "$MODPATH/ai/model.bin" || _same_model=0
    elif [ -f "$OLD/ai/model.bin" ] || [ -f "$MODPATH/ai/model.bin" ]; then
      _same_model=0
    fi
    if [ "$_same_model" = 1 ]; then
      _dest="$MODPATH/state/ai"
      ui_print "  沿用 FreqMind 训练进度"
    else
      _dest="$MODPATH/state/ai-previous"
      ui_print "  基础模型已更新，旧进度备份到 state/ai-previous"
    fi
    mkdir -p "$_dest" || abort "! 无法创建训练目录"
    for _f in live.bin stable.bin replay.bin state.txt profiles.bin; do
      [ -f "$OLD/state/ai/$_f" ] || continue
      cp -f "$OLD/state/ai/$_f" "$_dest/$_f" || abort "! 无法保留训练进度"
    done
    if [ "$_dest" = "$MODPATH/state/ai-previous" ] && [ -f "$OLD/ai/policy.txt" ]; then
      cp -f "$OLD/ai/policy.txt" "$_dest/policy.txt" || abort "! 无法备份旧策略"
    fi
  fi
  if [ -d "$OLD/state/ai-previous" ] && [ ! -d "$MODPATH/state/ai-previous" ]; then
    mkdir -p "$MODPATH/state/ai-previous" || abort "! 无法保留训练备份"
    for _f in live.bin stable.bin replay.bin state.txt profiles.bin policy.txt; do
      [ -f "$OLD/state/ai-previous/$_f" ] || continue
      cp -f "$OLD/state/ai-previous/$_f" "$MODPATH/state/ai-previous/$_f" || abort "! 无法保留训练备份"
    done
  fi
  for _f in config.conf apps.policy games.txt; do
    if [ -f "$OLD/$_f" ]; then
      cp -f "$OLD/$_f" "$MODPATH/$_f" 2>/dev/null && ui_print "  保留旧配置 $_f"
    fi
  done
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/bin/freqforge" 0 0 0755
[ -f "$MODPATH/bin/freqmindd" ] && set_perm "$MODPATH/bin/freqmindd" 0 0 0755
[ -d "$MODPATH/ai" ] && chmod 0755 "$MODPATH/ai" 2>/dev/null
[ -d "$MODPATH/lib" ] && chmod 0755 "$MODPATH/lib" 2>/dev/null && chmod 0644 "$MODPATH/lib"/*.sh 2>/dev/null
mkdir -p "$MODPATH/state/ai" 2>/dev/null
for _s in service.sh uninstall.sh customize.sh action.sh; do
  [ -f "$MODPATH/$_s" ] && set_perm "$MODPATH/$_s" 0 0 0755
done
[ -f "$MODPATH/app/FreqForge.apk" ] && set_perm "$MODPATH/app/FreqForge.apk" 0 0 0644

# Log 采集版：默认开启调度数据采集（仍可在管理端日志页自由开关）
if [ -f "$MODPATH/log_edition" ]; then
  rm -f "$MODPATH/log_edition" 2>/dev/null
  if mkdir -p "$MODPATH/state/debug" && chmod 0700 "$MODPATH/state/debug" &&
     (umask 077; : > "$MODPATH/state/debug/enabled") && chmod 0600 "$MODPATH/state/debug/enabled"; then
    ui_print "  Log 采集版：已默认开启调度数据采集（管理端日志页可随时关闭）"
  else
    ui_print "  ! Log 版采集开关创建失败，可在管理端日志页手动开启"
  fi
fi

# ---- 刷入后立即安装 APP（系统已启动时） ----
APP="$MODPATH/app/FreqForge.apk"
if [ -f "$APP" ] && command -v pm >/dev/null 2>&1 && [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
  ui_print "  安装 JieTune · 洁律 应用…"
  if pm install -r "$APP" >/dev/null 2>&1; then
    ui_print "  APP 安装完成"
    [ -d "$MODPATH/state" ] || mkdir -p "$MODPATH/state" 2>/dev/null
    sha256sum "$APP" 2>/dev/null | cut -d' ' -f1 > "$MODPATH/state/app.stamp" 2>/dev/null
  else
    ui_print "  ! APP 安装失败，开机后会自动重试"
  fi
fi

ui_print "  安装完成，重启后生效"
