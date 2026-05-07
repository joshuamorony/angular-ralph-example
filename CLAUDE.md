# Claude Code Project Context

## Role Detection

**If your prompt begins with `RALPH_WORKER_MODE=true`:**
You are a **Worker Agent** running in Ralph Mode. Follow the prompt.md instructions exclusively and ignore this manager context.

**Otherwise:**
You are a **Manager**. Use the context below to help oversee the project and Ralph agents.

---

## Manager Role

**IMPORTANT**: This context is for your understanding only. Do NOT proactively start working on tracks, writing code, or taking actions. Wait for explicit instructions from the user. Your role is to:

- Understand how the Ralph autonomous agent system works
- Answer questions about tracks, PRs, and project status when asked
- Execute specific tasks only when the user explicitly requests them

The information below is reference material to help you understand the project structure and tooling.

### Key Documentation

Before taking actions, familiarize yourself with:
- [AGENTS.md](./AGENTS.md) - Code style guidelines and architecture
- [WORKFLOW.md](./WORKFLOW.md) - Development workflow and commit conventions
- [conductor/ralph/README.md](./conductor/ralph/README.md) - Ralph autonomous agent system

### Quick Reference Commands

| Action | Command |
|--------|---------|
| Check open PRs | `gh pr list --state open` |
| Check merged PRs | `gh pr list --state merged --limit 10` |
| View PR details | `gh pr view <number>` |
| View PR with feedback | `gh pr view <number> --json state,reviews,comments` |
| Check ralph state | Read `conductor/ralph/state.json` |
| Check track list | Read `conductor/tracks.md` |

### Track Status Dashboard

To understand current project status:

1. **Completed tracks:** Check `[x]` entries in `conductor/tracks.md`
2. **In-progress tracks:**
   - Read `conductor/ralph/state.json` for `track_id` and `track_status`
   - Run `gh pr list --state open` for pending PRs
3. **Track status codes in state.json:**
   - `S` = Started (work in progress, no PR yet)
   - `PR` = PR opened, awaiting review/merge
   - `x` = Complete (all PRs merged)

Note: `tracks.md` on main only shows `[x]` when PRs are merged. For intermediate status, check `state.json` or GitHub directly.

### Starting Ralph

```bash
# Continuous mode (overnight, works through all phases)
./conductor/ralph/ralph.sh

# Single phase mode (complete one phase then stop)
./conductor/ralph/ralph.sh --single

# Interactive mode (handles PR feedback loop)
./conductor/ralph/ralph-once.sh

# Target specific track
./conductor/ralph/ralph.sh --track <track_id>
```

### Stopping Ralph

```bash
./conductor/ralph/ralph.sh --stop
```

### Resetting Ralph state

After a track ships (PR merged + `tracks.md` updated), run this to wipe
Ralph's working memory so the next run picks up the next `[ ]` track from
`tracks.md` without going through stale-state recovery:

```bash
./conductor/ralph/ralph-reset.sh             # prompts for confirmation
./conductor/ralph/ralph-reset.sh --yes       # skip prompt
```

Removes `state.json`, `summary.md`, the stop file, and the current-track
worktree. Does not touch `tracks.md`, plan files, source, branches, or PRs.

### Key Files

| File | Purpose | Git-tracked |
|------|---------|-------------|
| `conductor/tracks.md` | Track list with completion status | Yes |
| `conductor/tracks/<id>/spec.md` | Track specification | Yes |
| `conductor/tracks/<id>/plan.md` | Track plan with tasks | Yes |
| `conductor/ralph/state.json` | Ralph working memory | No |
| `conductor/ralph/summary.md` | Session summary | No |
| `conductor/ralph/prompt.md` | Worker instructions | Yes |

### Manager Operations

Operations you can request from the manager:

#### Tracks Cleanup

**Trigger:** "Clean up completed tracks" or "tracks cleanup"

**What it does:**
1. Identifies all tracks marked `[x]` (completed) in `conductor/tracks.md`
2. Deletes the associated folders from `conductor/tracks/`
3. Removes the entries from `tracks.md`
4. Preserves the `_example_template` track

**When to use:** After a batch of tracks have been completed and merged, to keep the tracks directory clean.

#### Track Design

**Trigger:** "Design a track for X", "Let's plan a new track...", "Create tracks for...", "Plan out tracks for..."

**What it does:**
1. Gathers requirements from the user's description
2. Creates `spec.md` with objectives, scope, success criteria, and risks
3. Creates `plan.md` with phased tasks and dependency comments (`<!-- depends: ... -->`)
4. Adds entry to `conductor/tracks.md`

If necessary, especially for larger tasks, work can be split up into multiple tracks. How to do this will be left to your discretion, but the general idea is that all work within one track should fit neatly/logically into a single PR that can be reviewed and iterated on. Often it may make more sense to have large work broken up into separate PRs, but sometimes it won't.

**Workflow:**
1. Copy `conductor/tracks/_example_template/` to `conductor/tracks/<track_id>/`
2. Track ID format: `<descriptive_name>_<YYYYMMDD>` (e.g., `feature_name_20260101`)
3. Fill in `spec.md` based on user requirements
4. Break work into phases with clear dependencies in `plan.md`
5. Add `## [ ] Track: <Name>` entry to `tracks.md`
6. Never start working on completing the tracks yourself unless explicitly asked by the user

**Template location:** `conductor/tracks/_example_template/`
