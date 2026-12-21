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
- **Language Support**: Korean / English toggle in the header (`EN` ⇄ `KO`). The initial language follows the saved choice in `localStorage`, then the browser language; the choice is synchronized to Elm views, `<html lang>`, the document title, and all Canvas labels. Translations live in `Presentation/Translations/` (`Catalog.elm`, `English.elm`, `Korean.elm`).

## Architecture

### Backend workspace (Stack multi-package)

The backend is a Stack workspace whose packages depend inward only:
`domain ← application ← {persistence, security, runtime, web} ← apps/backend`.

| Package | Path | Depends on | Responsibility |
|---|---|---|---|
| `stocks-domain` | `packages/domain` | `base`, `containers`, `text`, `vector` | Pure domain model; no `IO` |
| `stocks-application` | `packages/application` | domain | DCI contexts, role ports, pure application state machines |
| `stocks-concurrency` | `packages/concurrency` | `base` | Shared `trySync` helper for adapters |
| `stocks-persistence` | `packages/persistence` | domain, application | SQLite adapters for the archive, reader and identity, user and order roles |
| `stocks-security` | `packages/security` | domain, application | PBKDF2-HMAC-SHA256 password hasher, UUID token issuer |
| `stocks-runtime` | `packages/runtime` | domain, application | Market supervisor, broadcast hub and the market viewing port |
| `stocks-web` | `packages/web` | domain, application | WAI router, JSON/SSE codec, cookie sessions |
| `warp-t04-stocks` | `apps/backend` | all of the above | Composition root (`Bootstrap`), config, stats reporter, `Main` |

**Design approach**

- **Domain-Driven Design**: the domain is split into bounded contexts, `Domain.Market.*`, `Domain.Identity.*` and `Domain.Trading.*`, with a small `Domain.SharedKernel` (`UserId`). Value objects replace primitives (`UserId`, `Salt`, `PasswordHash`, `SessionToken`, `MarketActivity`, `OrderStatus`).
- **DCI (Data, Context, Interaction)**: domain types are the *Data*. Each application module is a *Context* that takes a `…Roles` record binding role players (ports such as `AccountRegistry`, `PasswordHasher`, `OrderLedger`, `MarketArchive`, `MarketFeed`, `Clock`). Its `mk…Service` function exposes the *Interactions*.
- **Functional programming**: pure cores and thin effectful shells. Adapters interpret pure transitions and perform effects only at the role boundary.
- **ADT state machines with pure transition functions**:

| Machine | Module | States | Transition |
|---|---|---|---|
| Order lifecycle | `Domain.Trading.Order` | `PendingExecution` → `Executed` / `Rejected` | `submitOrder`, `advanceOrder` |
| Registration | `Domain.Identity.Registration` | `AwaitingAccount` → `Registered` / `RegistrationRejected` | `beginRegistration`, `advanceRegistration` |
| Sign-in | `Domain.Identity.SignIn` | `AwaitingCredential` → `AwaitingVerification` → `SignedIn` / `SignInRejected` | `beginSignIn`, `advanceSignIn` |
| Market tick | `Domain.Market.Simulation` | `MarketState` (session rollover included) | `stepMarket` |
| Market runner | `Application.Market.Runner` | `Schedule = Idle \| DueAt deadline` | `stepRunner` (emits `RunnerEffect`) |
| Live view | `Application.Market.LiveView` | `AwaitingBoot \| Live \| Unavailable` | `observe` |
| SSE stream | `Application.Market.Stream` | `Connecting \| Streaming \| Ended` | `stepStream` (emits `StreamFrame`) |

**Modules**

- `packages/domain/src/Domain/`
  - `Market/`: `Types` (listing, quotes, candles, `MarketActivity`), `Random` (Mulberry32 + Box–Muller), `Simulation` (pure 50 ms `stepMarket`), `Session`, `Record` (write batches, checkpoints, restore), `Access`, `Query`, `Event`
  - `Identity/`: `Credentials` (validation and credential value objects), `Registration`, `SignIn`, `User`
  - `Trading/Order.hs`: order validation, pricing (fee `max($1, 0.03%)`) and lifecycle
- `packages/application/src/Application/`
  - `Identity/`: `Roles`, `Authentication`, `UserManagement`
  - `Trading/`: `Roles`, `OrderDesk`
  - `Market/`: `Roles`, `Access`, `Control`, `Query`, `Simulation`, `Runner`, `LiveView`, `Stream`
  - `Clock.hs`
- `packages/persistence/src/`: `Infrastructure/Database/{Connection,Schema,MarketShards,ShardedWriter,GroupCommitWriter,PreparedStatements,WalCheckpointer,Footprint}`, `Adapters/Sqlite/{MarketArchive,MarketWrites,MarketReader,MarketRows,IdentityStore,UserDirectory,OrderLedger}`
- `packages/security/src/Adapters/Security/`: `Pbkdf2Hasher`, `UuidTokenIssuer`
- `packages/runtime/src/Infrastructure/Market/`: `MarketSupervisor` (one runner thread per watched market, interpreting `Runner`), `MarketBroadcast` (bounded fan-out over `LiveView`), `MarketViewing`
- `packages/web/src/Adapters/Web/`: `AppRouter`, `JsonCodec`, `MarketStream` (interprets `Stream`), `Http`, `SessionCookie`
- `apps/backend/src/`: `Bootstrap` (wires roles to adapters), `Bootstrap/Config`, `Bootstrap/System` (clock, random seeds), `Bootstrap/StatsReporter`

**Tests** live with the package they cover:

- domain: pure unit tests
- application: contexts tested with in-memory role doubles, plus the pure machines
- persistence: SQLite integration tests
- runtime: supervisor and broadcast tests against an in-memory archive
- security: hasher and token issuer
- apps/backend: HTTP integration tests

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
| `DB_READER_COUNT` | CPU capabilities | Read-only connections in the main reader pool (each market shard gets `max 2 (DB_READER_COUNT / shards)`) |
| `DB_MARKET_SHARDS` | `clamp 1 4 (capabilities / 3)` | Market shard files, each with its own writer thread. Fixed when the database is first created; later values are ignored |
| `FRONTEND_ASSETS_DIR` | `apps/frontend/www` | Static frontend assets |
| `MARKET_AUTORUN` | `true` | Run market simulations (`false` only for tests and tooling) |
| `MARKET_IDLE_GRACE_SECONDS` | `30` | Keep a market running this long after its last viewer leaves |
| `STATS_INTERVAL_SECONDS` | `60` | Log a stats line every N seconds (`0` disables it) |

## Operations

- **Stats log**: every `STATS_INTERVAL_SECONDS` the server writes `stats db=…MB free=…MB wal=…MB active_markets=…` to stderr.
- **Storage growth**: about 7.5–8 KB per market-second (about 28 MB per market-hour, about 180 MB for a full trading session). Nothing is deleted except by account deletion.
- **Storage layout**: `DB_PATH` (for example `users.db`) holds accounts, sessions, orders, and the market registry. Market data lives in shard files next to it (`users.market-0.db`, `users.market-1.db`, …), and market `n` is stored in shard `n mod shards`. Every database runs its own WAL checkpointer thread, so the writers do not stop for routine checkpoints (a short blocking restart happens only when the WAL passes about 32 MB). On first start, a database that still keeps market data in the main file is moved into the shards automatically.
- **Parallel write path**: each market runner steps its simulation and encodes its SQL rows on its own thread. The batch is then committed by its shard's group-commit writer, which reuses prepared statements, so shards commit in parallel instead of queuing behind one writer.
- **Capacity** (Apple Silicon laptop, 12 cores, file database, 4 shards): the persistence path sustains about 11,000 market ticks per second, so about 500 concurrently watched markets keep the 20 ticks/s target. Beyond that every market slows down evenly instead of failing (600 markets ran at about 18 ticks/s). With a single shard the same machine sustains about 5,000 ticks per second.
- **Benchmark**: `BENCH_SHARDS=4 stack bench stocks-persistence` drives `BENCH_MARKETS` markets (default 200) as fast as possible for `BENCH_SECONDS` (default 10) against `BENCH_SHARDS` shards (default 1) and prints the committed batches per second.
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
