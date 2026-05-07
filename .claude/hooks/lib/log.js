/**
 * Best-effort JSONL logger for hook scripts.
 *
 * Appends one line per call to <log_dir>/<YYYY-MM-DD>.jsonl.
 * Silent on any failure — logging must never break the hook.
 */

const fs = require('fs');
const path = require('path');

function log(logDir, data) {
  try {
    fs.mkdirSync(logDir, { recursive: true });
    const now = new Date();
    const file = path.join(logDir, `${now.toISOString().slice(0, 10)}.jsonl`);
    const entry = JSON.stringify({ ts: now.toISOString(), ...data });
    fs.appendFileSync(file, entry + '\n');
  } catch {
    // swallow — logging errors never propagate
  }
}

module.exports = { log };
