import { labelsFor } from './labels.js';
import { BLOCK, formatCompact, formatPrice, formatTime } from './math.js';
import { markAnimating, markDirty, registerCanvas, unregisterCanvas } from './scheduler.js';
import { attachTape, detachTape, marketStore } from '../market-stream.js';

const SHOWN = 8;
const ROW = 28;
const HELD = SHOWN + 4;
const SLIDE_MS = 220;

class StockTapeElement extends HTMLElement {
  static get observedAttributes() {
    return ['data-code'];
  }

  constructor() {
    super();
    this.canvas = document.createElement('canvas');
    this.canvas.style.width = '100%';
    this.canvas.style.height = '100%';
    this.canvas.style.display = 'block';
    this.cx = this.canvas.getContext('2d');
    this.shown = [];
    this.topId = -1;
    this.slideStart = -Infinity;
    this.slideFrom = 0;
    this.pixelW = 0;
    this.pixelH = 0;
    this.cssW = 340;
    this.cssH = SHOWN * ROW;
    this.resizeObserver = null;
  }

  connectedCallback() {
    if (!this.canvas.parentNode) {
      this.appendChild(this.canvas);
    }
    this.resizeObserver = new ResizeObserver(() => markDirty(this));
    this.resizeObserver.observe(this);
    registerCanvas(this);
    attachTape(this);
  }

  disconnectedCallback() {
    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    detachTape(this);
    unregisterCanvas(this);
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (name === 'data-code' && oldVal !== newVal) {
      this.resetTape();
    }
  }

  resetTape() {
    this.shown = marketStore.trades.slice(0, HELD);
    this.topId = this.shown[0] ? this.shown[0][0] : -1;
    this.slideFrom = 0;
    this.slideStart = -Infinity;
    markDirty(this);
  }

  onTapeTick(trades) {
    const fresh = this.topId < 0 ? 0 : trades.findIndex((t) => t[0] <= this.topId);
    this.topId = trades[0] ? trades[0][0] : this.topId;
    this.shown = trades.slice(0, HELD);
    const k = fresh < 0 ? Math.min(4, this.shown.length) : Math.min(4, fresh);
    if (k > 0) {
      this.slideFrom = -k * ROW;
      this.slideStart = performance.now();
      markAnimating(this);
    } else {
      markDirty(this);
    }
  }

  ensureSize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = this.clientWidth || 340;
    const h = this.clientHeight || SHOWN * ROW;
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

  renderCanvas(now) {
    const stock = marketStore.stocks.get(marketStore.focused);
    const { width, height } = this.ensureSize();
    const cx = this.cx;
    const theme = marketStore.theme;

    cx.clearRect(0, 0, width, height);
    if (!stock || !this.shown.length) return false;

    const elapsed = now - this.slideStart;
    const sliding = elapsed >= 0 && elapsed < SLIDE_MS && this.slideFrom !== 0;
    let offset = 0;
    if (sliding) {
      const t = elapsed / SLIDE_MS;
      const eased = 1 - Math.pow(1 - t, 3);
      offset = this.slideFrom * (1 - eased);
    }

    cx.save();
    cx.beginPath();
    cx.rect(0, 0, width, height);
    cx.clip();
    cx.translate(0, offset);
    cx.textBaseline = 'middle';

    for (let i = 0; i < this.shown.length; i++) {
      const tr = this.shown[i];
      const y = i * ROW + ROW / 2;
      const isBlock = tr[3] >= BLOCK;
      const color = tr[4] > 0 ? theme.up : theme.down;

      if (isBlock) {
        cx.fillStyle = theme.brandTint;
        cx.beginPath();
        cx.roundRect(0, i * ROW + 2, width, ROW - 4, 8);
        cx.fill();
      } else if (i > 0) {
        cx.strokeStyle = theme.grid;
        cx.lineWidth = 1;
        cx.beginPath();
        cx.moveTo(0, i * ROW);
        cx.lineTo(width, i * ROW);
        cx.stroke();
      }

      cx.font = '12px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
      cx.textAlign = 'left';
      cx.fillStyle = theme.faint;
      cx.fillText(formatTime(tr[1]), 8, y);

      cx.fillStyle = color;
      cx.beginPath();
      cx.arc(84, y, 3, 0, Math.PI * 2);
      cx.fill();

      cx.font = '14px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
      cx.fillText(formatPrice(tr[2], stock.tick), 96, y);

      cx.textAlign = 'right';
      cx.font = isBlock
        ? '600 14px -apple-system, BlinkMacSystemFont, system-ui, sans-serif'
        : '14px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
      cx.fillStyle = isBlock ? theme.accent : theme.text;
      cx.fillText(formatCompact(tr[3]), width - 8, y);

      if (isBlock) {
        cx.font = '600 10px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
        cx.fillText(labelsFor(marketStore.language).block, width - 70, y);
      }
    }

    cx.restore();
    return sliding;
  }
}

export function registerTapeElement() {
  if (!customElements.get('stock-tape')) {
    customElements.define('stock-tape', StockTapeElement);
  }
}
