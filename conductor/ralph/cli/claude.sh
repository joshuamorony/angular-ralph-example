# Ralph CLI adapter: Anthropic Claude Code (`claude`)
#
# Reads from .ralph-init.json:
#   .agent.claude.model   — model ID (default: claude-opus-4-6)
#   .agent.claude.effort  — low|medium|high|max (default: max). Empty
#                           string disables the --effort flag.
#
# Output: streams JSONL, parses out assistant text, writes plain text
# to stdout for the wrapper to tee.

CLI_BINARY="claude"

cli_check() {
  if ! command -v "$CLI_BINARY" >/dev/null 2>&1; then
    echo "ERROR: Claude CLI ('$CLI_BINARY') not found on PATH." >&2
    echo "       Install: https://docs.anthropic.com/en/docs/claude-code" >&2
    return 1
  fi
}

# Read this adapter's config from .ralph-init.json (with sane fallbacks).
_claude_config() {
  local init_json="$PROJECT_ROOT/.ralph-init.json"
  if [ -f "$init_json" ] && command -v jq >/dev/null 2>&1; then
    CLAUDE_MODEL=$(jq -r '.agent.claude.model // "claude-opus-4-6"' "$init_json" 2>/dev/null)
    CLAUDE_EFFORT=$(jq -r '.agent.claude.effort // "max"' "$init_json" 2>/dev/null)
    # Treat literal "null" (jq's stringification of missing values) as empty.
    [ "$CLAUDE_MODEL" = "null" ]  && CLAUDE_MODEL="claude-opus-4-6"
    [ "$CLAUDE_EFFORT" = "null" ] && CLAUDE_EFFORT=""
  else
    CLAUDE_MODEL="claude-opus-4-6"
    CLAUDE_EFFORT="max"
  fi
}

cli_invoke() {
  local cwd="$1" prompt_file="$2"
  _claude_config
  local effort_args=()
  [ -n "$CLAUDE_EFFORT" ] && effort_args=(--effort "$CLAUDE_EFFORT")

  # Stream JSONL, extract assistant text via jq, emit plain text to stdout.
  (
    cd "$cwd" && \
    claude --model "$CLAUDE_MODEL" "${effort_args[@]}" \
      -p "RALPH_WORKER_MODE=true

$(cat "$prompt_file")" \
      --verbose --output-format stream-json 2>&1
  ) | while IFS= read -r line; do
    text=$(echo "$line" | jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text // empty' 2>/dev/null) || true
    [ -n "$text" ] && echo "$text"
  done
}
