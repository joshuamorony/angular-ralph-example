#!/usr/bin/env node
/**
 * block-main-commits — PreToolUse hook for Bash.
 *
 * Blocks history-mutating git commands when the current branch (in the
 * tool's cwd) is one of the protected branches. Ensures Ralph workers
 * and interactive sessions do work via feature branches / PRs.
 *
 * Fail-open: branch detection failure, parse errors, etc. all allow the
 * tool call through.
 */

const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const { load } = require('../lib/config.js');
const { log } = require('../lib/log.js');

const HOOKS_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = process.env.CLAUDE_PROJECT_DIR || path.resolve(HOOKS_DIR, '../..');
const CONFIG_PATH = path.join(PROJECT_DIR, '.claude', 'hooks-config.json');
const PATTERNS_PATH = path.join(HOOKS_DIR, 'patterns', 'block-main-commits.json');
const HOOK_NAME = 'block-main-commits';
const EMOJI = '🚫';

function loadPatterns() {
  const raw = fs.readFileSync(PATTERNS_PATH, 'utf8');
  const j = JSON.parse(raw);
  return {
    protected: j.protected_branches || ['main', 'master'],
    patterns: (j.patterns || []).map(p => ({ ...p, _re: new RegExp(p.regex, p.flags || '') })),
  };
}

function currentBranch(cwd) {
  try {
    const out = execFileSync('git', ['-C', cwd, 'branch', '--show-current'], {
      encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    });
    return out.trim();
  } catch {
    return null;
  }
}

function match(cmd, patterns) {
  if (!cmd) return null;
  for (const p of patterns) { if (p._re.test(cmd)) return p; }
  return null;
}

function allow() { console.log('{}'); }

function deny(pattern, branch) {
  const reason = `${EMOJI} [${pattern.id}] ${pattern.reason} (current branch: ${branch})`;
  console.log(JSON.stringify({
    hookSpecificOutput: {
      hookEventName: 'PreToolUse',
      permissionDecision: 'deny',
      permissionDecisionReason: reason,
    },
  }));
}

async function main() {
  let input = '';
  try { for await (const chunk of process.stdin) input += chunk; }
  catch { return allow(); }

  let data;
  try { data = JSON.parse(input); } catch { return allow(); }
  if (data.tool_name !== 'Bash') return allow();

  const cfg = load(CONFIG_PATH);
  let bundle;
  try { bundle = loadPatterns(); }
  catch (e) {
    log(cfg.log_dir, { hook: HOOK_NAME, event: 'ERROR', error: 'patterns load failed: ' + e.message });
    return allow();
  }

  const cmd = data.tool_input && data.tool_input.command;
  const hit = match(cmd, bundle.patterns);
  if (!hit) return allow();

  const branch = currentBranch(data.cwd || PROJECT_DIR);
  if (!branch || !bundle.protected.includes(branch)) return allow();

  log(cfg.log_dir, {
    hook: HOOK_NAME,
    event: 'BLOCKED',
    pattern_id: hit.id,
    branch,
    cmd: (cmd || '').slice(0, 200),
    session_id: data.session_id,
    cwd: data.cwd,
    permission_mode: data.permission_mode,
  });
  deny(hit, branch);
}

main().catch(() => allow());
