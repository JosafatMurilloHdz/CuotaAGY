'use strict';

// ============================================================================
//  CuotaAGY — Motor procedural de mascota AgyPet (Canvas-free, RGB directo)
//
//  Basado en AgyPet por Yassin Ragab (https://github.com/yvs1n/agypet)
//  Licencia MIT — adaptado para renderizado TrueColor ANSI en terminal.
// ============================================================================

const ARCH_MASK = [
  '.............####.............',
  '...........########...........',
  '..........##########..........',
  '..........##########..........',
  '.........############.........',
  '.........############.........',
  '........##############........',
  '........##############........',
  '........##############........',
  '........##############........',
  '.......################.......',
  '.......################.......',
  '.......################.......',
  '......##################......',
  '......#######....#######......',
  '......######......######......',
  '.....######........######.....',
  '.....#####..........#####.....',
  '.....####............####.....',
  '....#####............#####....',
  '....####..............####....',
  '...#####..............#####...',
  '...####................####...',
  '..####..................####..',
  '.####....................####.',
  '####......................####',
  '###........................###',
];

const DANCE_LEFT_MASK = [
  ...ARCH_MASK.slice(0, 22),
  '...####................######.',
  '..####..................#####.',
  '.####.........................',
  '####..........................',
  '###...........................',
];

const DANCE_RIGHT_MASK = [
  ...ARCH_MASK.slice(0, 22),
  '.######................####...',
  '.#####..................####..',
  '.........................####.',
  '..........................####',
  '...........................###',
];

const COMPACT_MASK = [
  ...Array(6).fill('..............................'),
  '.........############.........',
  '........##############........',
  '.......################.......',
  ...Array(9).fill('......##################......'),
  '.......################.......',
  '........##############........',
  '.........############.........',
  ...Array(6).fill('..............................'),
];

const GEMINI_MASK = [
  '.............##.............',
  '.............##.............',
  '.............##.............',
  '............####............',
  '............####............',
  '...........######...........',
  '..........########..........',
  '..........########..........',
  '.........##########.........',
  '........############........',
  '......################......',
  '.....##################.....',
  '...######################...',
  '############################',
  '############################',
  '...######################...',
  '.....##################.....',
  '......################......',
  '........############........',
  '.........##########.........',
  '..........########..........',
  '..........########..........',
  '...........######...........',
  '............####............',
  '............####............',
  '.............##.............',
  '.............##.............',
  '.............##.............',
];

const GEMINI_DANCE_LEFT = [
  '............##..............',
  '............##..............',
  '............##..............',
  '...........####.............',
  '...........####.............',
  '..........######............',
  '.........########...........',
  '.........########...........',
  '........##########..........',
  '.......############.........',
  '......################......',
  '.....##################.....',
  '...######################...',
  '############################',
  '############################',
  '...######################...',
  '.....##################.....',
  '......################......',
  '.........############.......',
  '..........##########........',
  '...........########.........',
  '...........########.........',
  '............######..........',
  '............####............',
  '............####............',
  '..............##............',
  '..............##............',
  '..............##............',
];

const GEMINI_DANCE_RIGHT = GEMINI_DANCE_LEFT.map((r) => [...r].reverse().join(''));

const GEMINI_COMPACT = [
  ...Array(4).fill('............................'),
  '.............##.............',
  '............####............',
  '...........######...........',
  '..........########..........',
  '.........##########.........',
  '........############........',
  '......################......',
  '.....##################.....',
  '....####################....',
  '...######################...',
  '...######################...',
  '....####################....',
  '.....##################.....',
  '......################......',
  '........############........',
  '.........##########.........',
  '..........########..........',
  '...........######...........',
  '............####............',
  '.............##.............',
  ...Array(4).fill('............................'),
];

const HEADPHONES_MASK = [
  '.......OOOOOOOO.......',
  '......O........O......',
  '.....O..........O.....',
  '.....O..........O.....',
  '....OC..........CO....',
  '...OAC..........CAO...',
  '...OAC..........CAO...',
  '...OAC..........CAO...',
  '...OAC..........CAO...',
  '....OC..........CO....',
];

const MOODS = [
  'Typing', 'Thinking', 'Working', 'Terminal', 'Browsing',
  'Delegating', 'Reading', 'Searching', 'Listening', 'Speaking',
  'Multitasking', 'Background', 'Alert', 'Question', 'Done',
  'LowUsage', 'QuotaExhausted', 'Error', 'Idle', 'Sleeping',
];

// Paleta RGB precomputada (sin parsing en cada frame)
const PAL = {
  eyeWhite: [248, 250, 252, 255],
  eyeDark: [11, 18, 32, 255],
  mWhite: [244, 244, 245, 255],
  mSilver: [161, 161, 170, 255],
  mDim: [82, 82, 91, 255],
  mCase: [39, 39, 42, 255],
  mScreen: [24, 24, 27, 255],
  yellow: [248, 198, 24, 255],
  amber: [245, 158, 11, 255],
  sky: [56, 189, 248, 255],
  blue: [30, 120, 255, 255],
  green: [78, 196, 70, 255],
  red: [239, 68, 58, 255],
  redBright: [239, 68, 68, 255],
  violet: [123, 97, 236, 255],
  cyan: [31, 168, 216, 255],
  cream: [255, 246, 214, 255],
  slateLight: [226, 232, 240, 255],
  slate: [148, 163, 184, 255],
  slateMid: [100, 116, 139, 255],
  slateDark: [63, 74, 92, 255],
  navy: [15, 23, 42, 255],
  shadowDark: [7, 7, 9, 136],
};

function gauss(u, v, mu, mv, su, sv) {
  const du = (u - mu) / su;
  const dv = (v - mv) / sv;
  return Math.exp(-0.5 * (du * du + dv * dv));
}

function lerpRgb(a, b, t) {
  const k = Math.max(0, Math.min(1, t));
  return [
    Math.round(a[0] + (b[0] - a[0]) * k),
    Math.round(a[1] + (b[1] - a[1]) * k),
    Math.round(a[2] + (b[2] - a[2]) * k),
    255,
  ];
}

function shiftLight(c, d) {
  if (d >= 0) {
    return [
      Math.min(255, Math.round(c[0] + (255 - c[0]) * d)),
      Math.min(255, Math.round(c[1] + (255 - c[1]) * d)),
      Math.min(255, Math.round(c[2] + (255 - c[2]) * d)),
      255,
    ];
  }
  const k = 1 + d;
  return [
    Math.max(0, Math.round(c[0] * k)),
    Math.max(0, Math.round(c[1] * k)),
    Math.max(0, Math.round(c[2] * k)),
    255,
  ];
}

function officialPixelRgb(u, v, compact, topEdge) {
  if (compact) v = Math.max(0.04, Math.min(0.96, (v - 0.16) / 0.68));
  const svgBlue = [0x31, 0x86, 0xFF, 255];
  let c = svgBlue;
  c = lerpRgb(c, [0x00, 0xC4, 0x62], Math.min(0.92, gauss(u, v, 0.24, 0.36, 0.14, 0.21) * 0.92));
  c = lerpRgb(c, [0xF8, 0xCE, 0x16], Math.min(0.92, gauss(u, v, 0.34, 0.14, 0.15, 0.15) * 0.88));
  c = lerpRgb(c, [0xFB, 0xBC, 0x04], Math.min(0.95, gauss(u, v, 0.45, 0.04, 0.14, 0.14) * 0.90));
  c = lerpRgb(c, [0xFC, 0x41, 0x3D], Math.min(0.96, gauss(u, v, 0.64, 0.16, 0.15, 0.22) * 0.96));
  c = lerpRgb(c, [0x6D, 0x8A, 0xF8], Math.min(0.70, gauss(u, v, 0.72, 0.44, 0.11, 0.15) * 0.68));
  c = lerpRgb(c, svgBlue, Math.min(0.75, gauss(u, v, 0.50, 0.72, 0.38, 0.26) * 0.65));
  if (topEdge && u < 0.6) c = shiftLight(c, 0.05);
  return c;
}

function geminiPixelRgb(u, v, compact, topEdge, sideEdge, bottomEdge) {
  if (compact) v = Math.max(0.06, Math.min(0.94, (v - 0.14) / 0.72));
  let c = lerpRgb([0x41, 0x93, 0xE8], [0x32, 0x87, 0xFE], Math.max(0, Math.min(1, (u - 0.45) / 0.45)));
  c = lerpRgb(c, [0xEC, 0x7A, 0x45], Math.min(1, gauss(u, v, 0.30, 0.32, 0.12, 0.13) * 0.85));
  c = lerpRgb(c, [0x7E, 0xCA, 0x58], Math.min(1, gauss(u, v, 0.30, 0.68, 0.12, 0.13) * 0.85));
  c = lerpRgb(c, [0xFA, 0x44, 0x41], Math.min(1, gauss(u, v, 0.46, 0.04, 0.19, 0.18) * 1.12));
  c = lerpRgb(c, [0xF8, 0xBF, 0x12], Math.min(1, gauss(u, v, 0.04, 0.50, 0.22, 0.18) * 1.14));
  c = lerpRgb(c, [0x12, 0xBA, 0x62], Math.min(1, gauss(u, v, 0.46, 0.96, 0.19, 0.18) * 1.12));
  if (topEdge && u > 0.52) c = shiftLight(c, 0.05);
  else if (bottomEdge && v > 0.85) c = shiftLight(c, -0.04);
  return c;
}

function darkPixelRgb(u, v, compact, topEdge, sideEdge, bottomEdge) {
  if (compact) v = Math.max(0.05, Math.min(0.95, (v - 0.16) / 0.68));
  let c = v < 0.45
    ? lerpRgb([74, 74, 82], [48, 48, 54], v / 0.45)
    : lerpRgb([48, 48, 54], [28, 28, 32], (v - 0.45) / 0.55);
  c = shiftLight(c, gauss(u, v, 0.52, 0.16, 0.22, 0.20) * 0.16);
  if (topEdge) c = lerpRgb(c, [126, 126, 138], 0.62);
  else if (sideEdge) c = lerpRgb(c, [118, 118, 130], 0.38);
  else if (bottomEdge && v < 0.72) c = shiftLight(c, -0.15);
  return c;
}

function bodyColorAt(skin, x, y) {
  const u = Math.max(0.0, Math.min(1.0, (x - 0.5) / 9.5));
  const v = Math.max(0.0, Math.min(1.0, y / 8.5));
  if (skin === 'dark') return darkPixelRgb(u, v, false, false, true, false);
  if (skin === 'gemini') return geminiPixelRgb(u, v, false, false, false, false);
  return officialPixelRgb(u, v, false, false);
}

const MASK_CACHE = Object.create(null);

function getMaskCells(skin, variant) {
  const key = `${skin}:${variant}`;
  if (MASK_CACHE[key]) return MASK_CACHE[key];

  const compact = variant === 'compact';
  const isGem = skin === 'gemini';
  const mask = isGem
    ? (compact ? GEMINI_COMPACT : (variant === 'danceL' ? GEMINI_DANCE_LEFT : (variant === 'danceR' ? GEMINI_DANCE_RIGHT : GEMINI_MASK)))
    : (compact ? COMPACT_MASK : (variant === 'danceL' ? DANCE_LEFT_MASK : (variant === 'danceR' ? DANCE_RIGHT_MASK : ARCH_MASK)));

  const rows = mask.length;
  const cols = mask[0].length;
  const originX = isGem ? 1.0 : 0.5;
  const cellW = (isGem ? 9.0 : 10.0) / cols;
  const cellH = 9.0 / rows;
  const cells = [];

  for (let r = 0; r < rows; r++) {
    const row = mask[r];
    for (let c = 0; c < cols; c++) {
      if (row[c] !== '#') continue;
      const hasLeft = c > 0 && row[c - 1] === '#';
      const hasRight = c + 1 < cols && row[c + 1] === '#';
      const hasTop = r > 0 && mask[r - 1][c] === '#';
      const hasBottom = r + 1 < rows && mask[r + 1][c] === '#';
      const u = cols > 1 ? c / (cols - 1) : 0.5;
      const v = rows > 1 ? r / (rows - 1) : 0.5;
      const fill = skin === 'dark'
        ? darkPixelRgb(u, v, compact, !hasTop, !hasLeft || !hasRight, !hasBottom)
        : (isGem
          ? geminiPixelRgb(u, v, compact, !hasTop, !hasLeft || !hasRight, !hasBottom)
          : officialPixelRgb(u, v, compact, !hasTop));
      cells.push({ x: originX + c * cellW, y: r * cellH, w: cellW, h: cellH, fill });
    }
  }
  MASK_CACHE[key] = cells;
  return cells;
}

// Dibuja la mascota sobre una función callback plot(rgba, x, y, w, h)
// en el espacio lógico de AgyPet (~x in [-4.5, 13.8], y in [-3.5, 9.2]).
function drawMascot(plot, {
  skin = 'classic',
  mood = 'Idle',
  tick = 0,
  state = {},
  orbCount = 3,
  lookX = 0,
  lookY = 0,
  propsMode = 'full', // 'full' | 'compact' | 'mini'
} = {}) {
  const safeSkin = (skin === 'dark' || skin === 'gemini') ? skin : 'classic';
  const isDark = safeSkin === 'dark';
  const isGemini = safeSkin === 'gemini';
  const isMono = isDark;
  const showAllProps = propsMode === 'full';
  const showCompactProps = propsMode === 'full' || propsMode === 'compact';

  const hurt = Boolean(state && state.hurt > 0);
  const hurtT = hurt ? (state.hurt || 0) : 0;
  const dancing = Boolean(state && state.dance > 0) && !hurt;
  const compact = mood === 'Sleeping' && !dancing && !hurt;
  const isIdle = mood === 'Idle';
  const pressed = !compact && !hurt && Boolean(state && state.press > 0);
  const pressT = pressed ? (state.press || 0) : 0;

  const shiftLeftProp = (showAllProps && (mood === 'Working' || mood === 'Terminal')) ? 1.4 : 0;

  const hopStep = Math.floor(tick / 3) % 4;
  const danceBob = dancing ? ((hopStep === 1 || hopStep === 3) ? -0.48 : -0.1) : 0;
  const doneHop = mood === 'Done'
    ? (propsMode === 'mini'
      ? -Math.abs(Math.sin(tick * 0.45)) * 0.35
      : -Math.round(Math.abs(Math.sin(tick * 0.45)) * 1.1))
    : 0;
  const lowDip = mood === 'LowUsage' && (tick % 16 >= 8) ? 0.14 : 0;
  const bobY = dancing ? danceBob : (doneHop !== 0 ? doneHop : lowDip);

  const wiggles = mood === 'Alert' || mood === 'Question' || mood === 'Error';
  const danceShift = dancing ? (hopStep === 0 ? -0.18 : (hopStep === 2 ? 0.18 : 0)) : 0;
  const wigX = hurt && hurtT >= 5 ? (hurtT % 2 === 0 ? -0.26 : 0.26)
    : (mood === 'Error' && tick % 6 < 2) ? (tick % 2 === 0 ? -0.4 : 0.4)
    : (wiggles && tick % 12 < 4 ? (tick % 2 === 0 ? -0.4 : 0.4) : danceShift);

  let spriteSx = 1.0;
  let spriteSy = 1.0;
  if (hurt) {
    spriteSx = hurtT >= 6 ? 1.07 : (hurtT >= 4 ? 0.98 : (hurtT >= 2 ? 1.02 : 1.0));
    spriteSy = hurtT >= 6 ? 0.90 : (hurtT >= 4 ? 1.03 : (hurtT >= 2 ? 0.98 : 1.0));
  } else if (pressed) {
    spriteSx = pressT >= 5 ? 1.07 : (pressT === 4 ? 0.97 : (pressT >= 2 ? 1.02 : 1.0));
    spriteSy = pressT >= 5 ? 0.89 : (pressT === 4 ? 1.05 : (pressT >= 2 ? 0.98 : 1.0));
  } else if (mood === 'QuotaExhausted') {
    spriteSx = 1.04;
    spriteSy = 0.90;
  }

  const dot = (fill, x, y, dw = 1, dh = 1, inSprite = true) => {
    const rx = inSprite ? 5.5 + (x - 5.5) * spriteSx : x;
    const ry = inSprite ? 9.0 + (y - 9.0) * spriteSy : y;
    const rw = inSprite ? dw * spriteSx : dw;
    const rh = inSprite ? dh * spriteSy : dh;
    const fx = shiftLeftProp + (inSprite ? wigX : 0) + rx;
    const fy = (inSprite ? bobY : 0) + ry;
    plot(fill, fx, fy, rw, rh);
  };

  const drawSingleEye = (ex, ey, ew, eh, gx = 0, gy = 0, pSize = 0.32, padX = 0.05, padY = 0.05, forceTall = false) => {
    if (typeof plot.eye === 'function') {
      const compactAdjX = propsMode === 'compact' ? (ex > 5.5 ? 0.25 : 0) : 0;
      const miniAdjX = propsMode === 'mini' ? (ex > 5.5 ? 0.36 : -0.06) : compactAdjX;
      const rx = 5.5 + (ex + miniAdjX - 5.5) * spriteSx;
      const ry = 9.0 + (ey - 9.0) * spriteSy;
      const rw = ew * spriteSx;
      const rh = eh * spriteSy;
      plot.eye(eyeMain, eyePupil, shiftLeftProp + wigX + rx, bobY + ry, rw, rh, gx, gy, { forceTall });
      return;
    }
    dot(eyeMain, ex, ey, ew, eh);
    const tx = Math.max(0, (ew - pSize) * 0.5 - padX);
    const ty = Math.max(0, (eh - pSize) * 0.5 - padY);
    const pxOff = (ew - pSize) * 0.5 + Math.max(-1, Math.min(1, gx)) * tx;
    const pyOff = (eh - pSize) * 0.5 + Math.max(-1, Math.min(1, gy)) * ty;
    dot(eyePupil, ex + pxOff, ey + pyOff, pSize, pSize);
  };

  const shape = (fill, x, y, rows, inSprite = false) => {
    for (let r = 0; r < rows.length; r++) {
      for (let c = 0; c < rows[r].length; c++) {
        if (rows[r][c] === '#') dot(fill, x + c, y + r, 1, 1, inSprite);
      }
    }
  };

  const eyeMain = PAL.eyeWhite;
  const eyePupil = PAL.eyeDark;
  const gemShiftY = isGemini ? 0.55 : 0;

  const armLU = bodyColorAt(safeSkin, 1.5, 4.8);
  const armLL = bodyColorAt(safeSkin, 1.1, 5.4);
  const armRU = bodyColorAt(safeSkin, 9.0, 4.8);
  const armRL = bodyColorAt(safeSkin, 9.4, 5.4);
  const armRaisedL = bodyColorAt(safeSkin, 2.0, 3.7);
  const armRaisedR = bodyColorAt(safeSkin, 9.0, 3.7);

  // Cuerpo
  const maskKey = compact
    ? 'compact'
    : (dancing && hopStep === 0 ? 'danceL' : (dancing && hopStep === 2 ? 'danceR' : 'normal'));
  const cells = getMaskCells(safeSkin, maskKey);
  for (let i = 0; i < cells.length; i++) {
    const cell = cells[i];
    dot(cell.fill, cell.x, cell.y, cell.w, cell.h, true);
  }

  const closed = !hurt && (tick % 58 >= 56);
  const lowUsageFace = !hurt && Boolean(state && state.lowUsage) && mood !== 'QuotaExhausted' && mood !== 'LowUsage';
  const faceBlocked = hurt || lowUsageFace;

  const drawEighthNote = (fill, x, y) => {
    dot(fill, x, y, 0.38, 1.25, false);
    dot(fill, x + 0.38, y, 0.55, 0.4, false);
    dot(fill, x - 0.32, y + 1.0, 0.72, 0.46, false);
  };

  if (dancing) {
    const leftHigh = hopStep === 0 || hopStep === 1;
    dot(leftHigh ? armRaisedL : armLU, leftHigh ? 1.1 : 1.5, leftHigh ? 3.8 : 4.8, 0.5, 1.0);
    if (!leftHigh) dot(armLL, 1.1, 5.4, 0.5, 0.5);
    const rightHigh = hopStep === 2 || hopStep === 3;
    dot(rightHigh ? armRaisedR : armRU, rightHigh ? 9.4 : 9.0, rightHigh ? 3.8 : 4.8, 0.5, 1.0);
    if (!rightHigh) dot(armRL, 9.4, 5.4, 0.5, 0.5);
    if (showCompactProps) {
      const nt = Math.floor(tick / 3) % 4;
      drawEighthNote(isMono ? PAL.mWhite : PAL.yellow, 0.65, 0.9 - nt * 0.3);
      drawEighthNote(isMono ? PAL.mSilver : PAL.sky, 9.25, 0.5 - ((nt + 2) % 4) * 0.3);
    }
  } else if (
    showCompactProps &&
    (mood === 'Listening' || mood === 'Speaking' || mood === 'Searching' || mood === 'Browsing' || mood === 'Background')
  ) {
    dot(armLU, 1.5, 4.8, 0.5, 1.0); dot(armLL, 1.1, 5.4, 0.5, 0.5);
    dot(armRU, 9.0, 4.8, 0.5, 1.0); dot(armRL, 9.4, 5.4, 0.5, 0.5);
  }

  // En todos los presets garantizamos ojos simétricos con esclera blanca (>=2px) + pupila oscura vía plot.eye
  const eyeScale = propsMode === 'mini' ? 1.18 : 1.0;

  const drawEyes = (lx, ly, rx, ry, isClosed, gx = 0, gy = 0, shortH = false) => {
    if (isClosed) {
      if (propsMode === 'mini' || propsMode === 'compact') {
        const y = ly + gemShiftY;
        dot(eyeMain, 3.6, y + 0.4, 1.4, 0.55);
        dot(eyeMain, 6.2, y + 0.4, 1.4, 0.55);
        return;
      }
      dot(eyeMain, lx, ly + gemShiftY + 0.36, 0.85, 0.36);
      dot(eyeMain, rx, ry + gemShiftY + 0.36, 0.85, 0.36);
      return;
    }
    const useLx = !showAllProps ? 3.9 : lx;
    const useRx = !showAllProps ? 6.3 : rx;
    const ew = 0.85;
    const eh = shortH ? 0.56 : 0.88;
    const pSize = shortH ? 0.28 : 0.36;
    const padY = shortH ? 0.04 : 0.05;
    drawSingleEye(useLx, ly + gemShiftY, ew, eh, gx, gy, pSize, 0.05, padY);
    drawSingleEye(useRx, ry + gemShiftY, ew, eh, gx, gy, pSize, 0.05, padY);
  };

  const drawHappyEyes = () => {
    dot(eyeMain, 3.75, 3.4 + gemShiftY, 0.38, 0.38);
    dot(eyeMain, 4.10, 3.04 + gemShiftY, 0.48, 0.38);
    dot(eyeMain, 4.55, 3.4 + gemShiftY, 0.38, 0.38);
    dot(eyeMain, 6.05, 3.4 + gemShiftY, 0.38, 0.38);
    dot(eyeMain, 6.40, 3.04 + gemShiftY, 0.48, 0.38);
    dot(eyeMain, 6.85, 3.4 + gemShiftY, 0.38, 0.38);
  };

  switch (mood) {
    case 'Idle':
      if (!faceBlocked) drawEyes(3.9, 3.2, 6.3, 3.2, closed, lookX, lookY);
      if (showCompactProps && !dancing && tick % 24 < 14) {
        dot(isMono ? PAL.mWhite : PAL.cream, 8.9, 1.3, 0.5, 0.5, false);
        if (tick % 24 < 9) {
          const rCol = isMono ? PAL.mSilver : PAL.slateLight;
          dot(rCol, 8.4, 1.3, 0.5, 0.5, false); dot(rCol, 9.4, 1.3, 0.5, 0.5, false);
          dot(rCol, 8.9, 0.8, 0.5, 0.5, false); dot(rCol, 8.9, 1.8, 0.5, 0.5, false);
        }
      }
      break;

    case 'Sleeping':
      if (!faceBlocked) {
        if (dancing) {
          drawHappyEyes();
        } else {
          dot(eyeMain, 4.0, 4.3 + gemShiftY, 0.85 * eyeScale, 0.35 * eyeScale);
          dot(eyeMain, 6.2, 4.3 + gemShiftY, 0.85 * eyeScale, 0.35 * eyeScale);
        }
      }
      if (showCompactProps && !dancing) {
        if ((Math.floor(tick / 10) % 4) >= 1) shape(isMono ? PAL.mDim : PAL.slateMid, 8.4, -1.1, ['###', '..#', '.#.', '###']);
        if (showAllProps && (Math.floor(tick / 10) % 4) >= 2) shape(isMono ? PAL.mWhite : PAL.sky, 9.8, -2.5, ['####', '..#.', '.#..', '####']);
      }
      break;

    case 'Listening':
      if (!faceBlocked) drawEyes(3.9, 3.1, 6.3, 3.1, false, lookX * 0.65, lookY * 0.55);
      if (showCompactProps) {
        const maxWaves = showAllProps ? 3 : 2;
        const activeWave = Math.floor(tick / 3) % maxWaves;
        for (let i = 0; i <= activeWave; i++) {
          const wh = 3.6 - i * 0.85;
          const wt = 4.5 - wh / 2;
          const wc = i === activeWave ? (isMono ? PAL.mWhite : PAL.sky) : (isMono ? PAL.mSilver : PAL.blue);
          dot(wc, -0.4 - i * 0.95, wt, 0.75, wh, false);
          dot(wc, 10.6 + i * 0.95, wt, 0.75, wh, false);
        }
      }
      break;

    case 'Thinking': {
      if (!faceBlocked) {
        const tg = Math.sin(tick * 0.08) * 0.78;
        drawSingleEye(3.95, 2.80 + gemShiftY, 0.82, 0.56, tg, -0.72, 0.28, 0.05, 0.04, false);
        drawSingleEye(6.25, 2.80 + gemShiftY, 0.82, 0.80, tg, -0.72, 0.32, 0.05, 0.05, true);
      }
      if (showCompactProps) {
        dot(armLU, 1.5, 4.8, 0.5, 1.0); dot(armLL, 1.1, 5.4, 0.5, 0.5);
        dot(bodyColorAt(safeSkin, 8.5, 4.6), 8.6, 4.6, 0.55, 0.85);
        dot(bodyColorAt(safeSkin, 8.5, 4.2), 7.6, 4.2, 1.05, 0.5);
      }
      if (showAllProps) {
        const rim = isMono ? PAL.mSilver : PAL.blue;
        const bg = isMono ? PAL.mCase : PAL.navy;
        dot(rim, 8.4, 0.6, 0.5, 0.5, false);
        dot(rim, 9.1, -0.2, 0.75, 0.75, false);
        dot(rim, 8.7, -2.6, 4.8, 2.2, false);
        dot(bg, 9.1, -2.25, 4.0, 1.5, false);
        const pulse = Math.floor(tick / 3) % 3;
        const sparks = isMono ? [PAL.mWhite, PAL.mSilver, PAL.mWhite] : [PAL.yellow, PAL.green, PAL.sky];
        for (let d = 0; d < 3; d++) {
          const lit = d === pulse;
          dot(lit ? sparks[d] : (isMono ? PAL.mDim : PAL.slateMid), 9.6 + d * 1.15, lit ? -1.85 : -1.65, 0.7, 0.7, false);
        }
      } else if (showCompactProps) {
        // 3 puntos flotantes compactos arriba
        const pulse = Math.floor(tick / 3) % 3;
        const sparks = isMono ? [PAL.mWhite, PAL.mSilver, PAL.mWhite] : [PAL.yellow, PAL.green, PAL.sky];
        for (let d = 0; d < 3; d++) {
          const lit = d === pulse;
          dot(lit ? sparks[d] : PAL.slateMid, 4.1 + d * 1.2, lit ? -1.8 : -1.4, 0.75, 0.75, false);
        }
      }
      break;
    }

    case 'Speaking':
      if (!faceBlocked) {
        drawEyes(3.9, 3.1, 6.3, 3.1, closed, Math.sin(tick * 0.14) * 0.5, -0.18 * Math.abs(Math.sin(tick * 0.09)));
      }
      if (!hurt) {
        const wideMouth = tick % 4 < 2;
        dot(eyeMain, wideMouth ? 5.12 : 5.19, (wideMouth ? 4.24 : 4.34) + gemShiftY, wideMouth ? 0.86 : 0.72, wideMouth ? 0.42 : 0.24);
      }
      if (showAllProps) {
        if ((Math.floor(tick / 3) % 4) >= 1) dot(isMono ? PAL.mWhite : PAL.eyeWhite, 10.3, 3.8, 0.9, 0.9, false);
        if ((Math.floor(tick / 3) % 4) >= 2) dot(isMono ? PAL.mSilver : PAL.sky, 11.4, 2.9, 0.9, 0.9, false);
        if ((Math.floor(tick / 3) % 4) >= 3) dot(isMono ? PAL.mDim : PAL.sky, 12.5, 2.0, 0.9, 0.9, false);
      }
      break;

    case 'Typing': {
      if (!faceBlocked) drawEyes(3.9, 3.3, 6.3, 3.3, closed, Math.sin(tick * 0.15) * 0.55, 0.35);
      if (showCompactProps) {
        dot(isMono ? PAL.mCase : PAL.slateDark, 1.4, 6.2, 8.2, 1.4);
        const tap = Math.floor(tick / 2) % 4;
        for (let i = 0; i < 4; i++) {
          const down = i === tap;
          dot(down ? (isMono ? PAL.mWhite : PAL.sky) : (isMono ? PAL.mSilver : PAL.slateLight), 2.1 + i * 1.8, down ? 6.65 : 6.45, 1.1, 0.55);
        }
        const leftDown = tick % 4 < 2;
        dot(bodyColorAt(safeSkin, 2.0, leftDown ? 5.3 : 4.8), 1.6, leftDown ? 5.3 : 4.8, 0.65, 0.9);
        dot(bodyColorAt(safeSkin, 9.0, leftDown ? 4.8 : 5.3), 8.7, leftDown ? 4.8 : 5.3, 0.65, 0.9);
      }
      if (showAllProps) {
        dot(isMono ? PAL.mCase : PAL.navy, 8.7, -0.9, 4.2, 2.0, false);
        for (let d = 0; d < 3; d++) {
          const lift = ((Math.floor(tick / 3) + d) % 3 === 0) ? -0.3 : 0;
          const dc = d === 0 ? (isMono ? PAL.mWhite : PAL.yellow) : (d === 1 ? (isMono ? PAL.mSilver : PAL.green) : (isMono ? PAL.mWhite : PAL.sky));
          dot(dc, 9.35 + d * 1.15, -0.18 + lift, 0.62, 0.62, false);
        }
      }
      break;
    }

    case 'Searching': {
      if (!faceBlocked) drawEyes(3.9, 3.2, 6.3, 3.2, false, Math.sin(tick * 0.14) * 0.9, -0.35);
      if (showCompactProps) {
        const gx = 3.5 + Math.round(Math.sin(tick * 0.14) * 2.4);
        shape(isMono ? PAL.mWhite : PAL.sky, gx, -2.4, ['.##.', '#..#', '.##.']);
        dot(isMono ? PAL.mSilver : PAL.blue, gx + 3.5, 0.6, 0.85, 0.85, false);
        dot(isMono ? PAL.mSilver : PAL.blue, gx + 4.3, 1.4, 0.85, 0.85, false);
        if (tick % 8 < 4) dot(isMono ? PAL.mSilver : PAL.eyeWhite, gx + 1.4, -1.4, 0.7, 0.7, false);
      }
      break;
    }

    case 'Reading': {
      const readSweep = -0.85 + ((tick % 16) / 15) * 1.7;
      if (showCompactProps) {
        const bx = 0.25;
        const by = 4.25 + gemShiftY * 0.45;
        const cover = isMono ? PAL.mDim : PAL.slateDark;
        const page = isMono ? PAL.mScreen : PAL.eyeWhite;
        const pageShade = isMono ? PAL.mCase : PAL.slateLight;
        const spine = isMono ? PAL.mWhite : PAL.blue;
        const ink = isMono ? PAL.mSilver : PAL.slate;
        const activeInk = isMono ? PAL.mWhite : PAL.blue;
        const ribbon = isMono ? PAL.mWhite : PAL.red;
        dot(cover, bx, by + 0.15, 5.15, 3.35);
        dot(cover, bx + 5.35, by + 0.15, 5.15, 3.35);
        dot(cover, bx + 4.75, by + 0.35, 1.0, 3.25);
        dot(pageShade, bx + 0.45, by + 0.05, 4.45, 0.28);
        dot(pageShade, bx + 5.60, by + 0.05, 4.45, 0.28);
        dot(page, bx + 0.45, by + 0.25, 4.35, 2.95);
        dot(page, bx + 5.70, by + 0.25, 4.35, 2.95);
        dot(spine, bx + 4.95, by + 0.20, 0.60, 3.10);
        dot(ribbon, bx + 5.05, by + 3.30, 0.42, 0.78 + Math.sin(tick * 0.2) * 0.08);
        const activeLine = Math.floor(tick / 4) % 6;
        for (let r = 0; r < 3; r++) {
          const ly = by + 0.75 + r * 0.75;
          dot(activeLine === r ? activeInk : ink, bx + 0.95, ly, r === 2 ? 2.4 : 3.2, 0.30);
          dot(activeLine === r + 3 ? activeInk : ink, bx + 6.20, ly, r === 2 ? 2.5 : 3.2, 0.30);
        }
        dot(armLU, bx - 0.15, by + 1.05, 0.68, 1.25);
        dot(armRU, bx + 9.97, by + 1.05, 0.68, 1.25);
        const flipCycle = (tick * 0.04) % 1.0;
        if (flipCycle < 0.38) {
          const fp = flipCycle / 0.38;
          const leafX = bx + 8.3 - fp * 6.2;
          const leafLift = Math.sin(fp * Math.PI) * (showAllProps ? 0.55 : 0.35);
          const leafH = showAllProps ? 2.65 : 2.35;
          const leafY = by + (showAllProps ? 0.28 : 0.45) - leafLift;
          dot(isMono ? PAL.mWhite : PAL.eyeWhite, leafX, leafY, 0.85, leafH);
          dot(ink, leafX + 0.2, leafY + 0.8, 0.45, 0.28);
        }
      }
      if (!faceBlocked) drawEyes(3.9, 3.1, 6.3, 3.1, false, readSweep, 0.65, true);
      break;
    }

    case 'Working': {
      if (!faceBlocked) {
        drawEyes(3.65, 3.45, 5.95, 3.45, false, -0.72 + Math.sin(tick * 0.22) * 0.28, Math.sin(tick * 0.11) * 0.45, true);
      }
      if (showAllProps) {
        const lx = -4.2;
        const wTyping = (tick % 90) < 72;
        dot(isMono ? PAL.mSilver : PAL.slate, lx, 1.8, 5.2, 6.2, false);
        dot(isMono ? PAL.mScreen : PAL.slateLight, lx + 0.85, 2.5, 3.5, 4.5, false);
        dot(isMono ? PAL.mCase : PAL.slateDark, lx, 8.0, 6.4, 0.9, false);
        const written = Math.floor(tick / 5);
        const codeCols = isMono ? [PAL.mWhite, PAL.mSilver, PAL.mDim, PAL.mWhite] : [PAL.blue, PAL.red, PAL.green, PAL.yellow];
        for (let row = 0; row < 4; row++) {
          const line = written - 3 + row;
          if (line < 0) continue;
          const seed = line * 7 + 3;
          const indent = seed % 3 === 0 ? 1 : 0;
          let lw = Math.min(1 + (seed % 3.5), 3.5 - indent);
          if (row === 3 && wTyping) lw = Math.min(lw, 1 + ((tick % 4) % Math.max(1, Math.floor(lw))));
          dot(codeCols[seed % codeCols.length], lx + 1.0 + indent * 0.8, 2.8 + row * 0.95, lw, 0.45, false);
        }
        if (wTyping && tick % 8 < 4) dot(isMono ? PAL.mWhite : PAL.sky, lx + 1.2, 6.3, 0.45, 0.45, false);
        const tap = Math.floor(tick / 2) % 2;
        dot(armLU, 0.4, 5.0, 2.0, 0.9, false);
        dot(armLL, 0.4, 5.9, 0.9, (wTyping && tap === 0) ? 1.8 : 0.9, false);
        dot(armLL, 1.4, 5.9, 0.9, (wTyping && tap === 1) ? 1.8 : 0.9, false);
      } else if (showCompactProps) {
        // mini barras de código arriba en modo compact
        const cols = isMono ? [PAL.mWhite, PAL.mSilver, PAL.mDim] : [PAL.blue, PAL.green, PAL.yellow];
        const phase = Math.floor(tick / 3) % 3;
        dot(cols[phase], 3.2, -1.7, 2.2, 0.55, false);
        dot(cols[(phase + 1) % 3], 5.8, -1.7, 1.8, 0.55, false);
      }
      break;
    }

    case 'Terminal': {
      if (!faceBlocked) {
        drawEyes(3.65, 3.45, 5.95, 3.45, false, -0.72 + Math.sin(tick * 0.22) * 0.28, Math.sin(tick * 0.11) * 0.45, true);
      }
      if (showAllProps) {
        const tx = -4.3;
        dot(isMono ? PAL.mSilver : PAL.slateDark, tx, 1.7, 5.4, 6.4, false);
        dot(isMono ? PAL.mScreen : PAL.mScreen, tx + 0.45, 2.2, 4.5, 5.4, false);
        dot(isMono ? PAL.mWhite : PAL.red, tx + 0.75, 2.45, 0.45, 0.45, false);
        dot(isMono ? PAL.mSilver : PAL.yellow, tx + 1.4, 2.45, 0.45, 0.45, false);
        dot(isMono ? PAL.mDim : PAL.green, tx + 2.05, 2.45, 0.45, 0.45, false);
        const prompt = isMono ? PAL.mWhite : PAL.green;
        const tWritten = Math.floor(tick / 5);
        const tCols = isMono ? [PAL.mWhite, PAL.mSilver, PAL.mDim, PAL.mWhite] : [prompt, PAL.slateLight, PAL.sky, PAL.yellow];
        for (let row = 0; row < 4; row++) {
          const line = tWritten - 3 + row;
          if (line < 0) continue;
          const seed = line * 5 + 7;
          const isCmd = seed % 3 === 0;
          const ry = 3.25 + row * 0.95;
          if (isCmd) dot(prompt, tx + 0.75, ry + 0.05, 0.36, 0.36, false);
          const sx = isCmd ? (tx + 1.35) : (tx + 0.85);
          let w = Math.min(1.0 + (seed % 4) * 0.65, isCmd ? 2.9 : 3.4);
          if (row === 3) w = Math.max(0.45, w * Math.min(1, ((tick % 5) / 3.5)));
          dot(tCols[seed % tCols.length], sx, ry, w, 0.42, false);
        }
        if (tick % 6 < 3) dot(prompt, tx + 3.9, 6.25, 0.52, 0.52, false);
        const tapT = Math.floor(tick / 2) % 2;
        dot(armLU, 0.5, 5.0, 1.8, 0.85, false);
        dot(armLL, 0.5, 5.85, 0.8, tapT === 0 ? 1.55 : 0.85, false);
        dot(armLL, 1.45, 5.85, 0.8, tapT === 1 ? 1.55 : 0.85, false);
      } else if (showCompactProps) {
        const prompt = isMono ? PAL.mWhite : PAL.green;
        dot(prompt, 3.8, -1.8, 0.9, 0.9, false);
        if (tick % 6 < 3) dot(prompt, 5.2, -1.5, 1.6, 0.6, false);
      }
      break;
    }

    case 'Browsing': {
      if (!faceBlocked) drawEyes(3.9, 3.1, 6.3, 3.1, false, 0.25 + Math.sin(tick * 0.16) * 0.65, -0.3 + Math.cos(tick * 0.22) * 0.3);
      if (showAllProps) {
        shape(isMono ? PAL.mWhite : PAL.sky, 8.6, -1.0, ['.###.', '#...#', '#...#', '.###.']);
        dot(isMono ? PAL.mSilver : PAL.blue, 9.6, 0.5, 3, 0.45, false);
        const sw = 1.2 + Math.round(Math.sin(tick * 0.25) * 0.9);
        dot(isMono ? PAL.mWhite : PAL.yellow, 8.6 + sw, -0.5, 0.65, 3.0, false);
      }
      break;
    }

    case 'Multitasking': {
      if (!faceBlocked) drawEyes(3.9, 3.1, 6.3, 3.1, false, Math.sin(tick * 0.32), -0.75 + Math.cos(tick * 0.32) * 0.25);
      if (showCompactProps) {
        const ph = tick % 6 < 3;
        dot(bodyColorAt(safeSkin, 2.0, ph ? 3.5 : 4.2), 1.0, ph ? 3.5 : 4.2, 0.55, 1.0);
        dot(bodyColorAt(safeSkin, 2.0, 4.4), 1.5, 4.4, 0.5, 0.6);
        dot(bodyColorAt(safeSkin, 9.0, ph ? 4.2 : 3.5), 9.45, ph ? 4.2 : 3.5, 0.55, 1.0);
        dot(bodyColorAt(safeSkin, 9.0, 4.4), 8.95, 4.4, 0.5, 0.6);
        const orbs = isMono
          ? [PAL.mWhite, PAL.mSilver]
          : [PAL.yellow, PAL.green, PAL.sky, PAL.violet, PAL.red, PAL.blue, PAL.cyan, PAL.eyeWhite];
        const nOrbs = Math.max(2, Math.min(8, orbCount || 3));
        const orbSize = nOrbs >= 6 ? 0.9 : 1.05;
        for (let i = 0; i < nOrbs; i++) {
          const a = tick * 0.24 + i * ((Math.PI * 2) / nOrbs);
          dot(orbs[i % orbs.length], 5.1 + Math.cos(a) * 3.8, -0.4 + Math.sin(a) * 1.45, orbSize, orbSize, false);
          if (showAllProps) {
            const pa = a - 0.36;
            dot(isMono ? PAL.mDim : PAL.slate, 5.2 + Math.cos(pa) * 3.8, -0.32 + Math.sin(pa) * 1.45, 0.45, 0.45, false);
          }
        }
      }
      break;
    }

    case 'Background': {
      if (!faceBlocked) drawHappyEyes();
      if (showAllProps) {
        const beat = tick % 10 < 5;
        dot(isMono ? PAL.mCase : PAL.navy, 9.0, 0.6, 3.8, 4.6, false);
        dot(isMono ? PAL.mDim : PAL.slateDark, 9.35, 1.0, 3.1, 1.5, false);
        dot(isMono ? PAL.mDim : PAL.slateDark, 9.35, 3.1, 3.1, 1.5, false);
        dot(beat ? (isMono ? PAL.mWhite : PAL.green) : (isMono ? PAL.mDim : PAL.cyan), 9.8, 1.45, 0.65, 0.65, false);
        dot(!beat ? (isMono ? PAL.mWhite : PAL.sky) : (isMono ? PAL.mDim : PAL.blue), 9.8, 3.55, 0.65, 0.65, false);
        dot(isMono ? PAL.mWhite : PAL.slateLight, 10.9, 1.6, 1.2, 0.35, false);
        dot(isMono ? PAL.mSilver : PAL.slateLight, 10.9, 3.7, 1.2, 0.35, false);
      }
      break;
    }

    case 'Alert':
      if (!faceBlocked) {
        const ax = Math.sin(tick * 0.65);
        const ay = Math.cos(tick * 0.45) * 0.65;
        drawSingleEye(3.65, 2.95 + gemShiftY, 1.12, 1.12, ax, ay, 0.48, 0.07, 0.07);
        drawSingleEye(6.12, 2.95 + gemShiftY, 1.12, 1.12, ax, ay, 0.48, 0.07, 0.07);
      }
      if (showCompactProps) {
        dot(armRaisedL, 1.1, 3.7, 0.5, 1.0); dot(armRaisedR, 9.4, 3.7, 0.5, 1.0);
        if (tick % 10 >= 2) {
          dot(isMono ? PAL.mWhite : PAL.amber, 5.0, -2.3, 1.0, 1.8, false);
          dot(isMono ? PAL.mWhite : PAL.amber, 5.0, -0.1, 1.0, 0.8, false);
        }
      }
      break;

    case 'Question':
      if (!faceBlocked) {
        const qx = Math.sin(tick * 0.12) * 0.7;
        const qy = -0.45 + Math.cos(tick * 0.12) * 0.35;
        drawSingleEye(3.75, 3.22 + gemShiftY, 0.78, 0.78, qx, qy, 0.30, 0.05, 0.05, false);
        drawSingleEye(6.02, 2.86 + gemShiftY, 1.24, 1.24, qx, qy, 0.48, 0.09, 0.09, true);
      }
      if (showCompactProps) {
        dot(armLL, 1.5, 4.8, 0.5, 0.5); dot(armLU, 1.1, 5.3, 0.5, 0.5); dot(armLL, 1.5, 5.8, 0.5, 0.5);
        dot(bodyColorAt(safeSkin, 9.0, 4.7), 9.0, 4.7, 0.5, 0.6);
        dot(bodyColorAt(safeSkin, 9.0, 3.7), 9.5, 3.7, 0.5, 1.1);
        dot(bodyColorAt(safeSkin, 9.0, 3.3), 8.8, 3.3, 0.7, 0.5);
        if (tick % 16 >= 2) {
          shape(isMono ? PAL.mWhite : PAL.sky, 4.0, -2.3, ['.##.', '...#', '..#.']);
          dot(isMono ? PAL.mWhite : PAL.sky, 6.0, 0.5, 0.9, 0.9, false);
        }
      }
      break;

    case 'Delegating': {
      if (!faceBlocked) drawEyes(3.9, 3.1, 6.3, 3.1, false, 0.75 + Math.sin(tick * 0.2) * 0.25, Math.sin(tick * 0.15) * 0.25);
      if (showAllProps) {
        const dCycle = (tick * 0.14) % 2.0;
        const dUpper = dCycle < 1.0;
        const dFrac = dCycle - Math.floor(dCycle);
        const throwWave = Math.sin(dFrac * Math.PI);
        dot(armLU, 1.5, 4.8, 0.5, 1.0); dot(armLL, 1.1, 5.4, 0.5, 0.5);
        dot(bodyColorAt(safeSkin, 9.0, 4.2), 8.7, 4.2 - throwWave * 0.35, 1.1, 0.65, false);
        const frame = isMono ? PAL.mCase : PAL.navy;
        const slot = isMono ? PAL.mSilver : PAL.slateDark;
        for (let row = 0; row < 2; row++) {
          const ny = row === 0 ? 0.1 : 3.4;
          dot(slot, 9.5, ny, 4.1, 2.6, false);
          dot(frame, 9.85, ny + 0.35, 3.4, 1.9, false);
          const isTarget = (row === 0) === dUpper;
          const rec = isTarget && dFrac > 0.68;
          const badge = row === 0 ? (isMono ? PAL.mWhite : PAL.yellow) : (isMono ? PAL.mSilver : PAL.violet);
          dot(badge, 10.2, ny + 0.7, 0.65, 0.65, false);
          dot(rec ? (isMono ? PAL.mWhite : PAL.green) : (isTarget ? (isMono ? PAL.mWhite : PAL.sky) : (isMono ? PAL.mDim : PAL.slateMid)), 11.1, ny + 0.8, 1.5, 0.45, false);
          dot(isMono ? PAL.mDim : PAL.green, 10.2, ny + 1.55, 2.1, 0.38, false);
        }
        if (dFrac < 0.88) {
          const eu = 0.5 - 0.5 * Math.cos(Math.PI * (dFrac / 0.88));
          const arc = Math.sin((dFrac / 0.88) * Math.PI) * 0.95;
          dot(isMono ? PAL.mWhite : PAL.yellow, 8.9 + eu * 1.45, 4.2 + (dUpper ? -2.85 : 0.25) * eu - arc, 0.62, 0.62, false);
        }
      }
      break;
    }

    case 'Error': {
      if (!faceBlocked) {
        const xEye = isMono ? PAL.mWhite : PAL.eyeWhite;
        dot(xEye, 3.55, 2.95 + gemShiftY, 0.48, 0.38); dot(xEye, 4.0, 3.3 + gemShiftY, 0.48, 0.38); dot(xEye, 3.55, 3.65 + gemShiftY, 0.48, 0.38);
        dot(xEye, 6.85, 2.95 + gemShiftY, 0.48, 0.38); dot(xEye, 6.4, 3.3 + gemShiftY, 0.48, 0.38); dot(xEye, 6.85, 3.65 + gemShiftY, 0.48, 0.38);
      }
      if (showCompactProps) {
        dot(armRaisedL, 1.1, 3.7, 0.5, 1.0); dot(armRaisedR, 9.4, 3.7, 0.5, 1.0);
        if (tick % 8 >= 2) {
          const errCol = isMono ? PAL.mWhite : PAL.redBright;
          const errTopY = showAllProps ? -2.8 : -2.0;
          const errDotY = showAllProps ? -0.6 : 0.1;
          dot(errCol, 5.0, errTopY, 1.0, showAllProps ? 1.8 : 1.5, false);
          dot(errCol, 5.0, errDotY, 1.0, 0.85, false);
        }
      }
      break;
    }

    case 'Done': {
      if (!faceBlocked) drawHappyEyes();
      if (showCompactProps) {
        dot(armRaisedL, 1.1, 3.7, 0.5, 1.0); dot(armRaisedR, 9.4, 3.7, 0.5, 1.0);
        dot(PAL.shadowDark, 2.5, 8.7, 6.0, 0.4, false);
        const liftA = tick % 8 < 4 ? -0.25 : 0.15;
        const liftB = tick % 8 < 4 ? 0.15 : -0.25;
        const c1 = isMono ? PAL.mWhite : PAL.red;
        const c2 = isMono ? PAL.mSilver : PAL.green;
        const c3 = isMono ? PAL.mWhite : PAL.yellow;
        const c4 = isMono ? PAL.mSilver : PAL.sky;
        const c5 = isMono ? PAL.mDim : PAL.blue;
        dot(c1, 0.2, 1.2 + liftA, 0.5, 0.85, false); dot(c1, 0.65, 1.6 + liftA, 0.5, 0.5, false);
        dot(c2, 1.3, -0.7 + liftB, 1.0, 0.42, false); dot(c2, 1.6, -1.0 + liftB, 0.42, 1.0, false);
        dot(c3, 3.1, -1.4 + liftA, 0.5, 0.5, false); dot(c3, 3.55, -1.0 + liftA, 0.5, 0.5, false);
        dot(c4, 5.4, -1.6 + liftB, 0.6, 0.6, false);
        dot(c5, 7.2, -1.1 + liftB, 0.5, 0.5, false); dot(c5, 7.65, -1.5 + liftB, 0.5, 0.5, false);
        dot(c3, 8.7, -0.6 + liftA, 0.9, 0.42, false); dot(c3, 9.0, -0.9 + liftA, 0.42, 0.9, false);
        dot(c1, 9.9, 0.8 + liftB, 0.5, 0.8, false);
      }
      break;
    }

    case 'LowUsage':
    case 'QuotaExhausted': {
      const drawSweat = () => {
        const drop = tick % 12;
        if (drop < 9) {
          const sx = showAllProps ? 7.45 : 8.15;
          const sy = (compact ? 3.25 : 2.15) + drop * 0.14;
          dot(isMono ? PAL.mWhite : PAL.sky, sx, sy, 0.42, 0.56, false);
          dot(isMono ? PAL.mSilver : PAL.slateLight, sx, sy - 0.16, 0.42, 0.24, false);
        }
      };

      if (mood === 'LowUsage') {
        if (showCompactProps) {
          dot(armLU, 1.5, 5.0, 0.5, 1.0); dot(armLL, 1.1, 5.6, 0.5, 0.5);
          dot(armRU, 9.0, 5.0, 0.5, 1.0); dot(armRL, 9.4, 5.6, 0.5, 0.5);
        }
        if (!faceBlocked) {
          const eyeY = 3.45 + gemShiftY;
          if (closed) {
            dot(eyeMain, 3.90, eyeY + 0.22, 0.85, 0.34);
            dot(eyeMain, 6.22, eyeY + 0.22, 0.85, 0.34);
          } else {
            drawSingleEye(3.90, eyeY, 0.85, 0.56, lookX, lookY, 0.28, 0.05, 0.04);
            drawSingleEye(6.22, eyeY, 0.85, 0.56, lookX, lookY, 0.28, 0.05, 0.04);
          }
          dot(eyeMain, 5.15, 4.45 + gemShiftY, 0.72, 0.28);
          drawSweat();
        }
        if (showAllProps) {
          const bx = 8.4;
          const by = 0.0;
          dot(isMono ? PAL.mSilver : PAL.slate, bx, by, 4.0, 2.1, false);
          dot(isMono ? PAL.mSilver : PAL.slate, bx + 4.0, by + 0.5, 0.42, 1.1, false);
          dot(isMono ? PAL.mScreen : PAL.navy, bx + 0.36, by + 0.36, 3.28, 1.38, false);
          if (tick % 8 < 5) dot(isMono ? PAL.mWhite : PAL.amber, bx + 0.58, by + 0.56, 0.84, 0.98, false);
          dot(isMono ? PAL.mDim : PAL.slateDark, bx + 1.62, by + 0.56, 0.76, 0.98, false);
          dot(isMono ? PAL.mDim : PAL.slateDark, bx + 2.58, by + 0.56, 0.76, 0.98, false);
        }
      } else {
        if (showCompactProps) {
          dot(armLU, 1.6, 5.4, 0.5, 0.9); dot(armLL, 1.2, 6.0, 0.5, 0.45);
          dot(armRU, 8.9, 5.4, 0.5, 0.9); dot(armRL, 9.3, 6.0, 0.5, 0.45);
        }
        if (!faceBlocked) {
          if (tick % 14 < 12) {
            dot(eyeMain, 3.90, 3.72 + gemShiftY, 0.85, 0.32);
            dot(eyeMain, 6.22, 3.72 + gemShiftY, 0.85, 0.32);
          }
          dot(eyeMain, 5.2, 4.55 + gemShiftY, 0.65, 0.28);
        }
        if (showAllProps) {
          dot(PAL.shadowDark, 2.4, 8.75, 6.2, 0.4, false);
          const bx = 8.2;
          const by = 0.0;
          const pulseOn = tick % 8 < 5;
          const rimCol = pulseOn ? (isMono ? PAL.mWhite : PAL.redBright) : (isMono ? PAL.mDim : PAL.slateDark);
          dot(rimCol, bx, by, 4.0, 2.1, false);
          dot(rimCol, bx + 4.0, by + 0.5, 0.42, 1.1, false);
          dot(isMono ? PAL.mScreen : PAL.navy, bx + 0.36, by + 0.36, 3.28, 1.38, false);
          if (pulseOn) {
            dot(rimCol, bx + 1.50, by + 0.66, 0.4, 0.4, false); dot(rimCol, bx + 2.10, by + 0.66, 0.4, 0.4, false);
            dot(rimCol, bx + 1.80, by + 0.92, 0.4, 0.4, false);
            dot(rimCol, bx + 1.50, by + 1.16, 0.4, 0.4, false); dot(rimCol, bx + 2.10, by + 1.16, 0.4, 0.4, false);
          }
          const hx = -1.5;
          const hy = 0.4;
          const hCol = isMono ? PAL.mSilver : PAL.slate;
          const sandCol = isMono ? PAL.mWhite : PAL.yellow;
          dot(hCol, hx, hy, 2.0, 0.36, false); dot(hCol, hx + 0.32, hy + 0.36, 1.36, 0.55, false);
          dot(hCol, hx + 0.68, hy + 0.91, 0.64, 0.38, false); dot(hCol, hx + 0.32, hy + 1.29, 1.36, 0.55, false);
          dot(hCol, hx, hy + 1.84, 2.0, 0.36, false);
          if (tick % 6 < 3) dot(sandCol, hx + 0.65, hy + 0.42, 0.7, 0.42, false);
          else dot(sandCol, hx + 0.65, hy + 1.40, 0.7, 0.42, false);
        }
      }
      break;
    }
  }

  // Overlay de cuota baja mientras trabaja
  if (lowUsageFace) {
    const shiftedLeft = showAllProps && (mood === 'Working' || mood === 'Terminal');
    const eyeShiftX = shiftedLeft ? -0.25 : 0;
    const eyeY = (compact ? 4.15 : 3.45) + gemShiftY;
    const mouthY = (compact ? 5.05 : 4.45) + gemShiftY;
    if (closed || mood === 'Sleeping') {
      dot(eyeMain, 3.90 + eyeShiftX, eyeY + 0.22, 0.85, 0.34);
      dot(eyeMain, 6.22 + eyeShiftX, eyeY + 0.22, 0.85, 0.34);
    } else {
      drawSingleEye(3.90 + eyeShiftX, eyeY, 0.85, 0.56, lookX, lookY, 0.28, 0.05, 0.04);
      drawSingleEye(6.22 + eyeShiftX, eyeY, 0.85, 0.56, lookX, lookY, 0.28, 0.05, 0.04);
    }
    if (mood !== 'Speaking' && !compact) dot(eyeMain, 5.15 + eyeShiftX, mouthY, 0.72, 0.28);
    const drop = tick % 12;
    if (drop < 9) {
      const sx = showAllProps ? 7.45 : 8.15;
      const sy = (compact ? 3.25 : 2.15) + drop * 0.14;
      dot(isMono ? PAL.mWhite : PAL.sky, sx, sy, 0.42, 0.56, false);
      dot(isMono ? PAL.mSilver : PAL.slateLight, sx, sy - 0.16, 0.42, 0.24, false);
    }
  }

  // Audífonos + notas musicales
  if (state && state.headphones && showCompactProps) {
    const yBase = compact ? 1.4 : (isGemini ? 1.25 : -0.45);
    const frameCol = isMono ? PAL.mSilver : PAL.slate;
    const cushionCol = isMono ? PAL.mScreen : PAL.navy;
    const accentCol = isMono ? PAL.mWhite : PAL.sky;
    for (let r = 0; r < HEADPHONES_MASK.length; r++) {
      const row = HEADPHONES_MASK[r];
      for (let c = 0; c < row.length; c++) {
        const ch = row[c];
        if (ch === '.') continue;
        const fill = ch === 'A' ? accentCol : (ch === 'C' ? cushionCol : frameCol);
        dot(fill, c * 0.5, yBase + r * 0.5, 0.53, 0.53);
      }
    }
    if (showAllProps && ((isIdle && !dancing) || compact)) {
      const t1 = Math.floor(tick / 3) % 6;
      const t2 = (Math.floor(tick / 3) + 3) % 6;
      const liftScale = compact ? 0.20 : 0.28;
      const lift1 = (t1 <= 3 ? t1 : 6 - t1) * liftScale;
      const lift2 = (t2 <= 3 ? t2 : 6 - t2) * liftScale;
      const c1 = isMono ? PAL.mWhite : PAL.sky;
      const c2 = isMono ? PAL.mSilver : PAL.yellow;
      const lx = compact ? -0.25 : 0.25;
      const ly = (compact ? 0.95 : -0.05) - lift1;
      dot(c1, lx, ly, 1.75, 0.38, false);
      dot(c1, lx, ly + 0.38, 0.38, 0.95, false);
      dot(c1, lx + 1.37, ly + 0.38, 0.38, 0.95, false);
      dot(c1, lx - 0.32, ly + 1.1, 0.72, 0.46, false);
      dot(c1, lx + 1.05, ly + 1.1, 0.72, 0.46, false);
      if (!compact) {
        drawEighthNote(c2, 9.15, -0.25 - lift2);
      }
    }
  }

  // Reacción hurt (poke repetido)
  if (hurt) {
    const ey = (compact ? 3.85 : 3.05) + gemShiftY;
    dot(eyeMain, 3.65, ey, 0.45, 0.38); dot(eyeMain, 4.05, ey + 0.32, 0.48, 0.38); dot(eyeMain, 3.65, ey + 0.64, 0.45, 0.38);
    dot(eyeMain, 6.75, ey, 0.45, 0.38); dot(eyeMain, 6.3, ey + 0.32, 0.48, 0.38); dot(eyeMain, 6.75, ey + 0.64, 0.45, 0.38);
  }

  // Estrellitas al hacer clic/press
  if (pressed && showCompactProps) {
    const dy = (6 - Math.min(6, pressT)) * 0.16;
    const leftStar = isDark ? PAL.mWhite : PAL.cream;
    const rightStar = isDark ? PAL.mSilver : PAL.sky;
    dot(leftStar, 1.55, -0.75 - dy, 0.42, 1.08, false);
    dot(leftStar, 1.20, -0.40 - dy, 1.08, 0.42, false);
    dot(rightStar, 9.05, -0.85 - dy, 0.42, 1.08, false);
    dot(rightStar, 8.70, -0.50 - dy, 1.08, 0.42, false);
  }
}

module.exports = {
  MOODS,
  drawMascot,
  getMaskCells,
};
