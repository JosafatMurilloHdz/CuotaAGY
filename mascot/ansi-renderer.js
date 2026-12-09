'use strict';

// ============================================================================
//  CuotaAGY — Rasterizador TrueColor ANSI con medios bloques (▀ / ▄)
//
//  Empaca 2 píxeles verticales en cada celda de terminal para mantener
//  relación de aspecto 1:1 con fondo transparente real del terminal.
// ============================================================================

const { drawMascot } = require('./agypet-engine');
const { renderCatBox, renderCatRows } = require('./cat-engine');

const RESET = '\x1b[0m';

const PRESETS = {
  // Panel Full: 30 columnas × 12 filas (framebuffer 30×24 px) — todos los props
  full: {
    cols: 30,
    rows: 12,
    px: 1.58,
    originX: 5.2,
    originY: 3.7,
    propsMode: 'full',
  },
  // Panel Mini: 16 columnas × 7 filas (framebuffer 16×14 px) — props compactos
  mini: {
    cols: 16,
    rows: 7,
    px: 1.12,
    originX: 1.8,
    originY: 2.3,
    propsMode: 'compact',
  },
  // Statusline Mini: 12 columnas × 5 filas (framebuffer 12×10 px) — cuerpo + ojos
  statusline: {
    cols: 12,
    rows: 5,
    px: 1.06,
    originX: 0.2,
    originY: 0.4,
    propsMode: 'mini',
  },
};

function supportsTrueColor() {
  if (process.env.CUOTAAGY_TRUECOLOR === '0') return false;
  if (process.env.CUOTAAGY_TRUECOLOR === '1') return true;
  const ct = (process.env.COLORTERM || '').toLowerCase();
  if (ct.includes('truecolor') || ct.includes('24bit')) return true;
  if (process.env.WT_SESSION || process.env.VSCODE_PID || process.env.TERM_PROGRAM) return true;
  // Windows 10/11 ConPTY soporta 24-bit por defecto
  if (process.platform === 'win32') return true;
  return false;
}

function rgbToAnsi256(r, g, b) {
  if (r === g && g === b) {
    if (r < 8) return 16;
    if (r > 248) return 231;
    return Math.round(((r - 8) / 247) * 24) + 232;
  }
  const ri = Math.round((r / 255) * 5);
  const gi = Math.round((g / 255) * 5);
  const bi = Math.round((b / 255) * 5);
  return 16 + 36 * ri + 6 * gi + bi;
}

function fgSeq(r, g, b, trueColor) {
  if (trueColor) return `\x1b[38;2;${r};${g};${b}m`;
  return `\x1b[38;5;${rgbToAnsi256(r, g, b)}m`;
}

function bgSeq(r, g, b, trueColor) {
  if (trueColor) return `\x1b[48;2;${r};${g};${b}m`;
  return `\x1b[48;5;${rgbToAnsi256(r, g, b)}m`;
}

function createBuffer(w, h) {
  return { w, h, data: new Uint8ClampedArray(w * h * 4) };
}

function fillRect(buf, fx1, fy1, fx2, fy2, rgba) {
  const w = buf.w;
  const h = buf.h;
  const x1 = Math.max(0, Math.min(w, Math.round(fx1)));
  const y1 = Math.max(0, Math.min(h, Math.round(fy1)));
  let x2 = Math.max(0, Math.min(w, Math.round(fx2)));
  let y2 = Math.max(0, Math.min(h, Math.round(fy2)));
  if (x2 <= x1 && fx2 > fx1 && x1 < w) x2 = x1 + 1;
  if (y2 <= y1 && fy2 > fy1 && y1 < h) y2 = y1 + 1;
  if (x1 >= x2 || y1 >= y2) return;

  const r = rgba[0];
  const g = rgba[1];
  const b = rgba[2];
  const a = rgba.length > 3 ? rgba[3] : 255;
  const data = buf.data;

  if (a >= 250) {
    for (let y = y1; y < y2; y++) {
      let off = (y * w + x1) * 4;
      for (let x = x1; x < x2; x++) {
        data[off] = r;
        data[off + 1] = g;
        data[off + 2] = b;
        data[off + 3] = 255;
        off += 4;
      }
    }
    return;
  }

  const alpha = a / 255;
  const inv = 1 - alpha;
  for (let y = y1; y < y2; y++) {
    let off = (y * w + x1) * 4;
    for (let x = x1; x < x2; x++) {
      const dstA = data[off + 3];
      if (dstA === 0) {
        data[off] = r;
        data[off + 1] = g;
        data[off + 2] = b;
        data[off + 3] = a;
      } else {
        data[off] = Math.round(r * alpha + data[off] * inv);
        data[off + 1] = Math.round(g * alpha + data[off + 1] * inv);
        data[off + 2] = Math.round(b * alpha + data[off + 2] * inv);
        data[off + 3] = Math.min(255, Math.round(a + dstA * inv));
      }
      off += 4;
    }
  }
}

function bufferToAnsiRows(buf, trueColor = true) {
  const { w, h, data } = buf;
  const rows = [];
  const rowCount = Math.floor(h / 2);

  for (let r = 0; r < rowCount; r++) {
    const yTop = r * 2;
    const yBot = yTop + 1;
    let out = '';
    let curFg = '';
    let curBg = '';

    for (let x = 0; x < w; x++) {
      const tOff = (yTop * w + x) * 4;
      const bOff = (yBot * w + x) * 4;
      const tVis = data[tOff + 3] >= 96;
      const bVis = data[bOff + 3] >= 96;

      if (!tVis && !bVis) {
        if (curFg !== '' || curBg !== '') {
          out += RESET;
          curFg = '';
          curBg = '';
        }
        out += ' ';
        continue;
      }

      if (tVis && !bVis) {
        const wantFg = fgSeq(data[tOff], data[tOff + 1], data[tOff + 2], trueColor);
        if (curBg !== '') {
          out += RESET;
          curFg = '';
          curBg = '';
        }
        if (curFg !== wantFg) {
          out += wantFg;
          curFg = wantFg;
        }
        out += '▀';
        continue;
      }

      if (!tVis && bVis) {
        const wantFg = fgSeq(data[bOff], data[bOff + 1], data[bOff + 2], trueColor);
        if (curBg !== '') {
          out += RESET;
          curFg = '';
          curBg = '';
        }
        if (curFg !== wantFg) {
          out += wantFg;
          curFg = wantFg;
        }
        out += '▄';
        continue;
      }

      // Ambos píxeles visibles
      const tr = data[tOff]; const tg = data[tOff + 1]; const tb = data[tOff + 2];
      const br = data[bOff]; const bg = data[bOff + 1]; const bb = data[bOff + 2];
      if (tr === br && tg === bg && tb === bb) {
        const wantFg = fgSeq(tr, tg, tb, trueColor);
        if (curBg !== '') {
          out += RESET;
          curFg = '';
          curBg = '';
        }
        if (curFg !== wantFg) {
          out += wantFg;
          curFg = wantFg;
        }
        out += '█';
      } else {
        const wantFg = fgSeq(tr, tg, tb, trueColor);
        const wantBg = bgSeq(br, bg, bb, trueColor);
        if (curFg !== wantFg) {
          out += wantFg;
          curFg = wantFg;
        }
        if (curBg !== wantBg) {
          out += wantBg;
          curBg = wantBg;
        }
        out += '▀';
      }
    }

    if (curFg !== '' || curBg !== '') {
      out += RESET;
    }
    rows.push(out);
  }

  return rows;
}

// Punto de entrada único para cualquier skin (classic / dark / gemini / cat)
function renderMascotAnsi({
  skin = 'classic',
  mood = 'Idle',
  tick = 0,
  state = {},
  orbCount = 3,
  lookX = 0,
  lookY = 0,
  preset = 'full',
  trueColor = supportsTrueColor(),
} = {}) {
  const cfg = PRESETS[preset] || PRESETS.full;

  if (skin === 'cat') {
    if (preset === 'statusline') {
      return renderCatRows(mood, tick, cfg.cols, state);
    }
    return renderCatBox(mood, tick, cfg.cols, cfg.rows, state);
  }

  const buf = createBuffer(cfg.cols, cfg.rows * 2);
  const { px, originX, originY, propsMode } = cfg;

  const plot = (rgba, x, y, w, h) => {
    const x1 = (x + originX) * px;
    const y1 = (y + originY) * px;
    const x2 = (x + originX + w) * px;
    const y2 = (y + originY + h) * px;
    fillRect(buf, x1, y1, x2, y2, rgba);
  };

  // Rasterización exacta de ojo + pupila en píxeles enteros (evita ojos de 1px o pupilas fuera de la esclera)
  plot.eye = (eyeRgba, pupilRgba, x, y, w, h, gx = 0, gy = 0, { forceTall = false } = {}) => {
    const cx = (x + w * 0.5 + originX) * px;
    const pw = Math.max(2, Math.round(w * px));
    const ph = forceTall ? Math.max(2, Math.round(h * px)) : Math.max(1, Math.round(h * px));
    const x1 = Math.max(0, Math.min(buf.w - pw, Math.round(cx - pw * 0.5)));
    const y1 = Math.max(0, Math.min(buf.h - ph, Math.round((y + originY) * px)));
    fillRect(buf, x1, y1, x1 + pw, y1 + ph, eyeRgba);
    const cgx = Math.max(-1, Math.min(1, gx));
    const cgy = Math.max(-1, Math.min(1, gy));
    const pCol = pw <= 1 ? x1 : x1 + Math.round(((cgx + 1) * 0.5) * (pw - 1));
    const pRow = ph <= 1 ? y1 : y1 + Math.round(((cgy + 1) * 0.5) * (ph - 1));
    fillRect(buf, pCol, pRow, pCol + 1, pRow + 1, pupilRgba);
  };

  drawMascot(plot, {
    skin,
    mood,
    tick,
    state,
    orbCount,
    lookX,
    lookY,
    propsMode,
  });

  return bufferToAnsiRows(buf, trueColor);
}

module.exports = {
  PRESETS,
  supportsTrueColor,
  createBuffer,
  fillRect,
  bufferToAnsiRows,
  renderMascotAnsi,
};
