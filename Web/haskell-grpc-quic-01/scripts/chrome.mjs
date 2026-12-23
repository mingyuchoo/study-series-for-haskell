// HTTP/3로 접속하는 Chrome을 임시 프로필로 엽니다. open-h3.mjs와 e2e.mjs가 함께 씁니다.
//
// Chrome은 사설 CA가 발급한 인증서로는 QUIC을 쓰지 않습니다. 그래서 이 서버의 공개 키만 예외로 허용하고,
// 평소 쓰는 프로필에는 영향을 주지 않도록 매번 새 프로필을 만들었다가 지웁니다.
//
// 환경 변수: CHROME_PATH(실행 파일), CHROME_ARGS(공백으로 구분한 추가 옵션), HTTPS_ADDR, MTLS_ADDR, CERT_DIR
import { spawn } from "node:child_process";
import { createHash, X509Certificate } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { connect as connectHttp2 } from "node:http2";
import { tmpdir } from "node:os";
import { delimiter, join, resolve } from "node:path";

const portOf = (address, fallback) => address?.split(":").at(-1) ?? fallback;
const mtlsPort = portOf(process.env.MTLS_ADDR, "8444");
const certs = resolve(process.env.CERT_DIR ?? join(import.meta.dirname, "../certs"));
const cert = (name) => readFileSync(join(certs, name));

export const origin = `https://localhost:${portOf(process.env.HTTPS_ADDR, "8443")}`;

/** alice 인증서로 mTLS 포트에 연결합니다. 서버의 TCP 포트는 HTTP/2만 받습니다. */
export const connectMtls = () =>
  connectHttp2(`https://localhost:${mtlsPort}`, {
    lookup: (_, options, done) => (options.all ? done(null, [{ address: "127.0.0.1", family: 4 }]) : done(null, "127.0.0.1", 4)),
    ca: cert("ca.crt"),
    cert: cert("alice.crt"),
    key: cert("alice.key"),
  });

/** 클라이언트 인증서로 로그인해 세션 쿠키를 받습니다. */
export const signIn = () =>
  new Promise((onSuccess, onError) => {
    const session = connectMtls().on("error", onError);
    const request = session.request({ ":path": "/login" });
    request.on("error", onError).on("response", (headers) => {
      const [name, value] = headers["set-cookie"]?.[0]?.split(";")[0].split("=") ?? [];
      if (value) onSuccess({ name, value });
      else onError(new Error(`로그인에 실패했습니다 (HTTP ${headers[":status"]})`));
      request.close();
      session.close();
    });
  });

const findChrome = () => {
  if (process.env.CHROME_PATH) return process.env.CHROME_PATH;
  const candidates =
    process.platform === "darwin"
      ? [
          "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
          "/Applications/Chromium.app/Contents/MacOS/Chromium",
        ]
      : ["google-chrome", "google-chrome-stable", "chromium", "chromium-browser"].flatMap((name) =>
          (process.env.PATH ?? "").split(delimiter).map((directory) => join(directory, name)),
        );
  const found = candidates.find((path) => existsSync(path));
  if (!found) throw new Error("Chrome을 찾을 수 없습니다. CHROME_PATH에 실행 파일 경로를 지정하세요.");
  return found;
};

/** 디버깅 포트를 열지 않고 파이프로만 Chrome을 제어합니다. */
const control = (chrome) => {
  const [, , , input, output] = chrome.stdio;
  const waiting = new Map();
  let nextId = 1;
  let buffer = "";
  output.setEncoding("utf8").on("data", (chunk) => {
    const messages = (buffer + chunk).split("\0");
    buffer = messages.pop();
    for (const { id, result, error } of messages.map((text) => JSON.parse(text))) {
      const pending = waiting.get(id);
      waiting.delete(id);
      if (error) pending?.onError(new Error(error.message));
      else pending?.onSuccess(result);
    }
  });
  input.on("error", () => {}); // Chrome이 먼저 닫힌 경우
  return (method, params = {}, sessionId = undefined) =>
    new Promise((onSuccess, onError) => {
      const id = nextId++;
      waiting.set(id, { onSuccess, onError });
      input.write(`${JSON.stringify({ id, method, params, sessionId })}\0`);
    });
};

/** Chrome을 띄웁니다. closed는 창이 닫히고 프로필까지 지워지면 끝나는 Promise입니다. */
export const launchChrome = (extraArguments = []) => {
  const executable = findChrome();
  const spki = createHash("sha256")
    .update(new X509Certificate(cert("server.crt")).publicKey.export({ type: "spki", format: "der" }))
    .digest("base64");
  const profile = mkdtempSync(join(tmpdir(), "taskboard-h3-"));
  const chrome = spawn(
    executable,
    [
      `--user-data-dir=${profile}`,
      `--origin-to-force-quic-on=${new URL(origin).host}`,
      `--ignore-certificate-errors-spki-list=${spki}`,
      "--host-resolver-rules=MAP localhost 127.0.0.1",
      "--remote-debugging-pipe",
      "--no-first-run",
      "--no-default-browser-check",
      "--password-store=basic",
      "--use-mock-keychain",
      ...extraArguments,
      ...(process.env.CHROME_ARGS?.split(" ").filter(Boolean) ?? []),
      "about:blank",
    ],
    { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] },
  );
  const send = control(chrome);
  const closed = new Promise((onSuccess, onError) => {
    const cleanUp = () => rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
    chrome.on("close", () => {
      cleanUp();
      onSuccess();
    });
    chrome.on("error", (error) => {
      cleanUp();
      onError(new Error(`Chrome을 실행하지 못했습니다: ${error.message}`));
    });
  });
  return {
    closed,
    close: () => void send("Browser.close").catch(() => {}),
    setCookie: ({ name, value }) =>
      send("Storage.setCookies", {
        cookies: [{ name, value, url: `${origin}/`, path: "/", secure: true, httpOnly: true, sameSite: "Strict" }],
      }),
    /** 첫 탭에 명령을 보내는 함수를 돌려줍니다. */
    attach: async () => {
      const { targetInfos } = await send("Target.getTargets");
      const { targetId } = targetInfos.find(({ type }) => type === "page");
      const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
      return (method, params) => send(method, params, sessionId);
    },
  };
};
