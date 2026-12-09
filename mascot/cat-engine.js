'use strict';

// ============================================================================
//  CuotaAGY — Motor de la skin Gato ASCII (clásico conservado + moods extendidos)
// ============================================================================

const RESET = '\x1b[0m';
const fg = (code) => `\x1b[38;5;${code}m`;

const CAT_C = {
  ok: fg(35),
  info: fg(32),
  warn: fg(172),
  bad: fg(160),
  accent: fg(135),
  cat: fg(215),
  action: fg(39),
};

function catFramesByMood(mood, dancing, hurt) {
  if (hurt) {
    return {
      color: CAT_C.bad,
      frames: [
        [' /\\_/\\ !', '( >.< ) ~ '],
        [' /\\_/\\  ', '( x.x ) ! '],
      ],
    };
  }
  if (dancing) {
    return {
      color: CAT_C.ok,
      frames: [
        [' \\/\\_/\\ ♪', '( ^.^ )/  '],
        ['  /\\_/\\/ ', ' \\( ^.^ )♪'],
        [' \\/\\_/\\  ', '( ^ω^ )/ ♪'],
        ['  /\\_/\\/♪', ' \\( ^ω^ ) '],
      ],
    };
  }
  switch (mood) {
    case 'Alert':
    case 'Question':
      return {
        color: CAT_C.warn,
        frames: [
          [' /\\_/\\', '( o.o )/!'],
          [' /\\_/\\', '( o.o ) ~ '],
          [' /\\_/\\', '( o.o ) ! '],
          [' /\\_/\\', '( o.o )/~ '],
        ],
      };
    case 'Thinking':
    case 'Typing':
      return {
        color: CAT_C.action,
        frames: [
          [' /\\_/\\', '( o.o ) ...'],
          [' /\\_/\\', '( >.< ) !!!'],
          [' /\\_/\\', '( o.o ) ~/ '],
          [' /\\_/\\', '( >.< ) !!/'],
        ],
      };
    case 'Working':
    case 'Terminal':
    case 'Delegating':
    case 'Multitasking':
      return {
        color: CAT_C.ok,
        frames: [
          [' /\\_/\\ /', '( =.= )/  ~'],
          [' /\\_/\\ \\\\', '( =.= ) \\\\ ~'],
          [' /\\_/\\/ ', '( =.= ) /~ '],
          [' /\\_/\\ \\ ', '( =.= ) \\~ '],
        ],
      };
    case 'Reading':
    case 'Searching':
    case 'Browsing':
      return {
        color: CAT_C.accent,
        frames: [
          [' /\\_/\\', '( ·ω· ) Q'],
          [' /\\_/\\', '( ·-· )  Q'],
          [' /\\_/\\', '( ·ω· )Q '],
          [' /\\_/\\', '( ·-· ) Q'],
        ],
      };
    case 'Error':
    case 'QuotaExhausted':
      return {
        color: CAT_C.bad,
        frames: [
          [' /\\_/\\', '( x.x )  ~'],
          [' /\\_/\\', '( X.X ) ~~'],
          [' /\\_/\\', '( x.X )  ~'],
          [' /\\_/\\', '( X.x ) ~~'],
        ],
      };
    case 'LowUsage':
      return {
        color: CAT_C.warn,
        frames: [
          [' /\\_/\\', '( -.- )yawn'],
          [' /\\_/\\ ~', '( ~o~ )    '],
          [' /\\_/\\', '( ~o~ )yawn'],
        ],
      };
    case 'Done':
    case 'Background':
      return {
        color: CAT_C.ok,
        frames: [
          [' /\\_/\\ *', '( ^.^ )/ *'],
          [' /\\_/\\  *', '( ^ω^ )\\  '],
          ['*/\\_/\\  ', '( ^.^ )/ *'],
          [' /\\_/\\ *', '( ^ω^ )\\* '],
        ],
      };
    case 'Sleeping':
      return {
        color: CAT_C.cat,
        frames: [
          [' /\\_/\\', '( -.- ) zZz'],
          [' /\\_/\\', '( -.- ) ZzZ'],
          [' /\\_/\\', '( u.u ) zzZ'],
          [' /\\_/\\', '( -.- ) Zzz'],
        ],
      };
    case 'Idle':
    default:
      return {
        color: CAT_C.cat,
        frames: [
          [' /\\_/\\', '( ^.^ )   ~'],
          [' /\\_/\\', '( ^.^ )  ~ '],
          [' /\\_/\\', '( -.- )   ~'],
          [' /\\_/\\', '( ^.^ )  ~ '],
        ],
      };
  }
}

function decorateCatHeadphones(rows, headphones, dancing, hurt, tick) {
  if (!headphones || dancing || hurt || !rows || rows.length < 1) return rows;
  const note = Math.floor(tick / 4) % 2 === 0 ? '♪' : '♫';
  const top = rows[0].replace(/^([ *])\/\\_\/\\(.)?/, (_m, pre, suf) => {
    const lead = pre === '*' ? '*' : 'd';
    const tail = suf && suf !== ' ' ? suf : 'b';
    return `${lead}/\\_/\\${tail}`;
  });
  const withNote = top.includes(note) ? top : `${top.trimEnd()} ${note}`;
  return [withNote, ...rows.slice(1)];
}

// Render para el statusline (2 filas exactas, ancho fijo width=12)
function renderCatRows(mood, tick, width = 12, state = {}) {
  const dancing = Boolean(state && state.dance > 0);
  const hurt = Boolean(state && state.hurt > 0);
  const headphones = Boolean(state && state.headphones);
  const { color, frames } = catFramesByMood(mood, dancing, hurt);
  const idx = Math.floor(tick / 3) % frames.length;
  const rows = decorateCatHeadphones(frames[idx], headphones, dancing, hurt, tick);
  return rows.map((r) => {
    const trimmed = r.length > width ? r.slice(0, width) : r;
    return `${color}${trimmed}${RESET}${' '.repeat(Math.max(0, width - trimmed.length))}`;
  });
}

// Render centrado dentro de un lienzo (cols × rows) para panel Full o Mini
function renderCatBox(mood, tick, cols, rows, state = {}) {
  const dancing = Boolean(state && state.dance > 0);
  const hurt = Boolean(state && state.hurt > 0);
  const headphones = Boolean(state && state.headphones);
  const { color, frames } = catFramesByMood(mood, dancing, hurt);
  const idx = Math.floor(tick / 3) % frames.length;
  const art = decorateCatHeadphones(frames[idx], headphones, dancing, hurt, tick);
  const artW = Math.max(...art.map((l) => l.length));
  const leftPad = Math.max(0, Math.floor((cols - artW) / 2));
  const topPad = Math.max(0, Math.floor((rows - art.length) / 2));

  const out = [];
  const empty = ' '.repeat(cols);
  for (let r = 0; r < rows; r++) {
    const artIdx = r - topPad;
    if (artIdx < 0 || artIdx >= art.length) {
      out.push(empty);
    } else {
      const line = art[artIdx].slice(0, cols);
      const rightPad = Math.max(0, cols - leftPad - line.length);
      out.push(`${' '.repeat(leftPad)}${color}${line}${RESET}${' '.repeat(rightPad)}`);
    }
  }
  return out;
}

module.exports = {
  catFramesByMood,
  renderCatRows,
  renderCatBox,
};
