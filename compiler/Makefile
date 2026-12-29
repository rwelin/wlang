# The self-hosted W compiler (w1), built with the stage0 prototype compiler.
#
#   make              build/w1 (stage0 C target, then gcc -O2)
#   make test         the W test blocks of the compiler modules (stage0 `w test`,
#                     interpreted), the conformance subset of milestone 6c-1,
#                     parse-all, check-valid and check-self
#   make unit         only the W test blocks
#   make conformance  only the conformance subset (tests/conformance/run.sh with
#                     build/w1 on the in-scope tests, see conformance-scope.txt)
#   make parse-all    every .w file of the conformance suite lexes and parses
#                     with exactly the expected lexical/syntax diagnostics
#   make check-asan   stage0's sanitizer build checks the compiler sources
#                     (guards the workaround for stage0-bugs/001)
#   make check-valid  w1 check accepts every valid program of the suite (run,
#                     trap, test, instr tests; X diagnostics allowed)
#   make check-self   w1 check --partial accepts the compiler sources and all of std
#   make bench        lex+parse and check throughput of w1 and stage0, and the
#                     interpreter's (w1 run --stats on tests/bench/*.w)
#   make past-x       informational: run out-of-scope tests past their X
#                     diagnostics (tests/past_x.sh)
#
# Variables: CC (default gcc), CFLAGS (default -O2), W0 (the stage0 driver).

ROOT    := ..
W0      ?= $(ROOT)/stage0/build/w
W0ASAN  ?= $(ROOT)/stage0/build/w-asan
CC      ?= gcc
CFLAGS  ?= -O2
W1CFLAGS = -std=c89 -fno-omit-frame-pointer $(CFLAGS)
SRC     := $(shell find src -name '*.w' | sort)

all: build/w1

$(W0):
	$(MAKE) -C $(ROOT)/stage0

build/w1.c: $(SRC) $(W0)
	@mkdir -p build
	$(W0) build --target=c -o build/w1.c src

build/w1: build/w1.c
	$(CC) $(W1CFLAGS) -o build/w1 build/w1.c -lm

test: unit conformance parse-all check-valid check-self

unit: $(W0)
	cd src && ../$(W0) test --all .

conformance: build/w1
	sh tests/conformance.sh build/w1

parse-all: build/w1
	sh tests/parse_all.sh build/w1

check-valid: build/w1
	sh tests/check_valid.sh build/w1

check-self: build/w1
	build/w1 check --partial src
	build/w1 check --partial --lib tests/std_all
	@echo "check-self: ok"

check-asan:
	$(MAKE) -C $(ROOT)/stage0 asan
	cd src && ../$(W0ASAN) check . && ../$(W0ASAN) test --all . > /dev/null

bench: build/w1
	sh tests/bench.sh build/w1 $(W0)
	sh tests/interp_bench.sh build/w1 $(W0)

past-x: build/w1
	sh tests/past_x.sh build/w1

clean:
	rm -rf build

.PHONY: all test unit conformance parse-all check-valid check-self check-asan bench past-x clean
