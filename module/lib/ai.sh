# FreqForge lib/ai.sh — D3QN 模型接入（freqmindd 一步决策 + 模型卡校验）

ai_available() {
  [ "$(cfg_get AI_ENABLED 0)" = "1" ] || return 1
  [ -x "$AIBIN" ] || return 1
  [ -f "$AI_POLICY" ] || return 1
  return 0
}

# 训练暂停与调频模式独立。应用策略可以覆盖游戏模式，不能绕过游戏暂停。
ai_game_guard() {
  ai_game_paused=0
  if [ "$(cfg_get AI_PAUSE_ON_GAME 0)" != 1 ]; then
    ai_game_until=0
    return 0
  fi
  if [ "$reason" = manual ]; then
    fg=$(fg_package 2>/dev/null)
    ai_game_until=$(awk -F= '$1=="ai_game_until"{print $2}' "$RUN/status" 2>/dev/null)
  fi
  is_uint "$ai_game_until" || ai_game_until=0
  case "$reason" in
    game:*) ai_game_until=$((now + dd_grace)); ai_game_paused=1 ;;
    game_grace) ai_game_until=$dd_gu; ai_game_paused=1 ;;
    app:*|manual)
      if is_game "$fg"; then
        ag_grace=$(cfg_get GAME_GRACE 10); is_uint "$ag_grace" || ag_grace=10
        ai_game_until=$((now + ag_grace))
        ai_game_paused=1
      fi ;;
  esac
  if [ "$now" -lt "$ai_game_until" ]; then ai_game_paused=1; fi
}

# 旧配置缺键或手工填写无效时，沿用默认保护。仅开关显式为 0 时传 off。
ai_training_config() {
  at_enabled=$(cfg_get AI_TRAIN_THERMAL 1)
  [ "$at_enabled" = 0 ] || at_enabled=1
  at_temp=$(cfg_get AI_TRAIN_TEMP_C 80)
  thermal_valid AI_TRAIN_TEMP_C "$at_temp" || at_temp=80
}

ai_training_status() {
  ai_training_config
  printf 'ai_train=%s\n' "$(cfg_get AI_TRAIN 1)"
  printf 'ai_pause_on_game=%s\n' "$(cfg_get AI_PAUSE_ON_GAME 0)"
  printf 'ai_train_thermal=%s\nai_train_temp_c=%s\n' "$at_enabled" "$at_temp"
  thermal_status
}

unset as_last_app ai_prev_uptime ai_deadline ai_expected_caps ai_caps_issue
ai_continuous() {
  ai_sample_break=
  if [ -n "${ai_deadline:-}" ]; then
    if [ "$dd_up" -lt "$ai_prev_uptime" ] || [ "$dd_up" -gt "$ai_deadline" ]; then
      ai_sample_break=interval
      return 1
    fi
  fi
  if [ -n "$ai_caps_issue" ]; then
    ai_sample_break=$ai_caps_issue
    return 1
  fi
  [ -z "${ai_expected_caps:-}" ] && return 0
  while IFS='|' read -r check_node check_goal; do
    [ -n "$check_node" ] || continue
    if ! read_cap "$check_node"; then
      ai_sample_break=unconfirmed
      return 1
    fi
    if [ "$cap_value" != "$check_goal" ]; then
      case "$check_node" in */scaling_max_freq) check_axis=cpu ;; *) check_axis=gpu ;; esac
      if [ "$cap_value" -gt 0 ] && [ "$cap_value" -lt "$check_goal" ]; then
        ai_sample_break=${check_axis}_lower
      else
        ai_sample_break=${check_axis}_higher
      fi
      return 1
    fi
  done <<EOF
$ai_expected_caps
EOF
  return 0
}

ai_step() {
  AI_CPU=""; AI_GPU=""
  as_train=0
  [ "$ai_game_paused" = 1 ] || as_train=$(cfg_get AI_TRAIN 1)
  as_app=
  if [ "$reason" != manual ] && [ "$screen" = on ]; then
    case "$fg" in
      ''|*[!A-Za-z0-9_.]*) ;;
      *)
        if [ "$fg" = "${as_last_app:-}" ] || valid_pkg "$fg"; then
          as_app=$fg
        fi ;;
    esac
  fi
  ai_sample_break=
  as_reset=0
  if [ "$reason" = manual ] || [ "${LAST_EFFECTIVE:-}" != ai ] || [ "${LAST_FG:-}" != "$fg" ] ||
     [ "${as_last_app:-}" != "$as_app" ] || ! ai_continuous; then
    as_reset=1
  fi
  as_out=$(
    unset FREQFORGE_HINTS FREQFORGE_DEBUG FREQFORGE_NEW_SESSION
    thermal_env
    ai_training_config
    if [ "$at_enabled" = 0 ]; then at_temp=off; fi
    export FREQFORGE_TRAIN_TEMP_C="$at_temp"
    if [ "${1:-}" = daemon ]; then
      export FREQFORGE_HINTS=1
      if [ -f "$STATE/debug/enabled" ]; then export FREQFORGE_DEBUG=1; fi
    fi
    [ "$as_reset" = 0 ] || export FREQFORGE_NEW_SESSION=1
    FREQFORGE_APP="$as_app" FREQFORGE_TRAIN="$as_train" "$AIBIN" step 2>/dev/null
  ) || return 1
  read -r AI_CPU AI_GPU as_hint as_rest <<EOF
$as_out
EOF
  is_uint "$AI_CPU" && is_uint "$AI_GPU" || return 1
  [ "$AI_CPU" -ge 1 ] && [ "$AI_CPU" -le 100 ] || return 1
  [ "$AI_GPU" -ge 1 ] && [ "$AI_GPU" -le 100 ] || return 1
  if [ "${1:-}" = daemon ]; then
    th_level=off
    if ! thermal_result "${as_rest%% *}"; then th_counters=; fi
  fi
  as_last_app=$as_app
  [ -d "$STATE" ] || mkdir -p "$STATE" 2>/dev/null
  printf '%s %s\n' "$AI_CPU" "$AI_GPU" > "$STATE/ai.last" 2>/dev/null
  return 0
}

# 一次读出四个簇的比例，调频与状态展示使用同一算法。
ai_shape() {
  as_mode=$(cfg_get AI_SHAPE_MODE balance)
  if ! mode_lookup "$as_mode" || [ -z "$mr_prime" ]; then
    mode_lookup balance || :
  fi
  as_cpu=$1
  is_uint "$as_cpu" || as_cpu=100
  as_cpu=${as_cpu#"${as_cpu%%[!0]*}"}
  as_cpu=${as_cpu:-0}
  as_peak=0
  set --
  for as_value in "$mr_prime" "$mr_big" "$mr_mid" "$mr_little"; do
    is_uint "$as_value" || as_value=100
    as_value=${as_value#"${as_value%%[!0]*}"}
    as_value=${as_value:-0}
    [ "${#as_value}" -le 7 ] || as_value=100
    [ "$as_value" -gt "$as_peak" ] && as_peak=$as_value
    set -- "$@" "$as_value"
  done
  [ "$as_peak" -gt 0 ] || as_peak=100
  printf '%d %d %d %d\n' \
    $((as_cpu * $1 / as_peak)) $((as_cpu * $2 / as_peak)) \
    $((as_cpu * $3 / as_peak)) $((as_cpu * $4 / as_peak))
}

apply_ai() {
  aa_cpu="$AI_CPU"; aa_gpu="$AI_GPU"
  is_uint "$aa_cpu" || aa_cpu=100
  is_uint "$aa_gpu" || aa_gpu=100
  read -r aa_prime aa_big aa_mid aa_little <<EOF
$(ai_shape "$aa_cpu")
EOF
  apply_pct "$aa_prime" "$aa_big" "$aa_mid" "$aa_little" "$aa_gpu"
}

# 模型卡里记录的 policy.txt sha256（policy_txt 块内第一条 sha256）
ai_card_sha() {
  [ -f "$AI_CARD" ] || return 1
  awk '/"policy_txt"/{f=1}
       f && /"sha256"/{
         line=$0
         sub(/^.*"sha256"[ \t]*:[ \t]*"/, "", line)
         sub(/".*$/, "", line)
         if (line != "") { print line; exit }
       }' "$AI_CARD" 2>/dev/null
}
ai_card_model_sha() {
  [ -f "$AI_CARD" ] || return 1
  awk '/"binary_model"/{f=1}
       f && /"sha256"/{
         line=$0
         sub(/^.*"sha256"[ \t]*:[ \t]*"/, "", line)
         sub(/".*$/, "", line)
         if (line != "") { print line; exit }
       }' "$AI_CARD" 2>/dev/null
}
ai_policy_sha() {
  [ -f "$AI_POLICY" ] || return 1
  sha256sum "$AI_POLICY" 2>/dev/null | awk '{print $1}'
}

# 校验 ai/policy.txt 与 ai/model.json 是否配套；0=一致 1=不一致/缺失
ai_check() {
  [ -f "$AI_CARD" ] || { printf 'FAIL 缺少模型卡 %s\n' "$AI_CARD"; return 1; }
  [ -f "$AI_POLICY" ] || { printf 'FAIL 缺少策略文件 %s\n' "$AI_POLICY"; return 1; }
  ac_want=$(ai_card_sha)
  [ -n "$ac_want" ] || { printf 'FAIL 模型卡里没有 policy_txt.sha256\n'; return 1; }
  ac_got=$(ai_policy_sha)
  if [ -z "$ac_got" ]; then
    printf 'WARN 无法计算 sha256（缺少 sha256sum），跳过校验\n'
    return 0
  fi
  if [ "$ac_want" = "$ac_got" ]; then
    ac_model_want=$(ai_card_model_sha)
    if [ -n "$ac_model_want" ]; then
      [ -f "$AI_MODEL" ] || { printf 'FAIL 模型卡要求 model.bin 但文件缺失\n'; return 1; }
      ac_model_got=$(sha256sum "$AI_MODEL" 2>/dev/null | awk '{print $1}')
      [ "$ac_model_want" = "$ac_model_got" ] || {
        printf 'FAIL model.bin 与模型卡不一致 card=%s file=%s\n' "$ac_model_want" "$ac_model_got"
        return 1
      }
      printf 'OK policy_sha=%s model_sha=%s\n' "$ac_got" "$ac_model_got"
    else
      printf 'OK sha256=%s\n' "$ac_got"
    fi
    return 0
  fi
  printf 'FAIL policy.txt 与模型卡不一致 card=%s file=%s\n' "$ac_want" "$ac_got"
  return 1
}

cmd_ai() {
  case "${1:-status}" in
    status)
      printf 'ai_enabled=%s\n' "$(cfg_get AI_ENABLED 0)"
      ai_training_status
      printf 'ai_binary=%s\n' "$([ -x "$AIBIN" ] && echo yes || echo no)"
      printf 'ai_policy=%s\n' "$([ -f "$AI_POLICY" ] && echo yes || echo no)"
      printf 'ai_model=%s\n' "$([ -f "$AI_MODEL" ] && echo yes || echo no)"
      printf 'ai_card=%s\n' "$([ -f "$AI_CARD" ] && echo yes || echo no)"
      printf 'ai_shape=%s\n' "$(cfg_get AI_SHAPE_MODE balance)"
      printf 'ai_last=%s\n' "$(cat "$STATE/ai.last" 2>/dev/null | tr -d '\r\n')"
      ai_check >/dev/null 2>&1 && printf 'ai_card_ok=yes\n' || printf 'ai_card_ok=no\n'
      [ -x "$AIBIN" ] && "$AIBIN" status 2>/dev/null
      ;;
    info)
      printf 'ai_policy_sha=%s\n' "$(ai_policy_sha 2>/dev/null)"
      [ -f "$AI_CARD" ] && cat "$AI_CARD" 2>/dev/null
      ;;
    check)
      ai_check
      return $?
      ;;
    on) cfg_lock; set_conf_raw AI_ENABLED 1; cfg_unlock; echo OK ;;
    off) cfg_lock; set_conf_raw AI_ENABLED 0; cfg_unlock; echo OK ;;
    reset) [ -x "$AIBIN" ] && "$AIBIN" reset >/dev/null 2>&1; rm -f "$STATE/ai.last"; echo OK ;;
    step)
      reason=manual; now=$(date +%s)
      ai_game_guard
      if ai_available && ai_step; then printf '%s %s\n' "$AI_CPU" "$AI_GPU"; else err "AI 不可用"; fi
      ;;
    *) err "用法: freqforge ai <status|info|check|on|off|reset|step>" ;;
  esac
}
