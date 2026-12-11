export const OPEN = 9.5 * 3600;
export const CLOSE = 16 * 3600;
export const SESSION = (CLOSE - OPEN) / 60;
export const LEVELS = 10;
export const BLOCK = 8000;

export function readThemeColors() {
  const s = getComputedStyle(document.documentElement);
  const dark = document.documentElement.classList.contains('dark');
  const get = (name) => s.getPropertyValue(name).trim();
  const line = get('--line');
  const border = get('--border');
  return {
    dark,
    bg: get('--bg'),
    surface: get('--surface'),
    inset: get('--inset'),
    raised: get('--raised'),
    border,
    line,
    grid: dark ? line : border,
    text: get('--text'),
    muted: get('--muted'),
    faint: get('--faint'),
    accent: get('--accent'),
    info: get('--info'),
    warn: get('--warn'),
    up: get('--up'),
    down: get('--down'),
    brandTint: get('--brand-tint'),
  };
}

export function alpha(hexOrRgb, opacity) {
  if (!hexOrRgb) return `rgba(128,128,128,${opacity})`;
  if (hexOrRgb.startsWith('#')) {
    const h = hexOrRgb.slice(1);
    const full = h.length === 3 ? h.split('').map((c) => c + c).join('') : h;
    const r = parseInt(full.slice(0, 2), 16);
    const g = parseInt(full.slice(2, 4), 16);
    const b = parseInt(full.slice(4, 6), 16);
    return `rgba(${r},${g},${b},${opacity})`;
  }
  return hexOrRgb;
}

export function toneOf(value, theme) {
  if (value > 0) return theme.up;
  if (value < 0) return theme.down;
  return theme.muted;
}

export function calm(rate) {
  let lo = NaN;
  let hi = NaN;
  return {
    fit(l, h) {
      if (Number.isNaN(lo)) {
        lo = l;
        hi = h;
      } else {
        lo = l < lo ? l : lo + (l - lo) * rate;
        hi = h > hi ? h : hi + (h - hi) * rate;
      }
      return { lo, hi };
    },
    reset() {
      lo = NaN;
      hi = NaN;
    },
  };
}

export function dashed(cx, x0, x1, y, color, dash = [3, 4]) {
  cx.strokeStyle = color;
  cx.lineWidth = 1;
  cx.setLineDash(dash);
  cx.beginPath();
  cx.moveTo(x0, y);
  cx.lineTo(x1, y);
  cx.stroke();
  cx.setLineDash([]);
}

export function hatch(cx, x, y, w, h, color, gap = 6) {
  if (w <= 0 || h <= 0) return;
  cx.save();
  cx.beginPath();
  cx.rect(x, y, w, h);
  cx.clip();
  cx.strokeStyle = color;
  cx.lineWidth = 1;
  cx.beginPath();
  for (let i = -h; i < w; i += gap) {
    cx.moveTo(x + i, y + h);
    cx.lineTo(x + i + h, y);
  }
  cx.stroke();
  cx.restore();
}

export function formatPrice(value, tick) {
  return value.toFixed(tick < 0.01 ? 3 : 2);
}

export function formatSigned(value, decimals = 2) {
  return `${value >= 0 ? '+' : ''}${value.toFixed(decimals)}`;
}

export function formatCompact(n) {
  const a = Math.abs(n);
  if (a >= 1e9) return `${(n / 1e9).toFixed(2)}B`;
  if (a >= 1e6) return `${(n / 1e6).toFixed(2)}M`;
  if (a >= 1e4) return `${(n / 1e3).toFixed(1)}K`;
  return `${Math.round(n)}`;
}

export function formatTime(seconds, withSeconds = true) {
  const pad = (v) => (v < 10 ? `0${v}` : `${v}`);
  const s = Math.floor(seconds);
  const hm = `${pad(Math.floor(s / 3600))}:${pad(Math.floor((s % 3600) / 60))}`;
  return withSeconds ? `${hm}:${pad(s % 60)}` : hm;
}

export function mergeCandles(stock, period) {
  const minutes = stock.minutes;
  if (period === '1m' || period === 'intraday') return minutes;
  if (period === '1D') {
    const q = stock.q;
    const today = [0, q.open, q.high, q.low, q.last, q.volume, q.volume > 0 ? q.turnover / q.volume : q.last];
    return stock.days.length ? [...stock.days, today] : [today];
  }
  const span = period === '5m' ? 300 : 900;
  const out = [];
  for (let i = 0; i < minutes.length; i++) {
    const m = minutes[i];
    const t = m[0] - ((m[0] - OPEN) % span);
    const last = out[out.length - 1];
    if (last && last[0] === t) {
      if (m[2] > last[2]) last[2] = m[2];
      if (m[3] < last[3]) last[3] = m[3];
      last[4] = m[4];
      last[5] += m[5];
      last[6] = m[6];
    } else {
      out.push([t, m[1], m[2], m[3], m[4], m[5], m[6]]);
    }
  }
  return out;
}

export function movingAverage(data, i, n) {
  if (i < n - 1) return null;
  let sum = 0;
  for (let k = i - n + 1; k <= i; k++) sum += data[k][4];
  return sum / n;
}
