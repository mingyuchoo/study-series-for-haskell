// frontend/pure의 계층 방향을 검사합니다. 부작용 패키지를 쓰지 않는지는 pure/elm.json으로 컴파일러가 확인합니다.
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

// 안쪽 계층일수록 숫자가 작습니다. 의존은 같은 층이나 안쪽으로만 향합니다.
const RANK = { Domain: 0, Application: 1, Interface: 2, Presentation: 2 };
const root = join(import.meta.dirname, "../frontend/pure/src");
const problems = readdirSync(root, { recursive: true, encoding: "utf8" })
  .filter((name) => name.endsWith(".elm"))
  .flatMap((name) => {
    const source = readFileSync(join(root, name), "utf8");
    const own = name.split(/[\\/]/)[0];
    return [...source.matchAll(/^import ([\w.]+)/gm)]
      .map(([, module]) => module)
      .filter((module) => RANK[module.split(".")[0]] > RANK[own] || ["Task", "Process", "Platform"].includes(module))
      .map((module) => `pure/src/${name}: ${module}을(를) import할 수 없습니다`);
  });
for (const problem of problems) console.error(problem);
process.exitCode = problems.length === 0 ? 0 : 1;
