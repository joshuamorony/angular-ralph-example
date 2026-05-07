#!/usr/bin/env bash
# protect-secrets — bash fallback. Mirrors JS impl; fails-open on errors.

HOOKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$HOOKS_DIR/../.." && pwd)}"
CONFIG_PATH="$PROJECT_DIR/.claude/hooks-config.json"
PATTERNS_PATH="$HOOKS_DIR/patterns/protect-secrets.json"
HOOK_NAME="protect-secrets"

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
case "$TOOL_NAME" in
  Read|Edit|Write|Bash) : ;;
  *) allow ;;
esac

# Extract target (file_path or command)
if [ "$TOOL_NAME" = "Bash" ]; then
  TARGET=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)
  ACTION="execute"
  PATTERN_GROUP="bash_patterns"
else
  TARGET=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
  case "$TOOL_NAME" in
    Read)  ACTION="read" ;;
    Edit)  ACTION="modify" ;;
    Write) ACTION="write to" ;;
  esac
  PATTERN_GROUP="sensitive_files"
fi
[ -n "$TARGET" ] || allow

SID=$(printf '%s'   "$INPUT" | jq -r '.session_id // empty'      2>/dev/null)
CWD=$(printf '%s'   "$INPUT" | jq -r '.cwd // empty'             2>/dev/null)
PMODE=$(printf '%s' "$INPUT" | jq -r '.permission_mode // empty' 2>/dev/null)

# Allowlist (hook-bundled + user-configured)
ALLOW_ENTRIES=$(jq -c '.allowlist[]' "$PATTERNS_PATH" 2>/dev/null) || allow
while IFS= read -r aline; do
  [ -z "$aline" ] && continue
  a_regex=$(printf '%s' "$aline" | jq -r '.regex'          2>/dev/null)
  a_flags=$(printf '%s' "$aline" | jq -r '.flags // empty' 2>/dev/null)
  a_posix=$(hooks_to_posix_ere "$a_regex")
  if [[ "$a_flags" == *i* ]]; then shopt -s nocasematch; else shopt -u nocasematch; fi
  if [[ "$TARGET" =~ $a_posix ]] 2>/dev/null; then
    shopt -u nocasematch
    allow
  fi
  shopt -u nocasematch
done <<< "$ALLOW_ENTRIES"

# User-configured allowlist files
if [ -n "$CFG_ALLOWLIST_FILES" ]; then
  while IFS= read -r upat; do
    [ -z "$upat" ] && continue
    if [[ "$TARGET" =~ $upat ]] 2>/dev/null; then
      allow
    fi
  done <<< "$CFG_ALLOWLIST_FILES"
fi

# Pattern iteration
PATTERNS=$(jq -c ".${PATTERN_GROUP}[]" "$PATTERNS_PATH" 2>/dev/null) || allow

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

  posix_regex=$(hooks_to_posix_ere "$p_regex")
  if [[ "$p_flags" == *i* ]]; then shopt -s nocasematch; else shopt -u nocasematch; fi

  if [[ "$TARGET" =~ $posix_regex ]] 2>/dev/null; then
    shopt -u nocasematch
    PAYLOAD=$(jq -n -c \
      --arg hook "$HOOK_NAME" --arg event "BLOCKED" \
      --arg pid "$p_id" --arg level "$p_level" \
      --arg tool "$TOOL_NAME" --arg target "${TARGET:0:200}" \
      --arg sid "$SID" --arg cwd "$CWD" --arg pmode "$PMODE" \
      '{hook:$hook,event:$event,pattern_id:$pid,level:$level,tool:$tool,target:$target,session_id:$sid,cwd:$cwd,permission_mode:$pmode}' 2>/dev/null) || PAYLOAD='{}'
    hooks_log "$CFG_LOG_DIR" "$PAYLOAD"

    EMOJI=""
    case "$p_level" in
      critical) EMOJI="🔐" ;;
      high)     EMOJI="🛡️" ;;
      strict)   EMOJI="⚠️" ;;
    esac
    jq -n -c \
      --arg event "PreToolUse" \
      --arg reason "$EMOJI [$p_id] Cannot $ACTION: $p_reason" \
      '{hookSpecificOutput:{hookEventName:$event, permissionDecision:"deny", permissionDecisionReason:$reason}}'
    exit 0
  fi
  shopt -u nocasematch
done <<< "$PATTERNS"

allow
