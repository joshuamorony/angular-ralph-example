# Ralph CLI adapter: OpenAI Codex (`codex`)
#
# !!! SKELETON — exact flags may need adjustment based on your installed
#     codex version. The current invocation pattern below targets the
#     public OpenAI Codex CLI. If your version differs, update the
#     `codex …` line in cli_invoke() and report back what worked. !!!
#
# Reads from .ralph-init.json:
#   .agent.codex.model            — model ID (default: o3)
#   .agent.codex.reasoning_effort — low|medium|high (default: high).
#                                   Empty string omits the flag.
#
# Output: plain text streaming, passed through to stdout.

CLI_BINARY="codex"

cli_check() {
  if ! command -v "$CLI_BINARY" >/dev/null 2>&1; then
    echo "ERROR: Codex CLI ('$CLI_BINARY') not found on PATH." >&2
    echo "       Install: https://github.com/openai/codex" >&2
    return 1
  fi
}

_codex_config() {
  local init_json="$PROJECT_ROOT/.ralph-init.json"
  if [ -f "$init_json" ] && command -v jq >/dev/null 2>&1; then
    CODEX_MODEL=$(jq -r '.agent.codex.model // "o3"' "$init_json" 2>/dev/null)
    CODEX_REASONING=$(jq -r '.agent.codex.reasoning_effort // "high"' "$init_json" 2>/dev/null)
    [ "$CODEX_MODEL" = "null" ]     && CODEX_MODEL="o3"
    [ "$CODEX_REASONING" = "null" ] && CODEX_REASONING=""
  else
    CODEX_MODEL="o3"
    CODEX_REASONING="high"
  fi
}

cli_invoke() {
  local cwd="$1" prompt_file="$2"
  _codex_config
  local reasoning_args=()
  [ -n "$CODEX_REASONING" ] && reasoning_args=(--config "model_reasoning_effort=$CODEX_REASONING")

  # Public Codex CLI: `codex exec` runs non-interactively.
  # If your version uses a different subcommand or flags, edit here.
  (
    cd "$cwd" && \
    codex exec --model "$CODEX_MODEL" "${reasoning_args[@]}" \
      --skip-git-repo-check \
      "RALPH_WORKER_MODE=true

$(cat "$prompt_file")" 2>&1
  )
}
