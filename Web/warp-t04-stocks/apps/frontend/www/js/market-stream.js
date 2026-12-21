import { normalizeLanguage } from './canvas/labels.js';
import { BLOCK, readThemeColors } from './canvas/math.js';
import { ensureTick, getFps, markAllDirty, markDirty, setFrameFlushCallback } from './canvas/scheduler.js';

const sparklinesByCode = new Map();
const chartElements = new Set();
const depthElements = new Set();
const tapeElements = new Set();
const rangesElements = new Set();

export const marketStore = {
  subscriberId: null,
  sessionNo: 1,
  owner: 'guest',
  running: true,
  clock: 36720,
  ticks: 0,
  composite: 4120.55,
  focused: 'ORBX',
  stocks: new Map(),
  book: { bids: [], asks: [] },
  trades: [],
  flow: { buy: [0, 0, 0, 0], sell: [0, 0, 0, 0] },
  theme: readThemeColors(),
  language: 'en',
  historyLoaded: new Set(),
  dayBoundsByCode: new Map(),
};

let eventSource = null;
let streamGeneration = 0;
let snapshotRequest = 0;
let bufferedTicks = null;
let reconnectAttempts = 0;
let reconnectTimer = 0;
let elmPorts = null;
let pendingElmFrame = null;
let pendingChangedQuotes = new Map();
let pendingTradeSummary = null;
let pendingDayBounds = null;

export function attachSparkline(code, el) {
  sparklinesByCode.set(code, el);
  markDirty(el);
}

export function detachSparkline(code, el) {
  if (sparklinesByCode.get(code) === el) {
    sparklinesByCode.delete(code);
  }
}

export function attachChart(el) {
  chartElements.add(el);
  markDirty(el);
}

export function detachChart(el) {
  chartElements.delete(el);
}

export function attachDepth(el) {
  depthElements.add(el);
  markDirty(el);
}

export function detachDepth(el) {
  depthElements.delete(el);
}

export function attachTape(el) {
  tapeElements.add(el);
  markDirty(el);
}

export function detachTape(el) {
  tapeElements.delete(el);
}

export function attachRanges(el) {
  rangesElements.add(el);
  markDirty(el);
}

export function detachRanges(el) {
  rangesElements.delete(el);
}

export function refreshThemeColors() {
  marketStore.theme = readThemeColors();
  markAllDirty();
}

export function setCanvasLanguage(language) {
  marketStore.language = normalizeLanguage(language);
  markAllDirty();
}

export function notifyChartLegend(legend) {
  if (elmPorts && elmPorts.onChartLegend) {
    elmPorts.onChartLegend.send(legend);
  }
}

function computeTradeSummary(trades) {
  let buys = 0;
  let sells = 0;
  let blocks = 0;
  for (let i = 0; i < trades.length; i++) {
    const tr = trades[i];
    if (tr[4] > 0) buys += tr[3];
    else sells += tr[3];
    if (tr[3] >= BLOCK) blocks += 1;
  }
  return { buys, sells, blocks };
}

function computeDayBounds(days) {
  if (!days || days.length === 0) return null;
  let low120 = Infinity;
  let high120 = -Infinity;
  for (let i = 0; i < days.length; i++) {
    const d = days[i];
    if (d[3] < low120) low120 = d[3];
    if (d[2] > high120) high120 = d[2];
  }
  return { low120, high120 };
}

export async function loadHistoryFor(code) {
  const stock = marketStore.stocks.get(code);
  if (!stock) return;
  if (marketStore.historyLoaded.has(code)) {
    const cachedBounds = marketStore.dayBoundsByCode.get(code);
    if (cachedBounds) {
      pendingDayBounds = cachedBounds;
      ensureTick();
    }
    return;
  }
  try {
    const res = await fetch(`/api/stocks/${encodeURIComponent(code)}/history`);
    if (!res.ok) return;
    const data = await res.json();
    stock.days = data.days || [];
    if (Array.isArray(data.minutes) && data.minutes.length > stock.minutes.length) {
      stock.minutes = data.minutes;
    }
    marketStore.historyLoaded.add(code);
    const bounds = computeDayBounds(stock.days);
    if (bounds) {
      marketStore.dayBoundsByCode.set(code, bounds);
      if (marketStore.focused === code) {
        pendingDayBounds = bounds;
        ensureTick();
      }
    }
    for (const el of chartElements) markDirty(el);
    for (const el of rangesElements) markDirty(el);
  } catch (_) {}
}

function flushPendingElmFrame(_, fps) {
  if (!elmPorts || !elmPorts.onMarketFrame) return;
  if (!pendingElmFrame && !pendingDayBounds) return;

  const base = pendingElmFrame || {
    clock: marketStore.clock,
    ticks: marketStore.ticks,
    composite: marketStore.composite,
    book: null,
    pulse: null,
  };

  let legend = null;
  for (const el of chartElements) {
    if (typeof el.getLatestLegend === 'function') {
      legend = el.getLatestLegend();
      break;
    }
  }

  const payload = {
    clock: base.clock,
    ticks: base.ticks,
    composite: base.composite,
    quotes: Array.from(pendingChangedQuotes.entries()),
    book: base.book,
    tradeSummary: pendingTradeSummary,
    pulse: base.pulse,
    fps,
    dayBounds: pendingDayBounds,
    chartLegend: legend,
  };

  pendingElmFrame = null;
  pendingChangedQuotes.clear();
  pendingTradeSummary = null;
  pendingDayBounds = null;

  elmPorts.onMarketFrame.send(payload);
}

export function bindElmPorts(ports) {
  elmPorts = ports;
  setFrameFlushCallback(flushPendingElmFrame);
}

const EMPTY_BOOK = { bids: [], asks: [] };
const EMPTY_FLOW = { buy: [0, 0, 0, 0], sell: [0, 0, 0, 0] };
const SNAPSHOT_RETRY_MS = 1000;
const MAX_RECONNECT_DELAY_MS = 30000;

export function connectMarketStream(initialFocus) {
  if (eventSource) {
    eventSource.close();
    eventSource = null;
  }
  window.clearTimeout(reconnectTimer);
  const generation = ++streamGeneration;
  marketStore.subscriberId = null;
  marketStore.focused = initialFocus || marketStore.focused || 'ORBX';
  bufferedTicks = [];

  const url = `/api/market/stream?focus=${encodeURIComponent(marketStore.focused)}`;
  const source = new EventSource(url);
  eventSource = source;

  source.addEventListener('hello', (ev) => {
    const data = JSON.parse(ev.data);
    marketStore.subscriberId = data.subscriberId;
    reconnectAttempts = 0;
    resynchronize(generation);
  });

  source.addEventListener('tick', (ev) => {
    const data = JSON.parse(ev.data);
    if (bufferedTicks) {
      bufferedTicks.push(data);
    } else {
      applyTick(data);
    }
  });

  source.addEventListener('running', (ev) => {
    applyRunning(!!JSON.parse(ev.data).running);
  });

  source.addEventListener('session', (ev) => {
    const data = JSON.parse(ev.data);
    marketStore.sessionNo = data.sessionNo;
    marketStore.historyLoaded.clear();
    marketStore.dayBoundsByCode.clear();
    resynchronize(generation);
  });

  source.addEventListener('resync', () => {
    resynchronize(generation);
  });

  source.addEventListener('unavailable', (ev) => {
    const data = JSON.parse(ev.data);
    scheduleReconnect(generation, data.retryAfterMs);
  });
}

function scheduleReconnect(generation, retryAfterMs) {
  if (generation !== streamGeneration) return;
  if (eventSource) {
    eventSource.close();
    eventSource = null;
  }
  const delay = Math.min(MAX_RECONNECT_DELAY_MS, (retryAfterMs || 2000) * 2 ** reconnectAttempts);
  reconnectAttempts += 1;
  reconnectTimer = window.setTimeout(() => {
    if (generation === streamGeneration) connectMarketStream(marketStore.focused);
  }, delay);
}

function resynchronize(generation) {
  if (generation !== streamGeneration) return;
  bufferedTicks = [];
  const request = ++snapshotRequest;
  loadMarketSnapshot(generation, request);
}

async function loadMarketSnapshot(generation, request) {
  const isCurrent = () => generation === streamGeneration && request === snapshotRequest;
  try {
    const code = marketStore.focused;
    const [snapshotRes, focusRes] = await Promise.all([
      fetch('/api/market/snapshot'),
      fetch(`/api/stocks/${encodeURIComponent(code)}/focus`),
    ]);
    if (!snapshotRes.ok) throw new Error(`snapshot ${snapshotRes.status}`);
    const snapshot = await snapshotRes.json();
    const focusView = focusRes.ok ? await focusRes.json() : null;
    if (!isCurrent()) return;
    applySnapshot(snapshot, focusView && focusView.code === marketStore.focused ? focusView : null);
    const pending = bufferedTicks || [];
    bufferedTicks = null;
    for (let i = 0; i < pending.length; i++) {
      if (pending[i].ticks > snapshot.ticks) applyTick(pending[i]);
    }
  } catch (_) {
    window.setTimeout(() => {
      if (isCurrent()) loadMarketSnapshot(generation, request);
    }, SNAPSHOT_RETRY_MS);
  }
}

function applySnapshot(snapshot, focusView) {
  marketStore.sessionNo = snapshot.sessionNo;
  marketStore.owner = snapshot.owner;
  marketStore.clock = snapshot.clock;
  marketStore.ticks = snapshot.ticks;
  marketStore.running = snapshot.running;
  marketStore.composite = snapshot.composite;
  if (focusView) applyFocusView(focusView);
  marketStore.stocks.clear();
  marketStore.historyLoaded.clear();

  const elmStocks = [];
  for (let i = 0; i < snapshot.stocks.length; i++) {
    const s = snapshot.stocks[i];
    marketStore.stocks.set(s.code, {
      code: s.code,
      name: s.name,
      sector: s.sector,
      tick: s.tick,
      q: s.q,
      minutes: s.minutes || [],
      days: [],
    });
    elmStocks.push({ code: s.code, name: s.name, sector: s.sector, tick: s.tick, q: s.q });
  }

  if (elmPorts && elmPorts.onMarketInit) {
    elmPorts.onMarketInit.send({
      owner: snapshot.owner,
      sessionNo: snapshot.sessionNo,
      clock: snapshot.clock,
      ticks: snapshot.ticks,
      running: snapshot.running,
      composite: snapshot.composite,
      focused: marketStore.focused,
      breadth: snapshot.breadth,
      sectors: snapshot.sectors,
      book: marketStore.book,
      flow: marketStore.flow,
      stocks: elmStocks,
    });
  }

  markAllDirty();
  for (const el of tapeElements) el.resetTape();
  loadHistoryFor(marketStore.focused);
}

function applyFocusView(view) {
  marketStore.book = view.book || EMPTY_BOOK;
  marketStore.flow = view.flow || EMPTY_FLOW;
  marketStore.trades = view.trades || [];
}

function newestTradeId() {
  return marketStore.trades.length > 0 ? marketStore.trades[0][0] : -1;
}

function applyTick(data) {
  marketStore.clock = data.clock;
  marketStore.ticks = data.ticks;
  marketStore.composite = data.composite;
  const forFocused = data.focused === marketStore.focused;

  let focusedChanged = false;
  const quotes = data.quotes || [];
  for (let i = 0; i < quotes.length; i++) {
    const [code, q, candle] = quotes[i];
    const stock = marketStore.stocks.get(code);
    if (!stock) continue;
    stock.q = q;
    const mins = stock.minutes;
    const lastMin = mins[mins.length - 1];
    if (lastMin && lastMin[0] === candle[0]) {
      mins[mins.length - 1] = candle;
    } else {
      mins.push(candle);
    }
    pendingChangedQuotes.set(code, q);
    const sp = sparklinesByCode.get(code);
    if (sp) sp.onQuoteUpdated(q);
    if (code === marketStore.focused) {
      focusedChanged = true;
    }
  }

  const book = forFocused ? data.book : null;
  if (book) {
    marketStore.book = book;
  }

  if (forFocused && data.trades && data.trades.length > 0) {
    const newest = newestTradeId();
    const fresh = data.trades.filter((tr) => tr[0] > newest);
    if (fresh.length > 0) {
      marketStore.trades = [...fresh, ...marketStore.trades].slice(0, 40);
      pendingTradeSummary = computeTradeSummary(marketStore.trades);
    }
  }

  if (focusedChanged) {
    for (const el of chartElements) markDirty(el);
  }

  if (data.ticks % 5 === 0) {
    for (const el of depthElements) markDirty(el);
    for (const el of tapeElements) el.onTapeTick(marketStore.trades);
  }

  const pulse = data.pulse ? { ...data.pulse, flow: forFocused ? data.pulse.flow : null } : null;
  if (pulse) {
    if (pulse.flow) {
      marketStore.flow = pulse.flow;
    }
    for (const el of rangesElements) markDirty(el);
  }

  pendingElmFrame = {
    clock: data.clock,
    ticks: data.ticks,
    composite: data.composite,
    book: book || (pendingElmFrame ? pendingElmFrame.book : null),
    pulse: pulse || (pendingElmFrame ? pendingElmFrame.pulse : null),
  };
  ensureTick();
}

function applyRunning(running) {
  marketStore.running = running;
  if (elmPorts && elmPorts.onMarketRunning) {
    elmPorts.onMarketRunning.send(running);
  }
}

async function switchStreamFocus(code) {
  const subscriberId = marketStore.subscriberId;
  try {
    if (subscriberId) {
      await fetch('/api/market/focus', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ subscriberId, code }),
      });
    }
    const res = await fetch(`/api/stocks/${encodeURIComponent(code)}/focus`);
    if (!res.ok || marketStore.focused !== code) return;
    const view = await res.json();
    if (marketStore.focused !== code) return;
    const known = new Set(marketStore.trades.map((tr) => tr[0]));
    const merged = [...marketStore.trades, ...(view.trades || []).filter((tr) => !known.has(tr[0]))];
    merged.sort((a, b) => b[0] - a[0]);
    marketStore.book = view.book || marketStore.book;
    marketStore.flow = view.flow || marketStore.flow;
    marketStore.trades = merged.slice(0, 40);
    pendingTradeSummary = computeTradeSummary(marketStore.trades);
    for (const el of depthElements) markDirty(el);
    for (const el of tapeElements) el.resetTape();
    for (const el of rangesElements) markDirty(el);
    if (elmPorts && elmPorts.onMarketFocus) {
      elmPorts.onMarketFocus.send({ focused: code, book: marketStore.book, flow: marketStore.flow });
    }
    ensureTick();
  } catch (_) {}
}

export function focusCanvasStock(code) {
  marketStore.focused = code;
  marketStore.book = EMPTY_BOOK;
  marketStore.flow = EMPTY_FLOW;
  marketStore.trades = [];
  for (const el of chartElements) el.resetScale();
  for (const el of depthElements) el.resetScale();
  for (const el of tapeElements) el.resetTape();
  for (const el of rangesElements) markDirty(el);
  loadHistoryFor(code);
  switchStreamFocus(code);
}

export function setCanvasChartPeriod(period) {
  for (const el of chartElements) {
    el.setPeriod(period);
  }
}

export function getTelemetryFps() {
  return getFps();
}
