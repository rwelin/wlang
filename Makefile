# Top-level targets for the W repository.
#
#   make check             the quick check for everyday changes (Raspberry Pi
#                          5: about 4.5 minutes from a clean tree, under one
#                          after editing a compiler source): see "check" below
#   make check-all         everything (about 26 minutes from a clean tree, a
#                          few after a change that leaves most generated C
#                          unchanged): see "check-all" below
#   make check-clean       forget which checks passed (the next check or
#                          check-all runs every check again)
#   make bootstrap         build/bin/w1: the compiler w1 from bootstrap/w1.c with
#                          only a C compiler: cc -std=c89 -O2 ... -lm
#   make bootstrap-check   the bootstrap chain: w1 built from bootstrap/w1.c (with
#                          native and emulated 64-bit integers, at -O0 and -O2,
#                          and with -DW_NO_POSIX, each under -std=c89
#                          -pedantic-errors -Wall -Wextra -Werror) translates
#                          compiler/src back into bootstrap/w1.c byte for byte,
#                          and so does w1 built by stage0
#                          (compiler/build/w1-stage0: the differential check)
#   make bootstrap-fresh   bootstrap/w1.c is what compiler/src and std give
#                          (regenerated with compiler/build/w1); also run by
#                          make -C compiler test
#   make bootstrap-update  regenerate bootstrap/w1.c (fixpoint from BOOT_W1,
#                          default build/bin/w1)
#   make std-test          the std tests (unit tests and examples) on w1's
#                          interpreter, the C target and the native target
#   make tutorial-check    the tutorial's examples run as its transcripts say
#                          (docs/tutorial/check.sh; part of check)
#   make std-docs          regenerate the std reference docs/std from std's doc
#                          comments (tools/stddoc); make std-docs-fresh checks
#                          that it is up to date (part of check)
#   make cc-cache-clean    empty build/cc-cache (see below); cc-cache-prune
#                          removes the entries not used for CC_CACHE_DAYS (14)
#                          days and keeps at most CC_CACHE_MB (1024) MB, most
#                          recently used first (check and check-all do)
#
# The compilers: build/bin/w1 is built from bootstrap/w1.c; it builds
# compiler/build/w1 from compiler/src, the w1 every check uses, which
# builds itself (compiler `make self`). stage0, the reference
# implementation, is tested on its own and builds w1 for the differential
# check (stage0 → w1 → bootstrap/w1.c). To use a new language feature in
# compiler/src, first implement it in w1, run bootstrap-update and commit
# bootstrap/w1.c; then use it.
#
# check (the quick check):
#   stage0 build and `make test` (golden tests, the conformance suite on the
#   interpreter, eval-consts, instrumentation, std tests)
#   compiler/build/w1 and, with it: the conformance suite on w1's
#   interpreter (compiler `make conformance`), the C target
#   (`make test-c`: the whole suite, std and unit tests, gcc -O2, native
#   64-bit integers), the native target (`make test-native`), parse-all,
#   check-valid, check-self, and bootstrap-fresh; the std tests on w1's
#   interpreter (std-test-interp; the C and native targets run them in
#   test-c and test-native) and std-docs-fresh
#   tools/rule_ids.sh and tools/coverage.sh; the tutorial's examples
#   (tutorial-check, docs/tutorial/check.sh)
#
# check-all: everything check does, and
#   stage0 `make test-asan` and `make test-emul` (the same tests on the
#   sanitizer build and the -DW_EMULATE_I64 build); `make test-c-emul` and
#   `make test-c-asan` (the C target with emulated 64-bit integers, and
#   with ASan + UBSan; `make test-c` is in check); `make fuzz` (short
#   default run) and `make bench-check` (run alone, on an idle machine)
#   tools/extract_examples.sh --check (spec section 22 matches the tests)
#   compiler `make unit` (w1's test blocks interpreted by stage0),
#   `test-c-emul`, `test-c-asan`, `self` (stage2), `self-native`,
#   `check-asan` (all of compiler `make test`, and more)
#   bootstrap-check (five builds of bootstrap/w1.c, and w1 built by stage0)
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
# build JOBS programs at a time each (default: CHECK_JOBS for check; 1 for
# check-all, which keeps the processors busy with several suites at once,
# and more jobs per suite only make them compete). The output of each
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
# the stage0 suites; the w1 suites (w1 is built by build/bin/w1); the w1
# suites that run stage0 too
S0_IN      = Makefile $(S0_DEPS) $(CONF_DEPS) $(STD_DEPS) $(TOOL_DEPS)
W1_IN      = Makefile $(W1_DEPS) $(CONF_DEPS) $(STD_DEPS) $(TOOL_DEPS) bootstrap/w1.c
W1_S0_IN   = $(W1_IN) $(S0_DEPS)

MAKE_STAGE0 = $(MAKE) -C stage0
MAKE_W1     = $(MAKE) -C compiler

# ---- the quick check ----------------------------------------------------

CHECK_OK = w1-test-c w1-test-native w1-conformance stage0-test \
           w1-parse-all w1-check-valid w1-check-self bootstrap-fresh \
           std-test-interp std-docs-fresh rule-ids coverage tutorial-check

check:
	$(PAR) cc-cache-prune w1-bin $(OK)/stage0-test
	$(PAR) CHECK_PHASE=run JOBS=$(or $(JOBS),$(CHECK_JOBS)) check-run
	@echo "check: all quick checks passed (make check-all runs everything)"

# ---- everything ---------------------------------------------------------

# longest first (make starts them in this order)
CHECK_ALL_OK = w1-test-c-asan stage0-test-c-asan boot-emul-O2 w1-test-c-emul \
               stage0-test-c-emul boot-native-O2 w1-test-c stage0-test-c \
               boot-native-O0 boot-emul-O0 boot-c89only boot-stage0 w1-self-native \
               w1-test-native stage0-fuzz stage0-test-asan w1-self w1-unit \
               w1-check-asan w1-conformance stage0-test stage0-test-emul \
               w1-parse-all w1-check-valid w1-check-self bootstrap-fresh \
               std-test-interp std-docs-fresh rule-ids coverage extract-examples \
               tutorial-check
# the bootstrap compilers check-all builds in its first step (while w1 is
# compiled); the others are built by their checks
BOOT_EARLY = native-O0 emul-O0 c89only

check-all:
	$(PAR) BOOT_AFTER=stage0-bins cc-cache-prune w1-bin stage0-bins-all $(addprefix build/boot/w1-,$(BOOT_EARLY))
	$(MAKE) --no-print-directory $(OK)/stage0-bench-check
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
# check and check-all run in steps: first the executables several checks
# use are built (stage0's by one sub-make, as several sub-makes must not
# build the same files at once; in parallel build/bin/w1 and with it
# compiler/build/w1, and for check: stage0's tests, for check-all: the
# other stage0 executables and the BOOT_EARLY bootstrap compilers);
# check-all then runs
# bench-check alone; then the checks run (CHECK_PHASE=run), started in the
# order of CHECK_OK or CHECK_ALL_OK, as everything they share is built.

S0_BINS = build/w build/runner build/trace_check build/u64_test \
          build/fltfmt_test build/fltparse_test
S0_BINS_ALL = $(S0_BINS) build/w-asan build/w-emul build/fltfmt_test_san build/fuzz

stage0-bins:
	$(MAKE_STAGE0) $(S0_BINS)
stage0-bins-all: stage0-bins
	$(MAKE_STAGE0) $(S0_BINS_ALL)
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

.PHONY: check check-all check-clean check-run check-all-run stage0-bins stage0-bins-all w1-bin boot-bins

# ---- the checks ---------------------------------------------------------

$(OK):
	mkdir -p $@

# A check's recipe begins with $(BEGIN) and ends with $(END): the stamp gets
# the time the check started, so a file changed while it ran is newer.
BEGIN = @rm -f $@ && touch $@.start
END   = @mv -f $@.start $@

# stage0
$(OK)/stage0-test $(OK)/stage0-test-asan $(OK)/stage0-test-emul \
$(OK)/stage0-test-c $(OK)/stage0-test-c-emul $(OK)/stage0-test-c-asan: $(S0_IN) | $(OK) $(S0_FIRST)
	$(BEGIN)
	$(MAKE_STAGE0) $(@:$(OK)/stage0-%=%)
	$(END)
$(OK)/stage0-fuzz: $(S0_IN) | $(OK) $(S0_FIRST)
	$(BEGIN)
	$(MAKE_STAGE0) fuzz
	$(END)
$(OK)/stage0-bench-check: Makefile $(S0_DEPS) | $(OK) $(S0_FIRST)
	$(BEGIN)
	$(MAKE_STAGE0) bench-check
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

# w1 (compiler/build/w1 and the tests of compiler/Makefile; unit and
# check-asan run w1's sources on stage0)
W1_CHECKS = conformance parse-all check-valid check-self test-c test-c-emul \
            test-c-asan test-native self self-native
$(addprefix $(OK)/w1-,$(W1_CHECKS)): $(W1_IN) compiler/build/w1 | $(OK)
	$(BEGIN)
	$(MAKE_W1) $(@:$(OK)/w1-%=%)
	$(END)
$(OK)/w1-unit $(OK)/w1-check-asan: $(W1_S0_IN) | $(OK) $(S0_FIRST)
	$(BEGIN)
	$(MAKE_W1) $(@:$(OK)/w1-%=%)
	$(END)

# std: the tests on w1's interpreter, and the reference docs/std
DOC_DEPS := $(wildcard tools/stddoc/*.w docs/std/*.md)
$(OK)/std-test-interp: $(W1_IN) compiler/build/w1 | $(OK)
	$(BEGIN)
	sh tools/std_test.sh compiler/build/w1 interp build/std-test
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

std-test: w1-bin
	sh tools/std_test.sh compiler/build/w1 interp build/std-test
	CC="sh $(CURDIR)/tools/cc_cached.sh $(CC)" sh tools/std_test.sh compiler/build/w1 c build/std-test "-O2 -Wall -Wextra -Werror"
	sh tools/std_test.sh compiler/build/w1 native build/std-test
std-docs: w1-bin
	sh tools/std_docs.sh compiler/build/w1
std-docs-fresh: w1-bin
	$(MAKE) CHECK_PHASE=run $(OK)/std-docs-fresh

.PHONY: std-test std-docs std-docs-fresh tutorial-check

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
# (check-all builds them in its first step, after stage0's executables:
# BOOT_AFTER=stage0-bins)
boot-bins: $(addprefix build/boot/w1-,$(BOOT_VARIANTS))
$(addprefix build/boot/w1-,$(BOOT_VARIANTS)): | $(BOOT_AFTER)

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
$(OK)/boot-stage0: $(W1_S0_IN) $(BOOT_GEN_IN) | $(OK) $(S0_FIRST)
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
	$(MAKE) -j$(BOOT_JOBS) --output-sync=target BOOT_AFTER=stage0-bins stage0-bins w1-bin boot-bins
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
