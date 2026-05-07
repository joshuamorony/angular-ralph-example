# Ralph CLI adapter: OpenCode (`opencode`)
#
# Reads from .ralph-init.json:
#   .agent.opencode.model — model ID (default: anthropic/claude-opus-4-6)
#
# Output: plain text streaming, passed through to stdout.

CLI_BINARY="opencode"

cli_check() {
  if ! command -v "$CLI_BINARY" >/dev/null 2>&1; then
    echo "ERROR: OpenCode CLI ('$CLI_BINARY') not found on PATH." >&2
    echo "       Install via your package manager or from https://opencode.ai" >&2
    return 1
  fi
}

_opencode_config() {
  local init_json="$PROJECT_ROOT/.ralph-init.json"
  if [ -f "$init_json" ] && command -v jq >/dev/null 2>&1; then
    OPENCODE_MODEL=$(jq -r '.agent.opencode.model // "anthropic/claude-opus-4-6"' "$init_json" 2>/dev/null)
    [ "$OPENCODE_MODEL" = "null" ] && OPENCODE_MODEL="anthropic/claude-opus-4-6"
  else
    OPENCODE_MODEL="anthropic/claude-opus-4-6"
  fi
}

cli_invoke() {
  local cwd="$1" prompt_file="$2"
  _opencode_config
  (
    cd "$cwd" && \
    opencode run --model "$OPENCODE_MODEL" "RALPH_WORKER_MODE=true

$(cat "$prompt_file")" 2>&1
  )
}
