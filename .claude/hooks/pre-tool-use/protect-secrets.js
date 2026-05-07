#!/usr/bin/env node
/**
 * protect-secrets — PreToolUse hook for Read|Edit|Write|Bash.
 *
 * Blocks access to sensitive files (SSH keys, .env, AWS creds, etc.) and
 * common secret-exfiltration patterns via Bash (curl @.env, scp id_rsa, etc.).
 *
 * Patterns loaded from ../patterns/protect-secrets.json. Config from
 * $CLAUDE_PROJECT_DIR/.claude/hooks-config.json. Fail-open on any error.
 */

const fs = require('fs');
const path = require('path');
const { load } = require('../lib/config.js');
const { log } = require('../lib/log.js');

const HOOKS_DIR = path.resolve(__dirname, '..');
const PROJECT_DIR = process.env.CLAUDE_PROJECT_DIR || path.resolve(HOOKS_DIR, '../..');
const CONFIG_PATH = path.join(PROJECT_DIR, '.claude', 'hooks-config.json');
const PATTERNS_PATH = path.join(HOOKS_DIR, 'patterns', 'protect-secrets.json');
const HOOK_NAME = 'protect-secrets';
const LEVELS = { critical: 1, high: 2, strict: 3 };
const EMOJIS = { critical: '🔐', high: '🛡️', strict: '⚠️' };

function loadPatterns() {
  const raw = fs.readFileSync(PATTERNS_PATH, 'utf8');
  const j = JSON.parse(raw);
  const compile = p => ({ ...p, _re: new RegExp(p.regex, p.flags || '') });
  return {
    allowlist: (j.allowlist || []).map(compile),
    sensitive_files: (j.sensitive_files || []).map(compile),
    bash_patterns: (j.bash_patterns || []).map(compile),
  };
}

function isAllowlisted(target, allowlist, userAllowFiles) {
  if (!target) return false;
  for (const a of allowlist) { if (a._re.test(target)) return true; }
  for (const pat of userAllowFiles) {
    try { if (new RegExp(pat).test(target)) return true; } catch { /* ignore bad user regex */ }
  }
  return false;
}

function match(target, patterns, threshold) {
  if (!target) return null;
  for (const p of patterns) {
    if ((LEVELS[p.level] ?? 99) <= threshold && p._re.test(target)) return p;
  }
  return null;
}

function allow() { console.log('{}'); }

function deny(pattern, action) {
  const reason = `${EMOJIS[pattern.level] ?? ''} [${pattern.id}] Cannot ${action}: ${pattern.reason}`.trim();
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

  const { tool_name, tool_input } = data;
  if (!['Read', 'Edit', 'Write', 'Bash'].includes(tool_name)) return allow();

  const cfg = load(CONFIG_PATH);
  const threshold = LEVELS[cfg.safety_level] ?? 2;
  let patterns;
  try { patterns = loadPatterns(); }
  catch (e) {
    log(cfg.log_dir, { hook: HOOK_NAME, event: 'ERROR', error: 'patterns load failed: ' + e.message });
    return allow();
  }

  let target, hit, actionWord;
  if (tool_name === 'Bash') {
    target = tool_input && tool_input.command;
    actionWord = 'execute';
    if (isAllowlisted(target, patterns.allowlist, cfg.allowlist.files)) return allow();
    hit = match(target, patterns.bash_patterns, threshold);
  } else {
    target = tool_input && tool_input.file_path;
    actionWord = tool_name === 'Read' ? 'read' : tool_name === 'Edit' ? 'modify' : 'write to';
    if (isAllowlisted(target, patterns.allowlist, cfg.allowlist.files)) return allow();
    hit = match(target, patterns.sensitive_files, threshold);
  }

  if (hit) {
    log(cfg.log_dir, {
      hook: HOOK_NAME,
      event: 'BLOCKED',
      pattern_id: hit.id,
      level: hit.level,
      tool: tool_name,
      target: (target || '').slice(0, 200),
      session_id: data.session_id,
      cwd: data.cwd,
      permission_mode: data.permission_mode,
    });
    return deny(hit, actionWord);
  }
  allow();
}

main().catch(() => allow());
