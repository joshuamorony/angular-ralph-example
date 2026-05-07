# Per-Developer Setup

The AI workflow (Claude Code + Ralph autonomous agents) needs two pieces of
per-developer config. Everything else in the repo is generic and ready to use.

Run both steps once after cloning.

## 1. Ralph config

Ralph reads your GitHub username (for LGTM detection on PRs) and a few
runtime defaults from `.ralph-init.json` at the repo root.

```bash
cp .ralph-init.example.json .ralph-init.json
```

Then open `.ralph-init.json` and replace `YOUR_GITHUB_USERNAME` with your
actual GitHub username. You can leave the other fields as-is unless you want
to change the agent CLI, model, effort, runtime limits, or worktree
location.

`.ralph-init.json` is gitignored.

## 2. Claude Code local settings

Claude Code needs read access to the worktrees directory that Ralph creates
next to the repo. That path is absolute and machine-specific, so it lives in
a local settings file:

```bash
cp .claude/settings.local.json.example .claude/settings.local.json
```

Open `.claude/settings.local.json` and change
`/ABSOLUTE/PATH/TO/angular-ralph-example-worktrees` to the real path on your machine.
By default Ralph creates the worktrees directory as a sibling of this repo
— e.g. if this repo is at `~/Dev/angular-ralph-example`, the worktrees path is
`~/Dev/angular-ralph-example-worktrees` (expanded to absolute).

`.claude/settings.local.json` is gitignored.

## Verifying the setup

```bash
./conductor/ralph/ralph.sh --help
```

This should print the help banner and exit. If `.ralph-init.json` is missing
or still has the placeholder username, the scripts fall back to the
hardcoded defaults baked in at install time, which may not match your
machine.

---

# Switching AI CLI (Claude / Codex / OpenCode / …)

Ralph picks the agent CLI from `.ralph-init.json`'s `agent.cli` field. To
switch CLIs, edit that field and re-run; the change takes effect on the
next iteration.

```jsonc
{
  "agent": {
    "cli": "claude",                       // <— switch this
    "max_runtime_hours": 8,
    "max_iterations": 50,
    "claude":   { "model": "claude-opus-4-6", "effort": "max" },
    "opencode": { "model": "anthropic/claude-opus-4-6" },
    "codex":    { "model": "o3", "reasoning_effort": "high" }
  }
}
```

Each CLI keeps its own model / effort settings under `agent.<cli_name>`,
so you can switch back and forth without losing per-CLI config. Make sure
you have the corresponding binary on PATH (`claude`, `opencode`, or
`codex`); each CLI has its own auth flow you need to complete first.

## Adding a new CLI

If your CLI isn't listed, drop a new adapter file into
`conductor/ralph/cli/<your_cli>.sh` and add `your_cli` to
`agent.cli`. See `conductor/ralph/cli/README.md` for the adapter contract
(two functions: `cli_check`, `cli_invoke`).

---

# Updating to a newer ralph-init template

The Ralph infrastructure (scripts, hooks, agent prompts) lives in this repo
under `conductor/` and `.claude/`. Upstream improvements to those files
land in the source `ralph-init` template; this section explains how to pull
them into this project.

## Where the template lives

The template is the `_template/` directory of the repo where `ralph-init`
is developed. You'll re-run its `init.sh` with this project as the target.

```bash
# From the source repo:
/path/to/ralph-init-source/_template/init.sh /path/to/this/project
```

`init.sh` recognizes a previously-installed target by the
`.ralph-init.json` marker. It seeds resolved values from that file so you
won't be re-prompted.

## What gets touched

| File / pattern                              | Update behavior                                         |
| ------------------------------------------- | ------------------------------------------------------- |
| `conductor/ralph/ralph.sh`, `ralph-once.sh`, `ralph-reset.sh`, `prompt.md`, `README.md` | Overwritten on conflict (with `.ralph-init.bak.<ts>` backup) |
| `.claude/hooks/`                            | Overwritten on conflict (with backup)                   |
| `.claude/settings.json`                     | **Merged** via `jq` — your custom permissions / hooks are preserved |
| `.gitignore`                                | New lines from the template are appended; existing lines untouched |
| `.ralph-init.example.json`                  | Overwritten — this is a generated artifact              |
| `.claude/settings.local.json.example`       | Overwritten — generated artifact                        |
| `.ralph-init.json`                          | **Write-once** — your local copy is never overwritten   |
| `.claude/settings.local.json`               | **Write-once** — your local copy is never overwritten   |
| `AGENTS.md`, `CLAUDE.md`, `WORKFLOW.md`, `SETUP.md` | Prompt before overwriting (you've likely hand-edited these) |
| `conductor/tracks/_example_template/`       | Overwritten on conflict (with backup)                   |

## Recommended flow

```bash
# 1. Make sure your tree is clean so the diff is easy to review.
git status

# 2. Re-run init.sh against this project.
/path/to/ralph-init-source/_template/init.sh /path/to/this/project

# 3. For each conflict, choose 'd' (diff) to inspect, then 's' (skip) or
#    'o' (overwrite). The installer writes a .ralph-init.bak.<ts> next to
#    each overwritten file.

# 4. Review the resulting diff:
git diff

# 5. Commit the upstream improvements:
git add -A
git commit -m "chore(conductor): pull in ralph-init template updates"

# 6. Delete the .ralph-init.bak.<timestamp> backup files once you're
#    satisfied. They're not gitignored.
find . -name '*.ralph-init.bak.*' -print -delete
```

For unattended updates (CI, scripted), pass `--force` to overwrite all
conflicts. Backups are still created.

## After updating: check the example files

If `.ralph-init.example.json` or `.claude/settings.local.json.example`
changed, your local `.ralph-init.json` / `.claude/settings.local.json` may
be missing fields the scripts now expect.

```bash
diff .ralph-init.example.json .ralph-init.json
diff .claude/settings.local.json.example .claude/settings.local.json
```

Manually copy any new keys into your local files. Existing values that the
scripts no longer use are harmless.
