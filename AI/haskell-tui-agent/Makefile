.PHONY: all install clean format lint liquid doc build test coverage bench repl run

EXECUTABLE := haskell-agent
SOURCES := packages tests bench

all: clean format lint build test

install:
	cabal update
	cabal build all --only-dependencies --enable-tests

clean:
	cabal clean

format:
	fourmolu --mode inplace $(SOURCES)

lint:
	hlint $(SOURCES)

liquid:
	cabal build --project-file=cabal.project.liquid --builddir=dist-newstyle/liquid \
		lib:kernel lib:identity lib:chat

doc:
	cabal haddock all

build:
	cabal build all

test:
	cabal test all --test-show-details=direct

coverage:
	cabal test all --enable-coverage

bench:
	cabal run -v0 bench:haskell-agent-bench

repl:
	cabal repl

run:
	cabal run -v0 $(EXECUTABLE)
