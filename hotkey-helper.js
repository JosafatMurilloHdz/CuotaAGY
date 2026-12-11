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
    const obj = JSON.parse(out);
    const splitH = obj && obj.result && (obj.result.handle || (obj.result.terminal && obj.result.terminal.handle));
    if (!splitH) throw new Error('Orca did not return a split handle');
    execFileSync(
      orcaExe,
      ['terminal', 'set-pane-title', '--terminal', splitH, '--title', 'CuotaAGY', '--json'],
      { stdio: 'ignore', windowsHide: true, timeout: 5000 }
    );
    try {
      execFileSync(
        orcaExe,
        ['terminal', 'switch', '--terminal', handle, '--json'],
        { stdio: 'ignore', windowsHide: true, timeout: 5000 }
      );
    } catch { /* ignorar */ }
  } catch {
    try {
      const prompt = 'Add-Type -AssemblyName System.Windows.Forms; $a=[System.Windows.Forms.MessageBox]::Show("No se pudo confirmar el split de Orca. ¿Abrir CuotaAGY en una ventana independiente?", "CuotaAGY", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question); if ($a -eq [System.Windows.Forms.DialogResult]::Yes) { exit 0 } else { exit 1 }';
      execFileSync('powershell.exe', ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', prompt], {
        windowsHide: true,
        timeout: 8000,
      });
      const child = spawn(process.execPath, [PANEL_JS, '--full', '--single'], {
        detached: true,
        stdio: 'ignore',
        windowsHide: false,
      });
      child.unref();
    } catch { /* el usuario rechazó el fallback */ }
  }
}

function openInWarp() {
  const sq = PANEL_JS.replace(/'/g, "''");
  const command = `node '${sq}' --full --single`;
  const psCommand = [
    '$ErrorActionPreference = "Stop"',
    '$configDir = Join-Path $env:LOCALAPPDATA "warp\\Warp\\config"',
    'if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }',
    '$keyPath = Join-Path $configDir "keybindings.yaml"',
    '$raw = if (Test-Path $keyPath) { [System.IO.File]::ReadAllText($keyPath, [System.Text.Encoding]::UTF8).TrimStart([char]0xFEFF) } else { "" }',
    '$lines = @($raw -split "`r?`n" | Where-Object { $_ -notmatch "pane_group:add_horizontal" })',
    '$keyOut = ($lines -join "`r`n").TrimEnd()',
    'if ($keyOut) { $keyOut += "`r`n" }',
    '$keyOut += "pane_group:add_horizontal: ctrl-alt-shift-right" + "`r`n"',
    '[System.IO.File]::WriteAllText($keyPath, $keyOut, (New-Object System.Text.UTF8Encoding($false)))',
    'Add-Type -AssemblyName System.Windows.Forms',
    '[System.Windows.Forms.SendKeys]::SendWait("^+%{RIGHT}")',
    'Start-Sleep -Milliseconds 350',
    `$escaped = '${command.replace(/'/g, "''")}'`,
    '$escaped = $escaped.Replace("~", "{~}").Replace("{", "{{").Replace("}", "}}").Replace("+", "{+}").Replace("^", "{^}").Replace("%", "{%}").Replace("(", "{(}").Replace(")", "{)}")',
    '[System.Windows.Forms.SendKeys]::SendWait($escaped + "~")',
  ].join('; ');

  try {
    const result = execFileSync('powershell.exe', ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', psCommand], {
      encoding: 'utf8',
      windowsHide: true,
      timeout: 8000,
    });
    if (String(result).trim()) return;
  } catch {
    try {
      const prompt = 'Add-Type -AssemblyName System.Windows.Forms; $a=[System.Windows.Forms.MessageBox]::Show("No se pudo confirmar el split de Warp. ¿Abrir CuotaAGY en una ventana independiente?", "CuotaAGY", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question); if ($a -eq [System.Windows.Forms.DialogResult]::Yes) { exit 0 } else { exit 1 }';
      execFileSync('powershell.exe', ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', prompt], {
        windowsHide: true,
        timeout: 8000,
      });
      const child = spawn(process.execPath, [PANEL_JS, '--full', '--single'], {
        detached: true,
        stdio: 'ignore',
        windowsHide: false,
      });
      child.unref();
    } catch { /* ignorar */ }
  }
}

if (MODE === 'orca') {
  openInOrca();
} else if (MODE === 'warp') {
  openInWarp();
}
