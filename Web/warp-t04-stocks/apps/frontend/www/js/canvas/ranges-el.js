import { labelsFor } from './labels.js';
import { formatPrice } from './math.js';
import { markDirty, registerCanvas, unregisterCanvas } from './scheduler.js';
import { attachRanges, detachRanges, marketStore } from '../market-stream.js';

const HORIZONS = [5, 20, 60, 120];

class StockRangesElement extends HTMLElement {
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
    this.code = 'ORBX';
    this.pixelW = 0;
    this.pixelH = 0;
    this.cssW = 400;
    this.cssH = HORIZONS.length * 34 + 16;
    this.resizeObserver = null;
  }

  connectedCallback() {
    if (!this.canvas.parentNode) {
      this.appendChild(this.canvas);
    }
    this.code = this.getAttribute('data-code') || marketStore.focused || 'ORBX';
    this.resizeObserver = new ResizeObserver(() => markDirty(this));
    this.resizeObserver.observe(this);
    registerCanvas(this);
    attachRanges(this);
  }

  disconnectedCallback() {
    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    detachRanges(this);
    unregisterCanvas(this);
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (name === 'data-code' && oldVal !== newVal) {
      this.code = newVal || 'ORBX';
      markDirty(this);
    }
  }

  ensureSize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = this.clientWidth || 400;
    const h = this.clientHeight || HORIZONS.length * 34 + 16;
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
    const stock = marketStore.stocks.get(this.code);
    if (!stock) return false;

    const { width, height } = this.ensureSize();
    const cx = this.cx;
    const theme = marketStore.theme;
    const labels = labelsFor(marketStore.language);
    const q = stock.q;
    const days = stock.days;

    cx.clearRect(0, 0, width, height);

    const rows = HORIZONS.map((n) => {
      let lo = q.low;
      let hi = q.high;
      const start = Math.max(0, days.length - n);
      for (let i = start; i < days.length; i++) {
        const d = days[i];
        if (d[3] < lo) lo = d[3];
        if (d[2] > hi) hi = d[2];
      }
      return { n, lo, hi };
    });

    let globalLo = Infinity;
    let globalHi = -Infinity;
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].lo < globalLo) globalLo = rows[i].lo;
      if (rows[i].hi > globalHi) globalHi = rows[i].hi;
    }

    const left = 40;
    const right = 6;
    const span = globalHi - globalLo || 1;
    const X = (v) => left + ((v - globalLo) / span) * (width - left - right);

    cx.font = '11px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
    cx.textBaseline = 'middle';

    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      const y = 10 + i * 34;

      cx.fillStyle = theme.muted;
      cx.textAlign = 'left';
      cx.fillText(labels.horizon(row.n), 0, y);

      cx.strokeStyle = theme.border;
      cx.lineWidth = 3;
      cx.lineCap = 'round';
      cx.beginPath();
      cx.moveTo(X(row.lo), y);
      cx.lineTo(X(row.hi), y);
      cx.stroke();

      cx.fillStyle = theme.down;
      cx.beginPath();
      cx.arc(X(row.lo), y, 4.5, 0, Math.PI * 2);
      cx.fill();

      cx.fillStyle = theme.up;
      cx.beginPath();
      cx.arc(X(row.hi), y, 4.5, 0, Math.PI * 2);
      cx.fill();

      cx.fillStyle = theme.faint;
      cx.textAlign = 'left';
      cx.fillText(formatPrice(row.lo, stock.tick), X(row.lo) - 4, y + 13);
      cx.textAlign = 'right';
      cx.fillText(formatPrice(row.hi, stock.tick), X(row.hi) + 4, y + 13);
    }

    const bottom = HORIZONS.length * 34;
    cx.strokeStyle = theme.faint;
    cx.lineWidth = 1;
    cx.setLineDash([3, 4]);
    cx.beginPath();
    cx.moveTo(X(q.prevClose), 0);
    cx.lineTo(X(q.prevClose), bottom);
    cx.stroke();
    cx.setLineDash([]);

    cx.strokeStyle = theme.accent;
    cx.lineWidth = 2;
    cx.beginPath();
    cx.moveTo(X(q.last), 0);
    cx.lineTo(X(q.last), bottom);
    cx.stroke();

    cx.fillStyle = theme.accent;
    cx.textAlign = 'center';
    const labelX = Math.max(left + 30, Math.min(width - 40, X(q.last)));
    cx.fillText(`${labels.last} ${formatPrice(q.last, stock.tick)}`, labelX, bottom + 8);

    return false;
  }
}

export function registerRangesElement() {
  if (!customElements.get('stock-ranges')) {
    customElements.define('stock-ranges', StockRangesElement);
  }
}
