# Top-level targets for the W repository.
#
#   make bootstrap         build/bin/w1: the compiler w1 from bootstrap/w1.c with
#                          only a C compiler (no stage0): cc -std=c89 -O2 ... -lm
#   make bootstrap-check   the bootstrap chain: w1 built from bootstrap/w1.c (with
#                          native and emulated 64-bit integers, at -O0 and -O2,
#                          and with -DW_NO_POSIX, each under -std=c89
#                          -pedantic-errors -Wall -Wextra -Werror) translates
#                          compiler/src back into bootstrap/w1.c byte for byte,
#                          and so does w1 built by stage0 (compiler/build/w1)
#   make bootstrap-fresh   bootstrap/w1.c is what compiler/src and std give
#                          (regenerated with compiler/build/w1); run by
#                          make -C compiler test
#   make bootstrap-update  regenerate bootstrap/w1.c (fixpoint from BOOT_W1,
#                          default build/bin/w1; BOOT_W1=compiler/build/w1 when
#                          the committed w1 cannot compile the new sources)
#   make check-all         everything below, in order; fails on the first failure
#
# check-all:
#   stage0 build and `make test` (golden tests, the conformance suite
#   tests/conformance against build/w, std tests); `make test-asan` (the
#   same against the sanitizer build, so the conformance suite runs on the
#   normal and the asan build) and `make test-emul`
#   stage0 `make test-c`, `test-c-emul`, `test-c-asan`: the conformance
#   suite, the C interop test and the std tests on the C target (generated C
#   compiled with native 64-bit integers, emulated ones, ASan + UBSan)
#   tools/rule_ids.sh (the spec's rule identifiers are well-formed and unique)
#   tools/coverage.sh (informational, but fails on unknown rule identifiers
#                      or codes named by tests)
#   tools/extract_examples.sh --check (spec section 22 matches the tests)
#   stage0 `make fuzz` (short default run) and `make bench-check`
#   compiler `make test` and `make check-asan` (the self-hosted compiler w1,
#   built by stage0: unit tests, its conformance subset, parse-all, the C
#   target in three variants, the self-build)

MAKE_STAGE0 = $(MAKE) -C stage0
check-all:
	$(MAKE_STAGE0)
	$(MAKE_STAGE0) test
	$(MAKE_STAGE0) test-asan
	$(MAKE_STAGE0) test-emul
	$(MAKE_STAGE0) test-c
	$(MAKE_STAGE0) test-c-emul
	$(MAKE_STAGE0) test-c-asan
	sh tools/rule_ids.sh > /dev/null
	sh tools/coverage.sh
	sh tools/extract_examples.sh --check
	$(MAKE_STAGE0) fuzz
	$(MAKE_STAGE0) bench-check
	$(MAKE) -C compiler test
	$(MAKE) -C compiler check-asan
	$(MAKE) -C compiler test-c-asan
	$(MAKE) bootstrap-check
	@echo "check-all: all checks passed"

# ---- bootstrap ----------------------------------------------------------

CC         ?= cc
BOOT_W1    ?= build/bin/w1
BOOT_WARN   = -std=c89 -pedantic-errors -Wall -Wextra -Werror
BOOT_JOBS  ?= 3
# the configurations of bootstrap-check: CFLAGS per name
BOOT_VARIANTS = native-O0 native-O2 emul-O0 emul-O2 c89only
BOOT_CFLAGS_native-O0 = -O0 -DW_NATIVE_I64
BOOT_CFLAGS_native-O2 = -O2 -DW_NATIVE_I64
BOOT_CFLAGS_emul-O0   = -O0 -DW_EMULATE_I64
BOOT_CFLAGS_emul-O2   = -O2 -DW_EMULATE_I64
BOOT_CFLAGS_c89only   = -O1 -DW_EMULATE_I64 -DW_NO_POSIX
STALE = { echo "bootstrap/w1.c is stale or not a fixpoint: run 'make bootstrap-update'"; exit 1; }

bootstrap: build/bin/w1

build/bin/w1: bootstrap/w1.c
	@mkdir -p build/bin
	$(CC) -std=c89 -O2 -o $@ bootstrap/w1.c -lm

build/boot/w1-%: bootstrap/w1.c
	@mkdir -p build/boot
	$(CC) $(BOOT_WARN) $(BOOT_CFLAGS_$*) -o $@ bootstrap/w1.c -lm

bootstrap-check-%: build/boot/w1-%
	sh bootstrap/gen.sh build/boot/w1-$* build/boot/out-$*.c
	cmp build/boot/out-$*.c bootstrap/w1.c || $(STALE)
	@echo "bootstrap-check: w1 built with $(BOOT_CFLAGS_$*) reproduces bootstrap/w1.c"

bootstrap-check-stage0:
	$(MAKE) -C compiler build/w1
	@mkdir -p build/boot
	sh bootstrap/gen.sh compiler/build/w1 build/boot/out-stage0.c
	cmp build/boot/out-stage0.c bootstrap/w1.c || $(STALE)
	@echo "bootstrap-check: w1 built by stage0 generates bootstrap/w1.c"

bootstrap-check:
	$(MAKE) -j$(BOOT_JOBS) $(addprefix bootstrap-check-,$(BOOT_VARIANTS) stage0)
	@echo "bootstrap-check: ok (bootstrap/w1.c is a fixpoint in every configuration)"

bootstrap-fresh:
	$(MAKE) -C compiler build/w1
	sh bootstrap/check_fresh.sh compiler/build/w1

bootstrap-update:
	@if [ "$(BOOT_W1)" = build/bin/w1 ]; then $(MAKE) build/bin/w1; fi
	CC="$(CC)" sh bootstrap/update.sh $(BOOT_W1)

clean:
	rm -rf build

.PHONY: check-all bootstrap bootstrap-check bootstrap-check-stage0 bootstrap-fresh bootstrap-update clean

# The Tour of W (docs/tour): runs every example with build/bin/w1 and writes
# build/tour/index.html.
tour: build/bin/w1
	python3 docs/tour/gen.py
.PHONY: tour
