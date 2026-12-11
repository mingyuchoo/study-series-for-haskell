import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { extname, normalize } from 'node:path';

const mimeTypes = new Map([
  ['.html', 'text/html; charset=utf-8'],
  ['.css', 'text/css; charset=utf-8'],
  ['.js', 'application/javascript; charset=utf-8'],
]);

const fixtureStocks = [
  ['ORBX', 'Orbex Freight', 'industry', 48.2, 48.85],
  ['KLPW', 'Kelpwise Foods', 'consumer', 21.35, 21.1],
  ['VLTG', 'Voltgrid Energy', 'energy', 112.6, 113.9],
  ['LUMO', 'Lumora Optics', 'tech', 236.4, 239.2],
  ['NVSM', 'Novasem Devices', 'tech', 412.3, 408.5],
  ['FRNH', 'Fernhollow Pharma', 'health', 91.05, 92.4],
  ['MNTP', 'Mintpath Payments', 'finance', 73.15, 72.6],
];

function buildMinutes(prevClose, last) {
  const out = [];
  for (let i = 0; i < 42; i++) {
    const t = 34200 + i * 60;
    const p = prevClose + ((last - prevClose) * i) / 41;
    out.push([t, p - 0.1, p + 0.15, p - 0.15, p, 4200 + i * 50, (prevClose + p) / 2]);
  }
  return out;
}

function buildDays(prevClose) {
  const out = [];
  for (let i = 120; i >= 1; i--) {
    const c = prevClose * (0.95 + ((120 - i) / 120) * 0.05);
    out.push([i, c - 0.3, c + 0.6, c - 0.5, c, 3500000, c]);
  }
  return out;
}

function buildBook(mid, tick) {
  const bids = [];
  const asks = [];
  for (let i = 0; i < 10; i++) {
    bids.push([Number((mid - (i + 1) * tick).toFixed(2)), 1200 + i * 300]);
    asks.push([Number((mid + i * tick).toFixed(2)), 1100 + i * 250]);
  }
  return { bids, asks };
}

function buildInitPayload(focusCode) {
  const stocks = fixtureStocks.map(([code, name, sector, prevClose, last]) => ({
    code,
    name,
    sector,
    tick: 0.01,
    q: {
      last,
      open: prevClose,
      high: Math.max(prevClose, last) + 0.4,
      low: Math.min(prevClose, last) - 0.3,
      prevClose,
      volume: 185000,
      turnover: 185000 * last,
      dir: last >= prevClose ? 1 : -1,
      changedAt: 1,
    },
    minutes: buildMinutes(prevClose, last),
  }));
  const focused = stocks.find((s) => s.code === focusCode) || stocks[0];
  return {
    sessionId: 'e2e-session',
    clock: 36720,
    ticks: 1,
    running: true,
    composite: 4135.2,
    focused: focused.code,
    breadth: { up: 92, down: 60, flat: 8 },
    sectors: [
      { id: 'tech', label: 'Technology', change: 0.85 },
      { id: 'health', label: 'Health', change: 0.42 },
      { id: 'finance', label: 'Finance', change: -0.31 },
      { id: 'consumer', label: 'Consumer', change: -0.18 },
      { id: 'industry', label: 'Industrials', change: 0.64 },
      { id: 'energy', label: 'Energy', change: 0.51 },
    ],
    book: buildBook(focused.q.last, focused.tick),
    flow: { buy: [42000, 38000, 29000, 18000], sell: [36000, 31000, 21000, 12000] },
    trades: [[1, 36720, focused.q.last, 9200, 1]],
    stocks,
  };
}

let mockOrders = [];
let nextOrderId = 1;
let mockUser = null;

function readJson(request) {
  return new Promise((resolve) => {
    let raw = '';
    request.on('data', (chunk) => { raw += chunk; });
    request.on('end', () => {
      try { resolve(JSON.parse(raw || '{}')); } catch { resolve({}); }
    });
  });
}

createServer(async (request, response) => {
  const url = new URL(request.url, 'http://localhost');
  const pathname = url.pathname;

  if (pathname === '/api/market/stream') {
    const focus = url.searchParams.get('focus') || 'ORBX';
    response.writeHead(200, {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-cache',
      Connection: 'keep-alive',
    });
    const init = buildInitPayload(focus);
    response.write(`event: init\ndata: ${JSON.stringify(init)}\n\n`);
    const timer = setInterval(() => {
      const s = init.stocks[0];
      s.q.last = Number((s.q.last + 0.01).toFixed(2));
      s.q.changedAt += 1;
      init.ticks += 1;
      init.clock += 1;
      const tick = {
        clock: init.clock,
        ticks: init.ticks,
        composite: init.composite + 0.12,
        quotes: [[s.code, s.q, [36720, s.q.open, s.q.high, s.q.low, s.q.last, 4400, s.q.last]]],
        book: buildBook(s.q.last, s.tick),
        trades: [[init.ticks + 10, init.clock, s.q.last, 500, 1]],
        pulse: null,
      };
      response.write(`event: tick\ndata: ${JSON.stringify(tick)}\n\n`);
    }, 100);
    request.on('close', () => clearInterval(timer));
    return;
  }

  if (pathname.startsWith('/api/stocks/') && pathname.endsWith('/history')) {
    const code = pathname.split('/')[3];
    const row = fixtureStocks.find((s) => s[0] === code) || fixtureStocks[0];
    response.writeHead(200, { 'Content-Type': 'application/json' });
    response.end(JSON.stringify({ code: row[0], days: buildDays(row[3]), minutes: buildMinutes(row[3], row[4]) }));
    return;
  }

  if (pathname === '/api/market/focus' || pathname === '/api/market/pause' || pathname === '/api/market/resume') {
    await readJson(request);
    response.writeHead(204).end();
    return;
  }

  if (pathname === '/api/auth/me') {
    if (mockUser) {
      response.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ user: mockUser }));
    } else {
      response.writeHead(401, { 'Content-Type': 'application/json' }).end(JSON.stringify({ error: 'Unauthorized' }));
    }
    return;
  }

  if (pathname === '/api/auth/register' || pathname === '/api/auth/login') {
    const body = await readJson(request);
    mockUser = { id: 1, name: body.name || 'Trader', email: body.email || 'trader@example.com' };
    response.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ user: mockUser }));
    return;
  }

  if (pathname === '/api/auth/logout') {
    mockUser = null;
    response.writeHead(204).end();
    return;
  }

  if (pathname.startsWith('/api/users/')) {
    if (request.method === 'PUT') {
      const body = await readJson(request);
      if (mockUser) mockUser = { ...mockUser, name: body.name };
      response.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ id: 1, name: body.name }));
      return;
    }
    if (request.method === 'DELETE') {
      mockUser = null;
      response.writeHead(204).end();
      return;
    }
  }

  if (pathname === '/api/orders' && request.method === 'GET') {
    response.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(mockOrders));
    return;
  }

  if (pathname === '/api/orders' && request.method === 'POST') {
    const body = await readJson(request);
    const cost = body.limitPrice * body.quantity;
    const fee = Math.max(1, cost * 0.0003);
    const saved = {
      id: nextOrderId++,
      code: body.code,
      side: body.side,
      limitPrice: body.limitPrice,
      quantity: body.quantity,
      estimatedCost: cost,
      fee,
      totalAmount: body.side === 'buy' ? cost + fee : cost - fee,
      status: 'filled',
      createdAt: '2026-12-11T10:12:00Z',
    };
    mockOrders = [saved, ...mockOrders];
    response.writeHead(201, { 'Content-Type': 'application/json' }).end(JSON.stringify(saved));
    return;
  }

  const rel = pathname === '/' ? '/index.html' : normalize(pathname);
  if (rel.includes('..')) {
    response.writeHead(400).end();
    return;
  }
  const mime = mimeTypes.get(extname(rel));
  if (!mime) {
    response.writeHead(404).end();
    return;
  }
  try {
    const body = await readFile(new URL(`../../apps/frontend/www${rel}`, import.meta.url));
    response.writeHead(200, { 'Content-Type': mime }).end(body);
  } catch {
    response.writeHead(404).end();
  }
}).listen(4173, '127.0.0.1');
