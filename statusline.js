#!/usr/bin/env node
'use strict';

// ============================================================================
//  CuotaAGY — Statusline v4 para Antigravity CLI (agy)
//
//  Instalación: %USERPROFILE%\.gemini\antigravity-cli\statusline.js
//  Configuración: bloque "statusLine" en ~/.gemini/antigravity-cli/settings.json
//
//  Novedades v4:
//   · Mascota mini TrueColor de AgyPet (Classic / Dark / Gemini) o Gato ASCII,
//     sincronizada automáticamente con las preferencias del panel vivo
//     (cuotaagy-prefs.json).
//   · Mapeo inteligente de estados de agy + transcript + cuota baja/agotada.
// ============================================================================

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');

const { renderMascotAnsi, supportsTrueColor } = require('./mascot/ansi-renderer');
const { resolveMood } = require('./mascot/mood-mapper');
const {
  loadPrefs,
  isPanelAlive,
  getCachePath,
  getEnvCachePath,
  getSessionId,
  sanitizeSessionId,
  detectTerminalEnv,
  readGlobalQuota,
  writeGlobalQuota,
  mergeQuotaWithGlobal,
} = require('./mascot/prefs');
const {
  sanitizeUntrustedInline,
  truncateAnsi,
  padRightAnsi,
  fmtTokens,
  shortName,
  shortArg,
  readSettingsSafe,
  resolveQuotaFamilies,
  getFamilyModelLabel,
  readGitBranch,
  resolveTranscriptPath,
  readTranscriptTail,
} = require('./mascot/telemetry');

// ANSI 256-color palette (crisp on both light and dark terminals)
const RESET = '\x1b[0m';
const BOLD = '\x1b[1m';
const fg = (code) => `\x1b[38;5;${code}m`;

const C = {
  sep: fg(244),     // neutral gray separator / bordes del recuadro
  faint: fg(245),   // empty bar cells / subtle labels
  label: fg(242),   // muted text
  model: fg(98),    // indigo/purple
  git: fg(161),     // rose/magenta
  dir: fg(31),      // steel blue
  ok: fg(35),       // emerald green
  info: fg(32),     // ocean blue
  warn: fg(172),    // warm amber
  bad: fg(160),     // crimson red
  accent: fg(135),  // violet
  gemini: fg(39),   // bright sky-cyan blue
  claude: fg(208),  // warm coral-orange
  action: fg(39),   // mascota trabajando
};

const H5_SEC = 5 * 3600;
const D7_SEC = 7 * 24 * 3600;

// ── Geometría del layout ────────────────────────────────────────────────────
const MASCOT_W = 12;    // ancho fijo de la zona de la mascota
const BOX_PW = 64;      // ancho interno del recuadro (entre bordes)
const BOX_MIN_WIDTH = 72; // ancho mínimo del terminal para modo recuadro

// ── Duraciones y gauges de cuota (idénticos a v1) ───────────────────────────

// Same compact duration style as ragnos-hud: 4d12h / 3h21m / 18m
function formatDuration(seconds) {
  if (typeof seconds !== 'number' || !Number.isFinite(seconds) || seconds <= 0) return '--';
  const totalMin = Math.max(1, Math.round(seconds / 60));
  const d = Math.floor(totalMin / 1440);
  const h = Math.floor((totalMin % 1440) / 60);
  const m = totalMin % 60;
  if (d > 0) return `${d}d${String(h).padStart(2, '0')}h`;
  if (h > 0) return `${h}h${String(m).padStart(2, '0')}m`;
  return `${m}m`;
}

function getResetSeconds(bucket) {
  if (!bucket || typeof bucket !== 'object') return NaN;
  if (bucket.reset_time && typeof bucket.updated_at === 'number') {
    const targetMs = Date.parse(bucket.reset_time);
    if (Number.isFinite(targetMs) && targetMs > 0) {
      const ms = targetMs - Date.now();
      if (ms > 0) return ms / 1000;
    }
  }
  if (typeof bucket.reset_in_seconds === 'number' && Number.isFinite(bucket.reset_in_seconds)) {
    const elapsed = typeof bucket.updated_at === 'number' ? Math.max(0, (Date.now() - bucket.updated_at) / 1000) : 0;
    const rem = bucket.reset_in_seconds - elapsed;
    return rem > 0 ? rem : NaN;
  }
  if (bucket.reset_time) {
    const targetMs = Date.parse(bucket.reset_time);
    if (Number.isFinite(targetMs) && targetMs > 0) {
      const ms = targetMs - Date.now();
      if (ms > 0) return ms / 1000;
    }
  }
  return NaN;
}

// Ragnos HUD style rate gauge:
// █ / ▌ = consumed (green up to time marker, amber/red if ahead of pace)
// ┃ = elapsed time marker in the window
// ▒ = elapsed time with unused margin
// ░ = remaining window
// ▲ = ahead of pace (burning faster than time), ▼ = behind pace (safe margin)
function renderRateGauge(label, bucket, windowSec, barLen) {
  if (!bucket || typeof bucket.remaining_fraction !== 'number') return null;

  const usedFrac = Math.max(0, Math.min(1, 1 - bucket.remaining_fraction));
  const usedPct = usedFrac * 100;
  const resetSec = getResetSeconds(bucket);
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

  const pctColor = ahead ? overColor : C.ok;
  const pctStr = `${BOLD}${pctColor}${Math.round(usedPct)}%${arrow}${RESET}`;
  const resetStr = hasTime ? ` ${C.accent}↻${RESET}${C.label}${formatDuration(resetSec)}${RESET}` : '';

  return `${BOLD}${C.label}${label}${RESET} ${bar} ${pctStr}${resetStr}`;
}

function renderContextBar(pct, width = 6) {
  const clamped = Math.max(0, Math.min(100, pct));
  const filled = Math.round((clamped / 100) * width);
  const color = clamped >= 80 ? C.bad : clamped >= 50 ? C.warn : C.ok;
  return `${color}${'━'.repeat(filled)}${C.faint}${'─'.repeat(width - filled)}${RESET}`;
}

function stateDot(state) {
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

// ── Mascota: AgyPet mini TrueColor (classic/dark/gemini) o Gato ASCII (cat) ─

function renderMascot(data, activity, prefs, settings) {
  const now = Date.now();
  const moodRes = resolveMood({ data, stale: false, activity, now, settings });
  const tick = Math.floor(now / 120);
  return renderMascotAnsi({
    skin: prefs.skin,
    mood: moodRes.mood,
    tick,
    state: {
      lowUsage: moodRes.lowUsage,
      headphones: prefs.headphones,
    },
    orbCount: moodRes.orbCount,
    preset: 'statusline',
    trueColor: supportsTrueColor(),
  });
}

// ── Caché para panel.js ─────────────────────────────────────────────────────
// Escritura instantánea y silenciosa; panel.js vive de este archivo.

function writeJsonAtomic(filePath, payload) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  const tmp = `${filePath}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, payload, 'utf8');
  try {
    fs.renameSync(tmp, filePath);
  } catch {
    fs.writeFileSync(filePath, payload, 'utf8');
    try { fs.unlinkSync(tmp); } catch { /* ignorar */ }
  }
}

function writeCache(data, now = Date.now()) {
  try {
    const sid = getSessionId();
    const envScope = detectTerminalEnv();
    const payload = JSON.stringify({
      cached_at: now,
      env: envScope,
      cuotaagy_session: sid || null,
      payload: data,
    });
    const cachePath = getCachePath();
    writeJsonAtomic(cachePath, payload);
    // Si hay sesión dedicada (sin override explícito CUOTAAGY_CACHE), actualizar también
    // el caché de respaldo del entorno para que Ctrl+Alt+P / agy-panel puedan reengancharse.
    if (sid && !process.env.CUOTAAGY_CACHE) {
      const envPath = getEnvCachePath();
      if (envPath !== cachePath) {
        try { writeJsonAtomic(envPath, payload); } catch { /* ignorar */ }
      }
    }
    if (data && data.quota && typeof data.quota === 'object') {
      writeGlobalQuota(data.quota, now);
    }
  } catch {
    // nunca fallar por el caché
  }
}

function maybeAutoOpenOrcaPanel(data, panelOpen) {
  if (panelOpen) return;
  if (process.env.CUOTAAGY_NO_PANEL === '1' || process.env.CUOTAAGY_AUTO_PANEL === '0') return;
  // Si viene del wrapper agy de PowerShell (con CUOTAAGY_SESSION) o es un test aislado, no duplicar
  if (process.env.CUOTAAGY_SESSION) return;
  if ((process.env.CUOTAAGY_CACHE || process.env.CUOTAAGY_ALIVE) && process.env.CUOTAAGY_AUTO_PANEL !== '1') return;

  const handle = String(process.env.ORCA_TERMINAL_HANDLE || '').trim();
  if (!handle || detectTerminalEnv() !== 'orca') return;

  const panelJs = path.join(__dirname, 'panel.js');
  if (!fs.existsSync(panelJs)) return;

  // Marcador atómico (wx) por handle de Orca + sesión para abrir solo 1 vez y respetar cierre manual (Alt+Q)
  const convKey = sanitizeSessionId((data && (data.conversation_id || data.session_id)) || '');
  const flagKey = sanitizeSessionId(`${handle}_${convKey}`) || 'orca';
  const flagPath = path.join(os.tmpdir(), `cuotaagy-orca-auto-${flagKey}.lock`);
  try {
    fs.writeFileSync(flagPath, JSON.stringify({ at: Date.now(), handle }), { flag: 'wx', encoding: 'utf8' });
  } catch {
    return; // ya se intentó abrir en esta sesión de Orca
  }

  const orcaExe = String(process.env.ORCA_CLI_COMMAND || '').trim() || 'orca';
  const helper = [
    'const { execFileSync } = require("child_process");',
    'const [orcaExe, handle, panelJs] = process.argv.slice(1);',
    'const sq = panelJs.replace(/\'/g, "\'\'");',
    'const cmd = `node \'${sq}\' --full --single; exit`;',
    'try {',
    '  const out = execFileSync(orcaExe, ["terminal", "split", "--terminal", handle, "--direction", "vertical", "--command", cmd, "--json"], { encoding: "utf8", windowsHide: true, timeout: 8000 });',
    '  try {',
    '    const obj = JSON.parse(out);',
    '    const splitH = (obj && obj.result && (obj.result.handle || (obj.result.terminal && obj.result.terminal.handle))) || "";',
    '    if (!splitH) throw new Error("Orca did not return a split handle");',
    '    execFileSync(orcaExe, ["terminal", "set-pane-title", "--terminal", splitH, "--title", "CuotaAGY", "--json"], { stdio: "ignore", windowsHide: true, timeout: 5000 });',
    '  } catch {}',
    '  try {',
    '    execFileSync(orcaExe, ["terminal", "switch", "--terminal", handle, "--json"], { stdio: "ignore", windowsHide: true, timeout: 5000 });',
    '  } catch {}',
    '} catch {}',
  ].join('\n');

  try {
    const child = spawn(process.execPath, ['-e', helper, orcaExe, handle, panelJs], {
      detached: true,
      stdio: 'ignore',
      windowsHide: true,
    });
    child.unref();
  } catch {
    // ignorar si no se pudo lanzar
  }
}

// ── Render principal ─────────────────────────────────────────────────────────

let raw = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (chunk) => { raw += chunk; });
process.stdin.on('end', () => {
  let data = {};
  try {
    data = raw.trim() ? JSON.parse(raw) : {};
  } catch {
    process.exit(0);
  }

  const now = Date.now();
  writeCache(data, now);

  // Sincronizar cuota global más reciente (útil si otra terminal consumió cuota o esta sesión acaba de abrir)
  const mergedQuota = mergeQuotaWithGlobal(data.quota, now, readGlobalQuota());
  if (mergedQuota.quota) {
    data = { ...data, quota: mergedQuota.quota };
  }

  const width = data.terminal_width || 120;
  const sep = ` ${C.sep}·${RESET} `;
  const state = data.agent_state || 'idle';
  const hasConfirm = data.tool_confirmation_pending === true;

  // ── Línea 1 (ancho completo): punto de estado, modelo, carpeta/git, costo, badges ──
  const hud1 = [];

  const modelName = sanitizeUntrustedInline((data.model && (data.model.display_name || data.model.id)) || 'Antigravity').trim() || 'Antigravity';
  let modelSeg = `${stateDot(state)} ${BOLD}${C.model}${modelName}${RESET}`;
  if (data.cycle_mode) {
    const modeLabel = data.cycle_mode === 'accept-edits' ? 'edits' : sanitizeUntrustedInline(data.cycle_mode);
    modelSeg += ` ${C.label}(${modeLabel})${RESET}`;
  }
  if (data.model && data.model.effort) {
    modelSeg += ` ${C.label}[${sanitizeUntrustedInline(data.model.effort)}]${RESET}`;
  }
  hud1.push(modelSeg);

  const cwd = (data.workspace && data.workspace.current_dir) || data.cwd || '';
  const folder = cwd ? sanitizeUntrustedInline(path.basename(cwd)).trim() : '';
  const branch = readGitBranch(cwd);
  const cleanBranch = branch ? sanitizeUntrustedInline(branch).trim() : '';
  if (folder || cleanBranch) {
    let locSeg = folder ? `${C.dir}${folder}${RESET}` : '';
    if (cleanBranch) locSeg += `${folder ? ' ' : ''}${C.git}⎇ ${cleanBranch}${RESET}`;
    hud1.push(locSeg);
  }

  if (data.cost && typeof data.cost.total_usd === 'number' && data.cost.total_usd > 0) {
    hud1.push(`${C.warn}$${data.cost.total_usd.toFixed(2)}${RESET}`);
  }

  const badges1 = [];
  if (data.sandbox && data.sandbox.enabled) badges1.push(`${C.warn}sandbox${RESET}`);
  if (data.vim && data.vim.mode) badges1.push(`${C.accent}${sanitizeUntrustedInline(data.vim.mode)}${RESET}`);
  const runningSubs = Array.isArray(data.subagents)
    ? data.subagents.filter((s) => s.status === 'running').length
    : 0;
  if (runningSubs > 0) badges1.push(`${C.accent}${runningSubs} sub${RESET}`);
  if (data.task_count > 0) badges1.push(`${C.info}${data.task_count} task${RESET}`);
  if (data.artifact_count > 0) badges1.push(`${C.info}${data.artifact_count} art${RESET}`);
  if (typeof data.pending_input_count === 'number' && data.pending_input_count > 0) {
    badges1.push(`${C.accent}${data.pending_input_count} cola${RESET}`);
  }
  if (badges1.length > 0) hud1.push(badges1.join(' '));

  const hud1Line = hud1.join(sep);

  // ── Si el panel vivo está abierto → 1 sola línea ultralimpia (sin duplicar cuotas) ──
  const prefs = loadPrefs();
  const settings = readSettingsSafe();
  const panelOpen = isPanelAlive();
  maybeAutoOpenOrcaPanel(data, panelOpen);
  const envScope = detectTerminalEnv();
  const reopenHint = (envScope === 'terminal' && process.platform === 'win32')
    ? `${C.info}[Ctrl+Alt+P panel]${RESET}`
    : `${C.info}[agy-panel]${RESET}`;

  if (panelOpen) {
    const confirmTag = hasConfirm ? ` ${BOLD}${C.warn}⚠ confirmar${RESET}` : '';
    process.stdout.write(`${truncateAnsi(`${hud1Line}${confirmTag}`, width)}\n`);
    return;
  }

  // ── Panel cerrado en modo minimalista → 2 líneas compactas con cuotas, contexto y atajo ──
  if (prefs.statuslineMode === 'minimal') {
    const confirmTag = hasConfirm ? ` ${BOLD}${C.warn}⚠ confirmar${RESET}` : '';
    const line1 = truncateAnsi(`${hud1Line}${confirmTag}${sep}${reopenHint}`, width);
    const line2Parts = [];

    if (data.quota && typeof data.quota === 'object') {
      const families = resolveQuotaFamilies(data, { settings, colors: C, padded: true });
      const barLen = width < 100 ? 6 : 8;
      for (const fam of families) {
        const q5h = data.quota[fam.k5h] || null;
        const q7d = data.quota[fam.k7d] || null;
        const g5h = renderRateGauge('5h', q5h, H5_SEC, barLen);
        const g7d = renderRateGauge('7d', q7d, D7_SEC, barLen);
        if (g5h) line2Parts.push(g5h);
        if (g7d) line2Parts.push(g7d);
      }
    }

    const cw = data.context_window;
    if (cw && typeof cw.used_percentage === 'number') {
      const pct = Math.round(cw.used_percentage);
      const pctColor = pct >= 80 ? C.bad : pct >= 50 ? C.warn : C.label;
      const tokIn = fmtTokens(cw.total_input_tokens);
      const tokSize = fmtTokens(cw.context_window_size);
      const tokSeg = tokIn ? ` ${C.label}(${tokIn}${tokSize ? `/${tokSize}` : ''})${RESET}` : '';
      let ctxSeg = `${C.label}ctx${RESET} ${pctColor}${pct}%${RESET}${tokSeg}`;
      if (pct >= 80) ctxSeg += ` ${BOLD}${C.bad}⚠compact${RESET}`;
      line2Parts.push(ctxSeg);
    }

    const line2 = line2Parts.length > 0 ? truncateAnsi(line2Parts.join(sep), width) : '';
    const minOut = line2 ? `${line1}\n${line2}\n` : `${line1}\n`;
    process.stdout.write(minOut);
    return;
  }

  // En modo box con panel cerrado, mostrar el atajo para reabrir el panel en la línea superior
  const hud1WithReopen = truncateAnsi(`${hud1Line}${sep}${reopenHint}`, width);

  // ── Texto de estado / actividad (fila derecha junto a las orejas del gato) ──
  const busy = state === 'working' || state === 'tool_use';
  const transcriptPath = busy ? resolveTranscriptPath(data) : null;
  const activity = transcriptPath ? readTranscriptTail(transcriptPath) : null;

  let statusText;
  if (activity) {
    const arg = shortArg(activity.arg, 26);
    statusText = `${C.action}⏵${RESET}${BOLD}${C.info}${shortName(activity.name)}${RESET}${arg ? ` ${C.label}· ${arg}${RESET}` : ''}`;
  } else if (state === 'working') {
    statusText = `${C.action}⏵${RESET}${C.label}pensando…${RESET}`;
  } else if (state === 'tool_use') {
    statusText = `${C.action}⏵${RESET}${C.label}trabajando…${RESET}`;
  } else if (state === 'reviewing') {
    statusText = `${C.accent}revisando…${RESET}`;
  } else if (state === 'authenticating' || state === 'initializing') {
    statusText = `${C.warn}iniciando…${RESET}`;
  } else if (state === 'error') {
    statusText = `${BOLD}${C.bad}⚠ sin señal${RESET}`;
  } else {
    statusText = `${C.ok}✓ listo${RESET}`;
  }
  if (hasConfirm) statusText += ` ${BOLD}${C.warn}⚠ confirmar${RESET}`;
  if (typeof data.pending_input_count === 'number' && data.pending_input_count > 0) {
    statusText += ` ${C.accent}${data.pending_input_count} en cola${RESET}`;
  }

  // ── Filas del panel: modelo por familia, cuotas y contexto ──
  const rights = [statusText];

  // modelo en uso + nivel de pensamiento, para mostrarlo junto a la familia
  const effortSeg = (data.model && data.model.effort) ? ` ${C.label}[${sanitizeUntrustedInline(data.model.effort)}]${RESET}` : '';

  if (data.quota && typeof data.quota === 'object') {
    const barLen = width < 85 ? 8 : 12;
    const families = resolveQuotaFamilies(data, { settings, colors: C, padded: true });

    for (const fam of families) {
      const q5h = data.quota[fam.k5h] || null;
      const q7d = data.quota[fam.k7d] || null;

      const g5h = renderRateGauge('5h', q5h, H5_SEC, barLen);
      const g7d = renderRateGauge('7d', q7d, D7_SEC, barLen);

      // fila de familia: etiqueta + modelo en uso (o modelos reales del orquestador)
      let tagRow = `${BOLD}${fam.color}${fam.tag}${RESET}`;
      const famModel = getFamilyModelLabel(fam, data, settings);
      if (famModel.model) {
        tagRow += ` ${C.sep}·${RESET} ${BOLD}${C.model}${shortName(famModel.model, 26)}${RESET}`;
        if (famModel.includeEffort) tagRow += effortSeg;
      }

      // salto de línea: el 5h va en su propia fila, despegado de la etiqueta
      if (g5h || g7d) rights.push(tagRow);
      if (g5h) rights.push(g5h);
      if (g7d) rights.push(g7d);
    }
  }

  // ── Contexto + tokens + compactación + caché (última fila del panel) ──
  const ctxLine = [];
  const cw = data.context_window;
  if (cw && typeof cw.used_percentage === 'number') {
    const pct = Math.round(cw.used_percentage);
    const pctColor = pct >= 80 ? C.bad : pct >= 50 ? C.warn : C.label;
    const tokIn = fmtTokens(cw.total_input_tokens);
    const tokSize = fmtTokens(cw.context_window_size);
    const tokSeg = tokIn ? `${C.label}(${tokIn}${tokSize ? `/${tokSize}` : ''})${RESET}` : '';
    ctxLine.push(`${C.label}ctx${RESET} ${renderContextBar(pct, width < 90 ? 4 : 6)} ${pctColor}${pct}%${RESET}${tokSeg ? ` ${tokSeg}` : ''}`);

    if (pct >= 80) {
      ctxLine.push(`${BOLD}${C.bad}⚠compact${RESET}`);
    }

    const u = cw.current_usage;
    if (u && typeof u.cache_read_input_tokens === 'number' && u.cache_read_input_tokens > 0) {
      const denom = (u.input_tokens || 0) + u.cache_read_input_tokens + (u.cache_creation_input_tokens || 0);
      if (denom > 0) {
        const hitPct = Math.round((u.cache_read_input_tokens / denom) * 100);
        const hitColor = hitPct >= 60 ? C.ok : hitPct >= 30 ? C.warn : C.label;
        ctxLine.push(`${C.label}caché${RESET} ${hitColor}${hitPct}%${RESET}`);
      }
    }
  }
  if (ctxLine.length > 0) rights.push(ctxLine.join(sep));

  const mascot = renderMascot(data, activity, prefs, settings);

  // ── Ensamblado: modo recuadro (ancho) o modo plano (v2, terminal estrecho) ──
  let out;
  if (width >= BOX_MIN_WIDTH) {
    // Recuadro alineado a la derecha con la mascota y los medidores dentro
    const lead = ' '.repeat(Math.max(0, width - (BOX_PW + 2)));
    const titleLen = 15; // '─┤ ✦ CuotaAGY ├'
    const boxTop = `${lead}${C.sep}╭─┤ ${RESET}${BOLD}${C.gemini}✦ CuotaAGY${RESET}${C.sep} ├${'─'.repeat(BOX_PW - titleLen)}╮${RESET}`;
    const boxBottom = `${lead}${C.sep}╰${'─'.repeat(BOX_PW)}╯${RESET}`;

    const rows = Math.max(mascot.length, rights.length);
    const mascotTop = mascot.length >= rows ? 0 : Math.floor((rows - mascot.length) / 2);
    const emptyMascot = ' '.repeat(MASCOT_W);
    const rightMaxW = BOX_PW - MASCOT_W - 2; // 1 espacio izq + mascota + 1 espacio centro
    const boxRows = [];
    for (let i = 0; i < rows; i++) {
      const mIdx = i - mascotTop;
      const catRow = (mIdx >= 0 && mIdx < mascot.length) ? mascot[mIdx] : emptyMascot;
      const right = padRightAnsi(rights[i] || '', rightMaxW);
      boxRows.push(`${lead}${C.sep}│${RESET} ${catRow} ${right}${C.sep}│${RESET}`);
    }
    out = [hud1WithReopen, boxTop, ...boxRows, boxBottom];
  } else {
    // Modo plano (v2): mascota a la izquierda, HUD a su derecha
    const hud2 = [];
    if (activity) {
      const arg = shortArg(activity.arg);
      hud2.push(`${C.action}⏵${RESET}${BOLD}${C.info}${shortName(activity.name)}${RESET}${arg ? ` ${C.label}· ${arg}${RESET}` : ''}`);
    } else if (statusText) {
      hud2.push(statusText);
    }
    const hud = [hud1WithReopen];
    if (hud2.length > 0) hud.push(hud2.join(sep));
    for (const r of rights) if (r !== statusText) hud.push(r);

    const pad = ' '.repeat(MASCOT_W + 1);
    const totalRows = Math.max(mascot.length, hud.length);
    out = [];
    for (let i = 0; i < totalRows; i++) {
      const left = i < mascot.length ? `${mascot[i]} ` : pad;
      const right = hud[i] || '';
      out.push(truncateAnsi(`${left}${right}`.trimEnd(), width));
    }
  }

  process.stdout.write(`${out.join('\n')}\n`);
});
