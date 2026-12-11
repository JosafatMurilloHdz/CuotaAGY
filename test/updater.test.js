'use strict';

const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const {
  parseSemver,
  compareSemver,
  parseChecksumFile,
  isForceCheck,
} = require('../updater');

console.log('CuotaAGY — Ejecutando pruebas del updater...\n');

assert.strictEqual(compareSemver('4.1.0', '4.0.9'), 1);
assert.strictEqual(compareSemver('4.0.0', '4.0.0'), 0);
assert.strictEqual(compareSemver('4.0.0-beta.2', '4.0.0-beta.10'), -1);
assert.strictEqual(compareSemver('4.0.0', '4.0.0-beta.10'), 1);
assert.strictEqual(parseSemver('v4.2.3').text, '4.2.3');

const hash = 'a'.repeat(64);
const checksum = `${hash}  Instalar-CuotaAGY.ps1\n${'b'.repeat(64)} *CuotaAGY-4.1.0.zip\n`;
assert.strictEqual(parseChecksumFile(checksum, 'Instalar-CuotaAGY.ps1'), hash);

const contract = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'version.json'), 'utf8'));
assert.strictEqual(contract.repository, 'JosafatMurilloHdz/CuotaAGY');
assert.strictEqual(parseSemver(contract.version).text, contract.version);
assert.strictEqual(isForceCheck(['check', '--force']), true);
assert.strictEqual(isForceCheck(['check', '--force-check']), true);
assert.strictEqual(isForceCheck(['check', '--quiet']), false);

const root = path.join(__dirname, '..');
const builder = fs.readFileSync(path.join(root, 'build-installer.js'), 'utf8');
const help = execFileSync(process.execPath, [path.join(root, 'panel.js'), '--help'], { encoding: 'utf8' });
const panel = execFileSync(process.execPath, [path.join(root, 'panel.js'), '--once', '--mini'], {
  encoding: 'utf8',
  env: { ...process.env, CUOTAAGY_COLS: '100', CUOTAAGY_ROWS: '35' },
});

assert.ok(builder.includes('function agy-check-update'));
assert.ok(builder.includes('check --force @args'));
assert.ok(help.includes('Alt+C'));
assert.ok(help.includes(`CuotaAGY v${contract.version}`));
assert.ok(panel.includes(`CuotaAGY v${contract.version}`));
assert.ok(panel.includes('Alt+C:Buscar'));

const narrowPanel = execFileSync(process.execPath, [path.join(root, 'panel.js'), '--once', '--mini'], {
  encoding: 'utf8',
  env: { ...process.env, CUOTAAGY_COLS: '55', CUOTAAGY_ROWS: '40' },
});
assert.ok(narrowPanel.includes(`CuotaAGY v${contract.version}`));

console.log('  [OK] SemVer, releases y checksums');
console.log('  [OK] Contrato de GitHub');
console.log('  [OK] Consulta manual, alias y versión visible');
