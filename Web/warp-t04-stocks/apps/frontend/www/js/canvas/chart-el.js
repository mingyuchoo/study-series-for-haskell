import { labelsFor } from './labels.js';
import {
  alpha,
  calm,
  dashed,
  formatCompact,
  formatPrice,
  formatSigned,
  formatTime,
  mergeCandles,
  movingAverage,
  OPEN,
  SESSION,
  toneOf,
} from './math.js';
import { markDirty, registerCanvas, unregisterCanvas } from './scheduler.js';
import { attachChart, detachChart, marketStore, notifyChartLegend } from '../market-stream.js';

const BODIES = { intraday: 1, '1m': 5, '5m': 7, '15m': 9, '1D': 5 };
const PAD = { left: 0, right: 54, top: 8, bottom: 18 };

function labelOf(c, period, labels) {
  if (period === '1D') {
    return c[0] === 0 ? labels.today : labels.daysAgo(c[0]);
  }
  return formatTime(c[0], false);
}

class StockChartElement extends HTMLElement {
  static get observedAttributes() {
    return ['data-code', 'data-period', 'data-running'];
  }

  constructor() {
    super();
    this.canvas = document.createElement('canvas');
    this.canvas.style.width = '100%';
    this.canvas.style.height = '100%';
    this.canvas.style.display = 'block';
    this.cx = this.canvas.getContext('2d');

    this.liveRing = document.createElement('div');
    this.liveRing.className = 'chart-live-ring is-running';

    this.crosshair = document.createElement('div');
    this.crosshair.className = 'chart-crosshair';
    this.vline = document.createElement('div');
    this.vline.className = 'chart-vline';
    this.hline = document.createElement('div');
    this.hline.className = 'chart-hline';
    this.dot = document.createElement('div');
    this.dot.className = 'chart-dot';
    this.readout = document.createElement('div');
    this.readout.className = 'chart-readout';
    this.readoutTime = document.createElement('div');
    this.readoutTime.className = 'chart-readout-time tabular';
    this.readoutPriceWrap = document.createElement('div');
    this.readoutPriceWrap.className = 'chart-readout-price tabular';
    this.readoutPrice = document.createElement('span');
    this.readoutPct = document.createElement('span');
    this.readoutPct.className = 'chart-readout-pct tabular';
    this.readoutPriceWrap.append(this.readoutPrice, this.readoutPct);
    this.readoutSub = document.createElement('div');
    this.readoutSub.className = 'chart-readout-sub tabular';
    this.readout.append(this.readoutTime, this.readoutPriceWrap, this.readoutSub);
    this.crosshair.append(this.vline, this.hline, this.dot, this.readout);

    this.code = 'ORBX';
    this.period = 'intraday';
    this.running = true;
    this.scale = calm(0.06);
    this.frame = null;
    this.lastData = [];
    this.cursor = null;
    this.pixelW = 0;
    this.pixelH = 0;
    this.cssW = 0;
    this.cssH = 216;
    this.resizeObserver = null;

    this.onPointerMove = this.onPointerMove.bind(this);
    this.onPointerLeave = this.onPointerLeave.bind(this);
  }

  connectedCallback() {
    if (!this.canvas.parentNode) {
      this.append(this.canvas, this.liveRing, this.crosshair);
    }
    this.code = this.getAttribute('data-code') || marketStore.focused || 'ORBX';
    this.period = this.getAttribute('data-period') || 'intraday';
    this.running = this.getAttribute('data-running') !== 'false';
    this.syncLiveRingRunning();

    this.addEventListener('pointerdown', this.onPointerMove);
    this.addEventListener('pointermove', this.onPointerMove);
    this.addEventListener('pointerup', this.onPointerLeave);
    this.addEventListener('pointercancel', this.onPointerLeave);
    this.addEventListener('pointerleave', this.onPointerLeave);

    this.resizeObserver = new ResizeObserver(() => markDirty(this));
    this.resizeObserver.observe(this);
    registerCanvas(this);
    attachChart(this);
  }

  disconnectedCallback() {
    this.removeEventListener('pointerdown', this.onPointerMove);
    this.removeEventListener('pointermove', this.onPointerMove);
    this.removeEventListener('pointerup', this.onPointerLeave);
    this.removeEventListener('pointercancel', this.onPointerLeave);
    this.removeEventListener('pointerleave', this.onPointerLeave);
    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    detachChart(this);
    unregisterCanvas(this);
  }

  attributeChangedCallback(name, oldVal, newVal) {
    if (oldVal === newVal) return;
    if (name === 'data-code') {
      this.code = newVal || 'ORBX';
      this.resetScale();
    } else if (name === 'data-period') {
      this.period = newVal || 'intraday';
      this.resetScale();
    } else if (name === 'data-running') {
      this.running = newVal !== 'false';
      this.syncLiveRingRunning();
    }
  }

  setPeriod(period) {
    this.period = period;
    this.resetScale();
  }

  resetScale() {
    this.scale.reset();
    this.cursor = null;
    this.crosshair.classList.remove('is-visible');
    markDirty(this);
  }

  syncLiveRingRunning() {
    const show = this.period === 'intraday' && this.running;
    this.liveRing.classList.toggle('is-running', show);
    this.liveRing.style.display = this.period === 'intraday' ? 'block' : 'none';
  }

  getLatestLegend() {
    const data = this.lastData;
    if (!data || !data.length) return null;
    const idx = this.cursor !== null ? Math.min(this.cursor, data.length - 1) : data.length - 1;
    const c = data[idx];
    return {
      price: c[4],
      avg: c[6],
      volume: Math.round(c[5]),
      ma5: movingAverage(data, idx, 5),
      ma10: movingAverage(data, idx, 10),
      ma20: movingAverage(data, idx, 20),
    };
  }

  onPointerMove(ev) {
    if (!this.frame || !this.lastData.length) return;
    const rect = this.getBoundingClientRect();
    const x = ev.clientX - rect.left;
    const f = this.frame;
    const d = this.lastData;
    const intraday = this.period === 'intraday';
    const step = BODIES[this.period] + 2;
    const raw = intraday
      ? Math.round(((x - PAD.left) / f.plotW) * f.span)
      : f.first + Math.floor((x - PAD.left) / step);
    const i = Math.max(f.first, Math.min(d.length - 1, raw));
    this.cursor = i;
    this.updateCrosshair(i);
    const legend = this.getLatestLegend();
    if (legend) notifyChartLegend(legend);
  }

  onPointerLeave() {
    if (this.cursor === null) return;
    this.cursor = null;
    this.crosshair.classList.remove('is-visible');
    const legend = this.getLatestLegend();
    if (legend) notifyChartLegend(legend);
  }

  updateCrosshair(i) {
    const stock = marketStore.stocks.get(this.code);
    const f = this.frame;
    const d = this.lastData;
    if (!stock || !f || !d.length || i >= d.length) return;

    const c = d[i];
    const intraday = this.period === 'intraday';
    const step = BODIES[this.period] + 2;
    const cxPos = intraday
      ? PAD.left + (i / f.span) * f.plotW
      : PAD.left + (i - f.first) * step + step / 2;
    const cyPos = PAD.top + ((f.hi - c[4]) / (f.hi - f.lo || 1)) * f.mainH;

    this.vline.style.transform = `translate3d(${cxPos}px, 0, 0)`;
    this.hline.style.transform = `translate3d(0, ${cyPos}px, 0)`;
    this.dot.style.transform = `translate3d(${cxPos}px, ${cyPos}px, 0)`;

    const readoutLeft = cxPos > this.cssW / 2 ? Math.max(4, cxPos - 156) : Math.min(this.cssW - 152, cxPos + 10);
    this.readout.style.transform = `translate3d(${readoutLeft}px, 0, 0)`;

    const prevC = stock.q.prevClose;
    const pct = ((c[4] - prevC) / prevC) * 100;
    const p = (v) => formatPrice(v, stock.tick);

    const labels = labelsFor(marketStore.language);
    this.readoutTime.textContent = labelOf(c, this.period, labels);
    this.readoutPrice.textContent = p(c[4]);
    this.readoutPct.textContent = `${formatSigned(pct)}%`;
    this.readoutPct.style.color = toneOf(c[4] - prevC, marketStore.theme);

    if (intraday) {
      this.readoutSub.textContent = `${labels.average} ${p(c[6])} · ${labels.volume} ${formatCompact(c[5])}`;
    } else {
      this.readoutSub.textContent = `${labels.open} ${p(c[1])} ${labels.high} ${p(c[2])}\n${labels.low} ${p(c[3])} ${labels.volumeShort} ${formatCompact(c[5])}`;
    }

    this.crosshair.classList.add('is-visible');
  }

  ensureSize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = this.clientWidth || 320;
    const h = this.clientHeight || 216;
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
    if (!stock || !stock.minutes.length) return false;

    const { width, height } = this.ensureSize();
    const cx = this.cx;
    const theme = marketStore.theme;
    const intraday = this.period === 'intraday';
    const d = mergeCandles(stock, this.period);
    this.lastData = d;
    if (!d.length) return false;

    const plotW = Math.max(40, width - PAD.left - PAD.right);
    const step = BODIES[this.period] + 2;
    const span = Math.min(SESSION, Math.ceil(Math.max(60, d.length) * 1.06));
    const count = intraday ? span : Math.max(1, Math.floor(plotW / step));
    const first = intraday ? 0 : Math.max(0, d.length - count);
    const end = Math.min(d.length, first + count);
    if (end <= first) return false;

    const volH = 40;
    const mainH = Math.max(40, height - PAD.top - PAD.bottom - volH - 12);
    const volTop = PAD.top + mainH + 12;
    const prevC = stock.q.prevClose;

    let lo = intraday ? prevC : Infinity;
    let hi = intraday ? prevC : -Infinity;
    for (let i = first; i < end; i++) {
      if (d[i][3] < lo) lo = d[i][3];
      if (d[i][2] > hi) hi = d[i][2];
    }
    const margin = (hi - lo) * 0.08 || hi * 0.01;
    const range = intraday ? { lo: lo - margin, hi: hi + margin } : this.scale.fit(lo - margin, hi + margin);

    const f = { first, count, span, lo: range.lo, hi: range.hi, mainH, volTop, volH, plotW };
    this.frame = f;

    const Y = (v) => PAD.top + ((f.hi - v) / (f.hi - f.lo || 1)) * mainH;
    const X = (i) =>
      intraday ? PAD.left + (i / span) * plotW : PAD.left + (i - first) * step + step / 2;
    const p = (v) => formatPrice(v, stock.tick);

    cx.clearRect(0, 0, width, height);

    cx.font = '11px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
    cx.textBaseline = 'middle';
    cx.lineWidth = 1;
    for (let k = 0; k <= 4; k++) {
      const v = f.hi - ((f.hi - f.lo) * k) / 4;
      const y = Y(v);
      cx.strokeStyle = theme.grid;
      cx.beginPath();
      cx.moveTo(PAD.left, y);
      cx.lineTo(PAD.left + plotW, y);
      cx.stroke();
      cx.fillStyle = theme.faint;
      cx.textAlign = 'right';
      cx.fillText(intraday ? `${formatSigned(((v - prevC) / prevC) * 100)}%` : p(v), width, y);
    }

    cx.strokeStyle = theme.grid;
    cx.beginPath();
    cx.moveTo(PAD.left, volTop + volH);
    cx.lineTo(PAD.left + plotW, volTop + volH);
    cx.stroke();

    if (intraday) {
      const nowX = X(d.length - 1);
      const last = d[d.length - 1][4];
      const tone = toneOf(last - prevC, theme);
      dashed(cx, PAD.left, PAD.left + plotW, Y(prevC), theme.faint);

      const fill = cx.createLinearGradient(0, PAD.top, 0, PAD.top + mainH);
      fill.addColorStop(0, alpha(tone, 0.26));
      fill.addColorStop(1, alpha(tone, 0));
      cx.beginPath();
      cx.moveTo(X(0), PAD.top + mainH);
      for (let i = 0; i < d.length; i++) cx.lineTo(X(i), Y(d[i][4]));
      cx.lineTo(nowX, PAD.top + mainH);
      cx.closePath();
      cx.fillStyle = fill;
      cx.fill();

      cx.lineJoin = 'round';
      cx.beginPath();
      cx.moveTo(X(0), Y(d[0][4]));
      for (let i = 1; i < d.length; i++) cx.lineTo(X(i), Y(d[i][4]));
      cx.strokeStyle = tone;
      cx.lineWidth = 1.5;
      cx.stroke();

      cx.beginPath();
      cx.moveTo(X(0), Y(d[0][6]));
      for (let i = 1; i < d.length; i++) cx.lineTo(X(i), Y(d[i][6]));
      cx.strokeStyle = theme.warn;
      cx.lineWidth = 1.1;
      cx.stroke();

      const vw = Math.max(1, plotW / span - 0.8);
      let vmax = 0;
      for (let i = 0; i < d.length; i++) {
        if (d[i][5] > vmax) vmax = d[i][5];
      }
      for (let i = 0; i < d.length; i++) {
        const c = d[i];
        const vh = (c[5] / (vmax || 1)) * volH;
        cx.fillStyle = alpha(c[4] >= c[1] ? theme.up : theme.down, 0.6);
        cx.fillRect(X(i) - vw / 2, volTop + volH - vh, vw, vh);
      }

      const ly = Y(last);
      cx.fillStyle = tone;
      cx.beginPath();
      cx.arc(nowX, ly, 3, 0, Math.PI * 2);
      cx.fill();

      this.liveRing.style.display = 'block';
      this.liveRing.style.backgroundColor = tone;
      this.liveRing.style.left = `${nowX - 13}px`;
      this.liveRing.style.top = `${ly - 13}px`;

      cx.fillStyle = theme.faint;
      cx.textBaseline = 'top';
      for (const [k, align] of [
        [0, 'left'],
        [0.5, 'center'],
        [1, 'right'],
      ]) {
        cx.textAlign = align;
        cx.fillText(formatTime(OPEN + Math.round(k * span) * 60, false), PAD.left + k * plotW, volTop + volH + 5);
      }
    } else {
      this.liveRing.style.display = 'none';
      const body = BODIES[this.period];
      let vmax = 0;
      for (let i = first; i < end; i++) {
        if (d[i][5] > vmax) vmax = d[i][5];
      }
      for (let i = first; i < end; i++) {
        const c = d[i];
        const x = X(i);
        const isUp = c[4] >= c[1];
        const color = isUp ? theme.up : theme.down;
        cx.strokeStyle = color;
        cx.lineWidth = 1;
        cx.beginPath();
        cx.moveTo(x, Y(c[2]));
        cx.lineTo(x, Y(c[3]));
        cx.stroke();

        const top = Y(Math.max(c[1], c[4]));
        const h = Math.max(1, Y(Math.min(c[1], c[4])) - top);
        cx.fillStyle = isUp ? theme.inset : color;
        cx.fillRect(x - body / 2, top, body, h);
        if (isUp) {
          cx.strokeRect(x - body / 2 + 0.5, top + 0.5, body - 1, Math.max(0, h - 1));
        }
        const vh = (c[5] / (vmax || 1)) * volH;
        cx.fillStyle = alpha(color, 0.5);
        cx.fillRect(x - body / 2, volTop + volH - vh, body, vh);
      }

      const avgs = [
        { n: 5, color: theme.accent },
        { n: 10, color: theme.info },
        { n: 20, color: theme.warn },
      ];
      cx.lineWidth = 1.2;
      cx.lineJoin = 'round';
      for (let a = 0; a < avgs.length; a++) {
        cx.strokeStyle = avgs[a].color;
        cx.beginPath();
        let started = false;
        for (let i = first; i < end; i++) {
          const v = movingAverage(d, i, avgs[a].n);
          if (v === null) continue;
          if (started) cx.lineTo(X(i), Y(v));
          else cx.moveTo(X(i), Y(v));
          started = true;
        }
        cx.stroke();
      }

      cx.fillStyle = theme.faint;
      cx.textBaseline = 'top';
      const n = end - first;
      for (const [k, align] of [
        [0, 'left'],
        [Math.floor(n / 2), 'center'],
        [n - 1, 'right'],
      ]) {
        cx.textAlign = align;
        const lx = Math.min(PAD.left + plotW, Math.max(PAD.left, X(first + k)));
        cx.fillText(labelOf(d[first + k], this.period, labelsFor(marketStore.language)), lx, volTop + volH + 5);
      }
    }

    const lastC = d[d.length - 1];
    const lastVal = lastC[4];
    const ly = Math.max(PAD.top + 8, Math.min(PAD.top + mainH - 8, Y(lastVal)));
    const pillTone = toneOf(intraday ? lastVal - prevC : lastVal - lastC[1], theme);
    if (!intraday) {
      dashed(cx, PAD.left, PAD.left + plotW, ly, alpha(pillTone, 0.7), [3, 3]);
    }
    cx.fillStyle = pillTone;
    cx.beginPath();
    cx.roundRect(PAD.left + plotW + 2, ly - 9, PAD.right - 2, 18, 5);
    cx.fill();
    cx.fillStyle = theme.inset;
    cx.textAlign = 'right';
    cx.textBaseline = 'middle';
    cx.font = '600 11px -apple-system, BlinkMacSystemFont, system-ui, sans-serif';
    cx.fillText(p(lastVal), width - 4, ly);

    if (this.cursor !== null) {
      this.updateCrosshair(Math.min(this.cursor, d.length - 1));
    }

    return false;
  }
}

export function registerChartElement() {
  if (!customElements.get('stock-chart')) {
    customElements.define('stock-chart', StockChartElement);
  }
}
