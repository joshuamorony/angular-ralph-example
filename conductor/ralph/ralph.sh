#!/bin/bash

# =============================================================================
# Ralph Mode - Autonomous Phase Execution
# =============================================================================
# Runs the agent in a loop to complete track phases autonomously.
# Creates PRs for each phase without waiting for merges.
#
# Usage:
#   ./ralph.sh                    # Continuous mode, auto-detect track
#   ./ralph.sh --single           # Complete one phase then stop
#   ./ralph.sh --track <id>       # Target specific track
#   ./ralph.sh --stop             # Send graceful shutdown signal
#
# Exit Codes:
#   0 - Success (all phases complete, or single phase in single mode, or stopped)
#   1 - Blocked (all remaining phases blocked)
#   2 - Timeout (8-hour limit reached)
#   3 - Fatal error
# =============================================================================

set -e

# =============================================================================
# Configuration
# =============================================================================

GITHUB_USERNAME="joshuamorony"
AGENT_CLI="claude" # See conductor/ralph/cli/ for available adapters.
MAX_RUNTIME_SECONDS=$((8 * 60 * 60))
MAX_ITERATIONS=50 # Hard cap on loop iterations. Prevents runaway loops when the API is down or rate-limited.

# Worktree configuration - agents work in isolated worktrees
WORKTREE_BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && cd .. && pwd)/angular-ralph-example-worktrees"

# =============================================================================
# Paths (relative to script location)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RALPH_DIR="$SCRIPT_DIR"
STATE_FILE="$RALPH_DIR/state.json"
STOP_FILE="$RALPH_DIR/stop"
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
  _override MAX_ITERATIONS  '.agent.max_iterations'
  _hours=""
  _override _hours          '.agent.max_runtime_hours'
  [ -n "$_hours" ] && MAX_RUNTIME_SECONDS=$((_hours * 60 * 60))
  unset _hours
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
# Each cli/<name>.sh defines cli_check + cli_invoke. The adapter reads its
# own model / effort settings from .ralph-init.json. See cli/README.md for
# the contract.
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

MODE="continuous"
TRACK=""

while [[ $# -gt 0 ]]; do
  case $1 in
  --single)
    MODE="single"
    shift
    ;;
  --track)
    TRACK="$2"
    shift 2
    ;;
  --stop)
    # Send stop signal and exit
    touch "$STOP_FILE"
    echo "Stop signal sent. Agent will exit after completing current task."
    echo "Stop file created at: $STOP_FILE"
    exit 0
    ;;
  --help | -h)
    echo "Ralph Mode - Autonomous Phase Execution"
    echo ""
    echo "Usage:"
    echo "  ./ralph.sh                    # Continuous mode, auto-detect track"
    echo "  ./ralph.sh --single           # Complete one phase then stop"
    echo "  ./ralph.sh --track <id>       # Target specific track"
    echo "  ./ralph.sh --stop             # Send graceful shutdown signal"
    echo ""
    echo "Exit Codes:"
    echo "  0 - Success"
    echo "  1 - Blocked"
    echo "  2 - Timeout"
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

echo "=== Ralph Mode ==="
echo "Mode: $MODE"
echo "CLI: $AGENT_CLI"
echo "Track: ${TRACK:-auto-detect}"
echo "Max runtime: $((MAX_RUNTIME_SECONDS / 3600)) hours"
echo "Project root: $PROJECT_ROOT"
echo ""

# Check that prompt file exists
if [ ! -f "$PROMPT_FILE" ]; then
  echo "ERROR: Prompt file not found at $PROMPT_FILE"
  exit 3
fi

# Verify the selected CLI adapter is satisfied (binary on PATH, etc.)
cli_check || exit 3

# Clean up any stale stop file from previous runs
if [ -f "$STOP_FILE" ]; then
  echo "Removing stale stop file from previous run..."
  rm -f "$STOP_FILE"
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
# from a malformed state.json reaching `rm -rf` / `git worktree remove`.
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

# Remove worktree for a completed track
remove_worktree() {
  local track_id="$1"
  local worktree_path
  worktree_path=$(get_worktree_path "$track_id")

  if [ -z "$worktree_path" ]; then
    return 0
  fi

  echo "Cleaning up worktree for track: $track_id"

  # Remove the worktree if it exists
  if git worktree list 2>/dev/null | grep -q "$worktree_path"; then
    git worktree remove "$worktree_path" --force 2>/dev/null || true
  fi

  # Clean up the directory if it still exists
  if [ -d "$worktree_path" ]; then
    rm -rf "$worktree_path"
  fi

  # Prune any stale worktrees
  git worktree prune 2>/dev/null || true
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
# Initialize State
# =============================================================================

# Write mode and requested track to state for the agent to read
# The agent will handle full initialization if needed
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
        jq --arg mode "$MODE" --arg track "$TRACK" '{
          mode: $mode,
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
  fi

  # Check for stale state: track_id exists but track is already complete in tracks.md
  # This can happen if script was restarted after ALL_COMPLETE or manual intervention
  EXISTING_TRACK=$(jq -r '.track_id // empty' "$STATE_FILE")
  if [ -n "$EXISTING_TRACK" ]; then
    TRACKS_FILE="$PROJECT_ROOT/conductor/tracks.md"
    if [ -f "$TRACKS_FILE" ]; then
      # Check if track is marked complete [x] in tracks.md
      if grep -q "\[x\].*$EXISTING_TRACK" "$TRACKS_FILE" 2>/dev/null; then
        echo "Detected stale state: track '$EXISTING_TRACK' is already complete."
        echo "Cleaning up worktree and resetting state..."

        # Clean up the old worktree
        remove_worktree "$EXISTING_TRACK"

        # Reset state.json for fresh start
        TMP_FILE=$(mktemp)
        jq --arg mode "$MODE" --arg track "$TRACK" '{
          mode: $mode,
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
      else
        # Track exists but not complete - just update mode
        TMP_FILE=$(mktemp)
        jq --arg mode "$MODE" --arg track "$TRACK" '
          .mode = $mode |
          .requested_track = (if $track == "" then null else $track end)
        ' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
      fi
    else
      # No tracks.md - just update mode
      TMP_FILE=$(mktemp)
      jq --arg mode "$MODE" --arg track "$TRACK" '
        .mode = $mode |
        .requested_track = (if $track == "" then null else $track end)
      ' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
    fi
  else
    # No track_id in state - just update mode
    TMP_FILE=$(mktemp)
    jq --arg mode "$MODE" --arg track "$TRACK" '
      .mode = $mode |
      .requested_track = (if $track == "" then null else $track end)
    ' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
  fi
else
  # Create minimal state for agent to read
  cat >"$STATE_FILE" <<EOF
{
    "mode": "$MODE",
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
# Main Loop
# =============================================================================

START_TIME=$(date +%s)
ITERATION=0

echo "Starting Ralph mode at $(date)"
echo "=========================================="
echo ""

while true; do
  ITERATION=$((ITERATION + 1))
  CURRENT_TIME=$(date +%s)
  ELAPSED=$((CURRENT_TIME - START_TIME))

  echo ""
  echo "=== Iteration $ITERATION (elapsed: $((ELAPSED / 60))m) ==="
  echo ""

  # -------------------------------------------------------------------------
  # Check iteration cap
  # -------------------------------------------------------------------------
  if [ "$ITERATION" -gt "$MAX_ITERATIONS" ]; then
    echo "ITERATION CAP: reached $MAX_ITERATIONS iterations. Terminating."
    echo "  This usually means the API is unavailable or rate-limited."

    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      echo "=== Summary ==="
      cat "$SUMMARY_FILE"
    fi

    exit 2
  fi

  # -------------------------------------------------------------------------
  # Check timeout
  # -------------------------------------------------------------------------
  if [ $ELAPSED -ge $MAX_RUNTIME_SECONDS ]; then
    echo "TIMEOUT: 8-hour runtime limit reached."

    # Update state with timeout
    if [ -f "$STATE_FILE" ]; then
      TMP_FILE=$(mktemp)
      jq '.termination = "timeout" | .termination_reason = "8-hour runtime limit reached"' \
        "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
    fi

    # Display summary if it exists
    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      echo "=== Summary ==="
      cat "$SUMMARY_FILE"
    fi

    exit 2
  fi

  # -------------------------------------------------------------------------
  # Check for stop signal before running agent
  # -------------------------------------------------------------------------
  if [ -f "$STOP_FILE" ]; then
    echo "Stop signal detected before iteration. Exiting."
    rm -f "$STOP_FILE"

    # Display summary if it exists
    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      echo "=== Summary ==="
      cat "$SUMMARY_FILE"
    fi

    exit 0
  fi

  # -------------------------------------------------------------------------
  # Run the agent and capture output
  # -------------------------------------------------------------------------
  echo "Running agent..."

  # Determine the working directory for the agent
  AGENT_CWD=$(get_agent_cwd)
  echo "Agent CWD: $AGENT_CWD"

  # Run agent with the prompt, showing real-time output while capturing for signal detection.
  # Adapter handles CLI-specific invocation + output formatting; we just tee its stdout.
  TEMP_OUTPUT=$(mktemp)
  cli_invoke "$AGENT_CWD" "$PROMPT_FILE" | tee "$TEMP_OUTPUT" || true
  AGENT_OUTPUT=$(cat "$TEMP_OUTPUT")
  rm -f "$TEMP_OUTPUT"

  # -------------------------------------------------------------------------
  # Check for termination signals in agent output
  # -------------------------------------------------------------------------

  # Check for phase completion signal - continue to next iteration
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>PHASE_COMPLETE</ralph>"; then
    echo ""
    echo "=== Phase complete. Starting next agent for next phase... ==="
    echo ""

    # Clear the termination field so next agent starts fresh
    if [ -f "$STATE_FILE" ]; then
      TMP_FILE=$(mktemp)
      jq '.termination = null' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
    fi

    sleep 3
    continue
  fi

  # Check for track complete signal - continue to next track
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>TRACK_COMPLETE</ralph>"; then
    echo ""
    echo "=== Track complete. Looking for next track... ==="
    echo ""

    # Get track ID before cleanup
    COMPLETED_TRACK=$(get_track_id)

    # Clean up worktree for the completed track (fallback - agent should have done this)
    if [ -n "$COMPLETED_TRACK" ]; then
      remove_worktree "$COMPLETED_TRACK"
      # Note: The agent should have already cleaned up the worktree and updated tracks.md
      # before merging (see prompt.md section 3.4). This is a fallback in case it didn't.
    fi

    # Reset state.json for new track detection
    if [ -f "$STATE_FILE" ]; then
      TMP_FILE=$(mktemp)
      jq '{
        mode: .mode,
        requested_track: null,
        started_at: .started_at,
        last_updated: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
        termination: null,
        termination_reason: null,
        worktree_path: null,
        track_id: null,
        phases: {},
        current_phase: null,
        session_log: []
      }' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
    fi

    sleep 3
    continue
  fi

  # Check for all tracks complete signal
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>ALL_COMPLETE</ralph>"; then
    echo ""
    echo "=== All tracks complete! ==="

    # Get track ID before cleanup
    COMPLETED_TRACK=$(get_track_id)

    # Clean up worktree for the completed track
    if [ -n "$COMPLETED_TRACK" ]; then
      remove_worktree "$COMPLETED_TRACK"
    fi

    # Reset state.json so next run starts fresh from PROJECT_ROOT
    if [ -f "$STATE_FILE" ]; then
      TMP_FILE=$(mktemp)
      jq '{
        mode: .mode,
        requested_track: null,
        started_at: .started_at,
        last_updated: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
        termination: "success",
        termination_reason: "All tracks complete",
        worktree_path: null,
        track_id: null,
        phases: {},
        current_phase: null,
        session_log: []
      }' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"
    fi

    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      cat "$SUMMARY_FILE"
    fi

    exit 0
  fi

  # Check for blocked signal
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>BLOCKED</ralph>"; then
    echo ""
    echo "=== All remaining phases are blocked ==="

    if [ -f "$STATE_FILE" ]; then
      REASON=$(jq -r '.termination_reason // "No reason provided"' "$STATE_FILE")
      echo "Reason: $REASON"
    fi

    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      cat "$SUMMARY_FILE"
    fi

    exit 1
  fi

  # Check for error signal
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>ERROR</ralph>"; then
    echo ""
    echo "=== Agent encountered an error ==="

    if [ -f "$STATE_FILE" ]; then
      REASON=$(jq -r '.termination_reason // "No reason provided"' "$STATE_FILE")
      echo "Reason: $REASON"
    fi

    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      cat "$SUMMARY_FILE"
    fi

    exit 3
  fi

  # Check for graceful stop signal
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>STOPPED</ralph>"; then
    echo ""
    echo "=== Graceful shutdown complete ==="

    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      cat "$SUMMARY_FILE"
    fi

    exit 0
  fi

  # Check for single mode completion
  if echo "$AGENT_OUTPUT" | grep -q "<ralph>SINGLE_COMPLETE</ralph>"; then
    echo ""
    echo "=== Single phase complete (single mode) ==="

    if [ -f "$SUMMARY_FILE" ]; then
      echo ""
      cat "$SUMMARY_FILE"
    fi

    exit 0
  fi

  # -------------------------------------------------------------------------
  # No recognized signal - check state.json as fallback
  # -------------------------------------------------------------------------
  if [ -f "$STATE_FILE" ]; then
    TERMINATION=$(jq -r '.termination // empty' "$STATE_FILE")

    if [ "$TERMINATION" = "phase_complete" ]; then
      echo ""
      echo "=== Phase complete (from state). Starting next agent... ==="

      # Clear termination for next agent
      TMP_FILE=$(mktemp)
      jq '.termination = null' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"

      sleep 3
      continue
    fi

    if [ "$TERMINATION" = "track_complete" ]; then
      echo ""
      echo "=== Track complete (from state). Looking for next track... ==="

      # Get track ID before cleanup
      COMPLETED_TRACK=$(get_track_id)

      # Clean up worktree for the completed track (fallback - agent should have done this)
      if [ -n "$COMPLETED_TRACK" ]; then
        remove_worktree "$COMPLETED_TRACK"
        # Note: The agent should have already cleaned up the worktree and updated tracks.md
        # before merging (see prompt.md section 3.4). This is a fallback in case it didn't.
      fi

      # Reset state.json for new track detection
      TMP_FILE=$(mktemp)
      jq '{
        mode: .mode,
        requested_track: null,
        started_at: .started_at,
        last_updated: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
        termination: null,
        termination_reason: null,
        worktree_path: null,
        track_id: null,
        phases: {},
        current_phase: null,
        session_log: []
      }' "$STATE_FILE" >"$TMP_FILE" && mv "$TMP_FILE" "$STATE_FILE"

      sleep 3
      continue
    fi
  fi

  # -------------------------------------------------------------------------
  # No termination signal detected - agent may have crashed or timed out
  # -------------------------------------------------------------------------
  echo ""
  echo "Warning: No termination signal detected from agent."
  echo "Continuing to next iteration in 5 seconds..."
  sleep 5
done
