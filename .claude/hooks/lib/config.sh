#!/usr/bin/env bash
# Shared config loader for bash hook fallbacks.
#
# Usage: source this file then call `hooks_config_load /path/to/hooks-config.json`
# Sets:
#   CFG_SAFETY_LEVEL        - one of critical|high|strict (default: high)
#   CFG_LOG_DIR             - directory for JSONL logs (default: ~/.claude/hooks-logs)
#   CFG_ALLOWLIST_FILES     - newline-separated regex list for protect-secrets
#   CFG_ALLOWLIST_CMDS      - newline-separated regex list for block-dangerous-commands
#
# Fail-open: missing/malformed config yields defaults so a misconfigured hook
# never bricks a Claude Code session.

hooks_config_load() {
  local cfg="$1"

  CFG_SAFETY_LEVEL="high"
  CFG_LOG_DIR="$HOME/.claude/hooks-logs"
  CFG_ALLOWLIST_FILES=""
  CFG_ALLOWLIST_CMDS=""

  [ -f "$cfg" ] || return 0
  jq -e . "$cfg" >/dev/null 2>&1 || return 0

  local sl
  sl=$(jq -r '.safety_level // empty' "$cfg" 2>/dev/null)
  case "$sl" in
    critical|high|strict) CFG_SAFETY_LEVEL="$sl" ;;
  esac

  local ld
  ld=$(jq -r '.log_dir // empty' "$cfg" 2>/dev/null)
  if [ -n "$ld" ]; then
    case "$ld" in
      "~") ld="$HOME" ;;
      "~/"*) ld="$HOME/${ld#"~/"}" ;;
    esac
    CFG_LOG_DIR="$ld"
  fi

  CFG_ALLOWLIST_FILES=$(jq -r '(.allowlist.files // []) | .[]' "$cfg" 2>/dev/null || true)
  CFG_ALLOWLIST_CMDS=$(jq -r '(.allowlist.command_patterns // []) | .[]' "$cfg" 2>/dev/null || true)
}
