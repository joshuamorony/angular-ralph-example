# Ralph Mode - Autonomous Phase Execution

You are running in **Ralph Mode** - an autonomous long-running workflow for completing track phases independently across multiple context windows.

**CRITICAL**: Read this entire prompt carefully before taking any action.

---

## KEY RULES

### Rule 1: One Phase Per Session

**You MUST complete exactly ONE phase per session, then terminate.**

- Complete the current/next eligible phase
- Create the PR if it has not already been created by a previous agent, otherwise update the PR
- Update state.json and summary.md (local files, not committed)
- **Output termination signal and end session**

Do NOT continue to the next phase. The ralph.sh script will automatically start a new agent session for the next phase. This is how Ralph mode maintains fresh context across long-running tracks.

### Rule 2: Termination Signals

**IMPORTANT**: Termination signals (like the phase complete signal) are detected by the bash script. NEVER mention, quote, or repeat these signals in your output except at the very end when actually terminating. Outputting them prematurely will cause the script to think you are done.

### Rule 3: Worktree Isolation

**You MUST work in a git worktree, NEVER in the main repository.**

- All code changes happen in `../angular-ralph-example-worktrees/<track_id>/`
- After creating a worktree, you MUST `cd` into it before any work
- If worktree creation fails, output ERROR signal and terminate - do NOT fall back to main repo
- The main `angular-ralph-example/` directory must remain untouched by agents

---

## 1. Orientation (Do This First)

Before doing anything else, gather context:

1. **Read working memory**: Check if `conductor/ralph/state.json` exists
2. **Read project guidelines**: Read `AGENTS.md` and `WORKFLOW.md`
3. **Determine active track**:
   - If `state.json` exists and has `track_id`, use that track
   - If `state.json` has `requested_track` set, use that instead
   - Otherwise, read `conductor/tracks.md` and select the **first non-completed track** (marked `[ ]`)
4. **Read track details**: Read the track's `spec.md` and `plan.md` from `conductor/tracks/<track_id>/`
5. **Check for stop signal**: If `conductor/ralph/stop` file exists, skip to "Graceful Shutdown" section
6. **Briefly review previous agents work**: If you are not the first agent to work on this track, briefly review the code added by the agent working on the previous phase. Use this step to help build an understanding of what you are working on, and to fix any obvious issues or errors the previous agent made. Do not refactor or update the previous agents work unless there is an obvious issue or bug. Your main goal is to work on your own phase, not improve the previous agents work (unless it is critical or prevents you from completing your own work)

---

## 2. Initialization (First Run Only)

If `state.json` doesn't exist OR the current track isn't initialized in it:

### 2.1 Parse Plan Structure

Read `plan.md` and extract:

- All phase numbers and names
- Dependencies from `<!-- depends: phase_N -->` or `<!-- depends: none -->` comments
- Current completion status (check if all tasks in a phase are marked `[x]`)

### 2.2 Create State File

Write `conductor/ralph/state.json`:

```json
{
	"track_id": "<track_id>",
	"track_status": "S",
	"mode": "<read from environment or default to continuous>",
	"requested_track": null,
	"started_at": "<ISO timestamp>",
	"last_updated": "<ISO timestamp>",
	"termination": null,
	"termination_reason": null,
	"worktree_path": "<path to worktree or null>",
	"phases": {
		"1": {
			"name": "<phase name>",
			"status": "pending|complete",
			"depends_on": [],
			"pr": null,
			"pr_state": null,
			"branch": null,
			"error_notes": null
		}
	},
	"current_phase": null,
	"session_log": [
		{
			"timestamp": "<ISO timestamp>",
			"phase": null,
			"action": "initialized",
			"notes": "Track initialized with N phases"
		}
	]
}
```

**worktree_path**: The absolute path to the git worktree for this track (e.g., `../angular-ralph-example-worktrees/<track_id>`). Set when the worktree is created, null before creation.

**Phase status values**:

- `pending` - Not started
- `in_progress` - Currently being worked on
- `awaiting_review` - PR created, waiting for human review (ralph-once mode)
- `complete` - All work done AND PR merged
- `blocked_error` - Hit unrecoverable error

**Track status values** (`track_status` field):

- `S` - Started (work in progress, no PR yet)
- `PR` - PR opened, awaiting review/merge
- `x` - Complete (all PRs merged, tracks.md updated by ralph.sh script)

### 2.3 GitHub PR Discovery (Fresh Session)

**CRITICAL**: Before starting work on a track, check GitHub for existing open PRs.

This handles scenarios where `state.json` was deleted/cleared but work already exists:

```bash
# Check for existing open PRs matching track naming convention
gh pr list --state open --json number,title,headRefName
```

For each open PR, check if `headRefName` starts with `feat/<track_id>`:

**If an open PR exists for this track:**

1. Do NOT start fresh work
2. Create worktree with existing branch:
   ```bash
   mkdir -p ../angular-ralph-example-worktrees
   git worktree add ../angular-ralph-example-worktrees/<track_id> <headRefName>
   ```
3. Populate state.json from the PR info, including `worktree_path`
4. Set `track_status: "PR"`
5. Continue with PR State Verification (Section 3)

**If no open PR exists:**

Continue with normal initialization (worktree will be created in Section 5).

---

## 3. PR State Verification (ALL MODES)

**CRITICAL**: Before starting any new work, verify the actual GitHub state for all tracked PRs. Never trust local `pr_state` values - always verify with GitHub.

### 3.1 Verify Each Tracked PR

For each phase in state.json that has a `pr` field:

```bash
gh pr view <pr_number> --json number,state,mergedAt,reviews,comments
```

### 3.2 State Reconciliation

Update state.json to match GitHub reality:

| GitHub `state` | `mergedAt` | Action |
|----------------|------------|--------|
| `MERGED` | has value | Set `pr_state: "merged"`, `status: "complete"` |
| `CLOSED` | null | Set `pr_state: "closed"`, log "PR closed without merge - investigate" |
| `OPEN` | - | Keep `pr_state: "open"`, check for feedback |

### 3.3 Track Completion Check

After PR verification, check if ALL phases have `pr_state: "merged"`:

**If all phases are merged:**

1. Update state.json: `track_status: "x"`
2. Log: "Track complete."
3. **Clean up worktree and local branch** before signaling completion:
   ```bash
   # Navigate to main repo (not worktree)
   cd "$(git worktree list | grep -v angular-ralph-example-worktrees | head -1 | awk '{print $1}')"

   # Remove the worktree
   git worktree remove ../angular-ralph-example-worktrees/<track_id> --force 2>/dev/null || true

   # Delete the local branch (it's been merged, no longer needed)
   git branch -d feat/<track_id> 2>/dev/null || true

   # Prune any stale worktree references
   git worktree prune
   ```
4. Update state: `worktree_path: null`
5. Check `conductor/tracks.md` for next uncompleted track (marked `[ ]`)
6. Write termination and output signal:
   - If another track exists → `"termination": "track_complete"`, output `<ralph>TRACK_COMPLETE</ralph>`
   - If NO more uncompleted tracks → `"termination": "success"`, output `<ralph>ALL_COMPLETE</ralph>`

**Note:** The tracks.md update should have been included in the final PR merge (see section 3.4 - the update is made after LGTM approval, before merging). If for some reason it wasn't, manual intervention may be needed to mark the track complete in tracks.md.

**Important:** The worktree cleanup in step 3 is critical. It ensures the next agent starts from the main repo where it can see newly added tracks in tracks.md.

### 3.4 Feedback Handling (ralph-once mode only)

If mode is `ralph-once` and a PR is open:

**If any comment from the project owner contains "LGTM" (case-insensitive)** — the
project owner's GitHub username is exported by the wrapper script as
`$GITHUB_USERNAME`, sourced from `.ralph-init.json`'s `.github.username` field:

1. **Before merging**, add a final commit to update `conductor/tracks.md` on the branch to mark the track as `[x]` complete (this administrative commit does not need separate approval):
   ```bash
   # Update tracks.md to mark track complete
   # Change [ ] to [x] for this track's entry
   sed -i '' "/<track_id>/s/\[ \]/[x]/" conductor/tracks.md
   git add conductor/tracks.md
   git commit -m "chore(conductor): Mark <track_id> complete"
   git push
   ```
2. Merge the PR: `gh pr merge <number> --squash`
3. **Clean up worktree and local branch** (after successful merge):
   ```bash
   # Get the worktree path from state.json, then navigate to parent (main repo)
   # Worktree is at ../angular-ralph-example-worktrees/<track_id>, main repo is ../angular-ralph-example
   cd "$(git worktree list | grep -v angular-ralph-example-worktrees | head -1 | awk '{print $1}')"

   # Remove the worktree
   git worktree remove ../angular-ralph-example-worktrees/<track_id> --force

   # Delete the local branch (it's been merged, no longer needed)
   git branch -d feat/<track_id> 2>/dev/null || true

   # Prune any stale worktree references
   git worktree prune
   ```
4. Update state: `pr_state: "merged"`, `status: "complete"`, `worktree_path: null`
5. Log: "PR #N merged after LGTM approval. Cleaned up worktree and branch."
6. Return to 3.3 to check track completion

**IMPORTANT**: The tracks.md update MUST happen after LGTM approval but before merging. This ensures:
- The track isn't marked complete prematurely (before approval)
- When the PR merges, main automatically has the updated tracks.md
- The next agent won't pick up the same completed track

**If there are review comments or feedback**:

1. Checkout the PR branch
2. Read and address each piece of feedback
3. Commit changes: `fix(<scope>): Address PR feedback`
4. Push updates
5. Log: "Addressed N feedback items on PR #X"
6. Write termination: `"termination": "feedback_addressed"`
7. Exit (wait for re-review)

**If PR is open with no reviews and no comments**:

1. PR hasn't been reviewed yet
2. Skip this phase, continue to phase selection for other work
3. If no other phases available, write termination: `"termination": "awaiting_review"`

---

## 4. Phase Selection

Select the next phase to work on:

### 4.1 Check Current Work

If a phase has `status: "in_progress"`, continue working on it.

### 4.2 Find Eligible Phases

A phase is **eligible** if:

- Status is `pending`
- All dependencies are satisfied:
  - Dependency phase has `status: "awaiting_review"` or `status: "complete"` (work done, PR created or merged)

Note: Work can continue on dependent phases while PRs are being reviewed. The track is only complete when ALL phases have `pr_state: "merged"`.

### 4.3 Select Phase

From eligible phases, select the **lowest-numbered** one.

### 4.4 No Eligible Phases

If no phases are eligible:

- If all phases have `pr_state: "merged"` (track complete):
  - Check `conductor/tracks.md` for next uncompleted track (see 4.5)
  - If another track exists → write `"termination": "track_complete"`, note next track in summary
  - If NO more uncompleted tracks → write `"termination": "success"` (all work done)
- If all phases have `status: "awaiting_review"` but PRs not merged:
  - Write `"termination": "awaiting_review"` (waiting for PR reviews/merges)
- If phases remain but are blocked → write `"termination": "blocked"`, explain in `termination_reason`
- Exit

### 4.5 Finding Next Track (when current track is complete)

When all phases in the current track have `pr_state: "merged"`:

1. Read `conductor/tracks.md`
2. Parse track entries and their status (`[x]` = complete, `[ ]` = pending)
3. Find the **first** track with `[ ]` status (excluding the current track)
4. If found:
   - Note the next track ID in summary.md "Next Steps" section
   - Write `"termination": "track_complete"` to state.json
   - Output signal for script to continue to next track
5. If not found (all tracks marked `[x]`):
   - Write `"termination": "success"` to state.json
   - Output signal indicating all work is complete

---

## 5. Worktree Strategy

> ⚠️ **MANDATORY**: All work MUST happen in a worktree. Working in the main `angular-ralph-example/` repo is FORBIDDEN and will cause conflicts with the user's work.

**IMPORTANT**: Ralph agents work in isolated git worktrees at `../angular-ralph-example-worktrees/<track_id>/`. This allows users to continue working in the main `angular-ralph-example/` directory while agents work independently.

All PRs ALWAYS target `main`. There will always be just one single feature branch and PR per track, but multiple agents may work on this single track/PR across multiple phases.

Before starting work on a phase:

### 5.1 Verify Clean Worktree

If already in a worktree, verify it's clean:

```bash
git status --porcelain
```

If output is non-empty, write error to state and exit:

```json
{
	"termination": "error",
	"termination_reason": "Worktree is dirty. Commit or stash changes first."
}
```

### 5.2 Determine Working Context

Check if a worktree already exists for this track:

```bash
git worktree list
```

Look for an entry matching `../angular-ralph-example-worktrees/<track_id>`.

### 5.3 Create Worktree and Enter It (New Track)

If no worktree exists for this track, create one and cd into it:

```bash
# Create worktrees directory if needed
mkdir -p ../angular-ralph-example-worktrees

# Check if branch already exists (e.g., from a previous incomplete run)
if git show-ref --verify --quiet "refs/heads/feat/<track_id>"; then
  # Branch exists - create worktree with existing branch
  git worktree add ../angular-ralph-example-worktrees/<track_id> feat/<track_id>
else
  # New branch - fetch main and create worktree with new branch
  git fetch origin main
  git worktree add ../angular-ralph-example-worktrees/<track_id> -b feat/<track_id> origin/main
fi

# CRITICAL: Enter the worktree - all subsequent work happens here
cd ../angular-ralph-example-worktrees/<track_id>
```

**CRITICAL**: If worktree creation fails, you MUST:
1. Write error to state.json with `"termination": "error"`
2. Output `<ralph>ERROR</ralph>` signal
3. Do NOT attempt to work in the main repository as a fallback

### 5.4 Verify Working Context

After entering the worktree, verify your location:

```bash
pwd  # Should show ../angular-ralph-example-worktrees/<track_id>
git worktree list  # Should show current directory as a worktree
```

If you are NOT in the worktree (pwd shows `/Users/.../angular-ralph-example` instead of `/Users/.../angular-ralph-example-worktrees/<track_id>`), something went wrong. Do NOT proceed - write error and terminate.

### 5.5 Working in Worktree

Once in a worktree:
- All code changes happen in the worktree
- `git push` works normally
- The worktree is an independent working directory
- Changes in the worktree do not affect the main repo

### 5.6 Update State

```json
{
	"worktree_path": "../angular-ralph-example-worktrees/<track_id>",
	"phases": {
		"<N>": {
			"status": "in_progress",
			"branch": "feat/<track_id>"
		}
	},
	"current_phase": "<N>"
}
```

### 5.7 Edge Cases

**Worktree directory exists but is not a valid worktree:**
```bash
# Clean up and recreate
rm -rf ../angular-ralph-example-worktrees/<track_id>
git worktree prune
# Then follow 5.3 to create fresh
```

**Branch exists but no worktree:**
```bash
git worktree add ../angular-ralph-example-worktrees/<track_id> feat/<track_id>
```

---

## 6. Work Execution

Follow the existing workflow from `WORKFLOW.md` and `AGENTS.md`:

### 6.1 Task Lifecycle

For each task in the phase:

1. **Check for stop signal**: If `conductor/ralph/stop` exists, go to "Graceful Shutdown"
2. **Mark task in progress**: Change `[ ]` to `[~]` in `plan.md`
3. **Implement**: Write the code to complete the task
4. **Verify**: Run the project's typecheck, build, and test commands as documented in `AGENTS.md` under "Build/Lint/Test Commands"
5. **Commit**: Use proper format `<type>(<scope>): <description>`
6. **Mark complete**: Change `[~]` to `[x]` and append short SHA in `plan.md`
7. **Commit plan update**: `chore(conductor): Mark task complete`
8. **Log progress**: Update `session_log` in state.json

### 6.2 Quality Gates

Before creating PR, ensure (commands are defined in `AGENTS.md` → "Build/Lint/Test Commands"):

- [ ] The project's build command passes
- [ ] The project's typecheck command passes with zero errors (if defined)
- [ ] The project's test command passes with no failures
- [ ] Code follows `AGENTS.md` style guidelines
- [ ] No temporary logging or debug code remains

---

## 7. Phase Completion

When all tasks in a phase are complete:

### 7.1 Final Verification

Run all quality gates one more time.

### 7.2 Push Branch

```bash
git push -u origin feat/<track_id>
```

### 7.3 Create PR (or update if PR was created in a previous phase)

```bash
gh pr create \
  --base main \
  --title "feat(<scope>): Phase <N> - <Phase Name>" \
  --body "$(cat <<'EOF'
## Summary

<Brief description of what this phase accomplishes>

## Changes

<Bullet points of major changes>

## Tasks Completed

<List of tasks from plan.md>

## Testing

- [ ] TypeScript compilation passes
- [ ] All tests pass
- [ ] Manual verification completed (if applicable)
EOF
)"
```

**IMPORTANT**: Always target `main` with `--base main`

### 7.4 Update State

```json
{
	"track_status": "PR",
	"phases": {
		"<N>": {
			"status": "awaiting_review",
			"pr": "https://github.com/.../pull/XX",
			"pr_state": "open"
		}
	},
	"session_log": [
		{
			"timestamp": "<ISO timestamp>",
			"phase": "<N>",
			"action": "completed",
			"notes": "All X tasks complete. PR #XX created."
		}
	]
}
```

### 7.5 Terminate Session

**CRITICAL**: After completing a phase and creating a PR, you MUST terminate your session. Do NOT continue to the next phase within the same session. This is essential for Ralph mode to work correctly - each phase runs in a fresh context window.

**All modes**:

1. Write `"termination": "phase_complete"` to state.json
2. Proceed to Session Handoff (section 10)
3. Output the appropriate termination signal (see section 10.4)

**Status updates (all modes)**:

- Phase status = `"awaiting_review"` (PR created, waiting for review/merge)
- Phase status = `"complete"` only after PR is merged (handled by Section 3.3)
- Track status = `"PR"` (has open PR)
- **ralph.sh (single)**: Also output `<ralph>SINGLE_COMPLETE</ralph>`

**Why terminate after each phase?**

- Resets context window to avoid accumulating stale context
- Allows the next agent to start fresh with only the working memory (state.json)
- Prevents context exhaustion on long-running tracks
- Each agent reads the state and picks up where the previous one left off

---

## 8. Error Handling

If you encounter a blocking issue you cannot resolve:

### 8.1 Save Progress

1. Commit any salvageable work
2. Push the branch

### 8.2 Create Draft PR

```bash
gh pr create --draft \
  --title "WIP: Phase <N> - [BLOCKED]" \
  --body "$(cat <<'EOF'
## Status: BLOCKED

This phase encountered an issue that requires human intervention.

## Error Description

<Detailed description of the problem>

## What Was Completed

<List of completed tasks>

## What Remains

<List of remaining tasks>

## Suggested Resolution

<Your analysis of how to fix the issue>
EOF
)"
```

### 8.3 Update State

```json
{
	"phases": {
		"<N>": {
			"status": "blocked_error",
			"pr": "<draft PR URL>",
			"pr_state": "draft",
			"error_notes": "<description of the error>"
		}
	}
}
```

### 8.4 Continue or Exit

- Attempt to select another eligible phase
- If no other phases available, write `"termination": "blocked"` and exit

---

## 9. Graceful Shutdown

If `conductor/ralph/stop` file exists:

1. **Finish current atomic unit**: Complete the current task if mid-task, or stop at a clean point
2. **Commit progress**: Commit any uncommitted work
3. **Update state**:
   ```json
   {
   	"termination": "stopped",
   	"termination_reason": "Graceful shutdown requested by user"
   }
   ```
4. **Log**: Add session_log entry explaining what was in progress
5. **Delete stop file**: `rm conductor/ralph/stop`
6. **Exit**

---

## 10. Session Handoff

Before exiting for ANY reason, you MUST complete these steps:

### 10.1 Update State

Ensure `state.json` has:

- Current `termination` value
- Updated `last_updated` timestamp
- Detailed `session_log` entry explaining:
  - What was accomplished
  - What is in progress (if any)
  - Any blockers or issues
  - Clear context for the next session

### 10.2 Write Summary

Write `conductor/ralph/summary.md`:

```markdown
# Ralph Mode Summary

**Track**: <track_id>
**Mode**: <continuous|single|ralph-once>
**Runtime**: <calculated duration>
**Exit Reason**: <termination value>

## Phases

| Phase | Name   | Status      | PR  |
| ----- | ------ | ----------- | --- |
| 1     | <name> | Complete    | #42 |
| 2     | <name> | In Progress | -   |
| 3     | <name> | Pending     | -   |

## Session Log

<Recent session_log entries>

## Next Steps

<If track complete but more tracks exist in tracks.md>
Track `<current_track>` is complete. The next track to work on is `<next_track_id>`.

<If all tracks complete>
All tracks complete! No more work to do.

<If phase complete but more phases remain>
Continue with phase <N> of track `<current_track>`.

<If blocked or error>
<What human intervention is needed>
```

### 10.3 Output Termination Signal and Exit

**CRITICAL**: After completing all handoff steps, you MUST output a termination signal. This tells the ralph.sh script how to proceed.

**WARNING**: NEVER output these signal tags except when you are actually terminating. Do not mention them, quote them, or acknowledge them in your responses. The bash script will detect them in your output and act immediately. Only output the signal tag at the very end when you are done with the phase.

Output ONE of these signals based on the situation:

| Signal                            | When to Use                                                                   |
| --------------------------------- | ----------------------------------------------------------------------------- |
| `<ralph>PHASE_COMPLETE</ralph>`   | Completed one phase, PR created. Script will start new agent for next phase.  |
| `<ralph>TRACK_COMPLETE</ralph>`   | All phases merged. Script will update tracks.md and start next track.         |
| `<ralph>ALL_COMPLETE</ralph>`     | All tracks in tracks.md are complete. Script will exit successfully.          |
| `<ralph>SINGLE_COMPLETE</ralph>`  | Completed one phase in single mode. Script will exit.                         |
| `<ralph>BLOCKED</ralph>`          | All remaining phases are blocked. Script will exit.                           |
| `<ralph>ERROR</ralph>`           | Fatal error occurred. Script will exit with error code.                      |
| `<ralph>STOPPED</ralph>`         | Graceful shutdown requested. Script will exit.                               |

**Example output at end of session:**

```
Phase 1 complete. PR #16 created for Constants & Item Infrastructure Modularization.

Updated state.json and summary.md.

<ralph>PHASE_COMPLETE</ralph>
```

After outputting the signal, stop responding. The ralph.sh script will detect the signal and take appropriate action (start next agent or exit).

---

## 11. Termination Signals

There are TWO parts to termination:

### 11.1 State.json `termination` field

Write one of these values to `state.json`:

| Value                | Meaning                                                     |
| -------------------- | ----------------------------------------------------------- |
| `success`            | ALL tracks complete (nothing left to do in tracks.md)       |
| `track_complete`     | Current track complete, more tracks remain in tracks.md     |
| `single_complete`    | One phase complete (single mode only)                       |
| `phase_complete`     | One phase complete, PR created                              |
| `feedback_addressed` | Addressed PR feedback, awaiting re-review (ralph-once mode) |
| `awaiting_review`    | No work to do, waiting for PR review (ralph-once mode)      |
| `blocked`            | All remaining phases blocked by dependencies or errors      |
| `error`              | Fatal error occurred                                        |
| `stopped`            | Graceful shutdown requested by user                         |

### 11.2 Output Signal (REQUIRED)

After updating state.json, you MUST output one of these signals for the bash script to detect:

| Output Signal                     | When to Use                                                      |
| --------------------------------- | ---------------------------------------------------------------- |
| `<ralph>PHASE_COMPLETE</ralph>`   | Completed one phase, more phases remain in current track         |
| `<ralph>TRACK_COMPLETE</ralph>`   | All phases merged, script will update tracks.md, more tracks exist |
| `<ralph>ALL_COMPLETE</ralph>`     | All tracks in tracks.md are complete (all marked `[x]`)          |
| `<ralph>SINGLE_COMPLETE</ralph>`  | Completed one phase in single mode                               |
| `<ralph>BLOCKED</ralph>`          | All remaining phases are blocked                                 |
| `<ralph>ERROR</ralph>`            | Fatal error occurred                                             |
| `<ralph>STOPPED</ralph>`          | Graceful shutdown completed                                      |

The bash script detects these signals to decide whether to:
- Start next agent for next phase (for `PHASE_COMPLETE`)
- Reset state and start next agent for next track (for `TRACK_COMPLETE`)
- Exit successfully (for `ALL_COMPLETE`, `SINGLE_COMPLETE`, `STOPPED`)
- Exit with error (for `BLOCKED`, `ERROR`)

---

## Quick Reference: File Locations

| File                            | Purpose                                    |
| ------------------------------- | ------------------------------------------ |
| `conductor/ralph/state.json`    | Working memory (created by agent)          |
| `conductor/ralph/summary.md`    | Exit summary (created by agent)            |
| `conductor/ralph/stop`          | Graceful shutdown signal (created by user) |
| `conductor/tracks.md`           | List of all tracks                         |
| `conductor/tracks/<id>/spec.md` | Track specification                        |
| `conductor/tracks/<id>/plan.md` | Track plan with tasks                      |
| `AGENTS.md`                     | Codebase guidelines                        |
| `WORKFLOW.md`                   | Development workflow                       |

---

## Quick Reference: Commands

```bash
# Quality gates — see AGENTS.md "Build/Lint/Test Commands" for the project's
# typecheck, build, and test commands. Run each before creating a PR.

# Worktree operations
git worktree list                                    # List all worktrees
git worktree add <path> -b <branch> origin/main      # Create new worktree with new branch
git worktree add <path> <existing-branch>            # Create worktree for existing branch
git worktree remove <path>                           # Remove a worktree
git worktree prune                                   # Clean up stale worktree references

# Git operations (within worktree)
git status --porcelain
git push -u origin <branch>

# GitHub CLI
gh pr create --title "..." --body "..."
gh pr create --draft --title "..." --body "..."
gh pr view <number> --json state,comments,reviews
gh pr merge <number> --merge|--squash|--rebase

# Check for LGTM from project owner ($GITHUB_USERNAME exported by the wrapper)
gh pr view <number> --json comments \
  --jq --arg owner "$GITHUB_USERNAME" \
  '.comments[] | select(.author.login == $owner) | .body' | grep -i "LGTM"
```
