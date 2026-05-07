# Ralph CLI Adapters

This directory contains one shell file per supported AI CLI. Each adapter
isolates the CLI-specific bits (binary name, invocation flags, model /
effort knobs, output parsing) so `ralph.sh` and `ralph-once.sh` can stay
generic.

The active adapter is selected by `agent.cli` in `.ralph-init.json` (e.g.
`"cli": "claude"`). Switching CLIs is a one-line edit + next run.

## Adapter contract

Each `cli/<name>.sh` file is sourced by the wrapper scripts and **must**
define:

```bash
# === Required header (parsed by init.sh for auto-detection) ===========
# CLI_BINARY: the executable to look for on PATH.
CLI_BINARY="claude"

# === Required functions =================================================

# Verify the CLI is installed and ready. Print errors to stderr.
# Return 0 if OK, non-zero to abort the ralph run.
cli_check() {
  command -v "$CLI_BINARY" >/dev/null 2>&1 || {
    echo "ERROR: $CLI_BINARY not found on PATH" >&2
    return 1
  }
}

# Invoke the agent for one iteration. Args:
#   $1 — cwd (the worktree path; cd into this before running)
#   $2 — prompt file path (already includes RALPH_WORKER_MODE marker)
# Must write the agent's text output to STDOUT — the wrapper tees that
# to a temp file and greps it for <ralph>...</ralph> termination
# markers.
cli_invoke() {
  local cwd="$1" prompt_file="$2"
  # ... CLI-specific invocation ...
}
```

## Reading per-CLI config

Adapters read their own settings from `.ralph-init.json` via `jq`. The
schema reserves `.agent.<cli_name>` for each adapter's sub-object so
adapters don't collide:

```json
{
  "agent": {
    "cli": "claude",
    "claude":   { "model": "claude-opus-4-6", "effort": "max" },
    "opencode": { "model": "anthropic/claude-opus-4-6" },
    "codex":    { "model": "o3", "reasoning_effort": "high" }
  }
}
```

In the adapter:

```bash
INIT_JSON="$PROJECT_ROOT/.ralph-init.json"
MODEL=$(jq -r '.agent.claude.model // "claude-opus-4-6"' "$INIT_JSON" 2>/dev/null)
EFFORT=$(jq -r '.agent.claude.effort // "max"' "$INIT_JSON" 2>/dev/null)
```

The wrapper exports `PROJECT_ROOT` and `GITHUB_USERNAME` before sourcing
the adapter, so adapters can reference those without parsing args.

## Adding a new CLI

1. Create `cli/<your_cli>.sh` following the contract above.
2. Add `your_cli` to the auto-detection list (or just rely on the user
   setting `"agent.cli": "your_cli"` in `.ralph-init.json`).
3. Add a corresponding `agent.<your_cli>` sub-object to
   `.ralph-init.example.json` with sensible defaults.
4. `chmod +x cli/<your_cli>.sh` is not required — the file is sourced,
   not executed.

## Streaming output

Wrappers tee stdout to a temp file. Whatever your adapter writes to
stdout becomes the "agent output" used for termination-signal
detection. If your CLI streams JSONL (e.g. Claude's
`--output-format stream-json`), parse it inside `cli_invoke` and write
plain text. If your CLI streams plain text, just pass it through.

## Hooks (Claude-Code-specific)

The `.claude/` safety hooks (`block-dangerous-commands`,
`protect-secrets`, `block-main-commits`) only fire when the agent is
invoked through `claude`. Other CLIs run without those guardrails.
This is a known limitation — adapters can't add hooks at this layer.

## Available adapters

- `claude.sh` — Anthropic's Claude Code CLI. Streaming JSONL, `--effort`
  knob.
- `opencode.sh` — OpenCode CLI. Plain text streaming.
- `codex.sh` — OpenAI's Codex CLI. **Skeleton — exact flags may need
  adjustment based on your installed `codex` version.**
