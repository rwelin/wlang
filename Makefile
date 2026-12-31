# Top-level targets for the W repository. This header is the one
# description of the checks; the READMEs point here.
#
#   make check             the quick check for everyday changes: see "check"
#                          below (Raspberry Pi 5, from a clean tree: about 6
#                          minutes of CPU time)
#   make check-all         everything: see "check-all" below (from a clean
#                          tree: about 3 hours of CPU time; much less after a
#                          change that leaves most generated C unchanged)
#   make check-clean       forget which checks passed (the next check or
#                          check-all runs every check again)
#   make bootstrap         build/bin/w1: the compiler w1 from bootstrap/w1.c with
#                          only a C compiler: cc -std=c89 -O2 ... -lm
#   make bootstrap-check   the bootstrap chain: w1 built from bootstrap/w1.c
#                          (BOOT_VARIANTS: native 64-bit integers; emulated
#                          ones without POSIX, a C89-only host; both -O2
#                          -std=c89 -pedantic-errors -Wall -Wextra -Werror)
#                          translates compiler/src back into bootstrap/w1.c
#                          byte for byte, and so does w1 built by stage0
#                          (compiler/build/w1-stage0: the differential check)
#   make bootstrap-fresh   bootstrap/w1.c is what compiler/src and std give
#                          (regenerated with compiler/build/w1)
#   make bootstrap-update  regenerate bootstrap/w1.c (fixpoint from BOOT_W1,
#                          default build/bin/w1)
#   make std-test          the std tests (unit tests and examples) on w1's
#                          interpreter, the C target and the native target
#   make tutorial-check    the tutorial's examples run as its transcripts say
#                          (docs/tutorial/check.sh)
#   make tour              the Tour of W, build/tour/index.html; make
#                          tour-check: its commands exit as
#                          docs/tour/expected.txt says (gen.py --check)
#   make std-docs          regenerate the std reference docs/std from std's doc
#                          comments (tools/stddoc); make std-docs-fresh checks
#                          that it is up to date
#   make cc-cache-clean    empty build/cc-cache (see below); cc-cache-prune
#                          removes the entries not used for CC_CACHE_DAYS (14)
#                          days and keeps at most CC_CACHE_MB (1024) MB, most
#                          recently used first (check and check-all do)
#
# The compilers: build/bin/w1 is built from bootstrap/w1.c; it builds
# compiler/build/w1 from compiler/src, the w1 every check uses. stage0,
# the frozen C89 prototype, is kept as an optional differential tester:
# check-all runs its plain `make test` (on its interpreter) and the stage0
# route of the bootstrap (stage0 → w1 → bootstrap/w1.c), not its other
# configurations (sanitizers, emulated integers, its C target, fuzzing,
# benchmarks: stage0/Makefile, by hand). To use a new language feature in
# compiler/src, first implement it in w1, run bootstrap-update and commit
# bootstrap/w1.c; then use it.
#
# check (CHECK_OK; the targets of compiler/Makefile are described there):
#   w1-conformance     the conformance suite on w1's interpreter, every test
#   w1-test-native     the native target (compiler test-native): the tests
#                      that run a program, the std tests and w1's unit tests,
#                      as native executables
#   w1-test-c-smoke    the C target, a smoke test (compiler test-c-smoke):
#                      the few tests and std modules of
#                      compiler/tests/c_smoke.txt as C compiled with gcc -O0
#                      -Wall -Wextra -Werror
#   w1-unit            w1's unit tests on its interpreter
#   w1-parse-all, w1-check-valid, w1-check-self, w1-golden, bootstrap-fresh
#   std-test-interp    the std tests on w1's interpreter (the C and native
#                      targets run them in test-c* and test-native)
#   std-docs-fresh, rule-ids (tools/rule_ids.sh), coverage
#   (tools/coverage.sh), tutorial-check
#   std-os-interp, std-os-c, std-os-native   std on the real runtime
#                      (tools/std_os_test.sh: tests/std on each target)
#
# check-all (CHECK_ALL_OK): everything check does, and
#   w1-test-c          the C target (compiler test-c): as w1-test-native, the
#                      tests as C compiled with gcc -O2 -Wall -Wextra -Werror
#   w1-test-c-emul     the C target with -DW_EMULATE_I64 -DW_NO_POSIX
#   w1-test-c-asan     the C target with ASan + UBSan
#   w1-self-native     w1 built natively builds itself, writes the same C
#   boot-native-O2, boot-c89only, boot-stage0   bootstrap-check
#   stage0-test        stage0 `make test` (golden tests, the conformance
#                      suite on its interpreter, eval-consts,
#                      instrumentation, std tests)
#   extract-examples   spec section 22 matches the tests
#   tour-check         the tour's commands exit as expected
#
# The tests that do not depend on the backend (the conformance kinds check
# and compile-error) run once, in w1-conformance (and stage0-test); the
# backend checks run only the tests that run a program
# (tests/conformance/README.md "Backends").
#
# Time limits: the conformance runner, the std tests, the tutorial and the
# tour limit the CPU time of every process they start (ulimit -t, default
# 120 s), which machine load does not inflate, and the conformance runner
# has a generous wall-clock backstop (1200 s) against a command that
# blocks; no check measures speed.
#
# Each check is recorded in a stamp build/ok/NAME when it passes. It runs
# again only when a file it depends on changed (the sources of stage0, of
# w1, the conformance suite, std, the spec, the scripts, the Makefiles),
# so `make check` or `make check-all` after a small change runs only the
# checks that change affects; `make check-clean` forgets every result.
#
# A check that fails leaves no stamp.
#
# The checks run in parallel: CHECK_JOBS make jobs (default: the number of
# processors), and the conformance runners on the C and native targets
# build JOBS programs at a time each (default: 2 for check, whose native
# suite outlasts the other checks; 1 for check-all, which keeps the
# processors busy with several suites at once). The two multiply:
# keep CHECK_JOBS x JOBS near the number of processors, as more jobs only
# make them compete. The output of each
# check is printed as one block when it finishes. The C compiler runs on
# the C the tests generate go through tools/cc_cached.sh with the cache
# build/cc-cache (W_CCACHE= disables it), so an unchanged test program is
# not compiled again.

NPROC     := $(shell getconf _NPROCESSORS_ONLN 2> /dev/null || echo 4)
CHECK_JOBS ?= $(NPROC)
export JOBS
W_CCACHE  ?= $(CURDIR)/build/cc-cache
export W_CCACHE
OK         = build/ok
PAR        = $(MAKE) -j$(CHECK_JOBS) --output-sync=target --no-print-directory

# What the checks read (a check runs again when one of these changes).
S0_DEPS   := $(shell find stage0 -path stage0/build -prune -o -type f -print)
W1_DEPS   := $(shell find compiler -path compiler/build -prune -o -type f -print)
CONF_DEPS := $(shell find tests -type f)
STD_DEPS  := $(shell find std -type f)
TOOL_DEPS := $(wildcard tools/*.sh)
SPEC       = docs/spec.md
BOOT_DEPS  = bootstrap/w1.c bootstrap/gen.sh bootstrap/check_fresh.sh
# the stage0 suite; the w1 suites (w1 is built by build/bin/w1)
S0_IN      = Makefile $(S0_DEPS) $(CONF_DEPS) $(STD_DEPS) $(TOOL_DEPS)
W1_IN      = Makefile $(W1_DEPS) $(CONF_DEPS) $(STD_DEPS) $(TOOL_DEPS) bootstrap/w1.c

MAKE_STAGE0 = $(MAKE) -C stage0
MAKE_W1     = $(MAKE) -C compiler

# ---- the quick check ----------------------------------------------------

# (longest first: make starts them in this order)
CHECK_OK = w1-test-native w1-conformance w1-test-c-smoke \
           w1-parse-all w1-check-valid w1-check-self w1-golden bootstrap-fresh \
           std-test-interp std-docs-fresh rule-ids coverage tutorial-check \
           w1-unit std-os-interp std-os-c std-os-native

# the first step of check and check-all, while compiler/build/w1 is built
FIRST = cc-cache-prune w1-bin

check:
	$(PAR) $(FIRST)
	$(PAR) CHECK_PHASE=run JOBS=$(or $(JOBS),2) check-run
	@echo "check: all quick checks passed (make check-all runs everything)"

# ---- everything ---------------------------------------------------------

# (longest first) and CHECK_OK; stage0-test runs in the first step (it
# needs nothing else: see below)
CHECK_ALL_ONLY = w1-test-c-asan w1-test-c-emul boot-c89only boot-native-O2 \
                 w1-test-c boot-stage0 w1-self-native tour-check extract-examples \
                 stage0-test
CHECK_ALL_OK = $(CHECK_ALL_ONLY) $(CHECK_OK)

check-all:
	$(PAR) $(FIRST) $(OK)/stage0-test
	$(PAR) CHECK_PHASE=run JOBS=$(or $(JOBS),1) check-all-run
	@echo "check-all: all checks passed"

check-clean:
	rm -rf $(OK)

# (the checks as prerequisites, so that make does not report each one that
# is up to date)
check-run: $(addprefix $(OK)/,$(CHECK_OK))
	@:
check-all-run: $(addprefix $(OK)/,$(CHECK_ALL_OK))
	@:

# ---- builds shared by several checks ------------------------------------
#
# check and check-all run in two steps: first (FIRST) the executables
# several checks use are built: build/bin/w1 and with it compiler/build/w1;
# for check-all in parallel stage0's, by one sub-make (several sub-makes
# must not build the same files at once), then its test. Then the checks run
# (CHECK_PHASE=run), started in the order of CHECK_OK or CHECK_ALL_OK, as
# everything they share is built.

S0_BINS = build/w build/runner build/trace_check build/u64_test \
          build/fltfmt_test build/fltparse_test

stage0-bins:
	$(MAKE_STAGE0) $(S0_BINS)
w1-bin: build/bin/w1
	$(MAKE_W1) build/w1

# compiler/build/w1 is a prerequisite of the w1 checks; the compiler's
# sub-make decides whether it is out of date.  While the checks run it is
# only a file (built in the first step), and the stage0 checks wait for
# nothing (make would otherwise start the checks in another order).
ifneq ($(CHECK_PHASE),run)
compiler/build/w1: w1-bin
	@:
S0_FIRST = stage0-bins
endif

.PHONY: check check-all check-clean check-run check-all-run stage0-bins w1-bin

# ---- the checks ---------------------------------------------------------

$(OK):
	mkdir -p $@

# A check's recipe begins with $(BEGIN) and ends with $(END): the stamp gets
# the time the check started, so a file changed while it ran is newer.
BEGIN = @rm -f $@ && touch $@.start
END   = @mv -f $@.start $@

# stage0 (its plain configuration only: see the header)
$(OK)/stage0-test: $(S0_IN) | $(OK) $(S0_FIRST)
	$(BEGIN)
	$(MAKE_STAGE0) test
	$(END)

# the spec and the suite
$(OK)/rule-ids: Makefile $(SPEC) tools/rule_ids.sh | $(OK)
	$(BEGIN)
	sh tools/rule_ids.sh > /dev/null
	@echo "rule-ids: ok"
	$(END)
$(OK)/coverage: Makefile $(SPEC) $(TOOL_DEPS) $(CONF_DEPS) | $(OK)
	$(BEGIN)
	sh tools/coverage.sh
	$(END)
$(OK)/extract-examples: Makefile $(SPEC) $(TOOL_DEPS) $(CONF_DEPS) | $(OK)
	$(BEGIN)
	sh tools/extract_examples.sh --check
	$(END)

# w1 (compiler/build/w1 and the tests of compiler/Makefile)
W1_CHECKS = conformance unit parse-all check-valid check-self golden test-c-smoke test-c \
            test-c-emul test-c-asan test-native self-native
$(addprefix $(OK)/w1-,$(W1_CHECKS)): $(W1_IN) compiler/build/w1 | $(OK)
	$(BEGIN)
	$(MAKE_W1) $(@:$(OK)/w1-%=%)
	$(END)

# std: the tests on w1's interpreter, and the reference docs/std
DOC_DEPS := $(wildcard tools/stddoc/*.w docs/std/*.md)
$(OK)/std-test-interp: $(W1_IN) compiler/build/w1 | $(OK)
	$(BEGIN)
	sh tools/std_test.sh compiler/build/w1 interp build/std-test
	$(END)
# std on the real runtime (tests/std): every program on the three targets
$(OK)/std-os-interp $(OK)/std-os-c $(OK)/std-os-native: $(W1_IN) compiler/build/w1 | $(OK)
	$(BEGIN)
	CC="sh $(CURDIR)/tools/cc_cached.sh $(CC)" sh tools/std_os_test.sh compiler/build/w1 $(@:$(OK)/std-os-%=%) build/std-os-$(@:$(OK)/std-os-%=%) "-O2 -Wall -Wextra -Werror"
	$(END)
$(OK)/std-docs-fresh: $(W1_IN) $(DOC_DEPS) compiler/build/w1 | $(OK)
	$(BEGIN)
	sh tools/std_docs.sh --check compiler/build/w1
	$(END)

# the tutorial: its examples run as their transcripts say, and its
# Markdown shows them exactly (docs/tutorial/check.sh, interpreter only)
TUT_DEPS := $(shell find docs/tutorial -type f)
# (sources, never remade: make's built-in rules would make shop.out from
# the directory shop)
$(TUT_DEPS): ;
$(OK)/tutorial-check: $(W1_IN) $(TUT_DEPS) compiler/build/w1 | $(OK)
	$(BEGIN)
	W1=compiler/build/w1 sh docs/tutorial/check.sh
	$(END)
tutorial-check: w1-bin
	$(MAKE) CHECK_PHASE=run $(OK)/tutorial-check

# the tour: every command it runs exits as docs/tour/expected.txt says
TOUR_DEPS := $(shell find docs/tour -type f)
$(OK)/tour-check: $(W1_IN) $(TOUR_DEPS) compiler/build/w1 | $(OK)
	$(BEGIN)
	W1=compiler/build/w1 python3 docs/tour/gen.py --check
	$(END)
tour-check: w1-bin
	$(MAKE) CHECK_PHASE=run $(OK)/tour-check

std-test: w1-bin
	sh tools/std_test.sh compiler/build/w1 interp build/std-test
	CC="sh $(CURDIR)/tools/cc_cached.sh $(CC)" sh tools/std_test.sh compiler/build/w1 c build/std-test "-O2 -Wall -Wextra -Werror"
	sh tools/std_test.sh compiler/build/w1 native build/std-test
std-docs: w1-bin
	sh tools/std_docs.sh compiler/build/w1
std-docs-fresh: w1-bin
	$(MAKE) CHECK_PHASE=run $(OK)/std-docs-fresh

.PHONY: std-test std-docs std-docs-fresh tutorial-check tour-check

# ---- bootstrap ----------------------------------------------------------

CC         ?= cc
BOOT_W1    ?= build/bin/w1
BOOT_WARN   = -std=c89 -pedantic-errors -Wall -Wextra -Werror
BOOT_JOBS  ?= 3
# the configurations of bootstrap-check, CFLAGS per name: native 64-bit
# integers, and a C89-only host (emulated 64-bit integers, no POSIX)
BOOT_VARIANTS = native-O2 c89only
BOOT_CFLAGS_native-O2 = -O2 -DW_NATIVE_I64
BOOT_CFLAGS_c89only   = -O2 -DW_EMULATE_I64 -DW_NO_POSIX
# what w1's translation of compiler/src reads (gen.sh hashes the sources)
BOOT_GEN_IN = Makefile $(BOOT_DEPS) $(W1_DEPS) $(STD_DEPS)
STALE = { echo "bootstrap/w1.c is stale or not a fixpoint: run 'make bootstrap-update'"; exit 1; }

bootstrap: build/bin/w1

build/bin/w1: bootstrap/w1.c
	@mkdir -p build/bin
	sh tools/cc_cached.sh $(CC) -std=c89 -O2 -o $@ bootstrap/w1.c -lm

build/boot/w1-%: bootstrap/w1.c
	@mkdir -p build/boot
	$(CC) $(BOOT_WARN) $(BOOT_CFLAGS_$*) -o $@.tmp bootstrap/w1.c -lm
	mv -f $@.tmp $@

# (not intermediate files: kept after the check)
.SECONDARY: $(addprefix build/boot/w1-,$(BOOT_VARIANTS))

$(OK)/boot-%: build/boot/w1-% $(BOOT_GEN_IN) | $(OK)
	$(BEGIN)
	sh bootstrap/gen.sh build/boot/w1-$* build/boot/out-$*.c
	cmp build/boot/out-$*.c bootstrap/w1.c || $(STALE)
	@echo "bootstrap-check: w1 built with $(BOOT_CFLAGS_$*) reproduces bootstrap/w1.c"
	$(END)

# bootstrap/w1.c is not stale: compiler/build/w1 (built from the current
# sources) translates them into it (bootstrap/check_fresh.sh)
$(OK)/bootstrap-fresh: compiler/build/w1 $(W1_IN) $(BOOT_GEN_IN) | $(OK)
	$(BEGIN)
	sh bootstrap/check_fresh.sh compiler/build/w1
	$(END)

# the differential check: w1 built by stage0 translates the sources into
# bootstrap/w1.c too (the two routes to w1 agree)
$(OK)/boot-stage0: $(W1_IN) $(S0_DEPS) $(BOOT_GEN_IN) | $(OK) $(S0_FIRST)
	$(BEGIN)
	$(MAKE_W1) build/w1-stage0
	@mkdir -p build/boot
	sh bootstrap/gen.sh compiler/build/w1-stage0 build/boot/out-stage0.c
	cmp build/boot/out-stage0.c bootstrap/w1.c || $(STALE)
	@echo "bootstrap-check: w1 built by stage0 reproduces bootstrap/w1.c"
	$(END)

bootstrap-check-%: $(OK)/boot-%
	@:

bootstrap-check:
	$(MAKE) -j$(BOOT_JOBS) --output-sync=target stage0-bins w1-bin
	$(MAKE) -j$(BOOT_JOBS) --output-sync=target CHECK_PHASE=run $(addprefix $(OK)/boot-,$(BOOT_VARIANTS) stage0) $(OK)/bootstrap-fresh
	@echo "bootstrap-check: ok (bootstrap/w1.c is a fixpoint in every configuration)"

bootstrap-fresh:
	$(MAKE) $(OK)/bootstrap-fresh

bootstrap-update:
	@if [ "$(BOOT_W1)" = build/bin/w1 ]; then $(MAKE) build/bin/w1; fi
	CC="$(CC)" sh bootstrap/update.sh $(BOOT_W1)

# ---- the C compiler cache -----------------------------------------------

cc-cache-clean:
	rm -rf build/cc-cache
# entries not used for CC_CACHE_DAYS days, then the least recently used
# beyond CC_CACHE_MB megabytes (run by check and check-all)
CC_CACHE_DAYS ?= 14
CC_CACHE_MB ?= 1024
cc-cache-prune:
	@sh tools/cc_cache_prune.sh build/cc-cache $(CC_CACHE_DAYS) $(CC_CACHE_MB)

clean:
	rm -rf build

.PHONY: bootstrap bootstrap-check bootstrap-fresh bootstrap-update cc-cache-clean cc-cache-prune clean

# The Tour of W (docs/tour): runs every example with build/bin/w1 and writes
# build/tour/index.html.
tour: build/bin/w1
	python3 docs/tour/gen.py
.PHONY: tour
