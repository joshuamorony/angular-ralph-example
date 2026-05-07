#!/usr/bin/env bash
# Best-effort JSONL logger for bash hook fallbacks.
#
# Usage: hooks_log <log_dir> <json_payload>
# Appends one line to <log_dir>/<YYYY-MM-DD>.jsonl, merging a `ts` field.
# Silent on any failure — logging must never break the hook.

hooks_log() {
  local dir="$1"
  local payload="$2"
  [ -n "$dir" ] || return 0
  [ -n "$payload" ] || return 0
  mkdir -p "$dir" 2>/dev/null || return 0
  local day ts file
  day=$(date -u +%Y-%m-%d 2>/dev/null) || return 0
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || return 0
  file="$dir/$day.jsonl"
  printf '%s\n' "$payload" | jq -c --arg ts "$ts" '. + {ts: $ts}' >> "$file" 2>/dev/null || true
}
