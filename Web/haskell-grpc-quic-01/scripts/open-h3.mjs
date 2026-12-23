// run.sh --h3: HTTP/3 전용 Chrome에 화면을 띄웁니다. 클라이언트 인증서를 가져올 필요가 없도록
// alice로 mTLS 로그인을 대신하고 쿠키를 넣어 줍니다.
import { launchChrome, origin, signIn } from "./chrome.mjs";

const RENEW_MS = 5 * 60 * 1000;
const firstCookie = await signIn();
const chrome = launchChrome();
process.on("SIGINT", chrome.close).on("SIGTERM", chrome.close);

const renewal = setInterval(() => {
  signIn()
    .then(chrome.setCookie)
    .catch((error) => console.error(`세션을 갱신하지 못했습니다: ${error.message}`));
}, RENEW_MS);

const show = async () => {
  await chrome.setCookie(firstCookie);
  const page = await chrome.attach();
  await page("Page.navigate", { url: `${origin}/` });
  console.log(`HTTP/3 전용 Chrome을 열었습니다: ${origin}/`);
};

try {
  await Promise.race([show(), chrome.closed]);
  await chrome.closed;
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
  chrome.close();
} finally {
  clearInterval(renewal);
}
