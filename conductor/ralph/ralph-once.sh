#!/bin/bash

# =============================================================================
# Ralph-Once Mode - Interactive Single-Iteration Execution
# =============================================================================
# Runs the agent once (no loop) for interactive use.
# Handles PR feedback loop: checks for LGTM/feedback before starting new work.
#
# Usage:
#   ./ralph-once.sh               # Auto-detect track
#   ./ralph-once.sh --track <id>  # Target specific track
#
# Behavior:
#   1. Checks for open PRs from previous phases
#   2. If LGTM comment found from the project owner (configured via .ralph-init.json) -> merge PR, continue to next phase
#   3. If feedback found -> address it, push, exit (wait for re-review)
#   4. If no review yet -> skip, work on another phase
#   5. Completes one phase, creates PR, exits
#
# Exit Codes:
#   0 - Success (phase complete, feedback addressed, or awaiting review)
#   1 - Blocked (all remaining phases blocked)
#   3 - Fatal error
# =============================================================================

set -e

# =============================================================================
# Configuration
# =============================================================================

GITHUB_USERNAME="joshuamorony"
AGENT_CLI="claude" # See conductor/ralph/cli/ for available adapters.

# Worktree configuration - agents work in isolated worktrees
WORKTREE_BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && cd .. && pwd)/angular-ralph-example-worktrees"

# =============================================================================
# Paths (relative to script location)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RALPH_DIR="$SCRIPT_DIR"
STATE_FILE="$RALPH_DIR/state.json"
SUMMARY_FILE="$RALPH_DIR/summary.md"
PROMPT_FILE="$RALPH_DIR/prompt.md"

# =============================================================================
# Runtime config overrides (.ralph-init.json)
# =============================================================================
# Lets you tweak runtime behavior without re-running init.sh. Hardcoded
# defaults above are used when the file or any individual key is missing.
INIT_JSON="$PROJECT_ROOT/.ralph-init.json"
if [ -f "$INIT_JSON" ] && command -v jq >/dev/null 2>&1; then
  _override() {
    local var="$1" key="$2"
    local val
    val=$(jq -r "$key // empty" "$INIT_JSON" 2>/dev/null) || return 0
    [ -n "$val" ] && [ "$val" != "null" ] && printf -v "$var" '%s' "$val"
  }
  _override GITHUB_USERNAME '.github.username'
  _override AGENT_CLI       '.agent.cli'
  unset -f _override
fi

# Export so the worker agent's bash subshell can read $GITHUB_USERNAME
# (used for LGTM detection in prompt.md) instead of having a per-developer
# username baked into the committed prompt. Also export PROJECT_ROOT so
# the CLI adapter (sourced below) can read .ralph-init.json from there.
export GITHUB_USERNAME
export PROJECT_ROOT

# =============================================================================
# Load CLI adapter
# =============================================================================
# Each cli/<name>.sh defines cli_check + cli_invoke. See cli/README.md.
CLI_ADAPTER="$SCRIPT_DIR/cli/$AGENT_CLI.sh"
if [ ! -f "$CLI_ADAPTER" ]; then
  echo "ERROR: no CLI adapter for '$AGENT_CLI' at $CLI_ADAPTER" >&2
  echo "       Available adapters:" >&2
  for a in "$SCRIPT_DIR"/cli/*.sh; do
    echo "         - $(basename "$a" .sh)" >&2
  done
  exit 3
fi
# shellcheck disable=SC1090
. "$CLI_ADAPTER"

# =============================================================================
# Argument Parsing
# =============================================================================

TRACK=""

while [[ $# -gt 0 ]]; do
  case $1 in
  --track)
    TRACK="$2"
    shift 2
    ;;
  --help | -h)
    echo "Ralph-Once Mode - Interactive Single-Iteration Execution"
    echo ""
    echo "Usage:"
    echo "  ./ralph-once.sh               # Auto-detect track"
    echo "  ./ralph-once.sh --track <id>  # Target specific track"
    echo ""
    echo "Behavior:"
    echo "  - Checks for open PRs and handles feedback loop"
    echo "  - LGTM from $GITHUB_USERNAME -> merge PR, continue"
    echo "  - Feedback found -> address it, push, exit"
    echo "  - No review -> work on another phase"
    echo ""
    echo "Exit Codes:"
    echo "  0 - Success"
    echo "  1 - Blocked"
    echo "  3 - Fatal error"
    exit 0
    ;;
  *)
    echo "Unknown option: $1"
    echo "Use --help for usage information"
    exit 3
    ;;
  esac
done

# =============================================================================
# Pre-flight Checks
# =============================================================================

cd "$PROJECT_ROOT"

echo "=== Ralph-Once Mode ==="
echo "CLI: $AGENT_CLI"
echo "Track: ${TRACK:-auto-detect}"
echo "Project root: $PROJECT_ROOT"
echo ""

# Check that prompt file exists
if [ ! -f "$PROMPT_FILE" ]; then
  echo "ERROR: Prompt file not found at $PROMPT_FILE"
  exit 3
fi

# Verify the selected CLI adapter is satisfied (binary on PATH, etc.)
cli_check || exit 3

# Check that gh CLI is available (needed for PR operations)
if ! command -v "gh" &>/dev/null; then
  echo "ERROR: GitHub CLI (gh) not found"
  echo "Please install it: https://cli.github.com/"
  exit 3
fi

# Prune any stale worktrees at startup
echo "Pruning stale worktrees..."
git worktree prune 2>/dev/null || true

# =============================================================================
# Worktree Helper Functions
# =============================================================================

# Get track ID from state.json or argument
get_track_id() {
  if [ -n "$TRACK" ]; then
    echo "$TRACK"
  elif [ -f "$STATE_FILE" ]; then
    jq -r '.track_id // empty' "$STATE_FILE"
  fi
}

# Validate a track_id is safe to use in path construction.
# Allows letters, digits, underscores, and hyphens — matches the documented
# track-id format (e.g. feature_name_20260101). Prevents `../` traversal
# from a malformed state.json reaching `git worktree remove`.
validate_track_id() {
  local track_id="$1"
  if [[ ! "$track_id" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "ERROR: invalid track_id (must match ^[A-Za-z0-9_-]+\$): $track_id" >&2
    return 1
  fi
  return 0
}

# Get worktree path for a track
get_worktree_path() {
  local track_id="$1"
  if [ -n "$track_id" ]; then
    validate_track_id "$track_id" || return 1
    echo "$WORKTREE_BASE/$track_id"
  fi
}

# Check if worktree exists for track
worktree_exists() {
  local track_id="$1"
  local worktree_path
  worktree_path=$(get_worktree_path "$track_id")

  if [ -z "$worktree_path" ]; then
    return 1
  fi

  # Check if it's a valid git worktree
  if git worktree list 2>/dev/null | grep -q "$worktree_path"; then
    return 0
  fi
  return 1
}

# Get the CWD for agent execution
# Returns worktree path if exists, otherwise PROJECT_ROOT for initial detection
get_agent_cwd() {
  local track_id
  track_id=$(get_track_id)

  # First check if state.json has worktree_path set
  if [ -f "$STATE_FILE" ]; then
    local stored_path
    stored_path=$(jq -r '.worktree_path // empty' "$STATE_FILE")
    if [ -n "$stored_path" ] && [ -d "$stored_path" ]; then
      echo "$stored_path"
      return
    fi
  fi

  # Check if worktree exists for track
  if [ -n "$track_id" ] && worktree_exists "$track_id"; then
    get_worktree_path "$track_id"
    return
  fi

  # Default to PROJECT_ROOT for initial track detection
  echo "$PROJECT_ROOT"
}

# =============================================================================
# Initialize/Update State
# =============================================================================

if [ -f "$STATE_FILE" ]; then
  # Check for "all complete" state with new tracks available
  # This happens when ALL_COMPLETE was signaled but new tracks were added to tracks.md
  PREV_TERMINATION=$(jq -r '.termination // empty' "$STATE_FILE")
  if [ "$PREV_TERMINATION" = "success" ]; then
    TRACKS_FILE="$PROJECT_ROOT/conductor/tracks.md"
    if [ -f "$TRACKS_FILE" ]; then
      # Check if there are any incomplete tracks (marked with [ ])
      if grep -q "^## \[ \] Track:" "$TRACKS_FILE" 2>/dev/null; then
        echo "Detected new tracks available after previous ALL_COMPLETE."
        echo "Resetting state for fresh start..."

        # Reset state.json for fresh start
        TMP_FILE=$(mktemp)
        jq --arg track "$TRACK" '{
          mode: "ralph-once",
          requested_track: (if $track == "" then null else $track end),
          started_at: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
          last_updated: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
          termination: null,
          termination_reason: null,
          worktree_path: null,
          track_id: null,
          phases: {},
          current_phase: null,
          session_log: []
        }' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
        echo "State reset. Will detect new track from tracks.md."
        echo ""
      fi
    fi
  else
    # Update existing state with mode
    TMP_FILE=$(mktemp)
    jq --arg track "$TRACK" '
          .mode = "ralph-once" |
          .requested_track = (if $track == "" then null else $track end) |
          .termination = null |
          .termination_reason = null
      ' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
  fi
else
  # Create minimal state for agent to read
  cat >"$STATE_FILE" <<EOF
{
    "mode": "ralph-once",
    "requested_track": $([ -n "$TRACK" ] && echo "\"$TRACK\"" || echo "null"),
    "started_at": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
    "last_updated": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
    "termination": null,
    "termination_reason": null,
    "worktree_path": null,
    "phases": {},
    "current_phase": null,
    "session_log": []
}
EOF
fi

# =============================================================================
# Run Agent (Single Iteration)
# =============================================================================

echo "Starting Ralph-Once at $(date)"
echo "=========================================="
echo ""

# Determine the working directory for the agent
AGENT_CWD=$(get_agent_cwd)
echo "Agent CWD: $AGENT_CWD"
echo ""
echo "Running agent..."

# Run agent for one iteration. Adapter handles CLI-specific invocation.
cli_invoke "$AGENT_CWD" "$PROMPT_FILE" || true

# =============================================================================
# Handle Result
# =============================================================================

echo ""
echo "=========================================="
echo "Agent iteration complete."
echo ""

if [ -f "$STATE_FILE" ]; then
  TERMINATION=$(jq -r '.termination // empty' "$STATE_FILE")

  if [ -n "$TERMINATION" ]; then
    echo "Result: $TERMINATION"

    case "$TERMINATION" in
    success)
      echo "All phases complete!"
      EXIT_CODE=0
      ;;
    phase_complete)
      echo "Phase completed. PR created and ready for review."
      EXIT_CODE=0
      ;;
    feedback_addressed)
      echo "PR feedback addressed. Awaiting re-review."
      EXIT_CODE=0
      ;;
    awaiting_review)
      echo "Waiting for PR review. No other work available."
      EXIT_CODE=0
      ;;
    blocked)
      echo "All remaining phases are blocked."
      REASON=$(jq -r '.termination_reason // "No reason provided"' "$STATE_FILE")
      echo "Reason: $REASON"
      EXIT_CODE=1
      ;;
    error)
      echo "Error occurred."
      REASON=$(jq -r '.termination_reason // "No reason provided"' "$STATE_FILE")
      echo "Reason: $REASON"
      EXIT_CODE=3
      ;;
    *)
      echo "Status: $TERMINATION"
      EXIT_CODE=0
      ;;
    esac
  else
    echo "No termination signal found. Agent may have exited unexpectedly."
    EXIT_CODE=0
  fi
else
  echo "No state file found. Agent may have exited unexpectedly."
  EXIT_CODE=3
fi

# =============================================================================
# Display Summary
# =============================================================================

if [ -f "$SUMMARY_FILE" ]; then
  echo ""
  echo "=== Summary ==="
  cat "$SUMMARY_FILE"
fi

echo ""
echo "=========================================="
echo "Ralph-Once finished at $(date)"

exit $EXIT_CODE
