#!/usr/bin/env node
'use strict';

// ============================================================================
//  CuotaAGY — Panel vivo TrueColor (panel.js)
//
//  Mascota AgyPet procedural (Classic / Dark / Gemini) + Gato ASCII a ~12 FPS,
//  telemetría completa de Antigravity CLI, baja latencia vía fs.watch en caché
//  y transcript incremental, vista Full/Mini y controles por teclado + ratón.
//
//  Uso:
//    node panel.js              → bucle vivo (Alt+Q / Ctrl+C para salir)
//    node panel.js --mini       → abrir en vista compacta
//    node panel.js --full       → abrir en vista completa
//    node panel.js --skin dark  → classic | dark | gemini | cat
//    node panel.js --demo       → recorre los 20 moods automáticamente
//    node panel.js --single     → no abrir si ya existe otro panel activo
//    node panel.js --no-mouse   → desactiva reporte de clics SGR
//    node panel.js --once       → un solo frame y salir (pruebas)
//    node panel.js --help       → mostrar ayuda y atajos
// ============================================================================

const fs = require('fs');
const path = require('path');
const { execFile } = require('child_process');
const { version: CUOTAAGY_VERSION } = require('./version.json');

const { MOODS } = require('./mascot/agypet-engine');
const { PRESETS, renderMascotAnsi, supportsTrueColor } = require('./mascot/ansi-renderer');
const { createMoodTracker, resolveMood, MOOD_LABELS } = require('./mascot/mood-mapper');
const {
  SKINS,
  SKIN_LABELS,
  STATUSLINE_MODES,
  sanitizeSessionId,
  getPrefsPath,
  getCachePath,
  getGlobalQuotaPath,
  getPanelAlivePath,
  getSettingsPath,
  discoverUnboundSession,
  pruneStaleSessions,
  isPidRunning,
  writePanelAlive,
  clearPanelAlive,
  isPanelAlive,
  loadPrefs,
  savePrefs,
  nextSkin,
  readGlobalQuota,
  writeGlobalQuota,
  mergeQuotaWithGlobal,
} = require('./mascot/prefs');
const {
  sanitizeUntrustedInline,
  visibleLen,
  truncateAnsi,
  padRightAnsi,
  fmtTokens,
  shortName,
  shortArg,
  resolveQuotaFamilies,
  getFamilyModelLabel,
  parseAgyUsageJson,
  resolveAgyExecutable,
  readGitBranch,
  classifyTranscriptLine,
  resolveActivityFromLines,
  resolveTranscriptPath,
} = require('./mascot/telemetry');

// ── Rutas y argumentos CLI ───────────────────────────────────────────────────

const ARGV = process.argv.slice(2);
const ONCE = ARGV.includes('--once');
const NO_MOUSE = ARGV.includes('--no-mouse');
const START_DEMO = ARGV.includes('--demo');
const SINGLE_INSTANCE = ARGV.includes('--single');

function getArgValue(flag) {
  const idx = ARGV.indexOf(flag);
  if (idx >= 0 && idx + 1 < ARGV.length) return ARGV[idx + 1];
  const eq = ARGV.find((a) => a.startsWith(`${flag}=`));
  return eq ? eq.slice(flag.length + 1) : null;
}

const CLI_SKIN = getArgValue('--skin');
const CLI_VIEW = ARGV.includes('--mini') ? 'mini' : (ARGV.includes('--full') ? 'full' : null);
const CLI_SESSION_ID = getArgValue('--session-id');
const CLI_PARENT_PID = getArgValue('--parent-pid');
const PARENT_PID = CLI_PARENT_PID && /^\d+$/.test(CLI_PARENT_PID) ? parseInt(CLI_PARENT_PID, 10) : 0;
const SESSION_FILE = getArgValue('--session-file');
const SET_SKIN = getArgValue('--set-skin');
const SET_SL = getArgValue('--set-sl');
const SHOW_HELP = ARGV.includes('--help') || ARGV.includes('-h');

const IS_MANUAL_BINDING = !CLI_SESSION_ID && !process.env.CUOTAAGY_SESSION && !ONCE && !START_DEMO && !SHOW_HELP && !SET_SKIN && !SET_SL && !process.env.CUOTAAGY_CACHE && !process.env.CUOTAAGY_ALIVE;
let ACTIVE_SESSION_ID = sanitizeSessionId(CLI_SESSION_ID || process.env.CUOTAAGY_SESSION || '');
if (IS_MANUAL_BINDING) {
  const bound = discoverUnboundSession({ env: process.env, cwd: process.cwd() });
  if (bound && bound.sessionId) {
    ACTIVE_SESSION_ID = bound.sessionId;
  }
}

let CACHE_PATH = getCachePath({ env: process.env, sessionId: ACTIVE_SESSION_ID });
let ALIVE_PATH = getPanelAlivePath({ env: process.env, sessionId: ACTIVE_SESSION_ID });
const GLOBAL_QUOTA_PATH = getGlobalQuotaPath(process.env);
const SETTINGS_PATH = getSettingsPath();
const PREFS_PATH = getPrefsPath();
const UPDATE_STATE_PATH = path.join(path.dirname(PREFS_PATH), 'cuotaagy-update.json');

if (SHOW_HELP) {
  console.log([
    `CuotaAGY v${CUOTAAGY_VERSION} — Panel vivo TrueColor para Antigravity CLI (agy)`,
    '',
    'Uso: node panel.js [opciones]',
    '  --full | --mini            Abrir en vista completa o compacta',
    '  --skin <nombre>            classic | dark | gemini | cat',
    '  --demo                     Recorrer los 20 moods en vivo',
    '  --single                   Salir si ya hay otro panel abierto para esta sesión',
    '  --session-id <id>          Vincular este panel a una sesión aislada de agy',
    '  --parent-pid <pid>         Cerrar automáticamente si el proceso padre termina',
    '  --no-mouse                 Desactivar clics SGR del ratón',
    '  --once                     Renderizar un frame y salir',
    '  --set-skin <nombre>        Guardar skin predeterminada y salir',
    '  --set-sl <box|minimal>     Guardar modo de statusline al cerrar panel',
    '  Alt+C                      Consultar ahora si hay actualizaciones',
    '  Alt+U                      Actualizar a la release disponible',
    '  --help | -h                Mostrar esta ayuda',
    '',
    'Atajos en vivo: Alt+S skin · Alt+1..4 skin directa · Alt+V vista · Alt+L sl',
    '                Alt+C buscar update · Alt+U instalar · Alt+R recargar cuota · Alt+H audífonos',
    '                Alt+D bailar · Alt+M demo (←/→) · Alt+Q salir',
  ].join('\n'));
  process.exit(0);
}

if (CLI_SKIN && !SKINS.includes(CLI_SKIN)) {
  console.error(`Skin inválida: "${CLI_SKIN}". Usa: ${SKINS.join(' | ')}`);
  process.exit(1);
}

// Comandos rápidos de configuración sin abrir el panel
if (SET_SKIN || SET_SL) {
  const cur = loadPrefs(PREFS_PATH);
  if (SET_SKIN) {
    if (!SKINS.includes(SET_SKIN)) {
      console.error(`Skin inválida: "${SET_SKIN}". Usa: ${SKINS.join(' | ')}`);
      process.exit(1);
    }
    cur.skin = SET_SKIN;
  }
  if (SET_SL) {
    if (!STATUSLINE_MODES.includes(SET_SL)) {
      console.error(`Modo de statusline inválido: "${SET_SL}". Usa: ${STATUSLINE_MODES.join(' | ')}`);
      process.exit(1);
    }
    cur.statuslineMode = SET_SL;
  }
  savePrefs(cur, PREFS_PATH);
  console.log(`CuotaAGY actualizado → skin: ${SKIN_LABELS[cur.skin]}, statusline al cerrar panel: ${cur.statuslineMode}`);
  process.exit(0);
}

// ── Constantes de tiempo y paleta ────────────────────────────────────────────

const TICK_MS = 85;             // ~11.8 FPS activo (cadencia nativa de AgyPet)
const IDLE_TICK_MS = 280;       // ~3.5 FPS en reposo/Sleeping (ahorro de CPU con varios paneles)
const STALE_MS = 30000;         // > 30 s sin sync → Sleeping
const CACHE_POLL_MS = 500;      // respaldo por si fs.watch pierde un evento
const DEMO_STEP_MS = 2500;      // intervalo entre moods en modo --demo
const TRUE_COLOR = supportsTrueColor();

const RESET = '\x1b[0m';
const BOLD = '\x1b[1m';
const DIM = '\x1b[2m';
const fg = (code) => `\x1b[38;5;${code}m`;
const bg = (code) => `\x1b[48;5;${code}m`;

const C = {
  sep: fg(244),
  faint: fg(240),
  label: fg(245),
  text: fg(252),
  model: fg(98),
  git: fg(161),
  dir: fg(31),
  ok: fg(35),
  info: fg(39),
  warn: fg(172),
  bad: fg(196),
  accent: fg(135),
  gemini: fg(39),
  claude: fg(208),
  action: fg(39),
  btnBg: bg(236),
  btnActiveBg: bg(24),
  btnFg: fg(252),
  btnCloseBg: bg(52),
};

const H5_SEC = 5 * 3600;
const D7_SEC = 7 * 24 * 3600;

// ── Estado reactivo de datos, caché, settings y transcript ───────────────────

let prefs = loadPrefs(PREFS_PATH);
let updateState = null;
if (CLI_SKIN && SKINS.includes(CLI_SKIN)) prefs.skin = CLI_SKIN;
if (CLI_VIEW) prefs.view = CLI_VIEW;

let cachedPayload = null;
let lastCacheReadAt = 0;
let globalQuotaCache = null;
let lastGlobalQuotaReadAt = 0;
let isRefreshingQuota = false;
let isCheckingUpdates = false;
let lastAutoRefreshAt = 0;
let settingsCache = { data: {}, at: 0 };
let gitCache = { dir: '', branch: null, at: 0 };

// Transcript incremental (baja latencia < 30 ms)
let transcriptState = {
  path: null,
  offset: 0,
  activity: null,
  pendingCalls: 0,
  lastEventAt: 0,
  watcher: null,
  dirWatched: null,
};

const moodTracker = createMoodTracker();

// Estado interactivo de la mascota
let tick = 0;
let demoMode = START_DEMO;
let demoIdx = 0;
let lastDemoStepAt = Date.now();
let danceTicks = 0;
let pressTicks = 0;
let hurtTicks = 0;
let clickStreak = 0;
let lastClickMs = 0;
let statusFlash = { text: '', until: 0 };

// Hitboxes calculados en cada render (coordenadas 1-based de terminal)
let currentHitboxes = [];

function flashMsg(text, ms = 1800) {
  statusFlash = { text, until: Date.now() + ms };
}

function readUpdateStateNow() {
  try {
    updateState = JSON.parse(fs.readFileSync(UPDATE_STATE_PATH, 'utf8'));
  } catch {
    updateState = null;
  }
}

function readCacheNow() {
  lastCacheReadAt = Date.now();
  try {
    const j = JSON.parse(fs.readFileSync(CACHE_PATH, 'utf8'));
    if (j && typeof j.cached_at === 'number' && j.payload && typeof j.payload === 'object') {
      cachedPayload = j;
      syncTranscriptWatcher(resolveTranscriptPath(j.payload));
      return j;
    }
  } catch {
    // caché aún inexistente o a medio escribir
  }
  return cachedPayload;
}

function readGlobalQuotaNow() {
  lastGlobalQuotaReadAt = Date.now();
  const gq = readGlobalQuota(GLOBAL_QUOTA_PATH);
  if (gq) globalQuotaCache = gq;
  return globalQuotaCache;
}

function refreshQuota(silent = false) {
  if (ONCE || isRefreshingQuota) return;
  isRefreshingQuota = true;
  if (!silent) {
    flashMsg('Recargando cuota…', 4000);
    scheduleImmediatePaint();
  }
  const agyBin = resolveAgyExecutable(process.env);
  execFile(
    agyBin,
    ['usage', '--json'],
    { timeout: 10000, windowsHide: true, maxBuffer: 512 * 1024 },
    (err, stdout) => {
      isRefreshingQuota = false;
      if (err) {
        if (!silent) flashMsg('No se pudo recargar cuota (agy usage)', 2500);
        scheduleImmediatePaint();
        return;
      }
      const parsed = parseAgyUsageJson(String(stdout || ''));
      if (parsed) {
        const ts = Date.now();
        writeGlobalQuota(parsed, ts, GLOBAL_QUOTA_PATH);
        readGlobalQuotaNow();
        if (!silent) flashMsg('Cuota actualizada');
      } else if (!silent) {
        flashMsg('Sin datos de cuota en respuesta', 2500);
      }
      scheduleImmediatePaint();
    }
  );
}

function readSettingsCached() {
  const now = Date.now();
  if (now - settingsCache.at < 5000) return settingsCache.data;
  settingsCache.at = now;
  try {
    settingsCache.data = JSON.parse(fs.readFileSync(SETTINGS_PATH, 'utf8'));
  } catch {
    settingsCache.data = {};
  }
  return settingsCache.data;
}

function readGitBranchCached(dir) {
  if (!dir) return null;
  const now = Date.now();
  if (gitCache.dir === dir && now - gitCache.at < 2000) return gitCache.branch;
  gitCache.dir = dir;
  gitCache.at = now;
  gitCache.branch = readGitBranch(dir);
  return gitCache.branch;
}

// ── Parser de transcript incremental (sin partir líneas ni UTF-8) ────────────

const TRANSCRIPT_CHUNK_BYTES = 65536;

function readTranscriptIncremental(filePath) {
  if (!filePath || typeof filePath !== 'string') return false;
  try {
    const st = fs.statSync(filePath);
    if (!st.isFile() || st.size === 0) return false;

    let readStart;
    let isIncremental = false;
    if (transcriptState.path === filePath && transcriptState.offset > 0 && st.size >= transcriptState.offset) {
      if (st.size === transcriptState.offset) return false;
      // Si el crecimiento supera 64 KB (ej. lectura grande de archivo), saltar a la cola reciente
      if (st.size - transcriptState.offset > TRANSCRIPT_CHUNK_BYTES) {
        readStart = st.size - TRANSCRIPT_CHUNK_BYTES;
      } else {
        readStart = transcriptState.offset;
        isIncremental = true;
      }
    } else {
      readStart = Math.max(0, st.size - TRANSCRIPT_CHUNK_BYTES);
    }

    const len = st.size - readStart;
    const fd = fs.openSync(filePath, 'r');
    let buf;
    try {
      buf = Buffer.alloc(len);
      fs.readSync(fd, buf, 0, len, readStart);
    } finally {
      fs.closeSync(fd);
    }

    // Avanzar el offset solo hasta el último salto de línea completo (evita cortar JSON o UTF-8)
    const lastNl = buf.lastIndexOf(0x0a);
    let sliceStart = 0;
    if (readStart > 0 && !isIncremental) {
      const firstNl = buf.indexOf(0x0a);
      if (firstNl >= 0 && (lastNl < 0 || firstNl < lastNl)) {
        sliceStart = firstNl + 1;
      }
    }
    let text;
    if (lastNl >= 0) {
      transcriptState.offset = readStart + lastNl + 1;
      text = buf.subarray(sliceStart, lastNl + 1).toString('utf8');
    } else {
      text = buf.subarray(sliceStart).toString('utf8');
      if (classifyTranscriptLine(text.trim())) {
        transcriptState.offset = readStart + len;
      }
    }

    const lines = text.split('\n');
    if (isIncremental) {
      let changed = false;
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim();
        if (!line.startsWith('{')) continue;
        const ev = classifyTranscriptLine(line);
        if (!ev) continue;
        if (ev.kind === 'tool') {
          transcriptState.activity = ev.tool;
          transcriptState.pendingCalls = ev.count;
          transcriptState.lastEventAt = Date.now();
          changed = true;
        } else if (ev.kind === 'result') {
          if (transcriptState.pendingCalls > 0) transcriptState.pendingCalls--;
          if (transcriptState.pendingCalls === 0 && transcriptState.activity !== null) {
            transcriptState.activity = null;
            transcriptState.lastEventAt = Date.now();
            changed = true;
          }
        } else if (ev.kind === 'clear') {
          transcriptState.pendingCalls = 0;
          if (transcriptState.activity !== null) {
            transcriptState.activity = null;
            transcriptState.lastEventAt = Date.now();
            changed = true;
          }
        }
      }
      return changed;
    }

    const resolved = resolveActivityFromLines(lines);
    const prevKey = transcriptState.activity ? `${transcriptState.activity.name}:${transcriptState.activity.arg}` : '';
    const nextKey = resolved.activity ? `${resolved.activity.name}:${resolved.activity.arg}` : '';
    transcriptState.activity = resolved.activity;
    transcriptState.pendingCalls = resolved.pendingCalls;
    if (prevKey !== nextKey) {
      transcriptState.lastEventAt = Date.now();
      return true;
    }
  } catch {
    // ignorar si el archivo no existe todavía
  }
  return false;
}

function syncTranscriptWatcher(filePath) {
  if (!filePath || typeof filePath !== 'string') return;
  const samePath = transcriptState.path === filePath;
  if (samePath && transcriptState.watcher) return;

  if (!samePath) {
    if (transcriptState.watcher) {
      try { transcriptState.watcher.close(); } catch { /* ignore */ }
      transcriptState.watcher = null;
    }
    transcriptState.path = filePath;
    transcriptState.offset = 0;
    transcriptState.activity = null;
    transcriptState.pendingCalls = 0;
  }
  readTranscriptIncremental(filePath);

  if (ONCE) return;
  const dir = path.dirname(filePath);
  const base = path.basename(filePath).toLowerCase();
  if (!fs.existsSync(dir)) return;
  try {
    transcriptState.dirWatched = dir;
    transcriptState.watcher = fs.watch(dir, { persistent: false }, (_evt, filename) => {
      if (filename && String(filename).toLowerCase() !== base) return;
      if (readTranscriptIncremental(filePath)) {
        scheduleImmediatePaint();
      }
    });
    transcriptState.watcher.on('error', () => {
      try { transcriptState.watcher.close(); } catch { /* ignore */ }
      transcriptState.watcher = null;
    });
  } catch {
    transcriptState.watcher = null;
  }
}

// ── Formateo de métricas, cuotas y gauges ────────────────────────────────────

function two(n) {
  return String(n).padStart(2, '0');
}

function fmtCountdown(sec) {
  if (!Number.isFinite(sec) || sec <= 0) return '--';
  const s = Math.floor(sec);
  const d = Math.floor(s / 86400);
  const h = Math.floor((s % 86400) / 3600);
  const m = Math.floor((s % 3600) / 60);
  const ss = s % 60;
  if (d > 0) return `${d}d ${two(h)}:${two(m)}:${two(ss)}`;
  return `${two(h)}:${two(m)}:${two(ss)}`;
}

function stateDot(state, stale) {
  if (stale) return `${C.faint}○${RESET}`;
  switch (state) {
    case 'working':
    case 'tool_use':
      return `${C.info}●${RESET}`;
    case 'reviewing':
      return `${C.accent}●${RESET}`;
    case 'error':
      return `${C.bad}●${RESET}`;
    case 'authenticating':
    case 'initializing':
      return `${C.warn}●${RESET}`;
    default:
      return `${C.ok}●${RESET}`;
  }
}

function renderLiveGauge(label, bucket, windowSec, barLen, cachedAt, now) {
  if (!bucket || typeof bucket.remaining_fraction !== 'number') return null;

  const usedFrac = Math.max(0, Math.min(1, 1 - bucket.remaining_fraction));
  const usedPct = usedFrac * 100;

  let resetSec = NaN;
  if (bucket.reset_time) {
    const ms = Date.parse(bucket.reset_time) - now;
    if (Number.isFinite(ms)) resetSec = ms / 1000;
  } else if (typeof bucket.reset_in_seconds === 'number' && bucket.reset_in_seconds > 0) {
    resetSec = bucket.reset_in_seconds - (now - cachedAt) / 1000;
  }
  const hasTime = Number.isFinite(resetSec) && resetSec > 0;
  const elapsed = hasTime ? Math.max(0, Math.min(1, 1 - resetSec / windowSec)) : NaN;

  const exactFill = usedFrac * barLen;
  let fullCells = Math.floor(exactFill);
  const rem = exactFill - fullCells;
  let hasHalf = false;
  if (rem >= 0.75) {
    fullCells += 1;
  } else if (rem >= 0.25 || (usedPct > 0 && exactFill < 0.75)) {
    hasHalf = true;
  }
  fullCells = Math.min(barLen, fullCells);

  const markPos = hasTime ? Math.round(elapsed * barLen) : -1;
  const ahead = hasTime && usedFrac > elapsed;
  const overColor = usedPct >= 85 ? C.bad : C.warn;

  let bar = '';
  for (let i = 0; i < barLen; i++) {
    if (i === markPos) {
      bar += `${BOLD}${C.accent}┃${RESET}`;
    }
    const fillColor = hasTime && i >= markPos ? overColor : C.ok;
    if (i < fullCells) {
      bar += `${fillColor}█${RESET}`;
    } else if (i === fullCells && hasHalf) {
      bar += `${fillColor}▌${RESET}`;
    } else if (hasTime && i < markPos) {
      bar += `${C.faint}▒${RESET}`;
    } else {
      bar += `${C.faint}░${RESET}`;
    }
  }
  if (markPos === barLen) {
    bar += `${BOLD}${C.accent}┃${RESET}`;
  }

  let arrow = '';
  if (hasTime) {
    const diff = usedFrac - elapsed;
    arrow = diff > 0.005 ? '▲' : diff < -0.005 ? '▼' : '=';
  }

  const pulse = Math.floor(now / 500) % 2 === 0;
  const pctColor = usedPct >= 99.5 ? C.bad : (ahead ? (pulse ? C.bad : C.warn) : C.ok);
  const pctStr = `${BOLD}${pctColor}${Math.round(usedPct)}%${arrow}${RESET}`;
  const resetStr = hasTime ? ` ${C.accent}↻${RESET}${C.label}${fmtCountdown(resetSec)}${RESET}` : '';

  return `${BOLD}${C.label}${label}${RESET} ${bar} ${pctStr}${resetStr}`;
}

function renderContextBar(pct, width = 8) {
  const clamped = Math.max(0, Math.min(100, pct));
  const filled = Math.round((clamped / 100) * width);
  const color = clamped >= 80 ? C.bad : clamped >= 50 ? C.warn : C.ok;
  return `${color}${'━'.repeat(filled)}${C.faint}${'─'.repeat(width - filled)}${RESET}`;
}

// ── Construcción de la barra interactiva de botones ──────────────────────────

function makeBtn(id, label, active = false, isClose = false) {
  const b = isClose ? C.btnCloseBg : (active ? C.btnActiveBg : C.btnBg);
  const text = ` ${label} `;
  return {
    id,
    width: text.length,
    rendered: `${b}${C.btnFg}${text}${RESET}`,
  };
}

function buildButtonRows(totalInnerW, startRowNumber, isMini) {
  const skinName = SKIN_LABELS[prefs.skin] || 'Classic';
  const viewName = isMini ? 'Mini' : 'Full';
  const slName = prefs.statuslineMode === 'minimal' ? 'Min' : 'Box';
  const allBtns = [
    makeBtn('skin', `Alt+S:${skinName}`, true),
    makeBtn('view', `Alt+V:${viewName}`, false),
    makeBtn('sl_mode', `SL:${slName}`, prefs.statuslineMode === 'minimal'),
    makeBtn('refresh_quota', isRefreshingQuota ? '↻…' : '↻', isRefreshingQuota),
    makeBtn('headphones', prefs.headphones ? '♪ON' : '♪Off', prefs.headphones),
    makeBtn('dance', 'Bailar', danceTicks > 0),
    makeBtn('demo', demoMode ? 'Demo:ON' : 'Demo', demoMode),
    makeBtn('check_updates', isCheckingUpdates ? 'Buscando…' : 'Alt+C:Buscar', isCheckingUpdates),
  ];
  if (updateState && updateState.status === 'update-available') {
    allBtns.push(makeBtn('update', `Alt+U:${updateState.availableVersion || 'Update'}`, true));
  }
  if (demoMode) {
    allBtns.push(makeBtn('demo_prev', '◀', false));
    allBtns.push(makeBtn('demo_next', '▶', false));
  }
  const closeBtn = makeBtn('quit', '✕', false, true);
  const availW = totalInnerW - 2;

  // Empacar en 1 fila si caben todos, o en 2 filas limpias en splits estrechos
  const rows = [[]];
  let curW = 0;
  for (const btn of allBtns) {
    const need = curW === 0 ? btn.width : curW + 1 + btn.width;
    if (need > availW && curW > 0) {
      rows.push([btn]);
      curW = btn.width;
    } else {
      rows[rows.length - 1].push(btn);
      curW = need;
    }
  }
  // Colocar [✕] al final de la última fila (o en fila nueva si no cabe)
  const lastRow = rows[rows.length - 1];
  const lastW = lastRow.reduce((s, b, i) => s + b.width + (i > 0 ? 1 : 0), 0);
  const closeOnLast = (lastW === 0 ? closeBtn.width : lastW + 1 + closeBtn.width) <= availW;
  if (!closeOnLast) rows.push([]);

  const lines = [];
  const hits = [];
  for (let r = 0; r < rows.length; r++) {
    const rowBtns = rows[r];
    const rowNum = startRowNumber + r;
    const isLast = r === rows.length - 1;
    let line = '';
    let col = 3; // col 1='│', col 2=' '
    for (let i = 0; i < rowBtns.length; i++) {
      const btn = rowBtns[i];
      if (i > 0) { line += ' '; col += 1; }
      line += btn.rendered;
      hits.push({ id: btn.id, row: rowNum, x1: col, x2: col + btn.width - 1 });
      col += btn.width;
    }
    const usedW = col - 3;
    if (isLast) {
      const spacer = Math.max(0, availW - usedW - closeBtn.width);
      line += ' '.repeat(spacer) + closeBtn.rendered;
      const closeX = 3 + usedW + spacer;
      hits.push({ id: closeBtn.id, row: rowNum, x1: closeX, x2: closeX + closeBtn.width - 1 });
    } else {
      line += ' '.repeat(Math.max(0, availW - usedW));
    }
    lines.push(line);
  }

  return { lines, hits };
}

// ── Render de un frame completo (side-by-side en ancho, apilado en split estrecho) ──

function resolveLayout() {
  const termCols = Number(process.env.CUOTAAGY_COLS) || (ONCE ? 100 : (process.stdout.columns || 100));
  const termRows = Number(process.env.CUOTAAGY_ROWS) || (ONCE ? 35 : (process.stdout.rows || 30));
  const minFullRows = demoMode ? 17 : 16;
  if (prefs.view === 'full' && termCols >= 64 && termRows >= minFullRows) {
    const rightW = Math.min(42, termCols - 38);
    return {
      mode: 'side',
      isMini: false,
      presetKey: 'full',
      rightW,
      termCols,
      termRows,
      compactVert: termRows < 19,
    };
  }
  if (termCols >= 64) {
    return { mode: 'side', isMini: true, presetKey: 'mini', rightW: 40, termCols, termRows, compactVert: termRows < 19 };
  }
  // Split estrecho (< 64 col): layout vertical apilado que NUNCA desborda ni en ancho ni en alto
  const outerW = Math.max(20, Math.min(62, termCols - 1));
  const innerW = outerW - 2;
  const compactVert = termRows < 25;
  const isMini = prefs.view === 'mini' || compactVert;
  const presetKey = (!isMini && innerW >= 30) ? 'full' : 'mini';
  return { mode: 'stacked', isMini, presetKey, innerW, rightW: innerW - 2, termCols, termRows, compactVert };
}

function renderFrame() {
  const now = Date.now();
  if (!cachedPayload || now - lastCacheReadAt >= CACHE_POLL_MS) {
    readCacheNow();
  }
  if (!globalQuotaCache || now - lastGlobalQuotaReadAt >= CACHE_POLL_MS) {
    readGlobalQuotaNow();
  }

  const cache = cachedPayload;
  const rawData = cache ? cache.payload : {};
  const cachedAt = cache ? cache.cached_at : 0;
  const stale = !cache || now - cachedAt > STALE_MS;

  // Fusionar cuota local con la caché global compartida (sincroniza consumo entre terminales)
  const mergedQuota = mergeQuotaWithGlobal(rawData.quota, cachedAt, globalQuotaCache);
  const data = mergedQuota.quota ? { ...rawData, quota: mergedQuota.quota } : rawData;

  if (!ONCE && !demoMode && !mergedQuota.quota && !isRefreshingQuota && (now - lastAutoRefreshAt > 60000)) {
    lastAutoRefreshAt = now;
    refreshQuota(true);
  }

  const state = stale ? 'idle' : (data.agent_state || 'idle');
  const hasConfirm = !stale && data.tool_confirmation_pending === true;
  const busy = !stale && (state === 'working' || state === 'tool_use');

  const resolvedTranscript = resolveTranscriptPath(data);
  if (busy && resolvedTranscript && (transcriptState.path !== resolvedTranscript || !transcriptState.watcher)) {
    syncTranscriptWatcher(resolvedTranscript);
  }
  const activity = busy ? transcriptState.activity : null;

  // Resolver mood real o modo Demo
  const cfg = readSettingsCached();
  let moodRes;
  if (demoMode) {
    if (!ONCE && now - lastDemoStepAt >= DEMO_STEP_MS) {
      demoIdx = (demoIdx + 1) % MOODS.length;
      lastDemoStepAt = now;
    }
    const dm = MOODS[demoIdx];
    moodRes = { mood: dm, label: MOOD_LABELS[dm] || dm, orbCount: 4, lowUsage: false };
  } else {
    moodRes = resolveMood({ data, stale, activity, now, tracker: moodTracker, settings: cfg });
  }

  const layout = resolveLayout();
  const isMini = layout.isMini;
  const isStacked = layout.mode === 'stacked';
  const presetKey = layout.presetKey;
  const mascotCfg = PRESETS[presetKey];
  const MASCOT_W = mascotCfg.cols;
  const RIGHT_W = layout.rightW;
  const INNER_W = isStacked ? layout.innerW : (1 + MASCOT_W + 3 + RIGHT_W + 1);

  // Render de la mascota
  const mascotState = {
    dance: danceTicks,
    press: pressTicks,
    hurt: hurtTicks,
    headphones: prefs.headphones,
    lowUsage: moodRes.lowUsage,
  };
  const lookX = Math.sin(tick * 0.06) * 0.45;
  const lookY = Math.cos(tick * 0.04) * 0.2;
  const mascotRows = renderMascotAnsi({
    skin: prefs.skin,
    mood: moodRes.mood,
    tick,
    state: mascotState,
    orbCount: moodRes.orbCount,
    lookX,
    lookY,
    preset: presetKey,
    trueColor: TRUE_COLOR,
  });

  // ── Encabezado con proyecto, rama git y cycle_mode ──
  const cwd = (data.workspace && data.workspace.current_dir) || data.cwd || '';
  const folder = cwd ? path.basename(cwd) : '';
  const branch = readGitBranchCached(cwd);
  const modeLabel = data.cycle_mode
    ? (data.cycle_mode === 'accept-edits' ? 'edits' : sanitizeUntrustedInline(data.cycle_mode))
    : null;

  const titleTag = INNER_W < 24 ? '✦ AGY' : (isMini ? '✦ CuotaAGY · Mini' : '✦ CuotaAGY');
  const titleSeg = `${C.sep}─┤ ${RESET}${BOLD}${C.gemini}${titleTag}${RESET}${C.sep} ├${RESET}`;
  let rightHdr = '';
  const maxHdrRight = Math.max(0, INNER_W - visibleLen(titleSeg) - 3);
  if ((folder || branch || modeLabel) && maxHdrRight >= 6) {
    const parts = [];
    if (folder) parts.push(`${C.dir}${shortName(folder, 14)}${RESET}`);
    if (branch) parts.push(`${C.git}⎇ ${shortName(branch, 12)}${RESET}`);
    if (modeLabel && !isMini && !isStacked) parts.push(`${C.label}(${modeLabel})${RESET}`);
    const cand = ` ${parts.join(` ${C.sep}·${RESET} `)} `;
    rightHdr = visibleLen(cand) <= maxHdrRight ? cand : ` ${truncateAnsi(parts.join(` ${C.sep}·${RESET} `), Math.max(4, maxHdrRight - 2))} `;
  }
  const fillDash = Math.max(1, INNER_W - visibleLen(titleSeg) - visibleLen(rightHdr) - 1);
  const boxTop = `${C.sep}╭${titleSeg}${'─'.repeat(fillDash)}${rightHdr}${C.sep}─╮${RESET}`;

  // ── Filas de telemetría de Antigravity ──
  const rows = [];

  // 1. Modelo + effort + costo
  const modelName = sanitizeUntrustedInline((data.model && (data.model.display_name || data.model.id)) || 'Antigravity').trim() || 'Antigravity';
  let modelSeg = `${stateDot(state, stale)} ${BOLD}${C.model}${shortName(modelName, RIGHT_W < 42 ? 18 : 24)}${RESET}`;
  if (data.model && data.model.effort) {
    modelSeg += ` ${C.label}[${sanitizeUntrustedInline(data.model.effort)}]${RESET}`;
  }
  if (data.cost && typeof data.cost.total_usd === 'number' && data.cost.total_usd > 0) {
    const est = data.cost.estimated ? '~' : '';
    modelSeg += ` ${C.sep}·${RESET} ${C.warn}${est}$${data.cost.total_usd.toFixed(2)}${RESET}`;
    if (!isMini && RIGHT_W >= 42 && typeof data.cost.subagent_usd === 'number' && data.cost.subagent_usd > 0) {
      modelSeg += `${C.label}(+${data.cost.subagent_usd.toFixed(2)})${RESET}`;
    }
  }
  rows.push(modelSeg);

  // 2. Actividad en vivo + etiqueta de mood (presupuesto dinámico para que [Mood] no desaparezca)
  const moodTag = `${C.faint}[${moodRes.label}]${RESET}`;
  const showMoodTag = !isMini || isStacked;
  const confirmSuffix = hasConfirm ? ` ${BOLD}${C.warn}⚠ confirmar${RESET}` : '';
  let statusLeft;
  if (demoMode) {
    statusLeft = `${C.accent}★ Demo ${demoIdx + 1}/${MOODS.length}:${RESET} ${BOLD}${C.text}${moodRes.mood}${RESET}`;
  } else if (activity) {
    const nameSeg = `${C.action}⏵${RESET}${BOLD}${C.info}${shortName(activity.name, 14)}${RESET}`;
    const reserved = (showMoodTag ? visibleLen(moodTag) + 1 : 0) + visibleLen(confirmSuffix);
    const argBudget = Math.max(6, RIGHT_W - visibleLen(nameSeg) - 3 - reserved);
    const arg = shortArg(activity.arg, argBudget);
    statusLeft = `${nameSeg}${arg ? ` ${C.label}· ${arg}${RESET}` : ''}`;
  } else if (state === 'working') {
    statusLeft = `${C.action}⏵${RESET}${C.label}pensando…${RESET}`;
  } else if (state === 'tool_use') {
    statusLeft = `${C.action}⏵${RESET}${C.label}trabajando…${RESET}`;
  } else if (stale) {
    statusLeft = `${C.warn}esperando a agy…${RESET}`;
  } else if (state === 'reviewing') {
    statusLeft = `${C.accent}revisando…${RESET}`;
  } else if (state === 'authenticating' || state === 'initializing') {
    statusLeft = `${C.warn}iniciando…${RESET}`;
  } else if (state === 'error') {
    statusLeft = `${BOLD}${C.bad}⚠ sin señal${RESET}`;
  } else {
    statusLeft = `${C.ok}✓ listo${RESET}`;
  }
  statusLeft += confirmSuffix;

  const moodGap = RIGHT_W - visibleLen(statusLeft) - visibleLen(moodTag);
  if (showMoodTag && moodGap >= 1) {
    rows.push(`${statusLeft}${' '.repeat(moodGap)}${moodTag}`);
  } else {
    rows.push(statusLeft);
  }

  if (!isMini && !layout.compactVert) {
    rows.push(`${C.faint}${'─'.repeat(RIGHT_W)}${RESET}`);
  }

  // 3. Cuotas por familia (ancho de barra adaptable para nunca desbordar, sin mezclar familias)
  if (data.quota && typeof data.quota === 'object') {
    const barLen = RIGHT_W >= 42 ? 16 : (RIGHT_W >= 36 ? 12 : (RIGHT_W >= 28 ? 8 : 5));
    const families = resolveQuotaFamilies(data, { settings: cfg, colors: C });
    const multiFamily = families.length > 1;
    const effortSeg = data.model && data.model.effort ? ` ${C.label}[${sanitizeUntrustedInline(data.model.effort)}]${RESET}` : '';

    for (const fam of families) {
      const q5h = data.quota[fam.k5h] || null;
      const q7d = data.quota[fam.k7d] || null;
      const ts5h = mergedQuota.timestamps[fam.k5h] || cachedAt;
      const ts7d = mergedQuota.timestamps[fam.k7d] || cachedAt;
      const g5h = renderLiveGauge('5h', q5h, H5_SEC, barLen, ts5h, now);
      const g7d = renderLiveGauge('7d', q7d, D7_SEC, barLen, ts7d, now);

      if (!isMini || multiFamily) {
        let tagRow = `${BOLD}${fam.color}${fam.tag}${RESET}`;
        if (multiFamily) {
          const famModel = getFamilyModelLabel(fam, data, cfg);
          if (famModel.model) {
            tagRow += ` ${C.sep}·${RESET} ${BOLD}${C.model}${shortName(famModel.model, Math.max(12, RIGHT_W - 14))}${RESET}`;
            if (famModel.includeEffort) tagRow += effortSeg;
          }
        }
        if (g5h || g7d) rows.push(tagRow);
      }
      if (g5h) rows.push(g5h);
      if (g7d) rows.push(g7d);
    }
  } else {
    rows.push(`${C.label}cuota sin datos aún${RESET}`);
  }

  if (!isMini && !layout.compactVert) {
    rows.push(`${C.faint}${'─'.repeat(RIGHT_W)}${RESET}`);
  }

  // 4. Contexto + tokens + caché + compactación
  const cw = data.context_window;
  if (cw && typeof cw.used_percentage === 'number') {
    const pct = Math.round(cw.used_percentage);
    const pctColor = pct >= 80 ? C.bad : pct >= 50 ? C.warn : C.label;
    const tokIn = fmtTokens(cw.total_input_tokens);
    const tokSize = fmtTokens(cw.context_window_size);
    let ctx = `${C.label}ctx${RESET} ${renderContextBar(pct, RIGHT_W >= 40 ? 8 : 6)} ${pctColor}${pct}%${RESET}`;
    if (tokIn) ctx += ` ${C.label}(${tokIn}${tokSize ? `/${tokSize}` : ''})${RESET}`;
    if (pct >= 80) {
      ctx += ` ${BOLD}${C.bad}⚠compact${RESET}`;
    } else {
      const u = cw.current_usage;
      if (u && typeof u.cache_read_input_tokens === 'number' && u.cache_read_input_tokens > 0) {
        const denom = (u.input_tokens || 0) + u.cache_read_input_tokens + (u.cache_creation_input_tokens || 0);
        if (denom > 0) {
          const hitPct = Math.round((u.cache_read_input_tokens / denom) * 100);
          const hitColor = hitPct >= 60 ? C.ok : hitPct >= 30 ? C.warn : C.label;
          ctx += ` ${C.sep}·${RESET} ${C.label}caché${RESET} ${hitColor}${hitPct}%${RESET}`;
        }
      }
    }
    rows.push(ctx);
  }

  // 5. Subagentes detallados
  const subs = Array.isArray(data.subagents) ? data.subagents : [];
  const runningSubs = subs.filter((s) => s && s.status === 'running');
  if (!isMini && subs.length > 0) {
    if (runningSubs.length > 0) {
      const names = runningSubs.map((s) => sanitizeUntrustedInline(s.name || s.role || 'sub')).slice(0, 3).join(', ');
      rows.push(`${C.accent}sub${RESET} ${BOLD}${C.info}${runningSubs.length} activos:${RESET} ${C.text}${names}${RESET}`);
    } else {
      rows.push(`${C.label}sub ${subs.length} completados${RESET}`);
    }
  }

  // 6. Badges de entorno
  const envBadges = [];
  if (data.sandbox && data.sandbox.enabled) envBadges.push(`${C.warn}sandbox${RESET}`);
  if (data.vim && data.vim.mode) envBadges.push(`${C.accent}vim:${sanitizeUntrustedInline(data.vim.mode)}${RESET}`);
  if (typeof data.task_count === 'number' && data.task_count > 0) envBadges.push(`${C.info}${data.task_count} task${RESET}`);
  if (typeof data.artifact_count === 'number' && data.artifact_count > 0) envBadges.push(`${C.info}${data.artifact_count} art${RESET}`);
  if (typeof data.pending_input_count === 'number' && data.pending_input_count > 0) {
    envBadges.push(`${C.accent}${data.pending_input_count} cola${RESET}`);
  }
  if (isMini && runningSubs.length > 0) {
    envBadges.unshift(`${C.accent}${runningSubs.length} sub${RESET}`);
  }
  if (envBadges.length > 0) {
    rows.push(`${C.label}env${RESET} ${envBadges.join(` ${C.sep}·${RESET} `)}`);
  }

  // ── Ensamblar cuerpo (apilado vertical en split estrecho o 2 columnas en ancho) ──
  const lines = [boxTop];
  const hitboxes = [];

  if (isStacked) {
    // Mascota centrada arriba
    const leftPad = Math.max(0, Math.floor((INNER_W - MASCOT_W) / 2));
    const rightPad = Math.max(0, INNER_W - leftPad - MASCOT_W);
    hitboxes.push({
      id: 'mascot',
      rowStart: 2,
      rowEnd: 2 + mascotRows.length - 1,
      x1: 2 + leftPad,
      x2: 2 + leftPad + MASCOT_W - 1,
    });
    for (const mRow of mascotRows) {
      lines.push(`${C.sep}│${RESET}${' '.repeat(leftPad)}${mRow}${' '.repeat(rightPad)}${C.sep}│${RESET}`);
    }
    lines.push(`${C.sep}├${'─'.repeat(INNER_W)}┤${RESET}`);
    for (const r of rows) {
      const rowNum = lines.length + 1;
      const padded = padRightAnsi(r, RIGHT_W);
      const reloadIdx = padded.indexOf('↻');
      if (reloadIdx >= 0) {
        const xIcon = 3 + visibleLen(padded.slice(0, reloadIdx));
        hitboxes.push({ id: 'refresh_quota', row: rowNum, x1: Math.max(3, xIcon - 1), x2: Math.min(2 + RIGHT_W, xIcon + 9) });
      }
      lines.push(`${C.sep}│${RESET} ${padded} ${C.sep}│${RESET}`);
    }
    lines.push(`${C.sep}├${'─'.repeat(INNER_W)}┤${RESET}`);
  } else {
    const bodyRowsCount = Math.max(mascotCfg.rows, rows.length);
    const mascotTopPad = Math.floor((bodyRowsCount - mascotCfg.rows) / 2);
    const emptyMascot = ' '.repeat(MASCOT_W);

    hitboxes.push({
      id: 'mascot',
      rowStart: 2 + mascotTopPad,
      rowEnd: 2 + mascotTopPad + mascotCfg.rows - 1,
      x1: 3,
      x2: 3 + MASCOT_W - 1,
    });

    const rightColStart = 3 + MASCOT_W + 3; // '│ ' + mascot + ' │ '
    for (let i = 0; i < bodyRowsCount; i++) {
      const rowNum = lines.length + 1;
      const mIdx = i - mascotTopPad;
      const leftCell = (mIdx >= 0 && mIdx < mascotRows.length) ? mascotRows[mIdx] : emptyMascot;
      const rightCell = padRightAnsi(rows[i] || '', RIGHT_W);
      const reloadIdx = rightCell.indexOf('↻');
      if (reloadIdx >= 0) {
        const xIcon = rightColStart + visibleLen(rightCell.slice(0, reloadIdx));
        hitboxes.push({ id: 'refresh_quota', row: rowNum, x1: Math.max(rightColStart, xIcon - 1), x2: Math.min(rightColStart + RIGHT_W - 1, xIcon + 9) });
      }
      lines.push(`${C.sep}│${RESET} ${leftCell} ${C.faint}│${RESET} ${rightCell} ${C.sep}│${RESET}`);
    }
    lines.push(`${C.sep}├${'─'.repeat(MASCOT_W + 2)}┴${'─'.repeat(RIGHT_W + 2)}┤${RESET}`);
  }

  // Barra de botones clicables (1 o 2 filas según el ancho del split)
  const btnStartRow = lines.length + 1;
  const bar = buildButtonRows(INNER_W, btnStartRow, isMini);
  for (const bLine of bar.lines) {
    lines.push(`${C.sep}│${RESET} ${bLine} ${C.sep}│${RESET}`);
  }
  for (const h of bar.hits) hitboxes.push(h);

  // Borde inferior
  lines.push(`${C.sep}╰${'─'.repeat(INNER_W)}╯${RESET}`);

  // Pie de estado truncado al ancho real del terminal para evitar saltos de línea
  const versionTag = `${C.label}CuotaAGY v${CUOTAAGY_VERSION}${RESET}`;
  let foot;
  if (now < statusFlash.until && statusFlash.text) {
    foot = `${versionTag} ${C.sep}·${RESET} ${C.ok}${statusFlash.text}${RESET}`;
  } else if (cache) {
    const agoSec = Math.max(0, (now - cachedAt) / 1000);
    const agoStr = agoSec < 10 ? `${agoSec.toFixed(1)}s` : `${Math.round(agoSec)}s`;
    const liveTag = transcriptState.watcher ? ` ${C.sep}·${RESET} ${C.ok}vivo${RESET}` : '';
    const staleTag = stale ? ` ${C.warn}(inactivo)${RESET}` : '';
    foot = `${versionTag} ${C.sep}·${RESET} ${C.label}sync ${agoStr}${RESET}${liveTag}${staleTag} ${C.sep}·${RESET} ${DIM}Alt+C buscar · Alt+U instalar · Alt+Q salir${RESET}`;
  } else {
    foot = `${versionTag} ${C.sep}·${RESET} ${C.warn}esperando a agy… (Alt+M Demo)${RESET}`;
  }
  if (lines.length < layout.termRows) {
    lines.push(truncateAnsi(foot, INNER_W + 2));
  }

  const visibleLines = lines.length > layout.termRows
    ? lines.slice(0, Math.max(1, layout.termRows))
    : lines;

  currentHitboxes = hitboxes;
  return visibleLines;
}

// ── Acciones interactivas (teclado + ratón) ──────────────────────────────────

function setSkin(skin) {
  if (!SKINS.includes(skin)) return;
  prefs.skin = skin;
  savePrefs(prefs, PREFS_PATH);
  flashMsg(`Skin: ${SKIN_LABELS[skin]} (guardada y sincronizada)`);
  scheduleImmediatePaint();
}

function cycleSkin() {
  setSkin(nextSkin(prefs.skin));
}

function toggleView() {
  prefs.view = prefs.view === 'full' ? 'mini' : 'full';
  savePrefs(prefs, PREFS_PATH);
  firstPaint = true; // limpiar pantalla al cambiar dimensiones del recuadro
  const layout = resolveLayout();
  if (prefs.view === 'full' && layout.isMini) {
    flashMsg(`Vista: Completa guardada (panel ${layout.termCols}×${layout.termRows}; requiere ≥64×16)`);
  } else {
    flashMsg(`Vista: ${prefs.view === 'full' ? 'Completa' : 'Mini'}`);
  }
  scheduleImmediatePaint();
}

function toggleStatuslineMode() {
  prefs.statuslineMode = prefs.statuslineMode === 'box' ? 'minimal' : 'box';
  savePrefs(prefs, PREFS_PATH);
  flashMsg(
    prefs.statuslineMode === 'minimal'
      ? 'Al cerrar panel: statusline minimalista (2 líneas)'
      : 'Al cerrar panel: statusline completo con mascota'
  );
  scheduleImmediatePaint();
}

function toggleHeadphones() {
  prefs.headphones = !prefs.headphones;
  savePrefs(prefs, PREFS_PATH);
  flashMsg(prefs.headphones ? 'Audífonos activados ♪' : 'Audífonos desactivados');
  scheduleImmediatePaint();
}

function triggerDanceOrPoke(fromMascotClick = false) {
  const now = Date.now();
  if (fromMascotClick) {
    if (now - lastClickMs < 1200) {
      clickStreak++;
    } else {
      clickStreak = 1;
    }
    lastClickMs = now;
    if (clickStreak >= 3) {
      hurtTicks = 10;
      danceTicks = 0;
      pressTicks = 0;
      clickStreak = 0;
      flashMsg('¡Auch! (poke)');
      scheduleImmediatePaint();
      return;
    }
  }
  pressTicks = 7;
  danceTicks = 28;
  flashMsg('♪ Bailando');
  scheduleImmediatePaint();
}

function toggleDemo() {
  demoMode = !demoMode;
  lastDemoStepAt = Date.now();
  flashMsg(demoMode ? 'Modo Demo activo (←/→ para navegar)' : 'Modo Demo desactivado');
  scheduleImmediatePaint();
}

function stepDemo(delta) {
  if (!demoMode) demoMode = true;
  demoIdx = (demoIdx + delta + MOODS.length) % MOODS.length;
  lastDemoStepAt = Date.now();
  scheduleImmediatePaint();
}

function startUpdate() {
  if (!updateState || updateState.status !== 'update-available') {
    flashMsg('No hay una actualización disponible');
    scheduleImmediatePaint();
    return;
  }
  const updaterPath = path.join(__dirname, 'updater.js');
  flashMsg(`Actualizando CuotaAGY a ${updateState.availableVersion || ''}...`, 3000);
  scheduleImmediatePaint();
  execFile(process.execPath, [updaterPath, 'update', '--yes', '--force-check'], {
    windowsHide: false,
  }, (err) => {
    if (err) {
      flashMsg(`Actualización fallida: ${err.message}`, 5000);
    } else {
      flashMsg('Actualización iniciada', 3000);
    }
    readUpdateStateNow();
    scheduleImmediatePaint();
  });
}

function checkUpdatesNow() {
  if (isCheckingUpdates) return;
  isCheckingUpdates = true;
  flashMsg('Consultando actualizaciones…', 5000);
  scheduleImmediatePaint();
  const updaterPath = path.join(__dirname, 'updater.js');
  execFile(process.execPath, [updaterPath, 'check', '--force-check', '--quiet'], {
    windowsHide: true,
  }, (err) => {
    isCheckingUpdates = false;
    readUpdateStateNow();
    if (err || (updateState && updateState.status === 'error')) {
      flashMsg(`No se pudieron buscar actualizaciones${updateState && updateState.lastError ? `: ${updateState.lastError}` : ''}`, 5000);
    } else if (updateState && updateState.status === 'update-available') {
      flashMsg(`Actualización disponible: v${updateState.availableVersion}`, 5000);
    } else {
      flashMsg(`CuotaAGY v${CUOTAAGY_VERSION} está al día`, 3500);
    }
    scheduleImmediatePaint();
  });
}

function handleAction(id) {
  switch (id) {
    case 'skin': cycleSkin(); break;
    case 'view': toggleView(); break;
    case 'sl_mode': toggleStatuslineMode(); break;
    case 'refresh_quota': refreshQuota(false); break;
    case 'headphones': toggleHeadphones(); break;
    case 'dance': triggerDanceOrPoke(false); break;
    case 'mascot': triggerDanceOrPoke(true); break;
    case 'demo': toggleDemo(); break;
    case 'demo_prev': stepDemo(-1); break;
    case 'demo_next': stepDemo(1); break;
    case 'check_updates': checkUpdatesNow(); break;
    case 'update': startUpdate(); break;
    case 'quit': shutdown(); break;
    default: break;
  }
}

function handleMouseClick(col, row) {
  for (const h of currentHitboxes) {
    const inRow = h.row !== undefined ? (row === h.row) : (row >= h.rowStart && row <= h.rowEnd);
    if (inRow && col >= h.x1 && col <= h.x2) {
      handleAction(h.id);
      return true;
    }
  }
  return false;
}

function setupInput() {
  if (ONCE || !process.stdin.isTTY) return;
  try {
    process.stdin.setRawMode(true);
  } catch {
    return;
  }
  process.stdin.resume();
  process.stdin.setEncoding('utf8');

  if (!NO_MOUSE) {
    // Activar SGR Mouse Reporting (clic izquierdo)
    process.stdout.write('\x1b[?1000h\x1b[?1006h');
  }

  process.stdin.on('data', (chunk) => {
    // Ctrl+C
    if (chunk === '\x03') {
      shutdown();
      return;
    }

    // Secuencias SGR Mouse: \x1b[<btn;col;rowM (press) o m (release)
    const mouseRe = /\x1b\[<(\d+);(\d+);(\d+)([Mm])/g;
    let m;
    let hadMouse = false;
    while ((m = mouseRe.exec(chunk)) !== null) {
      hadMouse = true;
      const btn = parseInt(m[1], 10);
      const col = parseInt(m[2], 10);
      const row = parseInt(m[3], 10);
      const kind = m[4];
      if (kind === 'M' && btn === 0) {
        handleMouseClick(col, row);
      } else if (kind === 'M' && demoMode && btn === 64) {
        stepDemo(-1);
      } else if (kind === 'M' && demoMode && btn === 65) {
        stepDemo(1);
      }
    }
    if (hadMouse) return;

    // Flechas para modo demo (estándar CSI y modo aplicación SS3)
    if (chunk === '\x1b[C' || chunk === '\x1bOC') { stepDemo(1); return; }
    if (chunk === '\x1b[D' || chunk === '\x1bOD') { stepDemo(-1); return; }

    // Combinaciones Alt+<tecla>: formato estándar (\x1b<c>) o CSI-u (\x1b[<code>;3u)
    let altKey = null;
    if (chunk.length === 2 && chunk[0] === '\x1b') {
      altKey = chunk[1].toLowerCase();
    } else {
      const csiU = chunk.match(/^\x1b\[(\d+);3u$/);
      if (csiU) {
        altKey = String.fromCharCode(parseInt(csiU[1], 10)).toLowerCase();
      }
    }

    if (altKey === 'q') shutdown();
    else if (altKey === 's') cycleSkin();
    else if (altKey === '1') setSkin('classic');
    else if (altKey === '2') setSkin('dark');
    else if (altKey === '3') setSkin('gemini');
    else if (altKey === '4') setSkin('cat');
    else if (altKey === 'v') toggleView();
    else if (altKey === 'l') toggleStatuslineMode();
    else if (altKey === 'r') refreshQuota(false);
    else if (altKey === 'h') toggleHeadphones();
    else if (altKey === 'd') triggerDanceOrPoke(false);
    else if (altKey === 'm') toggleDemo();
    else if (altKey === 'c') checkUpdatesNow();
    else if (altKey === 'u') startUpdate();
  });
}

// ── Watchers de caché y preferencias (baja latencia) ─────────────────────────

const watchers = [];
let cacheWatcher = null;

function attachCacheWatcher() {
  if (ONCE) return;
  if (cacheWatcher) {
    try { cacheWatcher.close(); } catch { /* ignore */ }
    cacheWatcher = null;
  }
  try {
    const cacheDir = path.dirname(CACHE_PATH);
    fs.mkdirSync(cacheDir, { recursive: true });
    const cacheBase = path.basename(CACHE_PATH).toLowerCase();
    let cacheTimer = null;
    const w = fs.watch(cacheDir, { persistent: false }, (_evt, filename) => {
      if (filename && String(filename).toLowerCase() !== cacheBase) return;
      if (cacheTimer) return;
      cacheTimer = setTimeout(() => {
        cacheTimer = null;
        readCacheNow();
        scheduleImmediatePaint();
      }, 6);
    });
    w.on('error', () => { /* polling fallback */ });
    cacheWatcher = w;
  } catch {
    // polling fallback activo
  }

  // 4. Vigilar disponibilidad de nuevas releases
  try {
    const updateDir = path.dirname(UPDATE_STATE_PATH);
    fs.mkdirSync(updateDir, { recursive: true });
    const updateBase = path.basename(UPDATE_STATE_PATH).toLowerCase();
    let updateTimer = null;
    const w = fs.watch(updateDir, { persistent: false }, (_evt, filename) => {
      if (filename && String(filename).toLowerCase() !== updateBase) return;
      if (updateTimer) return;
      updateTimer = setTimeout(() => {
        updateTimer = null;
        readUpdateStateNow();
        scheduleImmediatePaint();
      }, 20);
    });
    w.on('error', () => { /* polling fallback */ });
    watchers.push(w);
  } catch {
    // ignorar
  }
}

function tryRebindManualSession() {
  if (!IS_MANUAL_BINDING) return false;
  const now = Date.now();
  const missingCache = !fs.existsSync(CACHE_PATH);
  const isStale = !cachedPayload || (now - cachedPayload.cached_at > STALE_MS);
  if (ACTIVE_SESSION_ID && !missingCache && !isStale) return false;

  const bound = discoverUnboundSession({ env: process.env, cwd: process.cwd() });
  if (!bound || !bound.sessionId || bound.sessionId === ACTIVE_SESSION_ID) return false;

  clearPanelAlive(ALIVE_PATH);
  ACTIVE_SESSION_ID = bound.sessionId;
  CACHE_PATH = bound.cachePath;
  ALIVE_PATH = bound.alivePath;
  cachedPayload = null;
  writePanelAlive(ALIVE_PATH, ACTIVE_SESSION_ID);
  attachCacheWatcher();
  readCacheNow();
  scheduleImmediatePaint();
  return true;
}

function setupWatchers() {
  if (ONCE) return;

  // 1. Vigilar caché de la sesión/entorno (asegurando que exista el directorio sessions/)
  attachCacheWatcher();

  // 2. Vigilar cuotaagy-prefs.json (sincronización instantánea entre ventanas)
  try {
    const prefsDir = path.dirname(PREFS_PATH);
    const prefsBase = path.basename(PREFS_PATH).toLowerCase();
    let prefsTimer = null;
    const w = fs.watch(prefsDir, { persistent: false }, (_evt, filename) => {
      if (filename && String(filename).toLowerCase() !== prefsBase) return;
      if (prefsTimer) return;
      prefsTimer = setTimeout(() => {
        prefsTimer = null;
        const fresh = loadPrefs(PREFS_PATH);
        const viewChanged = fresh.view !== prefs.view;
        prefs = fresh;
        if (viewChanged) firstPaint = true;
        scheduleImmediatePaint();
      }, 10);
    });
    w.on('error', () => { /* ignorar */ });
    watchers.push(w);
  } catch {
    // ignorar
  }

  // 3. Vigilar quota-global.json (sincronización de consumo de cuota entre terminales)
  try {
    const quotaDir = path.dirname(GLOBAL_QUOTA_PATH);
    fs.mkdirSync(quotaDir, { recursive: true });
    const quotaBase = path.basename(GLOBAL_QUOTA_PATH).toLowerCase();
    let quotaTimer = null;
    const w = fs.watch(quotaDir, { persistent: false }, (_evt, filename) => {
      if (filename && String(filename).toLowerCase() !== quotaBase) return;
      if (quotaTimer) return;
      quotaTimer = setTimeout(() => {
        quotaTimer = null;
        readGlobalQuotaNow();
        scheduleImmediatePaint();
      }, 10);
    });
    w.on('error', () => { /* polling fallback */ });
    watchers.push(w);
  } catch {
    // polling fallback activo
  }
}

// ── Bucle de pintado (Synchronized Output, flicker-free) ─────────────────────

let firstPaint = true;
let paintScheduled = false;
let timer = null;
let heartbeatTimer = null;
let cleanedUp = false;

function paint() {
  paintScheduled = false;
  const lines = renderFrame();

  if (ONCE) {
    process.stdout.write(`${lines.join('\n')}\n`);
    return;
  }

  const clear = firstPaint ? '\x1b[2J' : '';
  firstPaint = false;
  const body = lines.map((l) => `${l}\x1b[K`).join('\n');
  // DEC Synchronized Output (2026) sin '\n' final para no provocar scroll en la última fila del viewport
  process.stdout.write(`\x1b[?2026h\x1b[H${clear}${body}\x1b[J\x1b[?2026l`);
}

function scheduleImmediatePaint() {
  if (ONCE || paintScheduled) return;
  paintScheduled = true;
  setImmediate(() => {
    paint();
    scheduleNextTick();
  });
}

function cleanupTerminal() {
  if (cleanedUp) return;
  cleanedUp = true;
  if (timer) clearTimeout(timer);
  if (heartbeatTimer) clearInterval(heartbeatTimer);
  clearPanelAlive(ALIVE_PATH);
  if (cacheWatcher) {
    try { cacheWatcher.close(); } catch { /* ignore */ }
    cacheWatcher = null;
  }
  for (const w of watchers) {
    try { w.close(); } catch { /* ignore */ }
  }
  if (transcriptState.watcher) {
    try { transcriptState.watcher.close(); } catch { /* ignore */ }
  }
  if (!ONCE) {
    try {
      if (process.stdin.isTTY) process.stdin.setRawMode(false);
    } catch { /* ignore */ }
    process.stdout.write('\x1b[?1006l\x1b[?1000l\x1b[?2026l\x1b[?25h\x1b[2J\x1b[H');
  }
}

function shutdown(cleanupOrphanedSession = false) {
  if (cleanupOrphanedSession === true) {
    if (ACTIVE_SESSION_ID && path.basename(CACHE_PATH) === `cache-${ACTIVE_SESSION_ID}.json`) {
      try { fs.unlinkSync(CACHE_PATH); } catch { /* ignore */ }
    }
    if (SESSION_FILE) {
      try { fs.unlinkSync(SESSION_FILE); } catch { /* ignore */ }
    }
  }
  cleanupTerminal();
  process.exit(0);
}

function getNextTickDelay() {
  const now = Date.now();
  const isSleepingIdle =
    !demoMode &&
    danceTicks === 0 &&
    pressTicks === 0 &&
    hurtTicks === 0 &&
    (!cachedPayload || (now - cachedPayload.cached_at > STALE_MS));
  return isSleepingIdle ? IDLE_TICK_MS : TICK_MS;
}

function scheduleNextTick() {
  if (cleanedUp || ONCE) return;
  if (timer) clearTimeout(timer);
  timer = setTimeout(() => {
    tick++;
    if (danceTicks > 0) danceTicks--;
    if (pressTicks > 0) pressTicks--;
    if (hurtTicks > 0) hurtTicks--;
    paint();
    scheduleNextTick();
  }, getNextTickDelay());
}

// ── Arranque ─────────────────────────────────────────────────────────────────

if (!ONCE) {
  pruneStaleSessions();
}

if (SINGLE_INSTANCE && !ONCE && isPanelAlive(6000, ALIVE_PATH)) {
  process.exit(0);
}

readCacheNow();
readGlobalQuotaNow();
readUpdateStateNow();

if (ONCE) {
  paint();
  process.exit(0);
}

process.on('SIGINT', () => shutdown(false));
process.on('SIGTERM', () => shutdown(false));
process.on('exit', cleanupTerminal);
process.on('uncaughtException', (err) => {
  cleanupTerminal();
  console.error(err);
  process.exit(1);
});

process.stdout.on('resize', () => {
  firstPaint = true;
  scheduleImmediatePaint();
});

if (PARENT_PID > 0 && !isPidRunning(PARENT_PID)) {
  shutdown(true);
}
process.stdout.write('\x1b[?25l\x1b[2J\x1b[H');
writePanelAlive(ALIVE_PATH, ACTIVE_SESSION_ID);
let lastAliveWriteAt = Date.now();
heartbeatTimer = setInterval(() => {
  const now = Date.now();
  if (now - lastAliveWriteAt >= 2500) {
    tryRebindManualSession();
    writePanelAlive(ALIVE_PATH, ACTIVE_SESSION_ID);
    lastAliveWriteAt = now;
  }
  if (PARENT_PID > 0 && !isPidRunning(PARENT_PID)) {
    shutdown(true);
  }
  if (SESSION_FILE && !fs.existsSync(SESSION_FILE)) {
    shutdown(false);
  }
}, 500);
setupInput();
setupWatchers();
paint();
scheduleNextTick();
