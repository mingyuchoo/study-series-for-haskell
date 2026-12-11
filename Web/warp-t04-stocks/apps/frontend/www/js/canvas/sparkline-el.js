import { alpha, calm, toneOf } from './math.js';
import { markAnimating, markDirty, registerCanvas, unregisterCanvas } from './scheduler.js';
import { attachSparkline, detachSparkline, marketStore } from '../market-stream.js';

const SPARK_POINTS = 24;
const SPARK_SMOOTH = 4;
const RING = 8;
const PULSE_GAP = 600;
const PULSE_DURATION = 700;

class StockSparklineElement extends HTMLElement {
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
    this.code = '';
    this.scale = calm(0.1);
    this.ys = [];
    this.seenChangedAt = -1;
    this.pulseStart = -Infinity;
    this.pixelW = 0;
    this.pixelH = 0;
    this.cssW = 100;
    this.cssH = 38;
  }

  connectedCallback() {
    if (!this.canvas.parentNode) {
      this.appendChild(this.canvas);
    }
    this.code = this.getAttribute('data-code') || '';
    registerCanvas(this);
    if (this.code) {
      attachSparkline(this.code, this);
    }
  }

  disconnectedCallback() {
    if (this.code) {
      detachSparkline(this.code, this);
    }
    unregisterCanvas(this);
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (name !== 'data-code' || oldVal === newVal) return;
    if (oldVal) detachSparkline(oldVal, this);
    this.code = newVal || '';
    this.scale.reset();
    this.seenChangedAt = -1;
    if (this.code && this.isConnected) {
      attachSparkline(this.code, this);
    }
  }

  onQuoteUpdated(q) {
    if (q.changedAt !== this.seenChangedAt) {
      this.seenChangedAt = q.changedAt;
      const now = performance.now();
      if (now - this.pulseStart >= PULSE_GAP) {
        this.pulseStart = now;
        markAnimating(this);
      }
    }
    markDirty(this);
  }

  ensureSize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = this.clientWidth || 100;
    const h = this.clientHeight || 38;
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
    const stock = marketStore.stocks.get(this.code);
    if (!stock || !stock.minutes.length) return false;

    const { width, height } = this.ensureSize();
    const cx = this.cx;
    const theme = marketStore.theme;
    const minutes = stock.minutes;
    const q = stock.q;

    cx.clearRect(0, 0, width, height);

    const n = Math.min(SPARK_POINTS, minutes.length);
    const ys = this.ys;
    ys.length = n;
    for (let k = 0; k < n; k++) {
      const end = Math.round((k / Math.max(1, n - 1)) * (minutes.length - 1));
      const start = Math.max(0, end - SPARK_SMOOTH + 1);
      let sum = 0;
      for (let i = start; i <= end; i++) sum += minutes[i][4];
      ys[k] = sum / (end - start + 1);
    }
    ys[n - 1] = q.last;

    let lo = q.prevClose;
    let hi = q.prevClose;
    for (let i = 0; i < n; i++) {
      if (ys[i] < lo) lo = ys[i];
      if (ys[i] > hi) hi = ys[i];
    }

    const r = this.scale.fit(lo, hi);
    const left = RING;
    const right = width - RING;
    const bottom = height - RING;
    const span = r.hi - r.lo || 1;
    const Y = (v) => RING + 2 + ((r.hi - v) / span) * (bottom - RING - 4);
    const X = (k) => left + (k / Math.max(1, n - 1)) * (right - left);
    const tone = toneOf(q.last - q.prevClose, theme);

    const curve = () => {
      cx.moveTo(X(0), Y(ys[0]));
      for (let k = 1; k < n - 1; k++) {
        cx.quadraticCurveTo(
          X(k),
          Y(ys[k]),
          (X(k) + X(k + 1)) / 2,
          (Y(ys[k]) + Y(ys[k + 1])) / 2,
        );
      }
      cx.lineTo(X(n - 1), Y(ys[n - 1]));
    };

    let top = bottom;
    for (let i = 0; i < n; i++) {
      const yv = Y(ys[i]);
      if (yv < top) top = yv;
    }

    const fill = cx.createLinearGradient(0, top, 0, bottom);
    fill.addColorStop(0, alpha(tone, 0.22));
    fill.addColorStop(1, alpha(tone, 0));
    cx.beginPath();
    curve();
    cx.lineTo(X(n - 1), bottom);
    cx.lineTo(X(0), bottom);
    cx.closePath();
    cx.fillStyle = fill;
    cx.fill();

    const fadeTo = left + (right - left) * 0.2;
    const fade = cx.createLinearGradient(left, 0, fadeTo, 0);
    fade.addColorStop(0, 'rgba(0,0,0,1)');
    fade.addColorStop(1, 'rgba(0,0,0,0)');
    cx.globalCompositeOperation = 'destination-out';
    cx.fillStyle = fade;
    cx.fillRect(0, 0, fadeTo, height);
    cx.globalCompositeOperation = 'source-over';

    cx.strokeStyle = alpha(theme.muted, 0.4);
    cx.lineWidth = 1;
    cx.setLineDash([1, 3]);
    cx.beginPath();
    cx.moveTo(left, Y(q.prevClose));
    cx.lineTo(right, Y(q.prevClose));
    cx.stroke();
    cx.setLineDash([]);

    cx.beginPath();
    curve();
    cx.strokeStyle = tone;
    cx.lineWidth = 1.75;
    cx.lineJoin = 'round';
    cx.lineCap = 'round';
    cx.stroke();

    const x = X(n - 1);
    const y = Y(ys[n - 1]);
    const elapsed = now - this.pulseStart;
    const pulsing = elapsed >= 0 && elapsed < PULSE_DURATION;
    if (pulsing) {
      const rawT = elapsed / PULSE_DURATION;
      const eased = 1 - Math.pow(1 - rawT, 3);
      const radius = 3 + eased * (RING - 3);
      cx.fillStyle = tone;
      cx.strokeStyle = tone;
      cx.globalAlpha = 0.35 * (1 - eased);
      cx.beginPath();
      cx.arc(x, y, radius, 0, Math.PI * 2);
      cx.fill();
      cx.globalAlpha = 0.9 * (1 - eased);
      cx.lineWidth = 1.5;
      cx.beginPath();
      cx.arc(x, y, radius, 0, Math.PI * 2);
      cx.stroke();
      cx.globalAlpha = 1;
    }

    cx.fillStyle = tone;
    cx.beginPath();
    cx.arc(x, y, 3, 0, Math.PI * 2);
    cx.fill();

    return pulsing;
  }
}

export function registerSparklineElement() {
  if (!customElements.get('stock-sparkline')) {
    customElements.define('stock-sparkline', StockSparklineElement);
  }
}
