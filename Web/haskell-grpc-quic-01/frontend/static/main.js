// Elm이 직접 할 수 없는 브라우저 기능만 포트로 잇습니다. 판단은 모두 Elm이 합니다.
const app = Elm.Main.init({ node: document.getElementById("root") });
const { ports } = app;

// elm/http는 응답이 끝나야 본문을 주므로, 끝나지 않는 Watch 스트림은 fetch로 읽습니다.
let watching = new AbortController();
ports.startWatch.subscribe(async ({ id, path, body }) => {
  watching.abort();
  watching = new AbortController();
  const { signal } = watching;
  let status = null;
  try {
    const response = await fetch(path, {
      method: "POST",
      headers: { "content-type": "application/grpc-web+proto", "x-grpc-web": "1" },
      body: new Uint8Array(body),
      signal,
    });
    const header = response.headers.get("grpc-status");
    if (header !== null) status = Number(header);
    if (response.ok) {
      for (const reader = response.body.getReader(); ; ) {
        const { done, value } = await reader.read();
        if (done) break;
        ports.watchChunk.send({ id, bytes: Array.from(value) });
      }
    }
  } catch (error) {
    if (signal.aborted) return;
    console.warn("Watch 스트림이 끊겼습니다", error);
  }
  if (!signal.aborted) ports.watchClosed.send({ id, status });
});

// /login은 mTLS 포트로 이동하고, 브라우저가 인증서를 내면 서버가 쿠키를 설정한 뒤 화면으로 돌려보냅니다.
// 다른 출처를 거치므로 응답 내용은 읽을 수 없습니다. 성공 여부는 다음 요청에서 드러납니다.
ports.renewSession.subscribe(async () => {
  try {
    await fetch("/login", { mode: "no-cors", credentials: "include", cache: "no-store" });
  } catch (error) {
    console.warn("세션을 갱신하지 못했습니다", error);
  }
  ports.renewalFinished.send(null);
});

// Resource Timing API로 브라우저가 실제 사용한 HTTP 버전을 읽습니다.
ports.observeProtocol.subscribe((service) => {
  new PerformanceObserver((list) => {
    const last = list
      .getEntries()
      .filter((entry) => entry.name.includes(service) && entry.nextHopProtocol)
      .at(-1);
    if (last) ports.protocolObserved.send(last.nextHopProtocol);
  }).observe({ type: "resource", buffered: true });
});
