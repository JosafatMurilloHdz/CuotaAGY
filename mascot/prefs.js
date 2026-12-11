'use strict';

// ============================================================================
//  CuotaAGY — Preferencias compartidas (panel.js + statusline.js)
//  Guarda automáticamente skin, vista (full/mini) y audífonos en JSON.
// ============================================================================

const fs = require('fs');
const os = require('os');
const path = require('path');

const SKINS = ['classic', 'dark', 'gemini', 'cat'];
const SKIN_LABELS = {
  classic: 'Classic',
  dark: 'Dark',
  gemini: 'Gemini',
  cat: 'Gato',
};

const VIEWS = ['full', 'mini'];
const STATUSLINE_MODES = ['box', 'minimal'];

const DEFAULT_PREFS = {
  skin: 'classic',
  view: 'full',
  headphones: false,
  statuslineMode: 'box', // 'box' (recuadro con mascota) | 'minimal' (2 líneas compactas al cerrar el panel)
};

function getCliDir(env = process.env) {
  const e = env || {};
  const home = e.USERPROFILE || e.HOME || os.homedir() || '';
  return path.join(home, '.gemini', 'antigravity-cli');
}

function getSessionsDir(env = process.env) {
  return path.join(getCliDir(env), 'sessions');
}

function sanitizeSessionId(raw) {
  return String(raw || '')
    .trim()
    .replace(/[^a-zA-Z0-9_-]+/g, '')
    .slice(0, 64);
}

function getSessionId(env = process.env) {
  const e = env || {};
  return sanitizeSessionId(e.CUOTAAGY_SESSION || '');
}

function unpackPathOpts(optsOrEnv) {
  if (optsOrEnv && typeof optsOrEnv === 'object' && ('env' in optsOrEnv || 'sessionId' in optsOrEnv)) {
    const env = optsOrEnv.env || process.env;
    const sessionId = sanitizeSessionId(
      optsOrEnv.sessionId !== undefined ? optsOrEnv.sessionId : getSessionId(env)
    );
    return { env, sessionId };
  }
  const env = optsOrEnv || process.env;
  return { env, sessionId: getSessionId(env) };
}

function getPrefsPath(env = process.env) {
  const e = env || {};
  if (e.CUOTAAGY_PREFS) return e.CUOTAAGY_PREFS;
  return path.join(getCliDir(e), 'cuotaagy-prefs.json');
}

function getEnvCachePath(env = process.env) {
  const e = env || {};
  return path.join(getCliDir(e), `statusline-cache-${detectTerminalEnv(e)}.json`);
}

function getCachePath(optsOrEnv) {
  const { env, sessionId } = unpackPathOpts(optsOrEnv);
  if (env && env.CUOTAAGY_CACHE) return env.CUOTAAGY_CACHE;
  if (sessionId) return path.join(getSessionsDir(env), `cache-${sessionId}.json`);
  return getEnvCachePath(env);
}

function getGlobalQuotaPath(env = process.env) {
  const e = env || {};
  if (e.CUOTAAGY_QUOTA_GLOBAL) return e.CUOTAAGY_QUOTA_GLOBAL;
  if (e.CUOTAAGY_CACHE) return path.join(path.dirname(e.CUOTAAGY_CACHE), 'quota-global.json');
  return path.join(getCliDir(e), 'quota-global.json');
}

function getSettingsPath(env = process.env) {
  return path.join(getCliDir(env), 'settings.json');
}

function sanitizeEnvScope(raw) {
  const clean = String(raw || '')
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 32);
  return clean || 'terminal';
}

function detectTerminalEnv(env = process.env) {
  const e = env || {};
  if (e.CUOTAAGY_ENV) return sanitizeEnvScope(e.CUOTAAGY_ENV);

  const termProg = String(e.TERM_PROGRAM || '').trim().toLowerCase();

  // Hosts embebidos primero (si se lanzan desde Windows Terminal heredan WT_SESSION)
  if (e.ORCA_TERMINAL_HANDLE || e.ORCA_CLI_COMMAND || e.ORCA_WORKTREE || e.ORCA_WORKSPACE || termProg === 'orca') {
    return 'orca';
  }
  if (e.ZED_TERM || e.ZED_ENVIRONMENT || termProg === 'zed') {
    return 'zed';
  }
  if (e.CURSOR_TRACE_ID || termProg === 'cursor') {
    return 'cursor';
  }
  if (e.WINDSURF_IPC_HOOK_CLI || termProg === 'windsurf') {
    return 'windsurf';
  }
  if (e.VSCODE_IPC_HOOK_CLI || e.VSCODE_INJECTION || e.VSCODE_PID || termProg === 'vscode') {
    return 'vscode';
  }
  if ((e.TERMINAL_EMULATOR && /jetbrains/i.test(e.TERMINAL_EMULATOR)) || e.IDEA_INITIAL_DIRECTORY) {
    return 'jetbrains';
  }
  if (e.WEZTERM_PANE || e.WEZTERM_EXECUTABLE || termProg === 'wezterm') {
    return 'wezterm';
  }
  if (e.ALACRITTY_WINDOW_ID || e.ALACRITTY_SOCKET || e.ALACRITTY_LOG) {
    return 'alacritty';
  }
  if (e.KITTY_WINDOW_ID || e.KITTY_PID) {
    return 'kitty';
  }
  if (e.WARP_IS_LOCAL_SHELL_SESSION || termProg === 'warpterminal') {
    return 'warp';
  }
  if (e.TABBY_CONFIG_DIRECTORY || termProg === 'tabby') {
    return 'tabby';
  }
  if (termProg === 'hyper') {
    return 'hyper';
  }
  if (e.ConEmuPID || e.CMDER_ROOT) {
    return 'conemu';
  }
  // Windows Terminal (con WT_SESSION o lanzado por handoff desde Explorador/Menú Inicio sin WT_SESSION)
  // comparte el mismo entorno 'terminal' para que Ctrl+Alt+P y agy siempre coincidan.
  if (e.WT_SESSION) {
    return 'terminal';
  }
  if (termProg) {
    return sanitizeEnvScope(termProg);
  }
  return 'terminal';
}

function getPanelAlivePath(optsOrEnv) {
  const { env, sessionId } = unpackPathOpts(optsOrEnv);
  if (env && env.CUOTAAGY_ALIVE) return env.CUOTAAGY_ALIVE;
  if (sessionId) return path.join(getSessionsDir(env), `alive-${sessionId}.json`);
  return path.join(getCliDir(env), `panel-alive-${detectTerminalEnv(env)}.json`);
}

function normalizeDirPath(p) {
  if (!p) return '';
  try {
    return path.resolve(String(p)).replace(/[\\/]+$/, '').toLowerCase();
  } catch {
    return String(p).replace(/[\\/]+$/, '').toLowerCase();
  }
}

function discoverUnboundSession({ env = process.env, cwd = '', maxAgeMs = 15 * 60 * 1000 } = {}) {
  const envScope = detectTerminalEnv(env);
  const sessionsDir = getSessionsDir(env);
  const normCwd = normalizeDirPath(cwd);
  const now = Date.now();
  const candidates = [];

  try {
    const entries = fs.readdirSync(sessionsDir);
    for (const name of entries) {
      if (!name.startsWith('cache-') || !name.endsWith('.json')) continue;
      const sid = sanitizeSessionId(name.slice('cache-'.length, -'.json'.length));
      if (!sid) continue;
      const alivePath = path.join(sessionsDir, `alive-${sid}.json`);
      if (isPanelAlive(6000, alivePath)) continue;
      const cachePath = path.join(sessionsDir, name);
      try {
        const j = JSON.parse(fs.readFileSync(cachePath, 'utf8'));
        if (!j || typeof j.cached_at !== 'number' || now - j.cached_at > maxAgeMs) continue;
        if (j.env && j.env !== envScope) continue;
        const pCwd = normalizeDirPath((j.payload && ((j.payload.workspace && j.payload.workspace.current_dir) || j.payload.cwd)) || '');
        const cwdMatch = Boolean(normCwd && pCwd && (normCwd === pCwd || normCwd.startsWith(`${pCwd}${path.sep}`) || pCwd.startsWith(`${normCwd}${path.sep}`)));
        candidates.push({ sessionId: sid, cachePath, alivePath, cachedAt: j.cached_at, cwdMatch });
      } catch {
        // ignorar archivo corrupto o en escritura
      }
    }
  } catch {
    // sessionsDir todavía no existe
  }

  if (candidates.length > 0) {
    // Never bind a manual panel to another project just because its cache is
    // newer. Explicit --session-id remains the escape hatch for edge cases.
    const matching = candidates.filter((candidate) => candidate.cwdMatch);
    if (normCwd && matching.length === 0) return null;
    const eligible = normCwd ? matching : candidates;
    eligible.sort((a, b) => {
      if (a.cwdMatch !== b.cwdMatch) return a.cwdMatch ? -1 : 1;
      return b.cachedAt - a.cachedAt;
    });
    return eligible[0];
  }

  // Respaldo: revisar si el caché del entorno apunta a una sesión libre reciente
  try {
    const envCache = JSON.parse(fs.readFileSync(getEnvCachePath(env), 'utf8'));
    const sid = sanitizeSessionId(envCache && envCache.cuotaagy_session);
    if (sid && typeof envCache.cached_at === 'number' && now - envCache.cached_at <= maxAgeMs) {
      const alivePath = path.join(sessionsDir, `alive-${sid}.json`);
      const cachePath = path.join(sessionsDir, `cache-${sid}.json`);
      if (!isPanelAlive(6000, alivePath) && fs.existsSync(cachePath)) {
        const sessionCache = JSON.parse(fs.readFileSync(cachePath, 'utf8'));
        const sessionCwd = normalizeDirPath((sessionCache.payload && ((sessionCache.payload.workspace && sessionCache.payload.workspace.current_dir) || sessionCache.payload.cwd)) || '');
        const cwdMatch = Boolean(normCwd && sessionCwd && (normCwd === sessionCwd || normCwd.startsWith(`${sessionCwd}${path.sep}`) || sessionCwd.startsWith(`${normCwd}${path.sep}`)));
        if (normCwd && !cwdMatch) return null;
        return { sessionId: sid, cachePath, alivePath, cachedAt: envCache.cached_at, cwdMatch };
      }
    }
  } catch {
    // sin caché de entorno
  }

  return null;
}

function pruneStaleSessions(maxAgeMs = 24 * 3600 * 1000, env = process.env) {
  const sessionsDir = getSessionsDir(env);
  const now = Date.now();
  try {
    const entries = fs.readdirSync(sessionsDir);
    for (const name of entries) {
      const full = path.join(sessionsDir, name);
      try {
        if (name.startsWith('alive-') && name.endsWith('.json')) {
          const j = JSON.parse(fs.readFileSync(full, 'utf8'));
          if (!j || (typeof j.pid === 'number' && !isPidRunning(j.pid)) || (typeof j.at === 'number' && now - j.at > maxAgeMs)) {
            fs.unlinkSync(full);
          }
        } else if (name.startsWith('cache-') && name.endsWith('.json')) {
          const st = fs.statSync(full);
          if (now - st.mtimeMs > maxAgeMs) {
            fs.unlinkSync(full);
          }
        }
      } catch {
        // ignorar archivo individual
      }
    }
  } catch {
    // directorio inexistente
  }
}

function writePanelAlive(customPath, sessionId) {
  const filePath = customPath || getPanelAlivePath();
  let sid = sanitizeSessionId(sessionId || '');
  if (!sid) {
    const base = path.basename(filePath);
    if (base.startsWith('alive-') && base.endsWith('.json')) {
      sid = sanitizeSessionId(base.slice('alive-'.length, -'.json'.length));
    }
  }
  if (!sid) {
    sid = getSessionId();
  }
  const payload = JSON.stringify({ pid: process.pid, at: Date.now(), env: detectTerminalEnv(), session: sid || null });
  try {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    const tmp = `${filePath}.tmp.${process.pid}`;
    fs.writeFileSync(tmp, payload, 'utf8');
    try {
      fs.renameSync(tmp, filePath);
    } catch {
      fs.writeFileSync(filePath, payload, 'utf8');
      try { fs.unlinkSync(tmp); } catch { /* ignorar */ }
    }
  } catch {
    // ignorar
  }
}

function clearPanelAlive(customPath) {
  const filePath = customPath || getPanelAlivePath();
  try {
    const cur = JSON.parse(fs.readFileSync(filePath, 'utf8'));
    if (!cur || cur.pid === process.pid) {
      fs.unlinkSync(filePath);
    }
  } catch {
    // ya no existe
  }
}

function isPidRunning(pid) {
  if (typeof pid !== 'number' || pid <= 0) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (err) {
    return err && err.code === 'EPERM';
  }
}

function isPanelAlive(maxAgeMs = 6000, customPath) {
  const filePath = customPath || getPanelAlivePath();
  try {
    const j = JSON.parse(fs.readFileSync(filePath, 'utf8'));
    if (j && typeof j.at === 'number' && Date.now() - j.at < maxAgeMs) {
      if (typeof j.pid === 'number' && !isPidRunning(j.pid)) {
        try { fs.unlinkSync(filePath); } catch { /* ignorar */ }
        return false;
      }
      return true;
    }
  } catch {
    // no hay panel abierto
  }
  return false;
}

function normalizePrefs(raw) {
  const src = raw && typeof raw === 'object' ? raw : {};
  const skin = SKINS.includes(src.skin) ? src.skin : DEFAULT_PREFS.skin;
  const view = VIEWS.includes(src.view) ? src.view : DEFAULT_PREFS.view;
  const headphones = Boolean(src.headphones);
  const statuslineMode = STATUSLINE_MODES.includes(src.statuslineMode)
    ? src.statuslineMode
    : DEFAULT_PREFS.statuslineMode;
  return { skin, view, headphones, statuslineMode };
}

function loadPrefs(customPath) {
  const filePath = customPath || getPrefsPath();
  let parsed = {};
  try {
    parsed = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch {
    // usar valores por defecto
  }
  const prefs = normalizePrefs(parsed);
  if (process.env.CUOTAAGY_SKIN && SKINS.includes(process.env.CUOTAAGY_SKIN)) {
    prefs.skin = process.env.CUOTAAGY_SKIN;
  }
  if (process.env.CUOTAAGY_VIEW && VIEWS.includes(process.env.CUOTAAGY_VIEW)) {
    prefs.view = process.env.CUOTAAGY_VIEW;
  }
  if (process.env.CUOTAAGY_SL && STATUSLINE_MODES.includes(process.env.CUOTAAGY_SL)) {
    prefs.statuslineMode = process.env.CUOTAAGY_SL;
  }
  return prefs;
}

function savePrefs(prefs, customPath) {
  const filePath = customPath || getPrefsPath();
  const clean = normalizePrefs(prefs);
  const payload = JSON.stringify(clean);
  try {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    const tmp = `${filePath}.tmp.${process.pid}`;
    fs.writeFileSync(tmp, payload, 'utf8');
    try {
      fs.renameSync(tmp, filePath);
    } catch {
      fs.writeFileSync(filePath, payload, 'utf8');
      try { fs.unlinkSync(tmp); } catch { /* ignore */ }
    }
    return true;
  } catch {
    try {
      fs.writeFileSync(filePath, payload, 'utf8');
      return true;
    } catch {
      return false;
    }
  }
}

function nextSkin(current) {
  const idx = SKINS.indexOf(current);
  return SKINS[(idx + 1) % SKINS.length];
}

function readGlobalQuota(customPath) {
  const filePath = customPath || getGlobalQuotaPath();
  try {
    const j = JSON.parse(fs.readFileSync(filePath, 'utf8'));
    if (j && typeof j === 'object' && j.buckets && typeof j.buckets === 'object') {
      return j;
    }
  } catch {
    // aún no existe o está en escritura
  }
  return null;
}

function writeGlobalQuota(quotaMap, updatedAt = Date.now(), customPath) {
  if (!quotaMap || typeof quotaMap !== 'object') return false;
  const filePath = customPath || getGlobalQuotaPath();
  const ts = typeof updatedAt === 'number' && Number.isFinite(updatedAt) ? updatedAt : Date.now();
  const existing = readGlobalQuota(filePath);
  const buckets = existing && existing.buckets && typeof existing.buckets === 'object'
    ? { ...existing.buckets }
    : {};

  let changed = false;
  for (const [key, rawBucket] of Object.entries(quotaMap)) {
    if (!rawBucket || typeof rawBucket !== 'object' || typeof rawBucket.remaining_fraction !== 'number') continue;
    const prev = buckets[key];
    // Preserve a newer observation. When samples belong to the same reset
    // window, quota can only decrease between refreshes, so never resurrect
    // capacity from a stale terminal snapshot.
    const prevResetMs = prev && prev.reset_time ? Date.parse(prev.reset_time) : NaN;
    const rawResetMs = rawBucket.reset_time
      ? Date.parse(rawBucket.reset_time)
      : (typeof rawBucket.reset_in_seconds === 'number' ? ts + rawBucket.reset_in_seconds * 1000 : NaN);
    const sameWindow = Number.isFinite(prevResetMs) && Number.isFinite(rawResetMs) && Math.abs(prevResetMs - rawResetMs) <= 120000;
    if (prev && typeof prev.updated_at === 'number' && prev.updated_at > ts) continue;
    if (sameWindow && prev.remaining_fraction < rawBucket.remaining_fraction) continue;

    const entry = {
      remaining_fraction: rawBucket.remaining_fraction,
      updated_at: ts,
    };
    if (typeof rawBucket.reset_time === 'string' && rawBucket.reset_time) {
      entry.reset_time = rawBucket.reset_time;
    } else if (typeof rawBucket.reset_in_seconds === 'number' && Number.isFinite(rawBucket.reset_in_seconds) && rawBucket.reset_in_seconds > 0) {
      entry.reset_time = new Date(ts + rawBucket.reset_in_seconds * 1000).toISOString();
    }
    if (typeof rawBucket.reset_in_seconds === 'number' && Number.isFinite(rawBucket.reset_in_seconds)) {
      entry.reset_in_seconds = rawBucket.reset_in_seconds;
    }
    buckets[key] = entry;
    changed = true;
  }

  if (!changed) return false;
  const maxTs = Math.max(
    ts,
    existing && typeof existing.updated_at === 'number' ? existing.updated_at : 0
  );
  const payload = JSON.stringify({ updated_at: maxTs, buckets });
  try {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    const tmp = `${filePath}.tmp.${process.pid}`;
    fs.writeFileSync(tmp, payload, 'utf8');
    try {
      fs.renameSync(tmp, filePath);
    } catch {
      fs.writeFileSync(filePath, payload, 'utf8');
      try { fs.unlinkSync(tmp); } catch { /* ignorar */ }
    }
    return true;
  } catch {
    return false;
  }
}

function mergeQuotaWithGlobal(localQuota, localCachedAt, globalQuota, maxGlobalAgeMs = 12 * 3600 * 1000) {
  const localTs = typeof localCachedAt === 'number' && Number.isFinite(localCachedAt) ? localCachedAt : 0;
  const now = Date.now();
  const hasLocal = Boolean(localQuota && typeof localQuota === 'object');
  const gBuckets = globalQuota && globalQuota.buckets && typeof globalQuota.buckets === 'object'
    ? globalQuota.buckets
    : null;

  if (!hasLocal && !gBuckets) {
    return { quota: null, timestamps: {} };
  }

  const merged = {};
  const timestamps = {};
  const keys = new Set([
    ...(hasLocal ? Object.keys(localQuota) : []),
    ...(gBuckets ? Object.keys(gBuckets) : []),
  ]);

  for (const key of keys) {
    const lb = hasLocal && localQuota[key] && typeof localQuota[key].remaining_fraction === 'number'
      ? localQuota[key]
      : null;
    const gbRaw = gBuckets && gBuckets[key] && typeof gBuckets[key].remaining_fraction === 'number'
      ? gBuckets[key]
      : null;
    const gTs = gbRaw && typeof gbRaw.updated_at === 'number' ? gbRaw.updated_at : 0;
    const gb = gbRaw && (now - gTs <= maxGlobalAgeMs) ? gbRaw : null;

    if (gb && (!lb || gTs > localTs)) {
      merged[key] = gb;
      timestamps[key] = gTs;
    } else if (lb) {
      merged[key] = lb;
      timestamps[key] = localTs;
    }
  }

  return Object.keys(merged).length > 0
    ? { quota: merged, timestamps }
    : { quota: null, timestamps: {} };
}

module.exports = {
  SKINS,
  SKIN_LABELS,
  VIEWS,
  STATUSLINE_MODES,
  DEFAULT_PREFS,
  getCliDir,
  getSessionsDir,
  sanitizeSessionId,
  getSessionId,
  getPrefsPath,
  getEnvCachePath,
  getCachePath,
  getGlobalQuotaPath,
  getSettingsPath,
  detectTerminalEnv,
  getPanelAlivePath,
  discoverUnboundSession,
  pruneStaleSessions,
  isPidRunning,
  writePanelAlive,
  clearPanelAlive,
  isPanelAlive,
  normalizePrefs,
  loadPrefs,
  savePrefs,
  nextSkin,
  readGlobalQuota,
  writeGlobalQuota,
  mergeQuotaWithGlobal,
};
