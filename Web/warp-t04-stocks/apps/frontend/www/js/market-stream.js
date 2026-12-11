import { BLOCK, readThemeColors } from './canvas/math.js';
import { ensureTick, getFps, markAllDirty, markDirty, setFrameFlushCallback } from './canvas/scheduler.js';

const sparklinesByCode = new Map();
const chartElements = new Set();
const depthElements = new Set();
const tapeElements = new Set();
const rangesElements = new Set();

export const marketStore = {
  sessionId: null,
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
  historyLoaded: new Set(),
  dayBoundsByCode: new Map(),
};

let eventSource = null;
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
  const sidParam = marketStore.sessionId ? `?sessionId=${encodeURIComponent(marketStore.sessionId)}` : '';
  try {
    const res = await fetch(`/api/stocks/${encodeURIComponent(code)}/history${sidParam}`);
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

export function connectMarketStream(initialFocus) {
  if (eventSource) {
    eventSource.close();
    eventSource = null;
  }

  const url = `/api/market/stream?focus=${encodeURIComponent(initialFocus || 'ORBX')}`;
  eventSource = new EventSource(url);

  eventSource.addEventListener('init', (ev) => {
    const data = JSON.parse(ev.data);
    marketStore.sessionId = data.sessionId;
    marketStore.clock = data.clock;
    marketStore.ticks = data.ticks;
    marketStore.running = data.running;
    marketStore.composite = data.composite;
    marketStore.focused = data.focused || 'ORBX';
    marketStore.book = data.book || { bids: [], asks: [] };
    marketStore.flow = data.flow || { buy: [0, 0, 0, 0], sell: [0, 0, 0, 0] };
    marketStore.trades = data.trades || [];
    marketStore.stocks.clear();
    marketStore.historyLoaded.clear();

    const elmStocks = [];
    for (let i = 0; i < data.stocks.length; i++) {
      const s = data.stocks[i];
      marketStore.stocks.set(s.code, {
        code: s.code,
        name: s.name,
        sector: s.sector,
        tick: s.tick,
        q: s.q,
        minutes: s.minutes || [],
        days: [],
      });
      elmStocks.push({
        code: s.code,
        name: s.name,
        sector: s.sector,
        tick: s.tick,
        q: s.q,
      });
    }

    if (elmPorts && elmPorts.onMarketInit) {
      elmPorts.onMarketInit.send({
        sessionId: data.sessionId,
        clock: data.clock,
        ticks: data.ticks,
        running: data.running,
        composite: data.composite,
        focused: marketStore.focused,
        breadth: data.breadth,
        sectors: data.sectors,
        book: marketStore.book,
        flow: marketStore.flow,
        stocks: elmStocks,
      });
    }

    markAllDirty();
    loadHistoryFor(marketStore.focused);
  });

  eventSource.addEventListener('tick', (ev) => {
    const data = JSON.parse(ev.data);
    marketStore.clock = data.clock;
    marketStore.ticks = data.ticks;
    marketStore.composite = data.composite;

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

    if (data.book) {
      marketStore.book = data.book;
    }

    if (data.trades && data.trades.length > 0) {
      marketStore.trades = [...data.trades, ...marketStore.trades].slice(0, 40);
      pendingTradeSummary = computeTradeSummary(marketStore.trades);
    }

    if (focusedChanged) {
      for (const el of chartElements) markDirty(el);
    }

    if (data.ticks % 5 === 0) {
      for (const el of depthElements) markDirty(el);
      for (const el of tapeElements) el.onTapeTick(marketStore.trades);
    }

    if (data.pulse) {
      if (data.pulse.flow) {
        marketStore.flow = data.pulse.flow;
      }
      for (const el of rangesElements) markDirty(el);
    }

    pendingElmFrame = {
      clock: data.clock,
      ticks: data.ticks,
      composite: data.composite,
      book: data.book || (pendingElmFrame ? pendingElmFrame.book : null),
      pulse: data.pulse || (pendingElmFrame ? pendingElmFrame.pulse : null),
    };
    ensureTick();
  });

  eventSource.addEventListener('focus', (ev) => {
    const data = JSON.parse(ev.data);
    marketStore.focused = data.focused || marketStore.focused;
    marketStore.book = data.book || { bids: [], asks: [] };
    marketStore.flow = data.flow || { buy: [0, 0, 0, 0], sell: [0, 0, 0, 0] };
    marketStore.trades = data.trades || [];

    for (const el of chartElements) el.resetScale();
    for (const el of depthElements) el.resetScale();
    for (const el of tapeElements) el.resetTape();
    for (const el of rangesElements) markDirty(el);

    if (elmPorts && elmPorts.onMarketFocus) {
      elmPorts.onMarketFocus.send({
        focused: marketStore.focused,
        book: marketStore.book,
        flow: marketStore.flow,
      });
    }

    loadHistoryFor(marketStore.focused);
  });

  eventSource.addEventListener('running', (ev) => {
    const data = JSON.parse(ev.data);
    marketStore.running = !!data.running;
    if (elmPorts && elmPorts.onMarketRunning) {
      elmPorts.onMarketRunning.send(marketStore.running);
    }
  });
}

export function focusCanvasStock(code) {
  marketStore.focused = code;
  for (const el of chartElements) el.resetScale();
  for (const el of depthElements) el.resetScale();
  for (const el of tapeElements) el.resetTape();
  for (const el of rangesElements) markDirty(el);
  loadHistoryFor(code);
}

export function setCanvasChartPeriod(period) {
  for (const el of chartElements) {
    el.setPeriod(period);
  }
}

export function getTelemetryFps() {
  return getFps();
}
