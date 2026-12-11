# warp-t04-stocks

A real-time simulated stock market terminal inspired by the `nsh.dev/gallery` **Stocks** app, built with **Haskell (GHC2024 / Warp)**, **SQLite**, **Elm 0.19.3**, and **Canvas 2D Web Components** under strict Clean Architecture and pure/side-effect separation.

## Highlights

- **Persistent Per-User Markets (50 ms / 20× market speed)**: Every signed-in user owns one market; visitors who are not signed in share a single guest market and cannot pause it. Each market simulates 22 fictional companies across 6 sectors, 160-issue breadth, 120-day daily candles, intraday 1m/5m/15m candles, 10-level order books, a block trade tape (`≥ 8,000`), and 4-bucket trade flow. Every tick is committed to SQLite before it is streamed, sessions roll over to the next trading day at the close, and all history is kept.
- **Simulate Only While Watched**: A market runs only while at least one tab is viewing it (plus an idle grace period) and resumes from its saved state on the next visit, including after a server restart.
- **60–120 FPS Dual-Lane Frontend**:
  - **Elm 0.19.3 Control/UI Lane** (`Html.Lazy` + `Html.Keyed`) handles responsive layouts (3-pane desktop, 2-pane tablet, push mobile), filters (`All / Gainers / Losers / Active`), Order Ticket, Auth, Profile, Saved Orders, and theme switching.
  - **Canvas Fast Lane** (5 DPR-aware Custom Elements on a single `requestAnimationFrame` dirty scheduler) renders 22 sparklines with pulse rings, Intraday/Candlestick + MA5/MA10/MA20 + GPU crosshair overlay, cumulative Depth with hatched spread, sliding Time & Sales tape, and 5d–120d Ranges dumbbells.
- **SQLite Persistence & Authentication**:
  - Persisted simulated orders (`POST /api/orders`, `GET /api/orders`) linked to authenticated users (or guest session).
  - Sign up, sign in, log out (`PBKDF2-HMAC-SHA256` + `HttpOnly; SameSite=Lax` cookie sessions), profile rename & account deletion, while preserving full `/api/users` CRUD compatibility.
- **Theme Support**: System preference (`prefers-color-scheme`) with zero-FOUC initialization plus manual `Auto → Light → Dark` cycling synchronized to both CSS tokens and all Canvas elements.

## Architecture

### Backend (`apps/backend/src/`)

- **Domain (`Domain/`)** — 100% pure, no IO or framework coupling:
  - `Random.hs`: deterministic Mulberry32 PRNG and Box–Muller Gaussian sampler
  - `MarketTypes.hs`: 22-stock listing, quotes, candles, order book, trades, flow, breadth
  - `Simulation.hs`: initial 120d + intraday seed generation and pure 50 ms `stepMarket` transition, including session rollover
  - `Session.hs`: session close, daily candle roll and next-session opening rules
  - `MarketRecord.hs`: write batches, checkpoints and restore of a persisted market
  - `MarketAccess.hs`: market ownership (user or guest) and control authorization
  - `MarketQuery.hs`: query read models and input validation (intervals, codes, limits)
  - `Order.hs`: limit order validation, fee (`max($1, 0.03%)`), and buy/sell totals
  - `Auth.hs`: credential validation and PBKDF2-HMAC-SHA256 password hashing/verification
  - `UserModel.hs`: user entity
- **Application (`Application/`)**:
  - `Ports.hs`: repository, query, feed and runtime port interfaces
  - `MarketAccessService.hs`: resolves (and creates on first visit) the requester's market
  - `MarketSimulationService.hs`: boot, save-then-publish ticks, running changes
  - `MarketControlService.hs`: owner-only pause and resume
  - `MarketQueryService.hs`: validated read queries over persisted market data
  - `UserService.hs`, `AuthService.hs`, `OrderService.hs`: use-case orchestration
- **Adapters (`Adapters/`)**:
  - `Repository/MarketRepositoryAdapter.hs`, `MarketQueryAdapter.hs`, `MarketRows.hs`: market persistence and read queries
  - `Repository/UserRepositoryAdapter.hs`, `AuthRepositoryAdapter.hs`, `OrderRepositoryAdapter.hs`: SQLite port implementations
  - `Web/JsonCodec.hs`: compact JSON/SSE encoding & decoding
  - `Web/MarketStream.hs`: per-subscriber SSE stream
  - `Web/AppRouter.hs`: WAI router for SSE streaming, REST APIs, cookie auth, and static files
- **Infrastructure (`Infrastructure/`)**:
  - `Config/AppConfig.hs`: runtime configuration from environment variables
  - `Database/Connection.hs`, `Schema.hs`: SQLite writer + read-only reader pool in WAL mode, schema setup
  - `Database/GroupCommitWriter.hs`: adaptive group commit for all market writes
  - `Database/Footprint.hs`: database, free-page and WAL size measurement
  - `Market/MarketSupervisor.hs`: one runner thread per watched market, idle shutdown, failure handling
  - `Market/MarketBroadcast.hs`: per-market fan-out with bounded subscriber queues and resync
  - `Monitoring/StatsReporter.hs`: periodic runtime stats log line

### Frontend (`apps/frontend/`)

- **Elm (`src/`)**:
  - `Domain/`: `Format.elm`, `Stock.elm`, `Filter.elm`, `Ticket.elm`
  - `Application/Stocks.elm`: pure TEA `Model`, `Msg`, `Effect`, `update`
  - `Presentation/`: `AppView.elm`, `MarketStrip.elm`, `Watchlist.elm`, `Detail.elm`, `Modals.elm`
  - `Infrastructure/`: `Ports.elm`, `Api.elm`, `Effects.elm`
- **Web Assets & Canvas Adapters (`www/`)**:
  - `index.html`, `styles.css`: NSH Gallery dark/light design tokens and GPU compositor transitions
  - `js/app.js`, `js/market-stream.js`, `js/flip-list.js`: stream/snapshot synchronization, RAF Elm coalescing, Escape key handling, and FLIP row animation
  - `js/canvas/`: `scheduler.js`, `math.js`, `sparkline-el.js`, `chart-el.js`, `depth-el.js`, `tape-el.js`, `ranges-el.js`

## API Endpoints

### Market Stream & Controls

The requester's market is chosen by the session cookie: a signed-in user gets their own market, everyone else the shared guest market.

- `GET /api/market/stream?focus=ORBX` — SSE stream of the requester's market: `hello` (`subscriberId`, `ticks`), `tick` (with `id:` and the `focused` code), `running`, `session` (trading day rollover), `resync` (reload the snapshot), `unavailable` (reconnect later)
- `POST /api/market/focus` — Switch the focused symbol of one stream (`{ "subscriberId", "code" }`)
- `POST /api/market/pause` / `POST /api/market/resume` — Pause or resume your own market (`403` for the guest market)

Clients open the stream first, then load the snapshot and apply only buffered ticks newer than it.

### Market Data (SQLite)

- `GET /api/market/snapshot` — Market state, quotes and current-session minute candles
- `GET /api/market/pulses?session=&limit=` — Per-second composite, breadth and sector history
- `GET /api/market/sessions` — Trading sessions with open and close times
- `GET /api/stocks/:code/history` — Latest 120 daily candles and current-session minutes
- `GET /api/stocks/:code/candles?interval=1m&session=&limit=` — Minute candles of any session
- `GET /api/stocks/:code/candles?interval=1d&before=&limit=` — Daily candles older than `before` days ago
- `GET /api/stocks/:code/trades?before=&limit=` — Trades newest first, paged by trade id
- `GET /api/stocks/:code/focus` — Last saved order book, trade flow and recent trades

### Orders (SQLite)
- `POST /api/orders` — Validate and persist a simulated limit order
- `GET /api/orders` — List saved orders for the authenticated user (or guest session)

### Authentication & Users (SQLite)
- `POST /api/auth/register` — Create user + credentials + session cookie
- `POST /api/auth/login` — Authenticate and set session cookie
- `POST /api/auth/logout` — Delete session and clear cookie
- `GET /api/auth/me` — Return the authenticated user
- `GET / POST /api/users`, `GET / PUT / DELETE /api/users/:id` — User CRUD endpoints

## Configuration

| Variable | Default | Meaning |
|----------|---------|---------|
| `DB_PATH` | `users.db` | SQLite database file |
| `DB_READER_COUNT` | CPU capabilities | Read-only connections in the reader pool |
| `FRONTEND_ASSETS_DIR` | `apps/frontend/www` | Static frontend assets |
| `MARKET_AUTORUN` | `true` | Run market simulations (`false` only for tests and tooling) |
| `MARKET_IDLE_GRACE_SECONDS` | `30` | Keep a market running this long after its last viewer leaves |
| `STATS_INTERVAL_SECONDS` | `60` | Log a stats line every N seconds (`0` disables it) |

## Operations

- **Stats log**: every `STATS_INTERVAL_SECONDS` the server writes `stats db=…MB free=…MB wal=…MB active_markets=…` to stderr.
- **Storage growth**: about 7.5–8 KB per market-second (about 28 MB per market-hour, about 180 MB for a full trading session). Nothing is deleted except by account deletion.
- **Capacity** (Apple Silicon laptop, file database): up to about 100 concurrently watched markets keep the 20 ticks/s target (≥ 95%). Beyond that the single SQLite writer becomes the limit and every market slows down evenly (200 markets ran at about 10 ticks/s) instead of failing.
- **Failures**: if a market cannot boot or has been deleted (for example with its owner's account), its simulation stops and its viewers receive `unavailable` and reconnect with backoff.

## Prerequisites

- [Stack](https://docs.haskellstack.org/) (GHC 9.10 / LTS 24.40), `fourmolu`, `hlint`
- Node.js 22+ and npm (installs pinned Elm 0.19.3, `elm-format`, `elm-test`, and Playwright)
- Docker (optional)

## Running & Testing

Run format, lint, build, unit tests, and start the server at `http://localhost:8000`:

```bash
./scripts/run.sh
```

Run checks only without starting the server:

```bash
./scripts/run.sh --skip-run
```

Run responsive Playwright E2E tests (desktop 1440px, tablet 768px, mobile 390px):

```bash
npm run test:e2e
```

Run full-stack Warp + SQLite + per-user market + FPS integration test:

```bash
npm run test:integration
```

Build and run with Docker:

```bash
make docker-build
make docker-run
```
