'use strict';

const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const {
  parseSemver,
  compareSemver,
  parseChecksumFile,
  downloadFile,
  downloadVerifiedAsset,
  updateState,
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

async function runHttpVerificationTests() {
  const validPayload = Buffer.from('# Instalar-CuotaAGY mock payload\nWrite-Host "OK"\n', 'utf8');
  const validHash = crypto.createHash('sha256').update(validPayload).digest('hex');
  const tamperedPayload = Buffer.from('# Tampered payload\n', 'utf8');

  const server = http.createServer((req, res) => {
    if (req.url === '/redirect/installer') {
      res.writeHead(302, { Location: '/assets/Instalar-CuotaAGY.ps1' });
      res.end();
      return;
    }
    if (req.url === '/assets/Instalar-CuotaAGY.ps1') {
      res.writeHead(200, { 'Content-Type': 'application/octet-stream' });
      res.end(validPayload);
      return;
    }
    if (req.url === '/assets/tampered.ps1') {
      res.writeHead(200, { 'Content-Type': 'application/octet-stream' });
      res.end(tamperedPayload);
      return;
    }
    if (req.url === '/assets/SHA256SUMS.txt') {
      res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end(`${validHash}  Instalar-CuotaAGY.ps1\n`);
      return;
    }
    if (req.url === '/assets/SHA256SUMS-empty.txt') {
      res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end(`${'0'.repeat(64)}  OtroArchivo.zip\n`);
      return;
    }
    if (req.url === '/loop') {
      res.writeHead(302, { Location: '/loop' });
      res.end();
      return;
    }
    res.writeHead(404);
    res.end('Not Found');
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'cuotaagy-updater-test-'));
  const fakeEnv = { USERPROFILE: tmpRoot, HOME: tmpRoot };

  try {
    // 1. Descarga con redirección 302 y SHA-256 válido
    updateState({
      assets: [
        { name: 'Instalar-CuotaAGY.ps1', url: `${baseUrl}/redirect/installer` },
        { name: 'SHA256SUMS.txt', url: `${baseUrl}/assets/SHA256SUMS.txt` },
      ],
    }, fakeEnv);
    const okDir = path.join(tmpRoot, 'ok');
    const { assetPath } = await downloadVerifiedAsset('Instalar-CuotaAGY.ps1', 'SHA256SUMS.txt', okDir, {
      env: fakeEnv,
      client: http,
    });
    assert.strictEqual(fs.readFileSync(assetPath, 'utf8'), validPayload.toString('utf8'));

    // 2. Archivo manipulado (SHA-256 inválido) debe rechazarse
    updateState({
      assets: [
        { name: 'Instalar-CuotaAGY.ps1', url: `${baseUrl}/assets/tampered.ps1` },
        { name: 'SHA256SUMS.txt', url: `${baseUrl}/assets/SHA256SUMS.txt` },
      ],
    }, fakeEnv);
    await assert.rejects(
      () => downloadVerifiedAsset('Instalar-CuotaAGY.ps1', 'SHA256SUMS.txt', path.join(tmpRoot, 'bad-hash'), {
        env: fakeEnv,
        client: http,
      }),
      /Checksum inválido/
    );

    // 3. Checksum faltante en SHA256SUMS.txt debe rechazarse
    updateState({
      assets: [
        { name: 'Instalar-CuotaAGY.ps1', url: `${baseUrl}/assets/Instalar-CuotaAGY.ps1` },
        { name: 'SHA256SUMS.txt', url: `${baseUrl}/assets/SHA256SUMS-empty.txt` },
      ],
    }, fakeEnv);
    await assert.rejects(
      () => downloadVerifiedAsset('Instalar-CuotaAGY.ps1', 'SHA256SUMS.txt', path.join(tmpRoot, 'missing-sum'), {
        env: fakeEnv,
        client: http,
      }),
      /No se encontró el checksum/
    );

    // 4. Respuesta HTTP 404 debe fallar sin dejar archivo residual
    const missingFile = path.join(tmpRoot, 'not-found', 'Instalar-CuotaAGY.ps1');
    await assert.rejects(
      () => downloadFile(`${baseUrl}/missing`, missingFile, 5000, 0, http),
      /HTTP 404/
    );
    assert.strictEqual(fs.existsSync(missingFile), false);

    // 5. Límite de redirecciones debe evitar bucles infinitos
    await assert.rejects(
      () => downloadFile(`${baseUrl}/loop`, path.join(tmpRoot, 'loop.ps1'), 5000, 0, http),
      /Demasiadas redirecciones/
    );

    console.log('  [OK] Descarga HTTP simulada, redirecciones y verificación SHA-256');
  } finally {
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
}

runHttpVerificationTests().catch((err) => {
  console.error(err);
  process.exitCode = 1;
});
