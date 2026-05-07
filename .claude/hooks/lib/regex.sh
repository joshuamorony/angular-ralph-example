#!/usr/bin/env bash
# Shared regex utilities for bash hook fallbacks.
#
# Usage: source this file then call `hooks_to_posix_ere <js_regex>` to get a
# best-effort POSIX ERE equivalent on stdout. Patterns using features POSIX
# ERE can't express (lookaheads, lookbehinds) should be marked `js_only: true`
# in the patterns JSON and skipped by the caller — this helper does not
# detect them.
#
# Translations applied:
#   \b        → (empty)        drops word-boundary anchors (lenient)
#   \s        → [[:space:]]
#   \w        → [[:alnum:]_]
#   \d        → [[:digit:]]
#   (?:...)   → (...)          non-capturing groups become capturing

hooks_to_posix_ere() {
  printf '%s' "$1" | sed -E 's/\\b//g; s/\\s/[[:space:]]/g; s/\\w/[[:alnum:]_]/g; s/\\d/[[:digit:]]/g; s/\(\?:/\(/g'
}
