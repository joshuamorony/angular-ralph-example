#!/usr/bin/env bash
# block-main-commits — bash fallback. Fails-open on errors.

HOOKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$HOOKS_DIR/../.." && pwd)}"
CONFIG_PATH="$PROJECT_DIR/.claude/hooks-config.json"
PATTERNS_PATH="$HOOKS_DIR/patterns/block-main-commits.json"
HOOK_NAME="block-main-commits"
EMOJI="🚫"

allow() { echo '{}'; exit 0; }

# shellcheck disable=SC1091
. "$HOOKS_DIR/lib/config.sh" || allow
# shellcheck disable=SC1091
. "$HOOKS_DIR/lib/log.sh" || allow
# shellcheck disable=SC1091
. "$HOOKS_DIR/lib/regex.sh" || allow

hooks_config_load "$CONFIG_PATH"

INPUT=$(cat) || allow
TOOL_NAME=$(printf '%s' "$INPUT" | jq -r '.tool_name // empty' 2>/dev/null) || allow
[ "$TOOL_NAME" = "Bash" ] || allow

CMD=$(printf '%s'   "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null) || allow
[ -n "$CMD" ] || allow
SID=$(printf '%s'   "$INPUT" | jq -r '.session_id // empty'      2>/dev/null)
CWD=$(printf '%s'   "$INPUT" | jq -r '.cwd // empty'             2>/dev/null)
PMODE=$(printf '%s' "$INPUT" | jq -r '.permission_mode // empty' 2>/dev/null)
[ -n "$CWD" ] || CWD="$PROJECT_DIR"

# Load patterns + protected branches
PROTECTED=$(jq -r '(.protected_branches // ["main","master"]) | .[]' "$PATTERNS_PATH" 2>/dev/null) || allow
PATTERNS=$(jq -c '.patterns[]' "$PATTERNS_PATH" 2>/dev/null) || allow

# Find first matching pattern (without branch check yet)
HIT_ID=""
HIT_REASON=""
while IFS= read -r pline; do
  [ -z "$pline" ] && continue
  p_id=$(printf    '%s' "$pline" | jq -r '.id'             2>/dev/null)
  p_regex=$(printf '%s' "$pline" | jq -r '.regex'          2>/dev/null)
  p_reason=$(printf '%s' "$pline" | jq -r '.reason'        2>/dev/null)
  p_flags=$(printf  '%s' "$pline" | jq -r '.flags // empty' 2>/dev/null)
  posix_regex=$(hooks_to_posix_ere "$p_regex")
  if [[ "$p_flags" == *i* ]]; then shopt -s nocasematch; else shopt -u nocasematch; fi
  if [[ "$CMD" =~ $posix_regex ]] 2>/dev/null; then
    shopt -u nocasematch
    HIT_ID="$p_id"
    HIT_REASON="$p_reason"
    break
  fi
  shopt -u nocasematch
done <<< "$PATTERNS"

[ -n "$HIT_ID" ] || allow

# Check current branch
BRANCH=$(git -C "$CWD" branch --show-current 2>/dev/null) || allow
[ -n "$BRANCH" ] || allow

# Match protected?
IS_PROTECTED=0
while IFS= read -r pb; do
  [ -z "$pb" ] && continue
  [ "$BRANCH" = "$pb" ] && { IS_PROTECTED=1; break; }
done <<< "$PROTECTED"
[ "$IS_PROTECTED" = "1" ] || allow

PAYLOAD=$(jq -n -c \
  --arg hook "$HOOK_NAME" --arg event "BLOCKED" \
  --arg pid "$HIT_ID" --arg branch "$BRANCH" \
  --arg cmd "${CMD:0:200}" \
  --arg sid "$SID" --arg cwd "$CWD" --arg pmode "$PMODE" \
  '{hook:$hook,event:$event,pattern_id:$pid,branch:$branch,cmd:$cmd,session_id:$sid,cwd:$cwd,permission_mode:$pmode}' 2>/dev/null) || PAYLOAD='{}'
hooks_log "$CFG_LOG_DIR" "$PAYLOAD"

jq -n -c \
  --arg event "PreToolUse" \
  --arg reason "$EMOJI [$HIT_ID] $HIT_REASON (current branch: $BRANCH)" \
  '{hookSpecificOutput:{hookEventName:$event, permissionDecision:"deny", permissionDecisionReason:$reason}}'
