# Ralph Mode

Ralph Mode enables autonomous long-running agent execution for completing track phases independently. Named after the "Ralph Wiggum" technique for running AI agents in a loop across multiple context windows.

## Overview

Ralph Mode allows the agent to:

- Work through multiple phases overnight without human intervention
- Create PRs for each completed phase
- Handle errors gracefully and continue with other phases
- Maintain context across sessions via `state.json`
- Support both autonomous (overnight) and interactive (attended) workflows

## Manager vs Worker Roles

Claude Code has two roles in this project:

**Manager (manual `claude` invocation):**
- Interactive sessions where you run `claude` directly
- Has access to dashboard commands for checking PR status, tracks, etc.
- Context loaded from `CLAUDE.md` in the project root
- Does NOT follow ralph prompt.md instructions

**Worker (ralph script invocation):**
- Autonomous sessions launched by `ralph.sh` or `ralph-once.sh`
- Follows `prompt.md` instructions exclusively
- Identified by `RALPH_WORKER_MODE=true` prefix in the prompt
- Focuses on completing phases and creating PRs

## Quick Start

```bash
# Autonomous mode - run overnight, complete all phases
./conductor/ralph/ralph.sh

# Interactive mode - complete one phase, handle PR feedback
./conductor/ralph/ralph-once.sh
```

## Scripts

### ralph.sh - Autonomous Mode

Runs the agent in a loop to complete track phases autonomously. Best for overnight or unattended execution.

```bash
# Continuous mode (default) - work through all phases
./conductor/ralph/ralph.sh

# Single phase mode - complete one phase then stop
./conductor/ralph/ralph.sh --single

# Target a specific track
./conductor/ralph/ralph.sh --track my_track_id

# Combined
./conductor/ralph/ralph.sh --single --track my_track_id

# Send graceful shutdown signal
./conductor/ralph/ralph.sh --stop
```

**Features:**

- 8-hour timeout safety limit
- Creates PRs for each phase without waiting for merges
- Handles errors by creating draft PRs and continuing
- Graceful shutdown via stop signal
- Writes summary on exit

### ralph-once.sh - Interactive Mode

Runs a single agent iteration for interactive use. Handles PR feedback loop.

```bash
# Auto-detect track
./conductor/ralph/ralph-once.sh

# Target specific track
./conductor/ralph/ralph-once.sh --track my_track_id
```

**Workflow:**

1. Checks for open PRs from previous phases
2. If LGTM comment found → merge PR, continue to next phase
3. If feedback found → address it, push updates, exit
4. If no review yet → skip, work on another phase
5. Completes one phase, creates PR, exits

### ralph-reset.sh - Reset state for a fresh start

Wipes Ralph's working memory so the next `ralph.sh` / `ralph-once.sh` run
picks up the next `[ ]` track from `tracks.md` without going through stale
-state recovery cycles. Useful after a track's PR has merged and you've
checked the `[x]` into `tracks.md`.

```bash
# Show plan, prompt for confirmation
./conductor/ralph/ralph-reset.sh

# Skip the confirmation prompt
./conductor/ralph/ralph-reset.sh --yes
```

Removes (if present): `state.json`, `summary.md`, the stop file, and the
worktree for the current track. Does **not** touch `tracks.md`, plan
files, source, branches, or open PRs.

## Setting Up a Track for Ralph Mode

### 1. Add Dependency Metadata to plan.md

Each phase in your `plan.md` should include a dependency comment:

```markdown
## Phase 1: Core Setup

<!-- depends: none -->

- [ ] Task 1: Set up base classes
- [ ] Task 2: Create interfaces

## Phase 2: Player Implementation

<!-- depends: phase_1 -->

- [ ] Task 1: Create player entity
- [ ] Task 2: Add movement controls

## Phase 3: Ambient Audio

<!-- depends: none -->

- [ ] Task 1: Set up audio manager
```

**Dependency Rules:**

- `<!-- depends: none -->` - Phase can start immediately
- `<!-- depends: phase_1 -->` - Phase requires Phase 1 to be complete (PR created)
- Multiple dependencies: `<!-- depends: phase_1, phase_2 -->`

**Branch Strategy:**

- All PRs always target `main`
- Branches are based off `main` when no dependencies or dependencies are merged
- Branches are based off dependency branches when dependency PRs are still open (allows work to continue)
- PRs should be merged in dependency order
- PRs based off dependency branches may show additional changes until dependencies are merged

### 2. Ensure Track is Listed

Your track must be in `conductor/tracks.md`:

```markdown
## [ ] Track: My Feature

_Link: [./conductor/tracks/my_feature/](./conductor/tracks/my_feature/)_
```

Ralph will auto-detect the first non-completed track (marked `[ ]`).

## Files

| File              | Purpose                                     |
| ----------------- | ------------------------------------------- |
| `ralph.sh`        | Autonomous loop script                      |
| `ralph-once.sh`   | Interactive single-iteration script         |
| `ralph-reset.sh`  | Reset state for a fresh start (next track)  |
| `cli/`            | Pluggable CLI adapters (one file per CLI)   |
| `prompt.md`       | Agent instructions (shared by both scripts) |
| `state.json`      | Working memory (created at runtime)         |
| `summary.md`      | Exit summary (created on termination)       |
| `stop`            | Graceful shutdown signal file               |

## State Management

Ralph maintains state in `state.json`:

```json
{
  "track_id": "my_track",
  "track_status": "PR",
  "mode": "continuous",
  "phases": {
    "1": {
      "status": "awaiting_review",
      "pr": "https://github.com/.../pull/42",
      "pr_state": "open"
    },
    "2": {
      "status": "in_progress",
      "branch": "feat/my_track_phase_2"
    }
  },
  "session_log": [...]
}
```

**Track Status Values (`track_status`):**

- `S` - Started (work in progress, no PR yet)
- `PR` - PR opened, awaiting review/merge
- `x` - Complete (all PRs merged, tracks.md updated on main by ralph.sh)

**Phase Status Values:**

- `pending` - Not started
- `in_progress` - Currently being worked on
- `awaiting_review` - PR created, waiting for review/merge
- `complete` - PR merged
- `blocked_error` - Hit unrecoverable error

Note: `tracks.md` on main is only updated to `[x]` when all PRs are merged. For intermediate status, check `state.json` or `gh pr list`.

## Graceful Shutdown

To stop Ralph cleanly while preserving work:

```bash
# Option 1: Use the --stop flag
./conductor/ralph/ralph.sh --stop

# Option 2: Create the stop file manually
touch conductor/ralph/stop
```

The agent will:

1. Finish the current task
2. Commit progress
3. Update state
4. Write summary
5. Exit cleanly

## PR Feedback Loop (ralph-once)

When using `ralph-once.sh`, the agent handles PR feedback:

1. **You create PR feedback** - Leave comments or review on the PR
2. **Run ralph-once again** - Agent reads feedback, addresses it, pushes updates
3. **Approve with LGTM** - Comment "LGTM" on the PR
4. **Run ralph-once again** - Agent merges PR, continues to next phase

The agent only accepts LGTM from the GitHub user listed in `.ralph-init.json`'s
`.github.username` field (per-developer; gitignored).

## Exit Codes

| Code | Meaning                                                |
| ---- | ------------------------------------------------------ |
| 0    | Success                                                |
| 1    | Blocked (all phases blocked by dependencies or errors) |
| 2    | Timeout (8-hour limit reached)                         |
| 3    | Fatal error                                            |

## Troubleshooting

### "Working directory is dirty"

Commit or stash your changes before running Ralph:

```bash
git stash
# or
git add . && git commit -m "WIP"
```

### Agent exits without completing work

Check `state.json` for termination reason:

```bash
cat conductor/ralph/state.json | jq '.termination, .termination_reason'
```

### Phases stuck as blocked

Check dependencies in `plan.md`. A phase is blocked if:

- Its dependency phase hasn't completed
- Its dependency phase hit an error (`blocked_error`)

### Resuming after error

1. Fix the underlying issue
2. Update `state.json` to change the phase status back to `pending` or `in_progress`
3. Run Ralph again

### Clearing state for fresh start

```bash
rm conductor/ralph/state.json
rm conductor/ralph/summary.md
```

## Configuration

Per-developer runtime values live in `.ralph-init.json` at the repo root
(gitignored; copy from `.ralph-init.example.json`). Both `ralph.sh` and
`ralph-once.sh` read these on startup; CLI adapters in `cli/` read their
own per-CLI sub-objects.

```json
{
  "github": { "username": "your-github-handle" },
  "agent":  {
    "cli":               "claude",
    "max_runtime_hours": 8,
    "max_iterations":    50,

    "claude":   { "model": "claude-opus-4-6",          "effort": "max" },
    "opencode": { "model": "anthropic/claude-opus-4-6" },
    "codex":    { "model": "o3",                       "reasoning_effort": "high" }
  }
}
```

- `agent.cli` selects the active adapter — must match a file in
  `conductor/ralph/cli/<name>.sh`.
- `agent.max_runtime_hours` / `max_iterations` are CLI-agnostic outer-loop
  bounds.
- `agent.<cli_name>` holds CLI-specific knobs read by that adapter.
  Switching `agent.cli` swaps the active CLI without losing the others'
  settings.

Editing `.ralph-init.json` takes effect on the next `ralph.sh` /
`ralph-once.sh` run — no re-install needed.

### Switching CLIs

```bash
# Switch to OpenCode
jq '.agent.cli = "opencode"' .ralph-init.json | sponge .ralph-init.json
# Switch to Codex
jq '.agent.cli = "codex"' .ralph-init.json | sponge .ralph-init.json
```

(Or just edit the file in your editor.)

Make sure the corresponding binary is on PATH (`claude`, `opencode`, or
`codex`) and authenticated. The adapter's `cli_check` will tell you
clearly if not.

### Permission configurations per CLI

- **Claude**: uses `.claude/settings.json` + `.claude/settings.local.json`
  (installed by `init.sh`). Safety hooks fire only here.
- **OpenCode**: bring your own `opencode.json`; not installed by
  `init.sh`. No safety-hook coverage.
- **Codex**: uses its own `~/.codex/` config; not installed by `init.sh`.
  No safety-hook coverage.

### Adding a new CLI

Drop a new file at `conductor/ralph/cli/<your_cli>.sh` following the
contract in `cli/README.md`. Add a corresponding `agent.<your_cli>`
sub-object to `.ralph-init.json`. No changes to `ralph.sh` /
`ralph-once.sh` required.

## Example Session

```bash
# Start Ralph overnight
$ ./conductor/ralph/ralph.sh
=== Ralph Mode ===
Mode: continuous
Track: auto-detect
Max runtime: 8 hours

Starting Ralph mode at Thu Jan 8 22:00:00 2026
==========================================

=== Iteration 1 (elapsed: 0m) ===
Running agent...
[Agent works on Phase 1...]

=== Iteration 2 (elapsed: 45m) ===
Running agent...
[Agent works on Phase 2...]

Agent signaled termination: success
All phases complete!

=== Summary ===
# Ralph Mode Summary

**Track**: my_feature
**Mode**: continuous
**Runtime**: 2h 15m
**Exit Reason**: success

## Phases

| Phase | Name | Status | PR |
|-------|------|--------|-----|
| 1 | Core Setup | Complete | #42 |
| 2 | Player Implementation | Complete | #43 |
| 3 | Ambient Audio | Complete | #44 |
```

## See Also

- [WORKFLOW.md](../../WORKFLOW.md) - Development workflow guidelines
- [AGENTS.md](../../AGENTS.md) - Codebase guidelines for agents
- [tracks.md](../tracks.md) - List of active tracks
