.PHONY: all install clean format lint doc build verify test coverage bench repl run bump-version check-version

EXECUTABLE := haskell-agent
SOURCES := packages tests bench
LIQUID := --project-file cabal.project.liquid --builddir dist-newstyle/liquid
VERIFIED := lib:haskell-agent-kernel lib:haskell-agent-identity lib:haskell-agent-chat lib:haskell-agent-reasoning
CABAL_FILES := $(wildcard packages/*/*.cabal tests/architecture/*.cabal bench/*.cabal)
MAIN_CABAL := packages/main/haskell-agent.cabal

all: clean format lint build verify test

install:
	cabal update
	cabal build all --only-dependencies --enable-tests --enable-benchmarks

clean:
	cabal clean

format:
	fourmolu --mode inplace $(SOURCES)

lint: check-version
	hlint $(SOURCES)

doc:
	cabal haddock all

build:
	cabal build all --enable-tests --enable-benchmarks

verify:
	cabal build $(LIQUID) $(VERIFIED)

test:
	cabal test all --test-show-details=direct

coverage:
	cabal test all --enable-coverage

bench:
	cabal run -v0 haskell-agent-bench:bench:haskell-agent-bench

repl:
	cabal repl exe:$(EXECUTABLE)

run:
	cabal run -v0 exe:$(EXECUTABLE)

# The version in $(MAIN_CABAL) is the project version; every package follows it.
bump-version:
	@echo '$(VERSION)' | grep -Eq '^[0-9]+(\.[0-9]+)*$$' \
		|| { echo 'usage: make bump-version VERSION=x.y.z' >&2; exit 1; }
	@for f in $(CABAL_FILES); do \
		sed -i.bak -E 's/^(version:[[:space:]]*).*/\1$(VERSION)/' "$$f" && rm "$$f.bak"; \
	done
	@echo 'Set version $(VERSION) in $(words $(CABAL_FILES)) packages'

check-version:
	@expected="$$(sed -nE 's/^version:[[:space:]]*//p' $(MAIN_CABAL))"; \
	status=0; \
	for f in $(CABAL_FILES); do \
		found="$$(sed -nE 's/^version:[[:space:]]*//p' "$$f")"; \
		if [ "$$found" != "$$expected" ]; then \
			echo "$$f: version $$found, expected $$expected" >&2; status=1; \
		fi; \
	done; \
	[ $$status -eq 0 ] && echo "All $(words $(CABAL_FILES)) packages at version $$expected"; \
	exit $$status
