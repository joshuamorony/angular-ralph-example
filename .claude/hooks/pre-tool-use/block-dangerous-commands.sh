#!/usr/bin/env bash
# block-dangerous-commands — bash fallback (used only when `node` isn't on PATH).
#
# Mirrors the JS implementation against the same patterns JSON. Patterns
# marked `js_only: true` are skipped (POSIX ERE can't express them).
# Fail-open on any internal error: emits `{}` (allow).

HOOKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$HOOKS_DIR/../.." && pwd)}"
CONFIG_PATH="$PROJECT_DIR/.claude/hooks-config.json"
PATTERNS_PATH="$HOOKS_DIR/patterns/block-dangerous-commands.json"
HOOK_NAME="block-dangerous-commands"

allow() { echo '{}'; exit 0; }

# shellcheck disable=SC1091
. "$HOOKS_DIR/lib/config.sh" || allow
# shellcheck disable=SC1091
. "$HOOKS_DIR/lib/log.sh" || allow
# shellcheck disable=SC1091
. "$HOOKS_DIR/lib/regex.sh" || allow

hooks_config_load "$CONFIG_PATH"

THRESHOLD=2
case "$CFG_SAFETY_LEVEL" in
  critical) THRESHOLD=1 ;;
  high)     THRESHOLD=2 ;;
  strict)   THRESHOLD=3 ;;
esac

INPUT=$(cat) || allow
TOOL_NAME=$(printf '%s' "$INPUT" | jq -r '.tool_name // empty' 2>/dev/null) || allow
[ "$TOOL_NAME" = "Bash" ] || allow

CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null) || allow
[ -n "$CMD" ] || allow

SID=$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
PMODE=$(printf '%s' "$INPUT" | jq -r '.permission_mode // empty' 2>/dev/null)

# Allowlist check
if [ -n "$CFG_ALLOWLIST_CMDS" ]; then
  while IFS= read -r allow_pat; do
    [ -z "$allow_pat" ] && continue
    if [[ "$CMD" =~ $allow_pat ]] 2>/dev/null; then
      allow
    fi
  done <<< "$CFG_ALLOWLIST_CMDS"
fi

PATTERNS=$(jq -c '.patterns[]' "$PATTERNS_PATH" 2>/dev/null) || allow

while IFS= read -r pline; do
  [ -z "$pline" ] && continue

  js_only=$(printf '%s' "$pline" | jq -r '.js_only // false' 2>/dev/null)
  [ "$js_only" = "true" ] && continue

  p_id=$(printf     '%s' "$pline" | jq -r '.id'             2>/dev/null)
  p_level=$(printf  '%s' "$pline" | jq -r '.level'          2>/dev/null)
  p_regex=$(printf  '%s' "$pline" | jq -r '.regex'          2>/dev/null)
  p_reason=$(printf '%s' "$pline" | jq -r '.reason'         2>/dev/null)
  p_flags=$(printf  '%s' "$pline" | jq -r '.flags // empty' 2>/dev/null)

  case "$p_level" in
    critical) plvl=1 ;;
    high)     plvl=2 ;;
    strict)   plvl=3 ;;
    *)        plvl=99 ;;
  esac
  [ "$plvl" -le "$THRESHOLD" ] || continue

  if [[ "$p_flags" == *i* ]]; then
    shopt -s nocasematch
  else
    shopt -u nocasematch
  fi

  posix_regex=$(hooks_to_posix_ere "$p_regex")

  if [[ "$CMD" =~ $posix_regex ]] 2>/dev/null; then
    shopt -u nocasematch
    PAYLOAD=$(jq -n -c \
      --arg hook "$HOOK_NAME" \
      --arg event "BLOCKED" \
      --arg pid "$p_id" \
      --arg level "$p_level" \
      --arg cmd "${CMD:0:200}" \
      --arg sid "$SID" \
      --arg cwd "$CWD" \
      --arg pmode "$PMODE" \
      '{hook:$hook,event:$event,pattern_id:$pid,level:$level,cmd:$cmd,session_id:$sid,cwd:$cwd,permission_mode:$pmode}' 2>/dev/null) || PAYLOAD='{}'
    hooks_log "$CFG_LOG_DIR" "$PAYLOAD"

    EMOJI=""
    case "$p_level" in
      critical) EMOJI="🚨" ;;
      high)     EMOJI="⛔" ;;
      strict)   EMOJI="⚠️" ;;
    esac
    jq -n -c \
      --arg event "PreToolUse" \
      --arg reason "$EMOJI [$p_id] $p_reason" \
      '{hookSpecificOutput:{hookEventName:$event, permissionDecision:"deny", permissionDecisionReason:$reason}}'
    exit 0
  fi
  shopt -u nocasematch
done <<< "$PATTERNS"

allow
