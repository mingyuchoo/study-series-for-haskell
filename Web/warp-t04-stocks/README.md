# warp-t04-stocks

A real-time simulated stock market terminal inspired by the `nsh.dev/gallery` **Stocks** app, built with **Haskell (GHC2024 / Warp)**, **SQLite**, **Elm 0.19.3**, and **Canvas 2D Web Components** under strict Clean Architecture and pure/side-effect separation.

## Highlights

- **Per-Tab Independent Market Simulation (50 ms / 20× market speed)**: Each browser tab runs an isolated Haskell SSE market session with 22 fictional companies across 6 sectors, 160-issue breadth, 120-day daily candles, intraday 1m/5m/15m candles, 10-level order book, block trade tape (`≥ 8,000`), and 4-bucket trade flow.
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
  - `Simulation.hs`: initial 120d + intraday seed generation and pure 50 ms `stepMarket` transition
  - `Order.hs`: limit order validation, fee (`max($1, 0.03%)`), and buy/sell totals
  - `Auth.hs`: credential validation and PBKDF2-HMAC-SHA256 password hashing/verification
  - `UserModel.hs`: user entity
- **Application (`Application/`)**:
  - `Ports.hs`: repository port interfaces
  - `UserService.hs`, `AuthService.hs`, `OrderService.hs`: use-case orchestration
- **Adapters (`Adapters/`)**:
  - `Repository/UserRepositoryAdapter.hs`, `AuthRepositoryAdapter.hs`, `OrderRepositoryAdapter.hs`: SQLite port implementations
  - `Web/JsonCodec.hs`: compact JSON/SSE delta encoding & decoding
  - `Web/AppRouter.hs`: WAI router for SSE streaming, REST APIs, cookie auth, and static files
- **Infrastructure (`Infrastructure/`)**:
  - `Config/AppConfig.hs`: runtime configuration (`FRONTEND_ASSETS_DIR`, port, DB path)
  - `Database/Connection.hs`: `MVar Connection` SQLite handle with WAL mode and schema setup
  - `Market/SessionEngine.hs`: per-tab `STM` session registry and command queue

### Frontend (`apps/frontend/`)

- **Elm (`src/`)**:
  - `Domain/`: `Format.elm`, `Stock.elm`, `Filter.elm`, `Ticket.elm`
  - `Application/Stocks.elm`: pure TEA `Model`, `Msg`, `Effect`, `update`
  - `Presentation/`: `AppView.elm`, `MarketStrip.elm`, `Watchlist.elm`, `Detail.elm`, `Modals.elm`
  - `Infrastructure/`: `Ports.elm`, `Api.elm`, `Effects.elm`
- **Web Assets & Canvas Adapters (`www/`)**:
  - `index.html`, `styles.css`: NSH Gallery dark/light design tokens and GPU compositor transitions
  - `js/app.js`, `js/market-stream.js`, `js/flip-list.js`: SSE buffer manager, RAF Elm coalescing, Escape key handling, and FLIP row animation
  - `js/canvas/`: `scheduler.js`, `math.js`, `sparkline-el.js`, `chart-el.js`, `depth-el.js`, `tape-el.js`, `ranges-el.js`

## API Endpoints

### Market Stream & Controls
- `GET /api/market/stream?focus=ORBX` — Per-tab independent SSE stream (`init`, `tick`, `focus`, `running`)
- `POST /api/market/focus` — Switch focused symbol for a tab (`{ "sessionId", "code" }`)
- `POST /api/market/pause` / `POST /api/market/resume` — Pause or resume a tab's market simulation
- `GET /api/stocks/:code/history?sessionId=...` — Fetch 120d daily candles and intraday minutes

### Orders (SQLite)
- `POST /api/orders` — Validate and persist a simulated limit order
- `GET /api/orders` — List saved orders for the authenticated user (or guest session)

### Authentication & Users (SQLite)
- `POST /api/auth/register` — Create user + credentials + session cookie
- `POST /api/auth/login` — Authenticate and set session cookie
- `POST /api/auth/logout` — Delete session and clear cookie
- `GET /api/auth/me` — Return the authenticated user
- `GET / POST /api/users`, `GET / PUT / DELETE /api/users/:id` — User CRUD endpoints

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

Run full-stack Warp + SQLite + multi-tab SSE + FPS integration test:

```bash
npm run test:integration
```

Build and run with Docker:

```bash
make docker-build
make docker-run
```
