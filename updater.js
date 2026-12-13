'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const https = require('https');
const { spawn } = require('child_process');

const ROOT = __dirname;
const CONTRACT_PATH = path.join(ROOT, 'version.json');
const ARGV = process.argv.slice(2);

function getCliDir(env = process.env) {
  return path.join(env.USERPROFILE || env.HOME || os.homedir() || '', '.gemini', 'antigravity-cli');
}

function readContract() {
  return JSON.parse(fs.readFileSync(CONTRACT_PATH, 'utf8'));
}

function isForceCheck(args) {
  return args.includes('--force') || args.includes('--force-check');
}

function parseSemver(raw) {
  const text = String(raw || '').trim().replace(/^v/, '');
  const match = text.match(/^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/);
  if (!match) return null;
  return {
    text,
    major: Number(match[1]),
    minor: Number(match[2]),
    patch: Number(match[3]),
    prerelease: match[4] ? match[4].split('.') : [],
  };
}

function compareSemver(a, b) {
  const left = typeof a === 'string' ? parseSemver(a) : a;
  const right = typeof b === 'string' ? parseSemver(b) : b;
  if (!left || !right) throw new Error('Invalid SemVer');

  for (const key of ['major', 'minor', 'patch']) {
    if (left[key] !== right[key]) return left[key] > right[key] ? 1 : -1;
  }
  if (!left.prerelease.length && right.prerelease.length) return 1;
  if (left.prerelease.length && !right.prerelease.length) return -1;
  for (let i = 0; i < Math.max(left.prerelease.length, right.prerelease.length); i++) {
    if (left.prerelease[i] === undefined) return -1;
    if (right.prerelease[i] === undefined) return 1;
    if (left.prerelease[i] === right.prerelease[i]) continue;
    const lNum = /^\d+$/.test(left.prerelease[i]);
    const rNum = /^\d+$/.test(right.prerelease[i]);
    if (lNum && rNum) return Number(left.prerelease[i]) > Number(right.prerelease[i]) ? 1 : -1;
    if (lNum) return -1;
    if (rNum) return 1;
    return left.prerelease[i] > right.prerelease[i] ? 1 : -1;
  }
  return 0;
}

function getStatePath(env = process.env) {
  return path.join(getCliDir(env), 'cuotaagy-update.json');
}

function readState(env = process.env) {
  try {
    return JSON.parse(fs.readFileSync(getStatePath(env), 'utf8'));
  } catch {
    return null;
  }
}

function writeJsonAtomic(filePath, value) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  const tmp = `${filePath}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(value, null, 2) + '\n', 'utf8');
  try {
    fs.renameSync(tmp, filePath);
  } catch {
    fs.rmSync(filePath, { force: true });
    fs.renameSync(tmp, filePath);
  }
  return true;
}

function updateState(patch, env = process.env) {
  const previous = readState(env) || {};
  const value = { ...previous, ...patch };
  writeJsonAtomic(getStatePath(env), value);
  return value;
}

function requestJson(url, timeoutMs = 8000) {
  return new Promise((resolve, reject) => {
    const req = https.get(url, {
      headers: {
        Accept: 'application/vnd.github+json',
        'User-Agent': 'CuotaAGY-Updater',
        'X-GitHub-Api-Version': '2022-11-28',
      },
    }, (res) => {
      let body = '';
      res.setEncoding('utf8');
      res.on('data', (chunk) => { body += chunk; });
      res.on('end', () => {
        if (res.statusCode && (res.statusCode < 200 || res.statusCode >= 300)) {
          reject(new Error(`GitHub respondió HTTP ${res.statusCode}`));
          return;
        }
        try {
          resolve(JSON.parse(body));
        } catch {
          reject(new Error('Respuesta JSON inválida de GitHub'));
        }
      });
    });
    req.setTimeout(timeoutMs, () => req.destroy(new Error(`Tiempo de espera agotado (${timeoutMs} ms)`)));
    req.on('error', reject);
  });
}

function downloadFile(url, dest, timeoutMs = 20000, redirectCount = 0, client = null) {
  return new Promise((resolve, reject) => {
    if (redirectCount > 5) {
      reject(new Error('Demasiadas redirecciones de descarga'));
      return;
    }
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    const transport = client || https;
    const req = transport.get(url, {
      headers: { 'User-Agent': 'CuotaAGY-Updater', Accept: 'application/octet-stream' },
    }, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        res.resume();
        const nextUrl = new URL(res.headers.location, url).toString();
        downloadFile(nextUrl, dest, timeoutMs, redirectCount + 1, client).then(resolve).catch(reject);
        return;
      }
      if (res.statusCode && (res.statusCode < 200 || res.statusCode >= 300)) {
        res.resume();
        fs.rmSync(dest, { force: true });
        reject(new Error(`Descarga respondió HTTP ${res.statusCode}`));
        return;
      }
      const file = fs.createWriteStream(dest);
      res.pipe(file);
      file.on('finish', () => file.close(resolve));
      file.on('error', reject);
    });
    req.setTimeout(timeoutMs, () => req.destroy(new Error(`Tiempo de espera agotado (${timeoutMs} ms)`)));
    req.on('error', (err) => {
      fs.rmSync(dest, { force: true });
      reject(err);
    });
  });
}

function sha256File(filePath) {
  return new Promise((resolve, reject) => {
    const hash = crypto.createHash('sha256');
    const stream = fs.createReadStream(filePath);
    stream.on('data', (chunk) => hash.update(chunk));
    stream.on('end', () => resolve(hash.digest('hex')));
    stream.on('error', reject);
  });
}

function parseChecksumFile(text, assetName) {
  for (const line of String(text || '').split(/\r?\n/)) {
    const match = line.trim().match(/^([a-fA-F0-9]{64})\s+\*?(.+)$/);
    if (match && path.basename(match[2].trim()) === assetName) {
      return match[1].toLowerCase();
    }
  }
  return null;
}

async function check({ force = false, quiet = false } = {}) {
  const contract = readContract();
  const state = readState();
  const now = Date.now();
  const intervalMs = (contract.checkIntervalHours || 24) * 3600 * 1000;

  if (!force && state && state.lastChecked && now - state.lastChecked < intervalMs) {
    const current = parseSemver(contract.version);
    const available = parseSemver(state.availableVersion);
    const updateAvailable = Boolean(current && available && compareSemver(available, current) > 0);
    if (!quiet) {
      console.log(updateAvailable
        ? `Actualización disponible: ${state.availableVersion} (instalada: ${contract.version})`
        : `CuotaAGY está al día (${contract.version}).`);
    }
    return { updateAvailable, installedVersion: contract.version, availableVersion: state.availableVersion || null, cached: true };
  }

  const lockPath = path.join(getCliDir(), 'cuotaagy-updater.lock');
  const lockPayload = `${process.pid}\n${now}\n`;
  try {
    fs.mkdirSync(path.dirname(lockPath), { recursive: true });
    fs.writeFileSync(lockPath, lockPayload, { flag: 'wx' });
  } catch (err) {
    if (err.code === 'EEXIST') {
      try {
        const lockAge = now - fs.statSync(lockPath).mtimeMs;
        if (lockAge > 10 * 60 * 1000) fs.rmSync(lockPath, { force: true });
        else return { updateAvailable: false, installedVersion: contract.version, skipped: true };
      } catch {
        return { updateAvailable: false, installedVersion: contract.version, skipped: true };
      }
      try {
        fs.writeFileSync(lockPath, lockPayload, { flag: 'wx' });
      } catch {
        return { updateAvailable: false, installedVersion: contract.version, skipped: true };
      }
    }
    throw err;
  }

  try {
    updateState({ status: 'checking', lastChecked: now, lastError: null });
    const apiUrl = `https://api.github.com/repos/${contract.repository}/releases/latest`;
    const release = await requestJson(apiUrl);
    const tag = release.tag_name || '';
    const available = parseSemver(tag);
    if (!available) throw new Error(`Tag inválido: ${tag}`);
    if (release.draft || release.prerelease) throw new Error('La release encontrada no es estable');

    const current = parseSemver(contract.version);
    const updateAvailable = compareSemver(available, current) > 0;
    const result = {
      status: updateAvailable ? 'update-available' : 'up-to-date',
      lastChecked: now,
      lastError: null,
      installedVersion: contract.version,
      availableVersion: available.text,
      publishedAt: release.published_at || null,
      releaseUrl: release.html_url || null,
      notes: release.body || '',
      assets: (release.assets || []).map((asset) => ({
        name: asset.name,
        size: asset.size,
        url: asset.browser_download_url,
      })),
    };
    updateState(result);
    if (!quiet) {
      console.log(updateAvailable
        ? `Actualización disponible: ${available.text} (instalada: ${contract.version})`
        : `CuotaAGY está al día (${contract.version}).`);
    }
    return { updateAvailable, installedVersion: contract.version, availableVersion: available.text, release };
  } catch (err) {
    updateState({ status: 'error', lastChecked: now, lastError: err.message });
    if (!quiet) console.error(`No se pudo comprobar CuotaAGY: ${err.message}`);
    return { updateAvailable: false, installedVersion: contract.version, error: err.message };
  } finally {
    try { fs.unlinkSync(lockPath); } catch {}
  }
}

async function downloadVerifiedAsset(assetName, checksumsName, destDir, opts = {}) {
  const env = opts.env || process.env;
  const client = opts.client || null;
  const timeoutMs = opts.timeoutMs || 20000;
  const contract = readContract();
  const state = readState(env);
  const asset = state && Array.isArray(state.assets)
    ? state.assets.find((item) => item.name === assetName)
    : null;
  const checksums = state && Array.isArray(state.assets)
    ? state.assets.find((item) => item.name === checksumsName)
    : null;
  if (!asset || !checksums) throw new Error(`Faltan ${assetName} o ${checksumsName} en la release`);

  const assetPath = path.join(destDir, assetName);
  const checksumPath = path.join(destDir, checksumsName);
  await downloadFile(checksums.url, checksumPath, timeoutMs, 0, client);
  await downloadFile(asset.url, assetPath, timeoutMs, 0, client);

  const expected = parseChecksumFile(fs.readFileSync(checksumPath, 'utf8'), assetName);
  if (!expected) throw new Error(`No se encontró el checksum de ${assetName}`);
  const actual = await sha256File(assetPath);
  if (actual !== expected) throw new Error(`Checksum inválido para ${assetName}`);

  return { assetPath, contract };
}

async function update({ yes = false, force = false } = {}) {
  const contract = readContract();
  const checked = await check({ force, quiet: false });
  if (checked.error) return 1;
  if (!checked.updateAvailable) return 0;

  if (!yes) {
    let answer = '';
    if (process.stdin.isTTY) {
      process.stdout.write('¿Actualizar CuotaAGY ahora? [s/N] ');
      process.stdin.setEncoding('utf8');
      process.stdin.resume();
      for await (const chunk of process.stdin) {
        answer = String(chunk).trim().toLowerCase();
        break;
      }
      process.stdin.pause();
    }
    if (!['s', 'si', 'sí', 'y', 'yes'].includes(answer)) {
      console.log('Actualización cancelada.');
      return 0;
    }
  }

  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'cuotaagy-update-'));
  let backupDir = null;
  let installDir = null;
  try {
    const installerName = 'Instalar-CuotaAGY.ps1';
    const checksumsName = 'SHA256SUMS.txt';
    const { assetPath } = await downloadVerifiedAsset(installerName, checksumsName, tempDir);
    updateState({ status: 'installing', lastError: null });

    installDir = path.join(process.env.USERPROFILE || process.env.HOME || os.homedir(), '.gemini', 'antigravity-cli');
    backupDir = path.join(tempDir, 'backup');
    if (fs.existsSync(installDir)) {
      fs.cpSync(installDir, backupDir, { recursive: true, force: true });
    }
    const args = [
      '-NoProfile',
      '-ExecutionPolicy', 'Bypass',
      '-File', assetPath,
      '-InstallDir', installDir,
      '-UpdateMode',
    ];
    const installer = spawn('powershell.exe', args, { stdio: 'inherit', windowsHide: false });
    const code = await new Promise((resolve) => installer.on('close', resolve));
    if (code !== 0) throw new Error(`El instalador terminó con código ${code}`);
    updateState({
      status: 'up-to-date',
      installedVersion: checked.availableVersion,
      lastError: null,
      lastUpdated: Date.now(),
    });
    console.log(`CuotaAGY actualizado a ${checked.availableVersion}.`);
    return 0;
  } catch (err) {
    if (backupDir && installDir && fs.existsSync(backupDir)) {
      try {
        fs.cpSync(backupDir, installDir, { recursive: true, force: true });
        console.error('Se restauró la instalación anterior.');
      } catch (restoreErr) {
        console.error(`No se pudo restaurar el backup: ${restoreErr.message}`);
      }
    }
    updateState({ status: 'error', lastError: err.message });
    console.error(`La actualización falló: ${err.message}`);
    return 1;
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
}

async function main() {
  const command = ARGV[0] || 'check';
  if (command === 'version') {
    const contract = readContract();
    const state = readState();
    console.log(`CuotaAGY ${contract.version}`);
    if (state && state.availableVersion) console.log(`Última release conocida: ${state.availableVersion}`);
    if (state && state.status) console.log(`Estado: ${state.status}`);
    return 0;
  }
  if (command === 'check') {
    await check({
      force: isForceCheck(ARGV),
      quiet: ARGV.includes('--quiet'),
    });
    return 0;
  }
  if (command === 'update') {
    return update({ yes: ARGV.includes('--yes'), force: ARGV.includes('--force-check') });
  }
  console.error('Uso: node updater.js <check|update|version> [--quiet|--yes|--force|--force-check]');
  return 1;
}

if (require.main === module) {
  main().then((code) => process.exitCode = code).catch((err) => {
    console.error(err.message);
    process.exitCode = 1;
  });
}

module.exports = {
  parseSemver,
  compareSemver,
  parseChecksumFile,
  sha256File,
  downloadFile,
  downloadVerifiedAsset,
  readState,
  getStatePath,
  updateState,
  check,
  isForceCheck,
};
