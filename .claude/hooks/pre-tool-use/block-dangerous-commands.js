#!/usr/bin/env node
/**
 * block-dangerous-commands — PreToolUse hook for Bash.
 *
 * Denies destructive shell patterns at the configured safety_level.
 * Patterns are loaded from ../patterns/block-dangerous-commands.json.
 * Config loaded from $CLAUDE_PROJECT_DIR/.claude/hooks-config.json.
 *
 * Fail-open: any internal error emits `{}` (allow) so a broken hook
 * never bricks a Claude Code session.
 */

const fs = require('fs');
const path = require('path');
const { load } = require('../lib/config.js');
const { log } = require('../lib/log.js');

const HOOKS_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = process.env.CLAUDE_PROJECT_DIR || path.resolve(HOOKS_DIR, '../..');
const CONFIG_PATH = path.join(PROJECT_DIR, '.claude', 'hooks-config.json');
const PATTERNS_PATH = path.join(HOOKS_DIR, 'patterns', 'block-dangerous-commands.json');
const HOOK_NAME = 'block-dangerous-commands';
const LEVELS = { critical: 1, high: 2, strict: 3 };
const EMOJIS = { critical: '🚨', high: '⛔', strict: '⚠️' };

function loadPatterns() {
  const raw = fs.readFileSync(PATTERNS_PATH, 'utf8');
  const j = JSON.parse(raw);
  return j.patterns.map(p => ({ ...p, _re: new RegExp(p.regex, p.flags || '') }));
}

function isAllowlisted(cmd, allowPatterns) {
  for (const pat of allowPatterns) {
    try { if (new RegExp(pat).test(cmd)) return true; } catch { /* skip bad user regex */ }
  }
  return false;
}

function check(cmd, patterns, level, allowCmds) {
  if (!cmd) return null;
  if (isAllowlisted(cmd, allowCmds)) return null;
  const threshold = LEVELS[level] ?? 2;
  for (const p of patterns) {
    if ((LEVELS[p.level] ?? 99) <= threshold && p._re.test(cmd)) return p;
  }
  return null;
}

function allow() { console.log('{}'); }

function deny(pattern) {
  const reason = `${EMOJIS[pattern.level] ?? ''} [${pattern.id}] ${pattern.reason}`.trim();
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
  try {
    for await (const chunk of process.stdin) input += chunk;
  } catch { return allow(); }

  let data;
  try { data = JSON.parse(input); } catch { return allow(); }
  if (data.tool_name !== 'Bash') return allow();

  const cfg = load(CONFIG_PATH);
  let patterns;
  try { patterns = loadPatterns(); }
  catch (e) {
    log(cfg.log_dir, { hook: HOOK_NAME, event: 'ERROR', error: 'patterns load failed: ' + e.message });
    return allow();
  }

  const cmd = data.tool_input && data.tool_input.command;
  const hit = check(cmd, patterns, cfg.safety_level, cfg.allowlist.command_patterns);

  if (hit) {
    log(cfg.log_dir, {
      hook: HOOK_NAME,
      event: 'BLOCKED',
      pattern_id: hit.id,
      level: hit.level,
      cmd: (cmd || '').slice(0, 200),
      session_id: data.session_id,
      cwd: data.cwd,
      permission_mode: data.permission_mode,
    });
    return deny(hit);
  }
  allow();
}

main().catch(() => allow());
