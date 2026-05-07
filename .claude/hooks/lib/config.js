/**
 * Shared config loader for hook scripts.
 *
 * Reads .claude/hooks-config.json (path passed in) with sensible defaults.
 * Fail-open: any error (missing file, malformed JSON, etc.) yields defaults so
 * a misconfigured hook never bricks a Claude Code session.
 */

const fs = require('fs');
const path = require('path');
const os = require('os');

const DEFAULTS = Object.freeze({
  safety_level: 'high',
  allowlist: Object.freeze({ files: [], command_patterns: [] }),
  log_dir: path.join(os.homedir(), '.claude', 'hooks-logs'),
});

function expandTilde(p) {
  if (typeof p !== 'string' || !p) return p;
  if (p === '~') return os.homedir();
  if (p.startsWith('~/')) return path.join(os.homedir(), p.slice(2));
  return p;
}

function load(configPath) {
  let raw;
  try { raw = fs.readFileSync(configPath, 'utf8'); }
  catch { return { ...DEFAULTS, allowlist: { ...DEFAULTS.allowlist } }; }

  let data;
  try { data = JSON.parse(raw); }
  catch { return { ...DEFAULTS, allowlist: { ...DEFAULTS.allowlist } }; }

  const validLevels = new Set(['critical', 'high', 'strict']);
  const safety_level = validLevels.has(data.safety_level) ? data.safety_level : DEFAULTS.safety_level;
  const allowlist = {
    files: Array.isArray(data.allowlist?.files) ? data.allowlist.files : [],
    command_patterns: Array.isArray(data.allowlist?.command_patterns) ? data.allowlist.command_patterns : [],
  };
  const log_dir = typeof data.log_dir === 'string' ? expandTilde(data.log_dir) : DEFAULTS.log_dir;

  return { safety_level, allowlist, log_dir };
}

module.exports = { load, DEFAULTS, expandTilde };
