#!/usr/bin/env node
'use strict';

// ============================================================================
//  CuotaAGY v4 — Suite automatizada de verificación integral
//  Uso: node test/run-tests.js
// ============================================================================

const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const { MOODS, drawMascot } = require(path.join(ROOT, 'mascot/agypet-engine'));
const { PRESETS, createBuffer, fillRect, renderMascotAnsi } = require(path.join(ROOT, 'mascot/ansi-renderer'));
const { renderCatRows, renderCatBox } = require(path.join(ROOT, 'mascot/cat-engine'));
const { classifyTool, resolveMood } = require(path.join(ROOT, 'mascot/mood-mapper'));
const {
  SKINS,
  detectTerminalEnv,
  getCachePath,
  getGlobalQuotaPath,
  getPanelAlivePath,
  discoverUnboundSession,
  writePanelAlive,
  isPanelAlive,
  clearPanelAlive,
  readGlobalQuota,
  writeGlobalQuota,
  mergeQuotaWithGlobal,
} = require(path.join(ROOT, 'mascot/prefs'));
const telemetry = require(path.join(ROOT, 'mascot/telemetry'));

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'cuotaagy-suite-'));
let passed = 0;

function test(name, fn) {
  try {
    fn();
    passed++;
    console.log(`  [OK] ${name}`);
  } catch (err) {
    console.error(`  [FAIL] ${name}`);
    console.error('       ', err && err.stack ? err.stack : err);
    fs.rmSync(tmpDir, { recursive: true, force: true });
    process.exit(1);
  }
}

console.log('CuotaAGY v4 — Ejecutando suite de pruebas...\n');

// 1. Cero recortes fuera del framebuffer en las 1,080 combinaciones × 60 ticks
test('1. Motores RGB: 0 píxeles recortados (1,080 combinaciones × 60 ticks)', () => {
  let checks = 0;
  for (const presetName of Object.keys(PRESETS)) {
    const cfg = PRESETS[presetName];
    const W = cfg.cols;
    const H = cfg.rows * 2;
    for (const skin of ['classic', 'dark', 'gemini']) {
      for (const mood of MOODS) {
        for (const stateName of ['base', 'headphones', 'dance', 'hurt', 'press', 'lowUsage']) {
          const state = {
            headphones: stateName === 'headphones',
            dance: stateName === 'dance' ? 15 : 0,
            hurt: stateName === 'hurt' ? 7 : 0,
            press: stateName === 'press' ? 5 : 0,
            lowUsage: stateName === 'lowUsage',
          };
          for (let tick = 0; tick < 60; tick++) {
            const plot = (_rgba, x, y, w, h) => {
              const x1 = Math.round((x + cfg.originX) * cfg.px);
              const y1 = Math.round((y + cfg.originY) * cfg.px);
              const x2 = Math.round((x + cfg.originX + w) * cfg.px);
              const y2 = Math.round((y + cfg.originY + h) * cfg.px);
              assert.ok(
                x1 >= 0 && x2 <= W && y1 >= 0 && y2 <= H,
                `Clip en ${presetName}/${skin}/${mood}/${stateName}@${tick}: x=[${x1}..${x2}/${W}] y=[${y1}..${y2}/${H}]`
              );
            };
            plot.eye = (_er, _pr, x, y, w, h) => plot(_er, x, y, w, h);
            drawMascot(plot, { skin, mood, tick, state, orbCount: 8, lookX: 0.45, lookY: 0.2, propsMode: cfg.propsMode });
          }
          checks++;
        }
      }
    }
  }
  assert.strictEqual(checks, 1080);
});

// 2. Integridad ocular en los 3 presets (esclera blanca + 2 pupilas separadas, incluso en Reading con hoja)
test('2. Ojos íntegros (esclera + 2 pupilas + puente) en full, mini y statusline', () => {
  const eyeMoods = ['Idle', 'Thinking', 'Alert', 'Question', 'LowUsage', 'Reading', 'Working', 'Terminal'];
  for (const presetName of ['full', 'mini', 'statusline']) {
    const cfg = PRESETS[presetName];
    for (const skin of ['classic', 'gemini']) {
      for (const mood of eyeMoods) {
        const buf = createBuffer(cfg.cols, cfg.rows * 2);
        const plot = (rgba, x, y, w, h) => {
          fillRect(buf, (x + cfg.originX) * cfg.px, (y + cfg.originY) * cfg.px, (x + cfg.originX + w) * cfg.px, (y + cfg.originY + h) * cfg.px, rgba);
        };
        plot.eye = (eyeRgba, pupilRgba, x, y, w, h, gx = 0, gy = 0, { forceTall = false } = {}) => {
          const cx = (x + w * 0.5 + cfg.originX) * cfg.px;
          const pw = Math.max(2, Math.round(w * cfg.px));
          const ph = forceTall ? Math.max(2, Math.round(h * cfg.px)) : Math.max(1, Math.round(h * cfg.px));
          const x1 = Math.max(0, Math.min(buf.w - pw, Math.round(cx - pw * 0.5)));
          const y1 = Math.max(0, Math.min(buf.h - ph, Math.round((y + cfg.originY) * cfg.px)));
          fillRect(buf, x1, y1, x1 + pw, y1 + ph, eyeRgba);
          const pCol = pw <= 1 ? x1 : x1 + Math.round(((Math.max(-1, Math.min(1, gx)) + 1) * 0.5) * (pw - 1));
          const pRow = ph <= 1 ? y1 : y1 + Math.round(((Math.max(-1, Math.min(1, gy)) + 1) * 0.5) * (ph - 1));
          fillRect(buf, pCol, pRow, pCol + 1, pRow + 1, pupilRgba);
        };
        drawMascot(plot, { skin, mood, tick: 4, state: {}, orbCount: 3, lookX: 0, lookY: 0, propsMode: cfg.propsMode });
        const pupilCoords = [];
        let whites = 0;
        for (let y = 0; y < buf.h; y++) {
          for (let x = 0; x < buf.w; x++) {
            const o = (y * buf.w + x) * 4;
            const r = buf.data[o], g = buf.data[o + 1], b = buf.data[o + 2], a = buf.data[o + 3];
            if (a < 96) continue;
            if (r === 248 && g === 250 && b === 252) whites++;
            if (r === 11 && g === 18 && b === 32) pupilCoords.push([x, y]);
          }
        }
        assert.strictEqual(pupilCoords.length, 2, `Se esperaban 2 pupilas en ${presetName}/${skin}/${mood}, encontradas ${pupilCoords.length}`);
        assert.ok(whites >= 2, `Esclera blanca insuficiente en ${presetName}/${skin}/${mood}`);
        const dx = Math.abs(pupilCoords[0][0] - pupilCoords[1][0]);
        assert.ok(dx >= 3, `Ojos demasiado pegados (dx=${dx}) en ${presetName}/${skin}/${mood}`);
      }
    }
  }
});

// 3. Skin Gato: ancho fijo y audífonos activos
test('3. Skin Gato: ancho exacto en 20 moods + feedback visual de audífonos', () => {
  for (const mood of MOODS) {
    for (const st of [{}, { dance: 8 }, { hurt: 6 }, { headphones: true }]) {
      for (let t = 0; t < 12; t++) {
        for (const row of renderCatRows(mood, t, 12, st)) {
          assert.strictEqual(telemetry.visibleLen(row), 12, `Cat statusline width mismatch en ${mood}`);
        }
        for (const row of renderCatBox(mood, t, 16, 7, st)) {
          assert.strictEqual(telemetry.visibleLen(row), 16, `Cat box width mismatch en ${mood}`);
        }
      }
    }
  }
  const idlePlain = renderCatRows('Idle', 0, 12, { headphones: false })[0];
  const idlePhones = renderCatRows('Idle', 0, 12, { headphones: true })[0];
  assert.notStrictEqual(idlePlain, idlePhones, 'headphones=true debe cambiar visualmente la skin Gato');
  assert.ok(idlePhones.includes('♪') || idlePhones.includes('♫'), 'Debe incluir nota musical con audífonos');
});

// 4. Unicode / ZWJ / tonos de piel / caracteres de control
test('4. Unicode/ANSI: ZWJ, tonos Fitzpatrick, tabs y truncateAnsi seguro', () => {
  assert.strictEqual(telemetry.visibleLen('👨‍💻 code'), 7);
  assert.strictEqual(telemetry.visibleLen('👍🏽 ok'), 5);
  assert.strictEqual(telemetry.visibleLen('a\tb\nc'), 5);
  const cut = telemetry.truncateAnsi('\x1b[32m👨‍💻 herramienta muy larga\tcon tab\x1b[0m', 10);
  assert.ok(telemetry.visibleLen(cut) <= 10, `truncateAnsi excedió 10 cols: ${telemetry.visibleLen(cut)}`);
  assert.ok(!cut.includes('\t') && !cut.includes('\n'), 'truncateAnsi debe sanitizar tabs/newlines');
  assert.ok(!cut.includes('\u200d\x1b[0m…'), 'truncateAnsi no debe dejar ZWJ colgante');
  assert.strictEqual(telemetry.sanitizeUntrustedInline('safe\x1b]52;c;payload\x07text').includes('\x1b'), false,
    'el texto dinámico no debe conservar ESC para impedir inyección de secuencias ANSI/OSC');
  assert.strictEqual(telemetry.sanitizeUntrustedInline('safe\u009b31mtext').includes('\u009b'), false,
    'el texto dinámico tampoco debe conservar controles C1');
});

// 5. Transcript real: DONE, ERROR, RUNNING, SYSTEM_MESSAGE, CHECKPOINT, >64KB tail y mapeo de tools
test('5. Transcript y mood-mapper: transiciones reales + cola >64KB + tools nativas', () => {
  const errBatch = [
    JSON.stringify({
      type: 'PLANNER_RESPONSE',
      status: 'DONE',
      tool_calls: [
        { name: 'edit_file', args: { Path: 'a.js' } },
        { name: 'edit_file', args: { Path: 'b.js' } },
        { name: 'run_command', args: { toolSummary: 'Build' } },
      ],
    }),
    JSON.stringify({ type: 'GENERIC', status: 'DONE' }),
    JSON.stringify({ type: 'GENERIC', status: 'ERROR' }),
  ];
  const mid = telemetry.resolveActivityFromLines(errBatch);
  assert.strictEqual(mid.pendingCalls, 1);
  assert.strictEqual(mid.activity.name, 'run_command');

  errBatch.push(JSON.stringify({ type: 'GENERIC', status: 'RUNNING' }));
  const cleared = telemetry.resolveActivityFromLines(errBatch);
  assert.strictEqual(cleared.activity, null);
  assert.strictEqual(cleared.pendingCalls, 0);

  for (const sysType of ['SYSTEM_MESSAGE', 'ERROR_MESSAGE', 'CHECKPOINT', 'USER_INPUT']) {
    const seq = [
      JSON.stringify({ type: 'PLANNER_RESPONSE', tool_calls: [{ name: 'read_file', args: { Path: 'x.js' } }] }),
      JSON.stringify({ type: sysType, status: 'DONE' }),
    ];
    assert.strictEqual(telemetry.resolveActivityFromLines(seq).activity, null, `${sysType} debe limpiar actividad`);
  }

  // Archivo > 70 KB con corte inicial en mitad de una línea JSON
  const bigTp = path.join(tmpDir, 'big-transcript.jsonl');
  const filler = JSON.stringify({ type: 'USER_INPUT', content: 'x'.repeat(70000) });
  const tailTool = JSON.stringify({ type: 'PLANNER_RESPONSE', tool_calls: [{ name: 'search_web', args: { query: 'cuotaagy' } }] });
  fs.writeFileSync(bigTp, `${filler}\n${tailTool}\n`, 'utf8');
  const tailAct = telemetry.readTranscriptTail(bigTp, 65536);
  assert.deepStrictEqual(tailAct, { name: 'search_web', arg: 'cuotaagy' });

  // Clasificación de herramientas nativas de agy
  assert.strictEqual(classifyTool('run_command'), 'Terminal');
  assert.strictEqual(classifyTool('read_file'), 'Reading');
  assert.strictEqual(classifyTool('edit_file'), 'Working');
  assert.strictEqual(classifyTool('update_steps'), 'Thinking');
  assert.strictEqual(classifyTool('schedule'), 'Background');
  assert.strictEqual(classifyTool('send_message'), 'Delegating');
  assert.strictEqual(classifyTool('invoke_subagent'), 'Delegating');
  assert.strictEqual(classifyTool('read_url_content'), 'Browsing');
});

// 6. Aislamiento estricto de cuotas por familia y etiquetas de Orquestador
test('6. Cuotas sin mezcla entre familias y etiquetas exactas en Orquestador', () => {
  // Claude sin bucket 3p-5h NO debe heredar gemini-5h
  const onlyGemQuota = {
    model: { id: 'claude-sonnet-4.6', display_name: 'Claude Sonnet 4.6' },
    agent_state: 'idle',
    quota: { 'gemini-5h': { remaining_fraction: 0.0, reset_in_seconds: 3600 } },
  };
  assert.strictEqual(telemetry.getActiveQuotaBuckets(onlyGemQuota, {}).length, 0);
  assert.strictEqual(resolveMood({ data: onlyGemQuota, stale: false, activity: null, settings: {} }).mood, 'Idle');

  // Orquestador: Gemini debe mostrar Gemini 4 Neon (High) y 3P debe mostrar Claude Sonnet 4.6
  const orchPayload = JSON.parse(fs.readFileSync(path.join(ROOT, 'test/orchestrator.json'), 'utf8'));
  const fams = telemetry.resolveQuotaFamilies(orchPayload, { settings: {} });
  assert.strictEqual(fams.length, 2);
  assert.strictEqual(telemetry.getFamilyModelLabel(fams[0], orchPayload, {}).model, 'Gemini 4 Neon (High)');
  assert.strictEqual(telemetry.getFamilyModelLabel(fams[1], orchPayload, {}).model, 'Claude Sonnet 4.6');
});

// 7. Heartbeat atómico y aislamiento por entorno (panel-alive-<entorno>.json)
test('7. Heartbeat atómico y aislamiento por entorno (WT / Orca / Zed / VS Code / Console)', () => {
  const aliveFile = path.join(tmpDir, 'panel-alive.json');
  assert.strictEqual(isPanelAlive(6000, aliveFile), false);
  writePanelAlive(aliveFile);
  assert.strictEqual(isPanelAlive(6000, aliveFile), true);
  clearPanelAlive(aliveFile);
  assert.strictEqual(isPanelAlive(6000, aliveFile), false);

  // Detección de entornos y prioridad de hosts embebidos sobre WT_SESSION heredado
  assert.strictEqual(detectTerminalEnv({}), 'terminal');
  assert.strictEqual(detectTerminalEnv({ WT_SESSION: 'guid-1' }), 'terminal');
  assert.strictEqual(detectTerminalEnv({ WT_SESSION: 'guid-1', ORCA_TERMINAL_HANDLE: 'h1' }), 'orca');
  assert.strictEqual(detectTerminalEnv({ WT_SESSION: 'guid-1', ORCA_CLI_COMMAND: 'orca' }), 'orca');
  assert.strictEqual(detectTerminalEnv({ WT_SESSION: 'guid-1', ZED_TERM: 'true' }), 'zed');
  assert.strictEqual(detectTerminalEnv({ WARP_IS_LOCAL_SHELL_SESSION: '1' }), 'warp');
  assert.strictEqual(detectTerminalEnv({ TERM_PROGRAM: 'WarpTerminal' }), 'warp');
  assert.strictEqual(detectTerminalEnv({ WT_SESSION: 'guid-1', VSCODE_IPC_HOOK_CLI: 'ipc' }), 'vscode');
  assert.strictEqual(detectTerminalEnv({ VSCODE_PID: '123', CURSOR_TRACE_ID: 'abc' }), 'cursor');
  assert.strictEqual(detectTerminalEnv({ WEZTERM_PANE: '0' }), 'wezterm');
  assert.strictEqual(detectTerminalEnv({ WT_SESSION: 'guid-1', CUOTAAGY_ENV: 'Mi Sesión #2' }), 'mi-sesi-n-2');

  assert.ok(getPanelAlivePath({ WT_SESSION: 'guid-1' }).endsWith('panel-alive-terminal.json'));
  assert.ok(getPanelAlivePath({}).endsWith('panel-alive-terminal.json'));
  assert.ok(getPanelAlivePath({ ORCA_TERMINAL_HANDLE: 'h1' }).endsWith('panel-alive-orca.json'));
  assert.ok(getPanelAlivePath({ ZED_TERM: 'true' }).endsWith('panel-alive-zed.json'));
  assert.strictEqual(getPanelAlivePath({ CUOTAAGY_ALIVE: aliveFile }), aliveFile);

  // Aislamiento end-to-end en statusline.js: panel vivo en terminal (WT/handoff) no debe ocultar CuotaAGY en Orca ni Zed
  const fakeHome = path.join(tmpDir, 'fake-home');
  const fakeCli = path.join(fakeHome, '.gemini', 'antigravity-cli');
  fs.mkdirSync(fakeCli, { recursive: true });
  const termAlive = path.join(fakeCli, 'panel-alive-terminal.json');
  writePanelAlive(termAlive);

  const idlePayload = fs.readFileSync(path.join(__dirname, 'idle.json'), 'utf8');
  const cleanEnv = {
    PATH: process.env.PATH,
    SystemRoot: process.env.SystemRoot,
    USERPROFILE: fakeHome,
    HOME: fakeHome,
    CUOTAAGY_CACHE: path.join(tmpDir, 'iso-cache.json'),
    CUOTAAGY_PREFS: path.join(tmpDir, 'iso-prefs.json'),
  };
  fs.writeFileSync(cleanEnv.CUOTAAGY_PREFS, JSON.stringify({ skin: 'classic', view: 'full', headphones: false, statuslineMode: 'box' }));

  // En WT con WT_SESSION o por handoff sin WT_SESSION, cuando panel-alive-terminal.json está vivo → 1 línea colapsada
  const outWtOpen = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: idlePayload,
    env: { ...cleanEnv, WT_SESSION: 'wt-1' },
    encoding: 'utf8',
  });
  assert.strictEqual(outWtOpen.trimEnd().split('\n').length, 1, 'WT debe colapsar a 1 línea cuando panel-alive-terminal.json está vivo');

  const outHandoffOpen = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: idlePayload,
    env: { ...cleanEnv },
    encoding: 'utf8',
  });
  assert.strictEqual(outHandoffOpen.trimEnd().split('\n').length, 1, 'WT por handoff (sin WT_SESSION) debe compartir panel-alive-terminal.json');

  // En Orca (incluso heredando WT_SESSION) → debe mostrar recuadro CuotaAGY y hint [agy-panel]
  const outOrca = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: idlePayload,
    env: { ...cleanEnv, WT_SESSION: 'wt-1', ORCA_TERMINAL_HANDLE: 'orca-1' },
    encoding: 'utf8',
  });
  assert.ok(outOrca.includes('CuotaAGY'), 'Orca debe mostrar el recuadro CuotaAGY aunque WT tenga panel abierto');
  assert.ok(outOrca.includes('[agy-panel]') && !outOrca.includes('[Ctrl+Alt+P panel]'), 'Orca debe mostrar hint [agy-panel]');

  // En Zed → debe mostrar recuadro CuotaAGY y hint [agy-panel]
  const outZed = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: idlePayload,
    env: { ...cleanEnv, ZED_TERM: 'true' },
    encoding: 'utf8',
  });
  assert.ok(outZed.includes('CuotaAGY'), 'Zed debe mostrar el recuadro CuotaAGY aunque WT tenga panel abierto');
  assert.ok(outZed.includes('[agy-panel]'), 'Zed debe mostrar hint [agy-panel]');

  // En terminal tras cerrar el panel → debe mostrar recuadro CuotaAGY y hint [Ctrl+Alt+P panel] en Windows
  clearPanelAlive(termAlive);
  const outWtClosed = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: idlePayload,
    env: { ...cleanEnv },
    encoding: 'utf8',
  });
  assert.ok(outWtClosed.includes('CuotaAGY'), 'Terminal debe mostrar recuadro cuando su panel se cierra');
  if (process.platform === 'win32') {
    assert.ok(outWtClosed.includes('[Ctrl+Alt+P panel]'), 'Terminal en Windows debe mostrar hint [Ctrl+Alt+P panel]');
  }

  // Aislamiento estricto por hilo/sesión (2 proyectos simultáneos en el mismo Orca)
  const sessEnvBase = {
    PATH: process.env.PATH,
    SystemRoot: process.env.SystemRoot,
    USERPROFILE: fakeHome,
    HOME: fakeHome,
    CUOTAAGY_PREFS: cleanEnv.CUOTAAGY_PREFS,
    ORCA_TERMINAL_HANDLE: 'orca-multi',
  };
  const baseObj = JSON.parse(idlePayload);
  const projA = { ...baseObj, cwd: 'C:/Work/ProyectoAlpha', workspace: { current_dir: 'C:/Work/ProyectoAlpha' } };
  const projB = { ...baseObj, cwd: 'C:/Work/ProyectoBeta', workspace: { current_dir: 'C:/Work/ProyectoBeta' } };

  execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: JSON.stringify(projA),
    env: { ...sessEnvBase, CUOTAAGY_SESSION: 's-alpha' },
    encoding: 'utf8',
  });
  execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: JSON.stringify(projB),
    env: { ...sessEnvBase, CUOTAAGY_SESSION: 's-beta' },
    encoding: 'utf8',
  });

  const panelA = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--full', '--session-id', 's-alpha'], {
    env: { ...sessEnvBase, CUOTAAGY_COLS: '100', CUOTAAGY_ROWS: '30' },
    encoding: 'utf8',
  });
  const panelB = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--full', '--session-id', 's-beta'], {
    env: { ...sessEnvBase, CUOTAAGY_COLS: '100', CUOTAAGY_ROWS: '30' },
    encoding: 'utf8',
  });
  assert.ok(panelA.includes('ProyectoAlpha') && !panelA.includes('ProyectoBeta'), 'Panel s-alpha debe mostrar solo ProyectoAlpha');
  assert.ok(panelB.includes('ProyectoBeta') && !panelB.includes('ProyectoAlpha'), 'Panel s-beta debe mostrar solo ProyectoBeta');

  // Reenganche inteligente por cwd y aislamiento de heartbeat por sesión
  const foundA = discoverUnboundSession({ env: sessEnvBase, cwd: 'C:/Work/ProyectoAlpha' });
  const foundB = discoverUnboundSession({ env: sessEnvBase, cwd: 'C:/Work/ProyectoBeta' });
  const foundElsewhere = discoverUnboundSession({ env: sessEnvBase, cwd: 'C:/Work/ProyectoGamma' });
  assert.strictEqual(foundA && foundA.sessionId, 's-alpha');
  assert.strictEqual(foundB && foundB.sessionId, 's-beta');
  assert.strictEqual(foundElsewhere, null, 'no debe reenganchar una sesión de otro directorio');

  const aliveAlpha = getPanelAlivePath({ env: sessEnvBase, sessionId: 's-alpha' });
  writePanelAlive(aliveAlpha);
  const aliveAlphaJson = JSON.parse(fs.readFileSync(aliveAlpha, 'utf8'));
  assert.strictEqual(aliveAlphaJson.session, 's-alpha', 'alive-<id>.json debe registrar el ID de sesión real');
  const slAlpha = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: JSON.stringify(projA),
    env: { ...sessEnvBase, CUOTAAGY_SESSION: 's-alpha' },
    encoding: 'utf8',
  });
  const slBeta = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: JSON.stringify(projB),
    env: { ...sessEnvBase, CUOTAAGY_SESSION: 's-beta' },
    encoding: 'utf8',
  });
  assert.strictEqual(slAlpha.trimEnd().split('\n').length, 1, 's-alpha con panel vivo debe colapsar a 1 línea');
  assert.ok(slBeta.includes('CuotaAGY'), 's-beta sin panel vivo debe seguir mostrando recuadro CuotaAGY');
  clearPanelAlive(aliveAlpha);
  assert.ok(getCachePath({ env: sessEnvBase, sessionId: 's-alpha' }).endsWith('cache-s-alpha.json'));
});

// 8. Statusline: 0 desbordamientos horizontales en los 4 modos × 6 anchos con payload adversarial
test('8. Statusline: 0 desbordamientos en box/minimal/panelOpen/flat (55..120 cols)', () => {
  const tmpCache = path.join(tmpDir, 'sl-cache.json');
  const tmpPrefs = path.join(tmpDir, 'sl-prefs.json');
  const tmpAlive = path.join(tmpDir, 'sl-alive.json');
  const tmpTp = path.join(tmpDir, 'sl-tp.jsonl');
  fs.writeFileSync(tmpTp, JSON.stringify({
    type: 'PLANNER_RESPONSE',
    tool_calls: [{ name: 'run_command', args: { toolSummary: 'Auditar despliegue 👨‍💻👍🏽\tcompleto' } }],
  }) + '\n');

  const orch = JSON.parse(fs.readFileSync(path.join(ROOT, 'test/orchestrator.json'), 'utf8'));
  const adv = {
    ...orch,
    cwd: 'C:/Proyectos/Carpeta\tLarga 👨‍💻/SubProyecto',
    transcript_path: tmpTp,
    tool_confirmation_pending: true,
  };

  for (const mode of ['box', 'minimal', 'panelOpen']) {
    if (mode === 'panelOpen') writePanelAlive(tmpAlive);
    else clearPanelAlive(tmpAlive);
    fs.writeFileSync(tmpPrefs, JSON.stringify({
      skin: 'classic',
      view: 'full',
      headphones: true,
      statuslineMode: mode === 'minimal' ? 'minimal' : 'box',
    }));
    for (const w of [55, 68, 72, 85, 98, 120]) {
      const out = execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
        input: JSON.stringify({ ...adv, terminal_width: w }),
        env: { ...process.env, CUOTAAGY_CACHE: tmpCache, CUOTAAGY_PREFS: tmpPrefs, CUOTAAGY_ALIVE: tmpAlive },
        encoding: 'utf8',
      });
      const lines = out.replace(/\n$/, '').split('\n');
      for (let i = 0; i < lines.length; i++) {
        const vl = telemetry.visibleLen(lines[i]);
        assert.ok(vl <= w, `Statusline overflow mode=${mode} w=${w} line=${i + 1}: ${vl} > ${w}`);
      }
      if (mode === 'box' && w >= 72) {
        const box = lines.slice(1);
        const widths = new Set(box.map((l) => telemetry.visibleLen(l)));
        assert.strictEqual(widths.size, 1, `Desalineación en recuadro statusline w=${w}: ${[...widths]}`);
        assert.ok(out.includes('Gemini 4 Neon (High)'), 'Orquestador debe mostrar el modelo Gemini real');
        assert.ok(!out.includes('Gemini · Orchestrator'), 'Orquestador no debe mostrar Gemini · Orchestrator');
      }
    }
  }
  clearPanelAlive(tmpAlive);
});

// 9. Panel vivo: --help, --skin inválido, 144 renders, altura corta, [Mood] visible y sin duplicar modelo
test('9. Panel vivo: CLI flags, 144 renders, altura corta, [Mood] y etiquetas', () => {
  const helpOut = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--help'], { encoding: 'utf8' });
  assert.ok(helpOut.includes('--single') && helpOut.includes('--session-id') && helpOut.includes('--parent-pid') && helpOut.includes('--help'));

  // Verificar auto-cierre por --parent-pid inexistente + limpieza de archivo de sesión huérfano
  const orphanSess = 's-orphan-test';
  const orphanEnv = {
    PATH: process.env.PATH,
    SystemRoot: process.env.SystemRoot,
    USERPROFILE: path.join(tmpDir, 'orphan-home'),
    HOME: path.join(tmpDir, 'orphan-home'),
  };
  const orphanCache = getCachePath({ env: orphanEnv, sessionId: orphanSess });
  fs.mkdirSync(path.dirname(orphanCache), { recursive: true });
  fs.writeFileSync(orphanCache, JSON.stringify({ cached_at: Date.now(), payload: {} }), 'utf8');
  execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--session-id', orphanSess, '--parent-pid', '9999999'], {
    env: orphanEnv,
    stdio: 'pipe',
    timeout: 5000,
  });
  assert.strictEqual(fs.existsSync(orphanCache), false, 'panel.js debe limpiar caché huérfano si el padre murió');

  let badSkinFailed = false;
  try {
    execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--skin', 'invalida', '--once'], { stdio: 'pipe' });
  } catch (e) {
    badSkinFailed = e.status === 1;
  }
  assert.ok(badSkinFailed, '--skin inválida debe terminar con código 1');

  const tmpCache = path.join(tmpDir, 'p-cache.json');
  const tmpPrefs = path.join(tmpDir, 'p-prefs.json');
  fs.writeFileSync(tmpPrefs, JSON.stringify({ skin: 'classic', view: 'full', headphones: false, statuslineMode: 'box' }));
  const envBase = { ...process.env, CUOTAAGY_CACHE: tmpCache, CUOTAAGY_PREFS: tmpPrefs };

  const fixtures = fs.readdirSync(__dirname).filter((f) => f.endsWith('.json'));
  assert.strictEqual(fixtures.length, 12);

  for (const f of fixtures) {
    const payload = JSON.parse(fs.readFileSync(path.join(__dirname, f), 'utf8'));
    fs.writeFileSync(tmpCache, JSON.stringify({ cached_at: Date.now(), payload }));
    for (const skin of SKINS) {
      for (const [cols, rows] of [[100, 30], [70, 30], [44, 30]]) {
        const out = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--skin', skin], {
          env: { ...envBase, CUOTAAGY_COLS: String(cols), CUOTAAGY_ROWS: String(rows) },
          encoding: 'utf8',
        });
        const lines = out.replace(/\n$/, '').split('\n');
        assert.ok(lines.length <= rows, `Overflow vertical ${f} ${skin} ${cols}x${rows}: ${lines.length} > ${rows}`);
        const box = lines.slice(0, -1);
        const widths = new Set(box.map((l) => telemetry.visibleLen(l)));
        assert.strictEqual(widths.size, 1, `Desalineación panel ${f} ${skin} cols=${cols}: ${[...widths]}`);
        assert.ok([...widths][0] <= cols, `Overflow horizontal panel ${f} cols=${cols}`);
      }
    }
  }

  // Verificar altura corta (80x16, 73x18, 69x16, 64x16 y 24x12) y alternancia real Full/Mini en splits tipo Orca/WT
  const orch = JSON.parse(fs.readFileSync(path.join(__dirname, 'orchestrator.json'), 'utf8'));
  fs.writeFileSync(tmpCache, JSON.stringify({ cached_at: Date.now(), payload: orch }));
  for (const [cols, rows] of [[80, 16], [73, 18], [69, 16], [64, 16], [24, 12]]) {
    const out = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--full'], {
      env: { ...envBase, CUOTAAGY_COLS: String(cols), CUOTAAGY_ROWS: String(rows) },
      encoding: 'utf8',
    });
    const lines = out.replace(/\n$/, '').split('\n');
    assert.ok(lines.length <= rows, `Overflow vertical en ${cols}x${rows}: ${lines.length} > ${rows}`);
    if (cols >= 64 && rows >= 16) {
      assert.ok(out.includes('Alt+V:Full'), `Debe renderizar vista Full en ${cols}x${rows}`);
      assert.ok(out.includes('↻'), `Debe mostrar botón/icono ↻ en ${cols}x${rows}`);
      assert.ok(!out.includes('CuotaAGY · Mini'), `No debe forzar Mini en ${cols}x${rows}`);
      const boxLines = lines.filter((l) => l.includes('│') || l.includes('╭') || l.includes('╰') || l.includes('├'));
      const widths = new Set(boxLines.map((l) => telemetry.visibleLen(l)));
      assert.strictEqual(widths.size, 1, `Desalineación Full en ${cols}x${rows}: ${[...widths]}`);
      assert.ok([...widths][0] < cols, `Ancho Full sin margen en ${cols}x${rows}: ${[...widths][0]}`);
    }
  }
  const orcaMini = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--mini'], {
    env: { ...envBase, CUOTAAGY_COLS: '73', CUOTAAGY_ROWS: '18' },
    encoding: 'utf8',
  });
  assert.ok(orcaMini.includes('Alt+V:Mini') && orcaMini.includes('CuotaAGY · Mini'), 'Debe cambiar a Mini en 73x18');

  // Verificar Orquestador en Full: muestra Gemini 4 Neon (High), nunca Gemini · Orchestrator
  const orchFull = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--full'], {
    env: { ...envBase, CUOTAAGY_COLS: '100', CUOTAAGY_ROWS: '30' },
    encoding: 'utf8',
  });
  assert.ok(orchFull.includes('Gemini 4 Neon (High)'));
  assert.ok(!orchFull.includes('Gemini · Orchestrator'));

  // Verificar que [Terminal] permanece visible con argumento largo y sin duplicar modelo en familia única
  const tpLong = path.join(tmpDir, 'long-arg.jsonl');
  fs.writeFileSync(tpLong, JSON.stringify({
    type: 'PLANNER_RESPONSE',
    tool_calls: [{ name: 'run_command', args: { toolSummary: 'Check file sync and live cache across modules' } }],
  }) + '\n');
  const working = JSON.parse(fs.readFileSync(path.join(__dirname, 'working.json'), 'utf8'));
  working.transcript_path = tpLong;
  fs.writeFileSync(tmpCache, JSON.stringify({ cached_at: Date.now(), payload: working }));
  const workOut = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--full'], {
    env: { ...envBase, CUOTAAGY_COLS: '100', CUOTAAGY_ROWS: '30' },
    encoding: 'utf8',
  });
  assert.ok(workOut.includes('[Terminal]'), 'El badge [Terminal] debe permanecer visible con argumentos largos');
  assert.ok(!workOut.includes('✦ Gemini · Gemini'), 'No debe duplicar el nombre del modelo en familia única');
});

// 10. Render completo de las 240 combinaciones (4 skins × 3 presets × 20 moods)
test('10. Render ANSI completo: 240/240 combinaciones (4 skins × 3 presets × 20 moods)', () => {
  let count = 0;
  for (const skin of SKINS) {
    for (const preset of Object.keys(PRESETS)) {
      const cfg = PRESETS[preset];
      for (const mood of MOODS) {
        const rows = renderMascotAnsi({ skin, mood, tick: 7, state: { headphones: true }, preset });
        if (skin === 'cat' && preset === 'statusline') {
          assert.strictEqual(rows.length, 2);
        } else {
          assert.strictEqual(rows.length, cfg.rows);
        }
        for (const r of rows) {
          assert.strictEqual(telemetry.visibleLen(r), cfg.cols, `Ancho incorrecto en ${skin}/${preset}/${mood}`);
        }
        count++;
      }
    }
  }
  assert.strictEqual(count, 240);
});

// 11. Sincronización global de cuota entre múltiples terminales + parser de agy usage --json
test('11. Cuota global sincronizada entre 2 sesiones + parser agy usage --json', () => {
  // Parser de agy usage --json
  const sampleUsage = JSON.stringify({
    status: 'SUCCESS',
    command: {
      name: 'usage',
      data: {
        groups: [
          {
            name: 'Gemini Models',
            buckets: [
              { id: 'gemini-5h', remaining_fraction: 0.35, reset_time: '2099-01-01T05:00:00Z' },
              { id: 'gemini-weekly', remaining_fraction: 0.72, reset_time: '2099-01-07T00:00:00Z' },
            ],
          },
          {
            name: 'Claude and GPT models',
            buckets: [
              { id: '3p-5h', remaining_fraction: 0.15, reset_time: '2099-01-01T04:00:00Z' },
            ],
          },
        ],
      },
    },
  });
  const parsed = telemetry.parseAgyUsageJson(sampleUsage);
  assert.ok(parsed && parsed['gemini-5h'] && parsed['gemini-weekly'] && parsed['3p-5h']);
  assert.strictEqual(parsed['gemini-5h'].remaining_fraction, 0.35);
  assert.strictEqual(parsed['3p-5h'].remaining_fraction, 0.15);

  // Sincronización multi-terminal: Terminal B inactiva (10% usado) hereda el 65% usado de Terminal A
  const syncHome = path.join(tmpDir, 'sync-home');
  const syncPrefs = path.join(tmpDir, 'sync-prefs.json');
  fs.writeFileSync(syncPrefs, JSON.stringify({ skin: 'classic', view: 'full', headphones: false, statuslineMode: 'box' }));
  const baseEnv = {
    PATH: process.env.PATH,
    SystemRoot: process.env.SystemRoot,
    USERPROFILE: syncHome,
    HOME: syncHome,
    CUOTAAGY_PREFS: syncPrefs,
  };

  const idleObj = JSON.parse(fs.readFileSync(path.join(__dirname, 'idle.json'), 'utf8'));
  const termBPayload = {
    ...idleObj,
    cwd: 'C:/Work/TerminalInactiva',
    workspace: { current_dir: 'C:/Work/TerminalInactiva' },
    quota: {
      'gemini-5h': { remaining_fraction: 0.90, reset_time: '2099-01-01T05:00:00Z' },
      'gemini-weekly': { remaining_fraction: 0.95, reset_time: '2099-01-07T00:00:00Z' },
    },
  };
  const termAPayload = {
    ...idleObj,
    cwd: 'C:/Work/TerminalActiva',
    workspace: { current_dir: 'C:/Work/TerminalActiva' },
    quota: {
      'gemini-5h': { remaining_fraction: 0.35, reset_time: '2099-01-01T05:00:00Z' },
      'gemini-weekly': { remaining_fraction: 0.72, reset_time: '2099-01-07T00:00:00Z' },
    },
  };

  // Terminal B guarda primero (10% usado)
  execFileSync(process.execPath, [path.join(ROOT, 'statusline.js')], {
    input: JSON.stringify(termBPayload),
    env: { ...baseEnv, CUOTAAGY_SESSION: 's-term-b' },
    encoding: 'utf8',
  });
  // Terminal A trabaja después y actualiza la cuota global (65% usado)
  const gPath = getGlobalQuotaPath(baseEnv);
  writeGlobalQuota(termAPayload.quota, Date.now() + 5000, gPath);
  const newerQuota = readGlobalQuota(gPath);
  writeGlobalQuota({ 'gemini-5h': { remaining_fraction: 0.9, reset_time: termAPayload.quota['gemini-5h'].reset_time } }, Date.now() + 6000, gPath);
  assert.ok(readGlobalQuota(gPath).buckets['gemini-5h'].remaining_fraction <= newerQuota.buckets['gemini-5h'].remaining_fraction,
    'una muestra de la misma ventana no debe restaurar cuota consumida');
  const gRead = readGlobalQuota(gPath);
  assert.ok(gRead && gRead.buckets['gemini-5h'].remaining_fraction === 0.35);

  const merged = mergeQuotaWithGlobal(termBPayload.quota, Date.now(), gRead);
  assert.strictEqual(merged.quota['gemini-5h'].remaining_fraction, 0.35);

  // El panel de Terminal B mantiene su proyecto propio pero muestra 65% (no 10%)
  const panelBOut = execFileSync(process.execPath, [path.join(ROOT, 'panel.js'), '--once', '--full', '--session-id', 's-term-b'], {
    env: { ...baseEnv, CUOTAAGY_COLS: '100', CUOTAAGY_ROWS: '30' },
    encoding: 'utf8',
  });
  assert.ok(panelBOut.includes('TerminalInact'), 'Terminal B debe conservar su propio proyecto');
  assert.ok(panelBOut.includes('65%'), 'Terminal B debe sincronizar el 65% de cuota global');
  assert.ok(!panelBOut.includes('10%'), 'Terminal B no debe quedarse pegada en el 10% viejo');
});

fs.rmSync(tmpDir, { recursive: true, force: true });
console.log(`\n✓ Todas las pruebas pasaron (${passed}/11 bloques).`);
