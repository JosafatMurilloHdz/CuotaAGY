'use strict';

// ============================================================================
//  CuotaAGY — Utilidades compartidas de telemetría, transcript, cuotas y ANSI
//  (Compartido por panel.js, statusline.js y mood-mapper.js)
// ============================================================================

const fs = require('fs');
const path = require('path');
const { getCliDir, getSettingsPath } = require('./prefs');

const RESET = '\x1b[0m';
const ANSI_RE = /\x1b\[[0-9;?]*[ -/]*[@-~]/g;

const CLAUDE_RE = /claude|opus|sonnet|haiku/i;
const THIRD_PARTY_RE = /claude|opus|sonnet|haiku|gpt|codex|\bo[134]\b/i;

// ── Ancho visible real en terminal (ANSI + Unicode/CJK/Emoji) ────────────────

function isCombiningCodePoint(cp) {
  return (
    (cp >= 0x0300 && cp <= 0x036f) ||
    (cp >= 0x1ab0 && cp <= 0x1aff) ||
    (cp >= 0x1dc0 && cp <= 0x1dff) ||
    (cp >= 0x20d0 && cp <= 0x20ff) ||
    (cp >= 0xfe00 && cp <= 0xfe0f) ||
    (cp >= 0xfe20 && cp <= 0xfe2f) ||
    (cp >= 0x1f3fb && cp <= 0x1f3ff) ||
    cp === 0x200b || cp === 0x200c || cp === 0x200d || cp === 0xfeff
  );
}

function isWideCodePoint(cp) {
  return (
    (cp >= 0x1100 && cp <= 0x115f) ||
    cp === 0x231a || cp === 0x231b ||
    (cp >= 0x23e9 && cp <= 0x23f0) ||
    cp === 0x26a1 ||
    cp === 0x2705 || cp === 0x2728 || cp === 0x274c || cp === 0x274e ||
    (cp >= 0x2e80 && cp <= 0x303e) ||
    (cp >= 0x3040 && cp <= 0xa4cf) ||
    (cp >= 0xac00 && cp <= 0xd7a3) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xfe10 && cp <= 0xfe19) ||
    (cp >= 0xfe30 && cp <= 0xfe6f) ||
    (cp >= 0xff01 && cp <= 0xff60) ||
    (cp >= 0xffe0 && cp <= 0xffe6) ||
    (cp >= 0x1f300 && cp <= 0x1faff) ||
    (cp >= 0x20000 && cp <= 0x3fffd)
  );
}

function charWidth(cp) {
  if (cp < 0x20 || (cp >= 0x7f && cp < 0xa0)) return 0;
  if (isCombiningCodePoint(cp)) return 0;
  if (isWideCodePoint(cp)) return 2;
  return 1;
}

function sanitizeInline(str) {
  if (str === null || str === undefined) return '';
  return String(str)
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1a\x1c-\x1f\x7f]/g, '');
}

function sanitizeUntrustedInline(str) {
  // Dynamic text can originate in transcripts or model metadata. Remove ESC
  // and all terminal control strings before combining it with our own styles.
  return sanitizeInline(str)
    .replace(/\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1b\\)|[ -/]*[@-~])/g, '')
    .replace(/[\x1b\x80-\x9f]/g, '');
}

function visibleLen(s) {
  const clean = sanitizeInline(s).replace(ANSI_RE, '');
  let w = 0;
  let afterZwj = false;
  for (const ch of clean) {
    const cp = ch.codePointAt(0);
    if (cp === 0x200d) {
      afterZwj = true;
      continue;
    }
    const cw = charWidth(cp);
    if (cw === 0) continue;
    if (afterZwj) {
      afterZwj = false;
      continue;
    }
    w += cw;
  }
  return w;
}

function truncateAnsi(str, maxCols) {
  if (maxCols <= 0) return '';
  const s = sanitizeInline(str);
  if (visibleLen(s) <= maxCols) return s;
  const limit = Math.max(0, maxCols - 1);
  let out = '';
  let vis = 0;
  let i = 0;
  let afterZwj = false;

  while (i < s.length) {
    if (s[i] === '\x1b' && s[i + 1] === '[') {
      let j = i + 2;
      while (j < s.length && (s.charCodeAt(j) < 0x40 || s.charCodeAt(j) > 0x7e)) j++;
      if (j < s.length) {
        out += s.slice(i, j + 1);
        i = j + 1;
        continue;
      }
    }
    const cp = s.codePointAt(i);
    const step = cp > 0xffff ? 2 : 1;
    if (cp === 0x200d) {
      afterZwj = true;
      out += s.slice(i, i + step);
      i += step;
      continue;
    }
    let cw = charWidth(cp);
    if (afterZwj && cw > 0) {
      cw = 0;
      afterZwj = false;
    }
    if (vis + cw > limit) break;
    out += s.slice(i, i + step);
    vis += cw;
    i += step;
  }
  if (out.endsWith('\u200d')) out = out.slice(0, -1);
  return `${out}${RESET}…`;
}

function padRightAnsi(str, width) {
  const cut = truncateAnsi(str, width);
  const gap = Math.max(0, width - visibleLen(cut));
  return `${cut}${' '.repeat(gap)}`;
}

// ── Formateo de nombres, argumentos y tokens ─────────────────────────────────

function fmtTokens(n) {
  if (typeof n !== 'number' || !Number.isFinite(n) || n <= 0) return null;
  if (n >= 1e6) return `${(n / 1e6).toFixed(n >= 1e7 ? 0 : 1)}M`;
  if (n >= 1e3) return `${Math.round(n / 1e3)}k`;
  return String(n);
}

function shortName(name, max = 18) {
  const n = sanitizeUntrustedInline(name).trim();
  return visibleLen(n) <= max ? n : truncateAnsi(n, max);
}

function shortArg(arg, max = 26) {
  if (!arg) return null;
  let a = sanitizeUntrustedInline(arg).trim();
  if (/^([a-zA-Z]:)?[\\/].+|^[.~][\\/]/.test(a)) {
    a = path.basename(a.replace(/[\\/]+/g, '/'));
  }
  a = a.replace(/\s+/g, ' ').trim();
  if (!a) return null;
  return visibleLen(a) <= max ? a : truncateAnsi(a, max);
}

// ── Settings y familias de cuota ─────────────────────────────────────────────

function readSettingsSafe(settingsPath) {
  const target = settingsPath || getSettingsPath();
  try {
    return JSON.parse(fs.readFileSync(target, 'utf8'));
  } catch {
    return {};
  }
}

function get3pLabel(text, padded = false) {
  if (CLAUDE_RE.test(text)) return '◆ Claude';
  if (/gpt|codex|\bo[134]\b/i.test(text)) return padded ? '◆ GPT   ' : '◆ GPT';
  return padded ? '◆ 3P    ' : '◆ 3P';
}

function makeFamily(key, labelText, colors = {}, padded = false) {
  if (key === 'gemini') {
    return {
      key: 'gemini',
      tag: '✦ Gemini',
      color: colors.gemini || '',
      k5h: 'gemini-5h',
      k7d: 'gemini-weekly',
    };
  }
  return {
    key: '3p',
    tag: get3pLabel(labelText, padded),
    color: colors.claude || '',
    k5h: '3p-5h',
    k7d: '3p-weekly',
  };
}

function resolveQuotaFamilies(data, { settings = null, colors = {}, padded = false } = {}) {
  const safeData = data && typeof data === 'object' ? data : {};
  const modelText = [safeData.model && safeData.model.display_name, safeData.model && safeData.model.id]
    .filter(Boolean)
    .join(' ');
  const cfg = settings || readSettingsSafe();
  const orch = safeData.orchestrator || cfg.orchestrator || {};
  const orchModels = [orch.planner, orch.executor].filter(Boolean);
  const isOrchestratorActive =
    Boolean(safeData.orchestrator) ||
    /orchestrator/i.test(modelText) ||
    (!modelText && /orchestrator/i.test(cfg.model || ''));

  if (isOrchestratorActive && orchModels.length > 0) {
    const has3p = orchModels.some((m) => THIRD_PARTY_RE.test(m));
    const hasGem = orchModels.some((m) => !THIRD_PARTY_RE.test(m));
    if (has3p && hasGem) {
      return [
        makeFamily('gemini', '', colors, padded),
        makeFamily('3p', orchModels.join(' '), colors, padded),
      ];
    }
    if (has3p) return [makeFamily('3p', orchModels.join(' '), colors, padded)];
    return [makeFamily('gemini', '', colors, padded)];
  }

  if (THIRD_PARTY_RE.test(modelText)) return [makeFamily('3p', modelText, colors, padded)];
  return [makeFamily('gemini', '', colors, padded)];
}

function getFamilyModelLabel(fam, data, settings = null) {
  const safeData = data && typeof data === 'object' ? data : {};
  const cfg = settings || readSettingsSafe();
  const modelName = sanitizeInline(safeData.model && (safeData.model.display_name || safeData.model.id)).trim();
  const modelText = [safeData.model && safeData.model.display_name, safeData.model && safeData.model.id]
    .filter(Boolean)
    .join(' ');
  const orch = safeData.orchestrator || cfg.orchestrator || {};
  const orchModels = [orch.planner, orch.executor]
    .filter((m) => typeof m === 'string' && m.trim())
    .map((m) => sanitizeInline(m).trim());
  const isOrchestratorActive =
    Boolean(safeData.orchestrator) ||
    /orchestrator/i.test(modelText) ||
    (!modelText && /orchestrator/i.test(cfg.model || ''));

  if (isOrchestratorActive && orchModels.length > 0) {
    const matched = orchModels.filter((m) => (fam.key === '3p' ? THIRD_PARTY_RE.test(m) : !THIRD_PARTY_RE.test(m)));
    const unique = [...new Set(matched)];
    if (unique.length > 0) return { model: unique.join(' + '), includeEffort: false };
  }

  const isCurrent3p = THIRD_PARTY_RE.test(modelText);
  if (modelName && !/orchestrator/i.test(modelText) && (fam.key === '3p' ? isCurrent3p : !isCurrent3p)) {
    return { model: modelName, includeEffort: true };
  }
  return { model: '', includeEffort: false };
}

function getActiveQuotaBuckets(data, settings = null) {
  if (!data || !data.quota || typeof data.quota !== 'object') return [];
  const families = resolveQuotaFamilies(data, { settings });
  const buckets = [];
  for (const fam of families) {
    const q5h = data.quota[fam.k5h] || null;
    const q7d = data.quota[fam.k7d] || null;
    if (q5h) buckets.push(q5h);
    if (q7d) buckets.push(q7d);
  }
  return buckets;
}

function parseAgyUsageJson(raw) {
  if (!raw || typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  let obj = null;
  try {
    obj = JSON.parse(trimmed);
  } catch {
    // Si hubo texto extra antes/después del JSON, intentar extraer la última línea JSON válida
    const lines = trimmed.split(/\r?\n/);
    for (let i = lines.length - 1; i >= 0; i--) {
      const l = lines[i].trim();
      if (!l.startsWith('{')) continue;
      try {
        obj = JSON.parse(l);
        break;
      } catch { /* seguir */ }
    }
  }
  if (!obj || typeof obj !== 'object') return null;
  const groups = obj.command && obj.command.data && Array.isArray(obj.command.data.groups)
    ? obj.command.data.groups
    : (Array.isArray(obj.groups) ? obj.groups : null);
  if (!groups) return null;

  const quota = {};
  for (const g of groups) {
    if (!g || !Array.isArray(g.buckets)) continue;
    for (const b of g.buckets) {
      if (!b || typeof b.id !== 'string' || typeof b.remaining_fraction !== 'number') continue;
      const entry = { remaining_fraction: b.remaining_fraction };
      if (typeof b.reset_time === 'string' && b.reset_time) {
        entry.reset_time = b.reset_time;
      }
      if (typeof b.reset_in_seconds === 'number' && Number.isFinite(b.reset_in_seconds)) {
        entry.reset_in_seconds = b.reset_in_seconds;
      }
      quota[b.id] = entry;
    }
  }
  return Object.keys(quota).length > 0 ? quota : null;
}

function resolveAgyExecutable(env = process.env) {
  const e = env || {};
  if (e.CUOTAAGY_AGY_BIN) return e.CUOTAAGY_AGY_BIN;
  if (process.platform === 'win32') {
    const localApp = e.LOCALAPPDATA || '';
    if (localApp) {
      const candidate = path.join(localApp, 'agy', 'bin', 'agy.exe');
      if (fs.existsSync(candidate)) return candidate;
    }
    return 'agy.exe';
  }
  return 'agy';
}

// ── Rama Git ─────────────────────────────────────────────────────────────────

function readGitBranch(dir) {
  if (!dir) return null;
  let cur = dir;
  for (let i = 0; i < 8; i++) {
    const gitPath = path.join(cur, '.git');
    try {
      const stat = fs.statSync(gitPath);
      let headFile;
      if (stat.isDirectory()) {
        headFile = path.join(gitPath, 'HEAD');
      } else if (stat.isFile()) {
        const content = fs.readFileSync(gitPath, 'utf8').trim();
        const match = content.match(/^gitdir:\s*(.+)$/);
        if (match) headFile = path.resolve(cur, match[1], 'HEAD');
      }
      if (headFile && fs.existsSync(headFile)) {
        const head = fs.readFileSync(headFile, 'utf8').trim();
        return head.startsWith('ref: refs/heads/')
          ? head.slice('ref: refs/heads/'.length)
          : head.slice(0, 7);
      }
    } catch {
      // seguir subiendo
    }
    const parent = path.dirname(cur);
    if (parent === cur) break;
    cur = parent;
  }
  return null;
}

// ── Resolución y parser real de transcript.jsonl de Antigravity CLI ──────────

const TOOL_NAME_SKIP_RE = /^(tool_use|tool_call|tool_result|function|response|content|message|user|model|assistant|text|thinking)$/i;
const LOW_PRIORITY_TOOL_RE = /^(update_steps|todo_write|todowrite)$/i;
const ARG_KEYS_LOWER = [
  'toolsummary', 'tool_summary', 'description',
  'file_path', 'filepath', 'path', 'file', 'filename',
  'commandline', 'command', 'cmd', 'script',
  'url', 'query', 'pattern', 'role', 'prompt',
];

function unwrapJsonString(val) {
  if (typeof val !== 'string') return '';
  let s = val.trim();
  if (s.length >= 2 && s[0] === '"' && s[s.length - 1] === '"') {
    try {
      const parsed = JSON.parse(s);
      if (typeof parsed === 'string') s = parsed.trim();
    } catch {
      // mantener tal cual
    }
  }
  return s;
}

function pickArgFromObj(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const entries = Object.entries(input);
  const byLower = new Map();
  for (const [k, v] of entries) {
    byLower.set(k.toLowerCase(), v);
  }
  for (const key of ARG_KEYS_LOWER) {
    if (!byLower.has(key)) continue;
    const unwrapped = unwrapJsonString(byLower.get(key));
    if (unwrapped) return unwrapped;
  }
  for (const [, v] of entries) {
    const unwrapped = unwrapJsonString(v);
    if (unwrapped && unwrapped.length <= 120 && !/^\d+$/.test(unwrapped)) {
      return unwrapped;
    }
  }
  return null;
}

function pickArg(raw) {
  if (raw && typeof raw === 'object') return pickArgFromObj(raw);
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (parsed && typeof parsed === 'object') return pickArgFromObj(parsed);
      if (typeof parsed === 'string' && parsed.trim()) return parsed.trim();
    } catch {
      return raw.trim();
    }
  }
  return null;
}

function classifyTranscriptLine(line) {
  let obj;
  try {
    obj = JSON.parse(line);
  } catch {
    return null;
  }
  if (!obj || typeof obj !== 'object') return null;

  // 1. Eventos de cierre / reinicio de turno en Antigravity CLI
  if (
    obj.type === 'USER_INPUT' ||
    obj.type === 'SYSTEM_MESSAGE' ||
    obj.type === 'ERROR_MESSAGE' ||
    obj.type === 'CHECKPOINT' ||
    obj.type === 'user' ||
    obj.role === 'user'
  ) {
    return { kind: 'clear' };
  }
  if (obj.type === 'tool_result' || obj.type === 'GENERIC') {
    return { kind: 'result' };
  }

  // 2. Formato nativo real de Antigravity CLI: PLANNER_RESPONSE -> tool_calls[]
  const callsArr = Array.isArray(obj.tool_calls)
    ? obj.tool_calls
    : (Array.isArray(obj.toolCalls) ? obj.toolCalls : null);
  if (obj.type === 'PLANNER_RESPONSE' && (!callsArr || callsArr.length === 0)) {
    return { kind: 'clear' };
  }
  if (callsArr && callsArr.length > 0) {
    let fallback = null;
    for (let i = callsArr.length - 1; i >= 0; i--) {
      const tc = callsArr[i];
      if (!tc || typeof tc !== 'object') continue;
      const fn = tc.function && typeof tc.function === 'object' ? tc.function : tc;
      const name = fn.tool_name || fn.toolName || fn.name;
      if (typeof name !== 'string' || !name || TOOL_NAME_SKIP_RE.test(name)) continue;
      const item = {
        name,
        arg: pickArg(fn.args || fn.arguments || fn.input || fn.parameters || fn.params),
      };
      if (!LOW_PRIORITY_TOOL_RE.test(name)) {
        return { kind: 'tool', tool: item, count: callsArr.length };
      }
      if (!fallback) fallback = item;
    }
    if (fallback) return { kind: 'tool', tool: fallback, count: callsArr.length };
  }

  // 3. Formatos estándar (Anthropic / OpenAI / genéricos / fixtures de prueba)
  const candidates = [
    obj,
    obj.tool_use,
    obj.toolUse,
    obj.tool_call,
    obj.toolCall,
    obj.functionCall,
    obj.function_call,
    obj.action,
  ];
  for (const c of candidates) {
    if (!c || typeof c !== 'object') continue;
    const name = c.tool_name || c.toolName || c.name;
    if (typeof name !== 'string' || !name || TOOL_NAME_SKIP_RE.test(name)) continue;
    return {
      kind: 'tool',
      tool: {
        name,
        arg: pickArg(c.input || c.arguments || c.args || c.parameters || c.params),
      },
      count: 1,
    };
  }
  if (obj.type === 'function' && obj.function && typeof obj.function.name === 'string') {
    return {
      kind: 'tool',
      tool: { name: obj.function.name, arg: pickArg(obj.function.arguments) },
      count: 1,
    };
  }
  if (Array.isArray(obj.content)) {
    for (let i = obj.content.length - 1; i >= 0; i--) {
      const part = obj.content[i];
      if (part && typeof part === 'object' && part.type === 'tool_use' && typeof part.name === 'string') {
        return {
          kind: 'tool',
          tool: { name: part.name, arg: pickArg(part.input) },
          count: 1,
        };
      }
    }
    if (obj.type === 'assistant' || obj.role === 'assistant') {
      return { kind: 'clear' };
    }
  }
  return null;
}

function extractToolFromLine(line) {
  const ev = classifyTranscriptLine(line);
  return ev && ev.kind === 'tool' ? ev.tool : null;
}

function resolveActivityFromLines(lines) {
  let completedResults = 0;
  for (let i = lines.length - 1; i >= 0; i--) {
    const line = lines[i].trim();
    if (!line.startsWith('{')) continue;
    const ev = classifyTranscriptLine(line);
    if (!ev) continue;
    if (ev.kind === 'clear') return { activity: null, pendingCalls: 0 };
    if (ev.kind === 'result') {
      completedResults++;
      continue;
    }
    if (ev.kind === 'tool') {
      const remaining = ev.count - completedResults;
      if (remaining <= 0) return { activity: null, pendingCalls: 0 };
      return { activity: ev.tool, pendingCalls: remaining };
    }
  }
  return { activity: null, pendingCalls: 0 };
}

// Resuelve el bug de agy CLI donde transcript_path apunta a ".gemini/antigravity/brain/..."
// en lugar de ".gemini/antigravity-cli/brain/..."
function resolveTranscriptPath(data) {
  const safeData = data && typeof data === 'object' ? data : {};
  const rawPath = typeof safeData.transcript_path === 'string' ? safeData.transcript_path.trim() : '';

  if (rawPath && fs.existsSync(rawPath)) return rawPath;

  const altRe = /([\\/]\.gemini[\\/])antigravity([\\/]brain[\\/])/i;
  let cliCandidate = null;
  if (rawPath && altRe.test(rawPath)) {
    cliCandidate = rawPath.replace(altRe, '$1antigravity-cli$2');
    if (fs.existsSync(cliCandidate)) return cliCandidate;
  }

  const convId = safeData.conversation_id || safeData.session_id;
  if (typeof convId === 'string' && /^[a-zA-Z0-9._-]+$/.test(convId)) {
    const byId = path.join(getCliDir(), 'brain', convId, '.system_generated', 'logs', 'transcript.jsonl');
    if (fs.existsSync(byId)) return byId;
    if (!cliCandidate) cliCandidate = byId;
  }

  // Si aún no existe el archivo (sesión recién abierta), preferir la ruta del CLI si existe su carpeta brain
  if (cliCandidate && fs.existsSync(path.join(getCliDir(), 'brain'))) {
    return cliCandidate;
  }
  return rawPath || cliCandidate || null;
}

function readTranscriptTail(filePath, maxBytes = 65536) {
  if (!filePath || typeof filePath !== 'string') return null;
  try {
    const st = fs.statSync(filePath);
    if (!st.isFile() || st.size === 0) return null;
    const readStart = Math.max(0, st.size - maxBytes);
    const len = st.size - readStart;
    const fd = fs.openSync(filePath, 'r');
    let buf;
    try {
      buf = Buffer.alloc(len);
      fs.readSync(fd, buf, 0, len, readStart);
    } finally {
      fs.closeSync(fd);
    }
    // Si empezamos en medio del archivo (> maxBytes), descartar la primera línea parcial
    let slice = buf;
    if (readStart > 0) {
      const firstNl = slice.indexOf(0x0a);
      if (firstNl >= 0 && firstNl + 1 < slice.length) {
        slice = slice.subarray(firstNl + 1);
      }
    }
    const text = slice.toString('utf8');
    const lines = text.split('\n');
    return resolveActivityFromLines(lines).activity;
  } catch {
    // ignorar si el transcript aún no existe
  }
  return null;
}

module.exports = {
  RESET,
  ANSI_RE,
  CLAUDE_RE,
  THIRD_PARTY_RE,
  sanitizeInline,
  sanitizeUntrustedInline,
  charWidth,
  visibleLen,
  truncateAnsi,
  padRightAnsi,
  fmtTokens,
  shortName,
  shortArg,
  readSettingsSafe,
  get3pLabel,
  makeFamily,
  resolveQuotaFamilies,
  getFamilyModelLabel,
  getActiveQuotaBuckets,
  parseAgyUsageJson,
  resolveAgyExecutable,
  readGitBranch,
  classifyTranscriptLine,
  extractToolFromLine,
  resolveActivityFromLines,
  resolveTranscriptPath,
  readTranscriptTail,
};
