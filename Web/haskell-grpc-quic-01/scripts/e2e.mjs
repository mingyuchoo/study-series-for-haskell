// 화면 없는 Chrome으로 실제 서버를 HTTP/3로 써 봅니다. 서버는 이미 떠 있어야 하며, run.sh e2e가 빈 DB로 띄웁니다.
import { launchChrome, origin, signIn } from "./chrome.mjs";

const chrome = launchChrome(["--headless=new"]);
let page;

const evaluate = async (expression) => {
  const { result, exceptionDetails } = await page("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
  if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
  return result.value;
};
/** 식이 참이 될 때까지 기다립니다. */
const until = async (name, expression, seconds = 10) => {
  for (const end = Date.now() + seconds * 1000; Date.now() < end; ) {
    if (await evaluate(expression)) return console.log(`  ✔ ${name}`);
    await new Promise((done) => setTimeout(done, 50));
  }
  throw new Error(`${name}\n--- 화면 ---\n${await evaluate("document.body.innerText")}`);
};
const text = (selector) => `(document.querySelector(${JSON.stringify(selector)})?.innerText ?? "")`;
const click = (label) => evaluate(`document.querySelector('[aria-label=${JSON.stringify(label)}]').click()`);
const add = async (title) => {
  await evaluate(`document.querySelector("#title").focus()`);
  await page("Input.insertText", { text: title });
  await evaluate(`document.querySelector("form button").click()`);
};
const cards = (column) => `[...document.querySelectorAll("[aria-labelledby=column-${column}] li strong")].map((e) => e.innerText).join()`;

const scenario = async () => {
  page = await chrome.attach();
  await page("Page.enable");
  await page("Page.navigate", { url: `${origin}/` });
  await until("세션이 없으면 로그인을 요청한다", `${text("main")}.includes("인증서로 로그인")`, 20);

  await chrome.setCookie(await signIn());
  await page("Page.navigate", { url: `${origin}/` });
  await until("Watch가 연결된다", `${text(".connection")} === "실시간 연결됨"`);
  await until("화면의 요청이 HTTP/3로 나간다", `${text("dl")}.includes("gRPC-Web, HTTP/3 (QUIC)")`);
  await until("인증서의 CN이 보인다", `${text("dl")}.includes("alice")`);

  await add("   ");
  await until("빈 제목은 이유를 알린다", `${text("[role=alert]")}.includes("제목을 입력해 주세요")`);
  await evaluate(`document.querySelector("#title").select()`);
  await add("QUIC 공부");
  await until("추가한 작업이 할 일에 나타난다", `${cards("todo")} === "QUIC 공부"`);
  await until("입력란이 비워진다", `document.querySelector("#title").value === ""`);

  await click("QUIC 공부: 완료(으)로 이동");
  await until("완료로 옮긴다", `${cards("done")} === "QUIC 공부" && ${cards("todo")} === ""`);
  await click("QUIC 공부: 삭제");
  await until("삭제한다", `document.querySelectorAll("li").length === 0`);

  await evaluate(`document.querySelector("header button").click()`);
  await until("로그아웃하면 로그인 화면으로 돌아간다", `${text("main")}.includes("인증서로 로그인")`);
  await page("Page.navigate", { url: `${origin}/` });
  await until("지난 쿠키로는 다시 들어갈 수 없다", `${text("main")}.includes("인증서로 로그인")`, 20);
};

try {
  const early = chrome.closed.then(() => Promise.reject(new Error("Chrome이 먼저 닫혔습니다")));
  await Promise.race([scenario(), early]);
} catch (error) {
  console.error(`  ✘ ${error.message}`);
  process.exitCode = 1;
}
chrome.close();
await chrome.closed;
