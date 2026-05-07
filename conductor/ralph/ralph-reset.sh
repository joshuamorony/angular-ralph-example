#!/bin/bash

# =============================================================================
# Ralph Reset - Force state back to a clean default
# =============================================================================
# Removes Ralph's working memory (state.json, summary.md, stop file) and the
# current-track worktree, so the next ralph.sh / ralph-once.sh run picks up
# the next [ ] track from tracks.md without going through stale-state
# recovery cycles.
#
# Does NOT touch:
#   - tracks.md, conductor/tracks/<id>/spec.md, plan.md
#   - any source code, branches, or open PRs
#   - worktrees for tracks other than the one in state.json
#
# Usage:
#   ./ralph-reset.sh            # Show plan, prompt for confirmation
#   ./ralph-reset.sh --yes      # Skip confirmation
#   ./ralph-reset.sh --help
# =============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RALPH_DIR="$SCRIPT_DIR"
STATE_FILE="$RALPH_DIR/state.json"
SUMMARY_FILE="$RALPH_DIR/summary.md"
STOP_FILE="$RALPH_DIR/stop"
WORKTREE_BASE="$(cd "$SCRIPT_DIR/../.." && cd .. && pwd)/angular-ralph-example-worktrees"

YES=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes | -y)
      YES=true
      shift
      ;;
    --help | -h)
      cat <<USAGE
Ralph Reset - Force state back to a clean default

Usage:
  $(basename "$0") [--yes]

Removes (if present):
  - $STATE_FILE
  - $SUMMARY_FILE
  - $STOP_FILE
  - The worktree for the current track under $WORKTREE_BASE

Does NOT touch tracks.md, plan.md, source code, branches, or PRs.

Flags:
  -y, --yes    Skip the confirmation prompt
  -h, --help   Show this help
USAGE
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Use --help for usage." >&2
      exit 2
      ;;
  esac
done

cd "$PROJECT_ROOT"

# -----------------------------------------------------------------------------
# Determine current track from state.json (if any)
# -----------------------------------------------------------------------------
TRACK_ID=""
if [ -f "$STATE_FILE" ] && command -v jq >/dev/null 2>&1; then
  TRACK_ID=$(jq -r '.track_id // empty' "$STATE_FILE" 2>/dev/null) || TRACK_ID=""
fi

WORKTREE_PATH=""
if [ -n "$TRACK_ID" ]; then
  if [[ ! "$TRACK_ID" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "ERROR: state.json has an invalid track_id: $TRACK_ID" >&2
    echo "  Refusing to derive a path from it. Inspect/delete state.json by hand." >&2
    exit 1
  fi
  WORKTREE_PATH="$WORKTREE_BASE/$TRACK_ID"
fi

# -----------------------------------------------------------------------------
# Plan
# -----------------------------------------------------------------------------
echo "=== Ralph Reset ==="
echo "Project root:  $PROJECT_ROOT"
echo "Current track: ${TRACK_ID:-<none>}"
echo ""
echo "Will remove (if present):"
to_remove=0
if [ -f "$STATE_FILE" ]; then
  echo "  - $STATE_FILE"
  to_remove=$((to_remove + 1))
fi
if [ -f "$SUMMARY_FILE" ]; then
  echo "  - $SUMMARY_FILE"
  to_remove=$((to_remove + 1))
fi
if [ -f "$STOP_FILE" ]; then
  echo "  - $STOP_FILE"
  to_remove=$((to_remove + 1))
fi
if [ -n "$WORKTREE_PATH" ] && { [ -d "$WORKTREE_PATH" ] || git worktree list 2>/dev/null | grep -q "$WORKTREE_PATH"; }; then
  echo "  - worktree $WORKTREE_PATH"
  to_remove=$((to_remove + 1))
fi
if [ "$to_remove" -eq 0 ]; then
  echo "  (nothing — Ralph state is already clean)"
  exit 0
fi
echo ""

# -----------------------------------------------------------------------------
# Confirm
# -----------------------------------------------------------------------------
if [ "$YES" != "true" ]; then
  printf "Proceed? [y/N] "
  read -r ans
  case "$ans" in
    y | Y | yes | YES) ;;
    *)
      echo "Aborted."
      exit 1
      ;;
  esac
fi

# -----------------------------------------------------------------------------
# Apply
# -----------------------------------------------------------------------------
if [ -n "$WORKTREE_PATH" ]; then
  if git worktree list 2>/dev/null | grep -q "$WORKTREE_PATH"; then
    echo "Removing worktree (git): $WORKTREE_PATH"
    git worktree remove "$WORKTREE_PATH" --force 2>/dev/null || true
  fi
  if [ -d "$WORKTREE_PATH" ]; then
    echo "Removing worktree dir:   $WORKTREE_PATH"
    rm -rf "$WORKTREE_PATH"
  fi
fi

git worktree prune 2>/dev/null || true

if [ -f "$STATE_FILE" ]; then
  rm -f "$STATE_FILE"
  echo "Deleted: state.json"
fi
if [ -f "$SUMMARY_FILE" ]; then
  rm -f "$SUMMARY_FILE"
  echo "Deleted: summary.md"
fi
if [ -f "$STOP_FILE" ]; then
  rm -f "$STOP_FILE"
  echo "Deleted: stop"
fi

echo ""
echo "Ralph state reset. Next run will pick up the next [ ] track from tracks.md."
