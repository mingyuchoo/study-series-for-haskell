<p align="center">
  <a href="https://github.com/mingyuchoo/haskell-study-series/blob/main/LICENSE"><img alt="license" src="https://img.shields.io/github/license/mingyuchoo/haskell-study-series"/></a>
  <a href="https://github.com/mingyuchoo/haskell-setup-series/issues"><img alt="Issues" src="https://img.shields.io/github/issues/mingyuchoo/haskell-setup-series?color=appveyor" /></a>
  <a href="https://github.com/mingyuchoo/haskell-setup-series/pulls"><img alt="GitHub pull requests" src="https://img.shields.io/github/issues-pr/mingyuchoo/haskell-setup-series?color=appveyor" /></a>
</p>

# README

## Haskell 프로그래밍 언어란

**Haskell의 근본 철학은 "행위를 정보로 물화(reify)하라"입니다. 범주론은 그 철학을 실현하는 수학적 언어이지, 철학 그 자체는 아닙니다.**

이 구분이 중요한 이유는 이렇습니다.

Haskell의 출발점은 순수 함수형 프로그래밍이라는 제약입니다. 부수 효과를 직접 수행할 수 없으므로, 행위를 기술하는 값을 만들어야 합니다. 이 제약이 자연스럽게 "행위의 정보화"를 강제합니다. 그런데 행위를 정보로 바꾸면 즉시 문제가 생깁니다. 그 정보들을 어떻게 조합하고, 어떤 법칙이 성립해야 프로그래머가 안전하게 추론할 수 있는가? 바로 여기서 범주론이 등장합니다.

범주론이 제공하는 것은 **조합의 문법**입니다. Functor는 구조 보존 사상의 법칙, Monad는 순차 합성의 법칙, Monoid는 결합의 법칙을 줍니다. 이 법칙들 덕분에 프로그래머는 행위를 정보로 바꾼 뒤에도 등식 추론(equational reasoning)을 할 수 있습니다. `f . id = f`, `join . fmap join = join . join` 같은 등식이 성립하기 때문에 코드를 대수적으로 리팩터링할 수 있습니다.

그러나 Haskell이 범주론에 **전적으로** 의존하는 것은 아닙니다. 타입클래스 자체는 범주론이 아니라 한정된 다형성(ad-hoc polymorphism)의 메커니즘이고, 대수적 데이터 타입은 범주론보다는 보편 대수(universal algebra)에 뿌리를 두고 있으며, 타입 시스템의 핵심인 System F는 논리학과 람다 대수에서 옵니다. 범주론은 이 여러 수학적 토대 중 하나입니다.

**그래서 더 정확한 진술은 이렇습니다.**

Haskell의 근본 철학은 **"모든 행위를 일급 정보로 만들어, 수학적 법칙 하에서 조합 가능하게 하라"**입니다. 범주론은 그 법칙들의 가장 강력한 공급원 역할을 합니다. 특히 효과의 조합(Functor-Applicative-Monad 계층)에서 범주론의 역할이 결정적입니다. 하지만 Haskell을 "범주론의 프로그래밍 언어"라고 부르는 것보다는, **"행위를 정보로 물화하되, 그 물화된 정보의 조합 법칙을 범주론에서 빌려오는 언어"**라고 보는 것이 더 정확합니다.

결국 Haskell이 추구하는 것은 프로그램 전체를 **등식으로 추론 가능한 수학적 대상**으로 만드는 것이고, 범주론은 그 목표에 가장 잘 부합하는 도구였던 것입니다.

## 저장소 구성

소규모 예제부터 다중 패키지 애플리케이션까지, 주제별 Haskell 학습 프로젝트 모음입니다. 각 프로젝트는 서로 독립된 Stack/Cabal 프로젝트이므로 **해당 디렉터리로 이동한 뒤** 빌드합니다.

| 디렉터리     | 내용                                                                                                          | 시스템 의존성                 |
| ------------ | ------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| `AI/`        | Azure OpenAI 클라이언트·에이전트, 순수 Haskell GPT(`haskell-gpt`), RNN, 뉴로심볼릭/TUI 에이전트, `llm-safe`   | BLAS/LAPACK, Z3               |
| `Books/`     | *Learn You a Haskell*, *Practical Haskell* 실습                                                               | –                             |
| `CLI/`       | 알고리즘(BFS/DFS, 그리디), 동시성(threads, STM, par), 파서, 웹 크롤러 등 50여 개의 소형 CLI 예제              | –                             |
| `Database/`  | `postgresql-simple`, `persistent-postgresql`, `sqlite-simple` 입문                                           | libpq                         |
| `Docs/`      | Functor/Applicative/Monad 그림 설명, LYAH HTML 사본, Pandoc 사용법                                            | –                             |
| `GUI/`       | GTK4(`gi-gtk`), Monomer 데스크톱 앱                                                                           | GTK4, GObject Introspection, SDL2, GLEW |
| `Graphics/`  | Diagrams(SVG), Gloss, OpenGL(GLUT), SDL2 데모                                                                 | OpenGL, freeglut, SDL2        |
| `JupyterLab/`| IHaskell 노트북 환경                                                                                          | ZeroMQ, Cairo, Pango, libmagic |
| `LSP/`       | Language Server Protocol 구현과 VS Code 확장                                                                  | –                             |
| `Modeling/`  | 도메인 모델링 예제(`MySaju`)                                                                                  | –                             |
| `Patterns/`  | Free Monad, MTL, Tagless Final, Polysemy, GADT, ReaderT 패턴 비교 + 아키텍처/스타일 가이드 문서               | –                             |
| `Scripts/`   | `runghc`/Stack/Cabal 스크립트 실행 예제                                                                       | –                             |
| `Testing/`   | HUnit, Hspec 테스트 예제                                                                                      | –                             |
| `TUI/`       | Brick 기반 파일 관리자(`hfm`), 퍼지 파인더(`fzh`), Todo(`tto`)                                                | ncurses(terminfo)             |
| `Web/`       | Warp, Scotty, Servant, Yesod, Threepenny-GUI, 소켓 서버, Azure Bicep 배포 예제                                | libpq(일부)                   |

### 공통 툴체인 기준

- **GHC 9.10.3** — 대부분의 `stack.yaml`이 `resolver: lts-24.40`(GHC 9.10.3)을 사용하며, `flake.nix`도 `ghc9103`을 고정합니다.
- **Cabal 3.16 / Stack 3.11** — `package.yaml`(hpack)이 원본이고 `*.cabal`은 생성물입니다.
- 거의 모든 프로젝트에 동일한 `Makefile` 타깃이 있습니다: `build`, `test`, `run`, `clean`, `format`, `coverage`, `ghcid`, `watch-test`, `release`, `docker-run`, `docker-compose-up`.
- `make format`은 각 프로젝트의 `.stylish-haskell.yaml`로 `stylish-haskell`을 실행합니다. `fourmolu.yaml`도 함께 있어 에디터/HLS 포매터로 쓸 수 있습니다.

## 개발 환경 준비

### 방법 1: Nix

```bash
$ nix develop
```

`flake.nix`가 GHC 9.10.3, cabal-install, Stack, HLS, ghcid, hlint, hoogle, hindent, stylish-haskell을 제공합니다.

### 방법 2: GHCup (Ubuntu 26.10 권장)

```bash
$ curl --proto '=https' --tlsv1.2 -sSf https://get-ghcup.haskell.org | sh

$ ghcup install ghc 9.10.3 --set
$ ghcup install cabal 3.16.1.0 --set
$ ghcup install stack 3.11.1 --set
$ ghcup install hls 2.14.0.0 --set
```

GHCup로 설치한 Stack은 `~/.stack/hooks/ghc-install.sh` 훅을 통해 GHC도 GHCup으로 설치하므로, Stack과 Cabal이 같은 GHC를 공유합니다.

## Ubuntu 26.10 패키지 설정

### 필수 패키지

```bash
$ sudo apt update
$ sudo apt install -y \
    build-essential curl git pkg-config xz-utils \
    libgmp-dev libffi-dev libncurses-dev zlib1g-dev
```

| 패키지           | 필요한 이유                                                                                  |
| ---------------- | -------------------------------------------------------------------------------------------- |
| `build-essential`| GHC가 C 컴파일러(`gcc`)와 링커(`ld`)를 백엔드로 호출                                         |
| `libgmp-dev`     | `Integer` 구현(`ghc-bignum`)이 `-lgmp`로 링크됨. **없으면 Hello World도 링크 실패**          |
| `libffi-dev`     | FFI 호출, GHCup 권장 의존성                                                                  |
| `libncurses-dev` | `libtinfo.so` 제공(`terminfo`, `haskeline`, `vty` → Brick TUI)                               |
| `zlib1g-dev`     | `zlib` 패키지(HTTP 클라이언트, `zip-archive`, `pandoc`, Yesod 등)가 pkg-config로 링크        |
| `pkg-config`     | `zlib`, `gi-*`, `sdl2`, `postgresql-libpq` 등의 C 라이브러리 탐지                            |

> **Ubuntu 26.10 참고:** `libtinfo-dev` 패키지는 더 이상 설치 후보가 없습니다. `libncurses-dev`가 `libtinfo.so`를 함께 제공하므로 이 패키지를 대신 설치합니다.

### 영역별 추가 패키지

```bash
# Database/, Web/ 의 PostgreSQL 예제 (postgresql-simple, persistent-postgresql)
$ sudo apt install -y libpq-dev

# GUI/GiGtkApp (gi-gtk, GTK4)
$ sudo apt install -y libgirepository1.0-dev libgtk-4-dev libgraphene-1.0-dev libadwaita-1-dev

# GUI/MonomerApp, GUI/MonomerTodo (Monomer)
$ sudo apt install -y libsdl2-dev libsdl2-ttf-dev libsdl2-image-dev libglew-dev

# Graphics/OpenGL, Graphics/Gloss (GLUT)
$ sudo apt install -y freeglut3-dev libgl-dev libglu1-mesa-dev

# Graphics/SDL2
$ sudo apt install -y libsdl2-dev

# AI/haskell-gpt (hmatrix)
$ sudo apt install -y libblas-dev liblapack-dev

# AI/haskell-neurosymbolic-agent, AI/haskell-tui-agent (Z3 SMT 솔버)
$ sudo apt install -y z3 libz3-dev

# JupyterLab (IHaskell)
$ sudo apt install -y libzmq3-dev libcairo2-dev libpango1.0-dev libmagic-dev libblas-dev liblapack-dev

# Docs/PANDOC.md
$ sudo apt install -y pandoc
```

SQLite 예제(`sqlite-simple`, `persistent-sqlite`)는 SQLite C 소스를 번들하므로 별도 패키지가 필요 없습니다.

## Ubuntu 26.10 링커 설정

Ubuntu 26.10의 툴체인은 GCC 15.3 + GNU Binutils 2.47입니다. GHC는 링크 단계에서 `gcc`를 호출하고, `gcc`가 다시 `ld`(기본값 `ld.bfd`)를 호출합니다.

### 1. `cannot find -lgmp` 오류

```text
/usr/bin/x86_64-linux-gnu-ld.bfd: cannot find -lgmp: No such file or directory
collect2: error: ld returned 1 exit status
ghc-9.10.3: `gcc' failed in phase `Linker'. (Exit code: 1)
```

런타임 라이브러리 `libgmp10`(`libgmp.so.10`)만 있고 링크용 심볼릭 링크 `libgmp.so`가 없어서 발생합니다. `libgmp-dev`를 설치하면 해결됩니다.

```bash
$ sudo apt install -y libgmp-dev
$ ls /usr/lib/x86_64-linux-gnu/libgmp.so   # 존재해야 함
```

### 2. gold 링커 제거 (`-fuse-ld=gold`)

Binutils 2.44부터 gold 링커가 기본 빌드에서 빠졌고, Ubuntu 26.10의 `binutils`(2.47)에는 `ld.gold`가 없습니다. 이전 Ubuntu에서 GHC를 설치했다면 GHC의 `settings` 파일에 `-fuse-ld=gold`가 기록되어 있어 다음과 같이 실패할 수 있습니다.

```text
collect2: fatal error: cannot find 'ld'
```

확인 및 조치:

```bash
# GHC가 사용하는 링크 플래그 확인
$ grep -n 'C compiler link flags\|fuse-ld' "$(ghc --print-libdir)/settings"
# 정상 예: ("C compiler link flags", "-Wl,--no-as-needed")

# gold가 남아 있으면 GHC를 재설치해 configure가 현재 링커를 다시 탐지하게 함 (권장)
$ ghcup rm ghc 9.10.3 && ghcup install ghc 9.10.3 --set

# Stack이 사용하는 GHC도 같은 방식으로 확인 (프로젝트 디렉터리에서)
$ grep -n 'fuse-ld' "$(stack exec -- ghc --print-libdir)/settings"
```

> `binutils-gold` 패키지(2.44)가 아직 저장소에 있지만 이전 버전이라 Binutils 2.47과 짝이 맞지 않으므로 설치하지 않는 것을 권장합니다.

### 3. (선택) 더 빠른 링커: lld / mold

큰 프로젝트(`Web/`, `AI/`, Yesod, Pandoc 의존 프로젝트)는 링크 시간이 길어 `lld`나 `mold`가 도움이 됩니다.

```bash
$ sudo apt install -y lld      # 또는 mold
```

프로젝트별로 적용 (Stack, `stack.yaml`):

```yaml
ghc-options:
  "$locals": -optl-fuse-ld=lld
```

프로젝트별로 적용 (Cabal, `cabal.project.local`):

```cabal
package *
  ghc-options: -optl-fuse-ld=lld
```

GHC 전역 기본값으로 바꾸려면 `"$(ghc --print-libdir)/settings"`의 `C compiler link flags`를 `"-Wl,--no-as-needed -fuse-ld=lld"`로 수정합니다(GHC 재설치 시 초기화됨).

### 4. macOS 전용 링커 플래그

`Database/postgresql-simple-init`, `Database/sqlite-simple-init`의 `package.yaml`에 있는 `-optl-Wl,-w`는 macOS ld-prime의 `-U option is redundant` 경고를 끄기 위한 것으로 `when: os(darwin)` 조건에서만 적용됩니다. Linux에서는 필요 없습니다.

### 동작 확인

```bash
$ cat > /tmp/Hello.hs <<'HS'
main :: IO ()
main = print (2 ^ 100 :: Integer)
HS
$ ghc -threaded /tmp/Hello.hs -o /tmp/hello && /tmp/hello
1267650600228229401496703205376
```

## 프로젝트 빌드

```bash
$ cd CLI/greedy-coins
$ make build      # stack build --fast ...
$ make test
$ make run
```

### Stack

```bash
$ stack new {project-name}
# or
$ stack new {project-name} quanterall/basic

$ stack build --test --file-watch --watch-all
# or, build faster
$ stack build --fast -j4 --ghc-options "-j16 +RTS -A256m -RTS"

$ stack test --file-watch --watch-all
# or, test automatically
$ ghcid --command "stack ghci test/Spec.hs"

# https://docs.haskellstack.org/en/stable/build_command/
$ stack test --coverage --fast --file-watch --watch-all --haddock

$ stack run
```

### Cabal

```bash
$ mkdir {project-name}
$ cd {project-name}
$ cabal init

$ cabal update
$ cabal build --only-dependencies
$ cabal check
$ cabal build
$ cabal test
$ cabal run
$ cabal sdist
$ cabal upload
$ cabal install
```

`cabal install`로 설치한 실행 파일의 위치는 `cabal path --installdir`로 확인하고 `PATH`에 추가합니다.

## 개발 도구

```bash
$ ghcup install hls --set
$ cabal install ghcid hlint fourmolu stylish-haskell hoogle
# or
$ stack install ghcid hlint fourmolu stylish-haskell hoogle
```

IHaskell 설치는 `JupyterLab/README.org`를 참고하세요.

### 포맷팅

```bash
# 프로젝트의 .stylish-haskell.yaml 사용
$ make format
# or
$ stylish-haskell -ri **/*.hs

# fourmolu (프로젝트의 fourmolu.yaml 사용)
$ fourmolu -i src app test
```
