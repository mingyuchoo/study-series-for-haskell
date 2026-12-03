.PHONY: all install clean format lint doc build test coverage bench repl run

EXECUTABLE := haskell-agent
SOURCES := packages tests bench

all: clean format lint build test

install:
	cabal update
	cabal build all --only-dependencies --enable-tests --enable-benchmarks

clean:
	cabal clean

format:
	fourmolu --mode inplace $(SOURCES)

lint:
	hlint $(SOURCES)

doc:
	cabal haddock all

build:
	cabal build all --enable-tests --enable-benchmarks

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
