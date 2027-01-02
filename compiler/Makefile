# The self-hosted W compiler w1.
#
# build/w1 is built by the bootstrap compiler ../build/bin/w1 (w1 compiled
# from the committed ../bootstrap/w1.c): `w1 build --target=c src`, then
# gcc -O2.
#
# The targets below are the checks of w1; the top-level `make check` and
# `make check-all` run them, each only when its inputs changed (the
# top-level Makefile's header lists which run where).
#
#   make              build/w1
#   make unit         the W test blocks of the compiler modules on w1's
#                     interpreter (`w1 test --all src`)
#   make conformance  the conformance suite on w1's interpreter
#                     (tests/conformance/run.sh build/w1; known failures:
#                     known-failures.txt)
#   make parse-all    every .w file of the conformance suite lexes and parses
#                     with exactly the expected lexical/syntax diagnostics
#   make check-valid  w1 check accepts every valid program of the suite (run,
#                     trap, test, instr tests) without any diagnostic
#   make check-self   w1 check accepts the compiler sources and all of std
#                     (tests/std_all.sh: a library importing every std module);
#                     std's #tag raw.supplied functions are those of
#                     src/check/supplied.w (tests/supplied.sh)
#   make golden       w1's own outputs that the spec leaves to the
#                     implementation (human diagnostics and their notes,
#                     w1 expand, --trace-ct, --lint-trace, --help, finding
#                     std): the transcripts of tests/golden
#                     (../tools/transcripts.sh; make golden UPDATE=1
#                     rewrites them)
#   make test-c       the C target (w1 build --target=c): the conformance
#                     tests that run a program with W_BACKEND=c, the std
#                     tests and the compiler's own tests as C programs (gcc
#                     -O2 -Wall -Wextra -Werror)
#   make test-c-smoke the quick check's C test: only the conformance tests and
#                     std modules of tests/c_smoke.txt, at -O0 -Wall -Wextra
#                     -Werror (no unit tests)
#   make test-c-emul  the same, generated C compiled with -DW_EMULATE_I64 -DW_NO_POSIX
#                     (the configuration of a C89-only host), only the
#                     programs with 64-bit arithmetic or system calls
#                     (tests/c_select.sh; the others with -fsyntax-only),
#                     no unit tests (the top-level boot-c89only runs w1
#                     so built)
#   make test-c-asan  the same, generated C compiled with ASan + UBSan by
#                     ASAN_CC (clang if installed, else CC), only the
#                     programs with memory or arithmetic (tests/c_select.sh)
#   make test-native  the native target (w1 build --target=linux-aarch64, on an
#                     aarch64 Linux host): the conformance tests that run a
#                     program with W_BACKEND=native, the std tests and the
#                     compiler's own tests as native executables, #foreign
#                     rejection
#   make self-native  build/w1n: w1 built natively by build/w1; w1n builds itself
#                     (identical executable), writes the same C as build/w1, and
#                     passes the conformance suite
#   make bootstrap-fresh  ../bootstrap/w1.c is what build/w1 generates from src
#                     and std (else run make bootstrap-update at the top level)
#   make bench        lex+parse and check throughput of w1 (on the generated
#                     programs of tests/bench/gen*.sh), the interpreter's (w1
#                     run --stats on tests/bench/*.w), and the C target's
#                     (tests/c_bench.sh)
#   make bench-native native executables vs the C target (gcc -O2); w1n vs w1
#                     built by gcc -O2; native build time of w1 vs gcc -O2
#
# Variables: CC (default gcc), CFLAGS (default -O2), W1BOOT (the compiler
# that builds build/w1), ASAN_CC (the C compiler of test-c-asan), JOBS
# (programs built at a time by each backend suite, default 4).

ROOT    := ..
W1BOOT  ?= $(ROOT)/build/bin/w1
CC      ?= gcc
CFLAGS  ?= -O2
W1CFLAGS = -std=c89 -fno-omit-frame-pointer $(CFLAGS)
SRC     := $(shell find src -name '*.w' | sort)
# the library the compiler imports (and the generated C contains, with the
# C runtime shim std/rt/c)
STDSRC  := $(shell find $(ROOT)/std -name '*.w' | sort) $(wildcard $(ROOT)/std/rt/c/*)
# The C compiler for the generated C of the tests: through the cache of
# ../tools/cc_cached.sh (an unchanged program is not compiled again) unless
# W_CCACHE is set empty
W_CCACHE ?= $(abspath $(ROOT)/build/cc-cache)
export W_CCACHE
ccw = $(if $(W_CCACHE),sh $(abspath $(ROOT)/tools/cc_cached.sh) $(1),$(1))
CCW = $(call ccw,$(CC))
ASAN_CC ?= $(shell command -v clang > /dev/null 2>&1 && echo clang || echo $(CC))

all: build/w1

$(ROOT)/build/bin/w1: $(ROOT)/bootstrap/w1.c
	$(MAKE) -C $(ROOT) build/bin/w1

build/w1.c: $(SRC) $(STDSRC) $(W1BOOT)
	@mkdir -p build
	$(W1BOOT) build --target=c -o build/w1.c src

build/w1: build/w1.c
	$(CCW) $(W1CFLAGS) -o build/w1 build/w1.c -lm

unit: build/w1
	cd src && ../build/w1 test --all .

conformance: build/w1
	W_CC="$(CCW)" XFAIL=$(CURDIR)/known-failures.txt sh $(ROOT)/tests/conformance/run.sh build/w1

parse-all: build/w1
	sh tests/parse_all.sh build/w1

check-valid: build/w1
	sh tests/check_valid.sh build/w1

golden: build/w1
	sh $(ROOT)/tools/transcripts.sh $(if $(UPDATE),--update) golden build/w1 tests/golden

check-self: build/w1
	sh tests/supplied.sh
	sh tests/std_all.sh build/std_all
	build/w1 check src
	build/w1 check --lib build/std_all
	@# build without --target: the C compiler makes an executable (build.driver.target_default)
	@mkdir -p build/exe && build/w1 build -o build/exe/hello $(ROOT)/tests/conformance/18-library/hello.w && \
		build/exe/hello | cmp - $(ROOT)/tests/conformance/18-library/hello.stdout && test ! -f build/exe/hello.c
	@echo "check-self: ok"

CWARN = -Wall -Wextra -Werror
CSAN  = -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer

test-c: build/w1
	CC="$(CCW)" sh tests/backend_tests.sh build/w1 build/c c c "-O2 $(CWARN)"

test-c-smoke: build/w1
	CC="$(CCW)" sh tests/backend_tests.sh build/w1 build/c-smoke c c "-O0 $(CWARN)" tests/c_smoke.txt

test-c-emul: build/w1
	CC="$(CCW)" sh tests/backend_tests.sh build/w1 build/c-emul c c-emul "-O2 -DW_EMULATE_I64 -DW_NO_POSIX $(CWARN)"

test-c-asan: build/w1
	CC="$(call ccw,$(ASAN_CC))" sh tests/backend_tests.sh build/w1 build/c-asan c c-asan "$(CSAN) $(CWARN)"

test-native: build/w1
	sh tests/backend_tests.sh build/w1 build/native native

self-native: build/w1
	W_CC="$(CCW)" sh tests/self_native.sh build/w1 build

# bootstrap/w1.c must be what the current sources give (../Makefile: bootstrap-update)
bootstrap-fresh: build/w1
	sh $(ROOT)/bootstrap/check_fresh.sh build/w1

bench: build/w1
	sh tests/bench.sh build/w1
	sh tests/interp_bench.sh build/w1
	CC=$(CC) sh tests/c_bench.sh build/w1

bench-native: self-native
	CC=$(CC) sh tests/native_bench.sh build/w1 build/w1n

clean:
	rm -rf build

.PHONY: all unit conformance parse-all check-valid check-self golden test-c test-c-smoke test-c-emul test-c-asan test-native self-native bootstrap-fresh bench bench-native clean
