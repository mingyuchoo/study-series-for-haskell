import { labelsFor } from './labels.js';
import { alpha, calm, formatPrice, hatch, LEVELS } from './math.js';
import { markDirty, registerCanvas, unregisterCanvas } from './scheduler.js';
import { attachDepth, detachDepth, marketStore } from '../market-stream.js';

const SPAN = LEVELS + 2;

function cumulative(levels) {
  let sum = 0;
  const out = new Array(levels.length);
  for (let i = 0; i < levels.length; i++) {
    sum += levels[i][1];
    out[i] = sum;
  }
  return out;
}

class StockDepthElement extends HTMLElement {
  constructor() {
    super();
    this.canvas = document.createElement('canvas');
    this.canvas.style.width = '100%';
    this.canvas.style.height = '100%';
    this.canvas.style.display = 'block';
    this.cx = this.canvas.getContext('2d');
    this.top = calm(0.25);
    this.pixelW = 0;
    this.pixelH = 0;
    this.cssW = 340;
    this.cssH = 120;
    this.resizeObserver = null;
  }

  connectedCallback() {
    if (!this.canvas.parentNode) {
      this.appendChild(this.canvas);
    }
    this.resizeObserver = new ResizeObserver(() => markDirty(this));
    this.resizeObserver.observe(this);
    registerCanvas(this);
    attachDepth(this);
  }

  disconnectedCallback() {
    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    detachDepth(this);
    unregisterCanvas(this);
  }

  resetScale() {
    this.top.reset();
    markDirty(this);
  }

  ensureSize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = this.clientWidth || 340;
    const h = this.clientHeight || 120;
    const pw = Math.round(w * dpr);
    const ph = Math.round(h * dpr);
    if (pw !== this.pixelW || ph !== this.pixelH) {
      this.canvas.width = pw;
      this.canvas.height = ph;
      this.pixelW = pw;
      this.pixelH = ph;
      this.cssW = w;
      this.cssH = h;
    }
    this.cx.setTransform(dpr, 0, 0, dpr, 0, 0);
    return { width: this.cssW, height: this.cssH };
  }

  renderCanvas() {
    const b = marketStore.book;
    const stock = marketStore.stocks.get(marketStore.focused);
    if (!stock || !b.bids.length || !b.asks.length) return false;

    const { width, height } = this.ensureSize();
    const cx = this.cx;
    const theme = marketStore.theme;
    const bids = cumulative(b.bids);
    const asks = cumulative(b.asks);
    const tick = stock.tick;
    const mid = (b.bids[0][0] + b.asks[0][0]) / 2;
    const lo = mid - SPAN * tick;
    const hi = mid + SPAN * tick;
    const ymax = this.top.fit(0, Math.max(bids[bids.length - 1], asks[asks.length - 1]) * 1.1).hi || 1;

    const padTop = 4;
    const padBottom = 18;
    const h = height - padTop - padBottom;
    const X = (p) => ((p - lo) / (hi - lo)) * width;
    const Y = (v) => padTop + h - (v / ymax) * h;

    cx.clearRect(0, 0, width, height);

    cx.strokeStyle = theme.grid;
    cx.lineWidth = 1;
    for (let k = 1; k <= 3; k++) {
      const gy = padTop + (h * k) / 4;
      cx.beginPath();
      cx.moveTo(0, gy);
      cx.lineTo(width, gy);
      cx.stroke();
    }

    const bx = X(b.bids[0][0]);
    const ax = X(b.asks[0][0]);
    hatch(cx, bx, padTop, ax - bx, h, theme.border, 4);

    const drawSide = (levels, sums, color, dir) => {
      cx.beginPath();
      cx.moveTo(X(levels[0][0]), padTop + h);
      let y = Y(sums[0]);
      cx.lineTo(X(levels[0][0]), y);
      for (let i = 1; i < levels.length; i++) {
        cx.lineTo(X(levels[i][0]), y);
        y = Y(sums[i]);
        cx.lineTo(X(levels[i][0]), y);
      }
      cx.lineTo(dir < 0 ? 0 : width, y);
      cx.lineTo(dir < 0 ? 0 : width, padTop + h);
      cx.closePath();
      cx.fillStyle = alpha(color, 0.16);
      cx.fill();
      cx.strokeStyle = color;
      cx.lineWidth = 1.5;
      cx.stroke();
    };

    drawSide(b.bids, bids, theme.up, -1);
    drawSide(b.asks, asks, theme.down, 1);

    cx.strokeStyle = theme.muted;
    cx.setLineDash([2, 3]);
    cx.beginPath();
    cx.moveTo(X(mid), padTop);
    cx.lineTo(X(mid), padTop + h);
    cx.stroke();
    cx.setLineDash([]);

    cx.font = '11px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
    cx.fillStyle = theme.faint;
    cx.textBaseline = 'top';
    cx.textAlign = 'left';
    cx.fillText(formatPrice(lo, tick), 0, padTop + h + 5);
    cx.textAlign = 'right';
    cx.fillText(formatPrice(hi, tick), width, padTop + h + 5);
    cx.textAlign = 'center';
    cx.fillStyle = theme.text;
    cx.fillText(`${labelsFor(marketStore.language).mid} ${formatPrice(mid, tick)}`, width / 2, padTop + h + 5);

    return false;
  }
}

export function registerDepthElement() {
  if (!customElements.get('stock-depth')) {
    customElements.define('stock-depth', StockDepthElement);
  }
}
