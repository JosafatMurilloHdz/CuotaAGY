'use strict';

const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const {
  parseSemver,
  compareSemver,
  parseChecksumFile,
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

console.log('  [OK] SemVer, releases y checksums');
console.log('  [OK] Contrato de GitHub');
