'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const root = path.resolve(__dirname, '..');
const installer = fs.readFileSync(path.join(root, 'Instalar-CuotaAGY.ps1'), 'utf8');
const builder = fs.readFileSync(path.join(root, 'build-installer.js'), 'utf8');
const match = installer.match(/\$payloadB64\s*=\s*@'\s*([\s\S]*?)\s*'@/);
assert.ok(match, 'No se encontró el payload comprimido del instalador');

const bundle = JSON.parse(zlib.gunzipSync(Buffer.from(match[1].replace(/\s+/g, ''), 'base64')).toString('utf8'));
const expected = [
  'version.json', 'updater.js', 'panel.js', 'panel.cmd', 'statusline.js', 'hotkey-helper.js', 'hotkey-daemon.ps1', 'README.md',
  'mascot/agypet-engine.js', 'mascot/ansi-renderer.js', 'mascot/cat-engine.js',
  'mascot/mood-mapper.js', 'mascot/prefs.js', 'mascot/telemetry.js',
];
assert.deepStrictEqual(Object.keys(bundle).sort(), expected.sort(), 'El manifiesto embebido cambió');
for (const [relative, contents] of Object.entries(bundle)) {
  assert.strictEqual(contents, fs.readFileSync(path.join(root, relative), 'utf8'), `${relative} difiere del archivo fuente`);
}
const wtFallback = 'if (`$wtCmd -and (-not `$isOrca) -and (-not `$isOtherEmbedded)) {';
assert.ok(builder.includes(wtFallback), 'La plantilla debe intentar el split aunque WT_SESSION falte');
assert.ok(installer.includes(wtFallback), 'El instalador generado debe contener la detección de WT corregida');
assert.ok(!builder.includes('`$isWindowsTerminal = [bool]`$env:WT_SESSION'), 'No volver a condicionar el split a WT_SESSION');
assert.ok(builder.includes('pane_group:add_horizontal: ctrl-alt-shift-right'), 'Debe configurar la acción nativa de split derecho de Warp');
assert.ok(installer.includes('pane_group:add_horizontal: ctrl-alt-shift-right'), 'El instalador generado debe configurar el split derecho de Warp');
assert.ok(builder.includes('Ask-CuotaAgyFallback'), 'El perfil debe pedir confirmación antes de usar una ventana independiente');
assert.ok(builder.includes('$splitOk = `$LASTEXITCODE -eq 0'), 'Orca debe validar el código de salida antes de confirmar el split');
assert.ok(!bundle['hotkey-helper.js'].includes("'wt.exe'"), 'El helper global no debe lanzar una ventana de WT para Warp');
console.log(`Bundle del instalador sincronizado (${expected.length} archivos).`);
