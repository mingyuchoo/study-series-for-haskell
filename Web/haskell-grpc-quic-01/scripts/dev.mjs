// 개발 서버: http://localhost:5173 에서 화면을 제공하고, Elm 코드를 고치면 다시 컴파일해 새로고침합니다.
// 브라우저 대신 alice 인증서로 mTLS를 수행합니다. 로컬 개발에서만 사용하세요.
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, watch } from "node:fs";
import { createServer } from "node:http";
import { extname, join, resolve } from "node:path";
import { connectMtls } from "./chrome.mjs";

const PORT = 5173;
const HOSTS = [`localhost:${PORT}`, `127.0.0.1:${PORT}`];
const SERVICE = "/taskboard.v1.TaskService/";
const frontend = resolve(import.meta.dirname, "../frontend");
const statics = join(frontend, "static");
const script = join(frontend, "elm-stuff/dev/elm.js");
const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
};
const RELOAD = `<script>new EventSource("/@reload").onmessage = () => location.reload()</script>`;

// ------------------------------------------------------------ 컴파일과 새로고침

const listeners = new Set();
let compiling = false;
let again = false;
const compile = () => {
  if (compiling) {
    again = true;
    return;
  }
  compiling = true;
  spawn("elm", ["make", "effect/Main.elm", `--output=${script}`], { cwd: frontend, stdio: ["ignore", "ignore", "inherit"] })
    .on("error", (error) => {
      console.error(`elm을 실행하지 못했습니다: ${error.message}`);
      process.exit(1);
    })
    .on("close", (code) => {
      compiling = false;
      if (again) {
        again = false;
        compile();
      } else if (code === 0) {
        for (const response of listeners) response.write("data: reload\n\n");
      }
    });
};
let timer;
const changed = () => {
  clearTimeout(timer);
  timer = setTimeout(compile, 100);
};
mkdirSync(join(script, ".."), { recursive: true });
for (const folder of ["effect", "pure/src", "static"]) watch(join(frontend, folder), { recursive: true }, changed);
compile();

// ------------------------------------------------------------ 백엔드로 전달

let backend;
const connection = () => {
  if (!backend || backend.closed || backend.destroyed) backend = connectMtls().on("error", () => {});
  return backend;
};

const proxy = (request, response) => {
  const headers = { ":method": request.method, ":path": request.url };
  for (const name of ["content-type", "x-grpc-web", "grpc-timeout"])
    if (request.headers[name]) headers[name] = request.headers[name];
  const upstream = connection().request(headers);
  const fail = () => (response.headersSent ? response.destroy() : response.writeHead(502).end());
  upstream.on("error", fail).on("response", ({ ":status": status, ...rest }) => {
    response.writeHead(status, Object.fromEntries(Object.entries(rest).filter(([name]) => !name.startsWith(":"))));
    upstream.pipe(response);
  });
  request.pipe(upstream);
  // 화면이 Watch를 닫으면 백엔드의 스트림도 닫습니다.
  response.on("close", () => upstream.close());
};

// ------------------------------------------------------------ 화면

createServer((request, response) => {
  // 다른 사이트가 DNS를 바꿔 치거나 폼을 보내 alice의 권한을 쓰지 못하게 합니다.
  const { host, origin } = request.headers;
  if (!HOSTS.includes(host) || (origin && !HOSTS.includes(origin.replace("http://", "")))) return response.writeHead(403).end();
  if (request.url.startsWith(SERVICE)) return proxy(request, response);
  if (request.url === "/@reload") {
    response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store" }).write("\n");
    listeners.add(response);
    return response.on("close", () => listeners.delete(response));
  }
  const path = new URL(request.url, "http://localhost").pathname;
  const file = path === "/elm.js" ? script : extname(path) ? join(statics, path) : join(statics, "index.html");
  if (!existsSync(file)) return response.writeHead(404).end();
  const body = readFileSync(file);
  response.writeHead(200, { "content-type": TYPES[extname(file)] ?? "application/octet-stream", "cache-control": "no-store" });
  response.end(file.endsWith(".html") ? body.toString().replace("</body>", `${RELOAD}</body>`) : body);
})
  .on("error", (error) => {
    console.error(`개발 서버를 열지 못했습니다: ${error.message}`);
    process.exit(1);
  })
  .listen(PORT, "localhost", () => console.log(`개발 서버: http://localhost:${PORT}`));
