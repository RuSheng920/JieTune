# FreqForge lib/ai.sh — D3QN 小模型接入（freqmindd 一步决策 + 模型卡校验）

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

ai_step() {
  AI_CPU=""; AI_GPU=""
  as_train=0
  [ "$ai_game_paused" = 1 ] || as_train=$(cfg_get AI_TRAIN 1)
  as_out=$(
    # 非智能模式期间没有推理，恢复时不能把这段间隔拼成一条训练样本。
    if [ "${LAST_EFFECTIVE-ai}" != ai ]; then export FREQFORGE_NEW_SESSION=1; fi
    FREQFORGE_TRAIN="$as_train" "$AIBIN" step 2>/dev/null
  ) || return 1
  read -r AI_CPU AI_GPU as_rest <<EOF
$as_out
EOF
  is_uint "$AI_CPU" && is_uint "$AI_GPU" || return 1
  [ "$AI_CPU" -ge 1 ] && [ "$AI_CPU" -le 100 ] || return 1
  [ "$AI_GPU" -ge 1 ] && [ "$AI_GPU" -le 100 ] || return 1
  [ -d "$STATE" ] || mkdir -p "$STATE" 2>/dev/null
  printf '%s %s\n' "$AI_CPU" "$AI_GPU" > "$STATE/ai.last" 2>/dev/null
  return 0
}

# 一次读出四个簇的比例，调频与状态展示使用同一算法。
ai_shape() {
  awk -v m="$(cfg_get AI_SHAPE_MODE balance)" -v cpu="$1" '
    $1 == "balance" {fallback=$0}
    $1 == m && $1 !~ /^#/ && NF >= 2 {row=$0; exit}
    END {
      $0 = row != "" ? row : fallback
      for (i=2; i<=5; i++) {
        if ($i !~ /^[0-9]+$/) $i=100
        if ($i+0 > peak) peak=$i+0
      }
      if (!peak) peak=100
      for (i=2; i<=5; i++) printf "%d%s", cpu*$i/peak, (i==5 ? "\n" : " ")
    }' "$MODES" 2>/dev/null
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
    printf 'OK sha256=%s\n' "$ac_got"
    return 0
  fi
  printf 'FAIL policy.txt 与模型卡不一致 card=%s file=%s\n' "$ac_want" "$ac_got"
  return 1
}

cmd_ai() {
  case "${1:-status}" in
    status)
      printf 'ai_enabled=%s\n' "$(cfg_get AI_ENABLED 0)"
      printf 'ai_train=%s\n' "$(cfg_get AI_TRAIN 1)"
      printf 'ai_pause_on_game=%s\n' "$(cfg_get AI_PAUSE_ON_GAME 0)"
      printf 'ai_binary=%s\n' "$([ -x "$AIBIN" ] && echo yes || echo no)"
      printf 'ai_policy=%s\n' "$([ -f "$AI_POLICY" ] && echo yes || echo no)"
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
