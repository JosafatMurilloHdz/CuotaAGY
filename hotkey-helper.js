#!/usr/bin/env node
'use strict';

// ============================================================================
//  CuotaAGY — Despachador de atajo Ctrl+Alt+P para Orca y Warp
//  Uso: node hotkey-helper.js <orca|warp>
// ============================================================================

const fs = require('fs');
const path = require('path');
const { execFileSync, spawn } = require('child_process');

const MODE = String(process.argv[2] || '').trim().toLowerCase();
const PANEL_JS = path.join(__dirname, 'panel.js');

if (!fs.existsSync(PANEL_JS)) {
  process.exit(0);
}

function findActiveOrcaHandle(payload) {
  const res = payload && payload.result ? payload.result : null;
  if (!res) return null;
  const terminals = Array.isArray(res.terminals) ? res.terminals : [];
  if (terminals.length === 0) return null;

  const layouts = Array.isArray(res.visualLayouts) ? res.visualLayouts : [];
  const byLeaf = new Map();
  const byTab = new Map();
  for (const t of terminals) {
    if (!t || !t.handle) continue;
    if (t.leafId) byLeaf.set(t.leafId, t);
    if (t.tabId) {
      if (!byTab.has(t.tabId)) byTab.set(t.tabId, []);
      byTab.get(t.tabId).push(t);
    }
  }

  for (const layout of layouts) {
    const root = layout && layout.root;
    if (!root || !Array.isArray(root.tabs)) continue;
    const activeTab = root.tabs.find((tb) => tb && tb.tabId === root.activeTabId) || root.tabs[root.tabs.length - 1];
    if (!activeTab) continue;

    // Si el pane activo es el propio panel CuotaAGY, buscar otro pane de la misma pestaña
    const activeTerm = activeTab.activeLeafId ? byLeaf.get(activeTab.activeLeafId) : null;
    if (activeTerm && activeTerm.title !== 'CuotaAGY') {
      return activeTerm.handle;
    }
    const tabTerms = byTab.get(activeTab.tabId) || [];
    const nonPanel = tabTerms.find((t) => t.title !== 'CuotaAGY');
    if (nonPanel) return nonPanel.handle;
  }

  // Fallback: terminal conectada más reciente que no sea CuotaAGY
  const sorted = terminals
    .filter((t) => t && t.handle && t.connected !== false && t.title !== 'CuotaAGY')
    .sort((a, b) => (b.lastOutputAt || 0) - (a.lastOutputAt || 0));
  return sorted.length > 0 ? sorted[0].handle : null;
}

function runOrcaList(orcaExe, args) {
  try {
    const out = execFileSync(orcaExe, args, {
      encoding: 'utf8',
      windowsHide: true,
      timeout: 6000,
    });
    return JSON.parse(out);
  } catch {
    return null;
  }
}

function openInOrca() {
  const orcaExe = String(process.env.ORCA_CLI_COMMAND || '').trim() || 'orca';
  let data = runOrcaList(orcaExe, ['terminal', 'list', '--worktree', 'active', '--include-visual-layouts', '--json']);
  let handle = findActiveOrcaHandle(data);
  if (!handle) {
    data = runOrcaList(orcaExe, ['terminal', 'list', '--include-visual-layouts', '--json']);
    handle = findActiveOrcaHandle(data);
  }
  if (!handle) return;

  const sq = PANEL_JS.replace(/'/g, "''");
  const panelCmd = `node '${sq}' --full --single; exit`;
  try {
    const out = execFileSync(
      orcaExe,
      ['terminal', 'split', '--terminal', handle, '--direction', 'vertical', '--command', panelCmd, '--json'],
      { encoding: 'utf8', windowsHide: true, timeout: 8000 }
    );
    try {
      const obj = JSON.parse(out);
      const splitH = obj && obj.result && (obj.result.handle || (obj.result.terminal && obj.result.terminal.handle));
      if (splitH) {
        execFileSync(
          orcaExe,
          ['terminal', 'set-pane-title', '--terminal', splitH, '--title', 'CuotaAGY', '--json'],
          { stdio: 'ignore', windowsHide: true, timeout: 5000 }
        );
      }
    } catch { /* ignorar */ }
    try {
      execFileSync(
        orcaExe,
        ['terminal', 'switch', '--terminal', handle, '--json'],
        { stdio: 'ignore', windowsHide: true, timeout: 5000 }
      );
    } catch { /* ignorar */ }
  } catch {
    // ignorar si Orca no respondió
  }
}

function openInWarp() {
  try {
    const child = spawn(
      'wt.exe',
      ['-w', 'new', '--title', 'CuotaAGY', process.execPath, PANEL_JS, '--full', '--single'],
      { detached: true, stdio: 'ignore', windowsHide: false }
    );
    child.on('error', () => {
      try {
        const fb = spawn(process.execPath, [PANEL_JS, '--full', '--single'], {
          detached: true,
          stdio: 'ignore',
          windowsHide: false,
        });
        fb.unref();
      } catch { /* ignorar */ }
    });
    child.unref();
  } catch {
    // ignorar
  }
}

if (MODE === 'orca') {
  openInOrca();
} else if (MODE === 'warp') {
  openInWarp();
}
