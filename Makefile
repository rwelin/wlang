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
#   make check-times       the checks that passed, longest first, with the
#                          seconds each took (build/ok/NAME.time)
#   make bootstrap         build/bin/w1: the compiler w1 from bootstrap/w1.c with
#                          only a C compiler: cc -std=c89 -pedantic-errors
#                          -Wall -Wextra -Werror -O2 ... -lm
#   make bootstrap-check   the bootstrap chain: w1 built from bootstrap/w1.c
#                          translates compiler/src back into bootstrap/w1.c
#                          byte for byte: build/bin/w1 (boot-fixpoint: its
#                          translation is compiler/build/w1.c), w1 with
#                          emulated 64-bit integers and no POSIX, a C89-only
#                          host (boot-c89only, -O2), and w1 built with ASan +
#                          UBSan (boot-asan: w1's own code under the
#                          sanitizers; clang if installed); all -std=c89
#                          -pedantic-errors -Wall -Wextra -Werror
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
# compiler/build/w1 from compiler/src, the w1 every check uses (README.md
# "The compiler" draws the chain). To use a new language feature in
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
#   w1-parse-all, w1-check-valid, w1-check-self, w1-golden, bootstrap-fresh,
#   boot-fixpoint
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
#   w1-test-c-emul     the C target with -DW_EMULATE_I64 -DW_NO_POSIX, the
#                      programs with 64-bit arithmetic or system calls
#                      (compiler/tests/c_select.sh; the others only compile)
#   w1-test-c-asan     the C target with ASan + UBSan (clang if installed),
#                      the programs with memory or arithmetic
#   w1-self-native     w1 built natively builds itself, writes the same C
#                      (a second, independent code generator agrees)
#   boot-c89only, boot-asan   bootstrap-check
#   extract-examples   spec section 22 matches the tests
#   tour-check         the tour's commands exit as expected
#
# The tests that do not depend on the backend (the conformance kinds check
# and compile-error) run once, in w1-conformance; the backend checks run only the tests that run a program
# (tests/conformance/README.md "Backends").
#
# Time limits: the conformance runner, the std tests, the tutorial and the
# tour limit the CPU time of every process they start (ulimit -t, default
# 120 s), which machine load does not inflate, and the conformance runner
# has a generous wall-clock backstop (1200 s) against a command that
# blocks; no check measures speed.
#
# Each check is recorded in a stamp build/ok/NAME when it passes. It runs
# again only when a file it depends on changed (the sources of w1, the
# conformance suite, std, the spec, the scripts, the Makefiles),
# so `make check` or `make check-all` after a small change runs only the
# checks that change affects; `make check-clean` forgets every result.
#
# A check that fails leaves no stamp.
#
# The checks run in parallel, CHECK_JOBS jobs in all (default: the number
# of processors), in one pool: make's job slots. The suites of the C and
# native targets build up to JOBS programs at a time each (default 4), and
# each build waits for a slot (tools/slot.sh), so a suite that is left
# alone at the end gets every slot:
#
#   slots   [asan builds.......................................]
#   (4)     [emul builds...........] [asan builds..............]
#           [boot-asan.....][c builds.........] [asan builds...]
#           [conformance][boot-c89only][std-os-c][...] [asan...]
#
# The output of each check is printed as one block when it finishes. The
# C compiler runs on the C the tests generate go through tools/cc_cached.sh
# with the cache build/cc-cache (W_CCACHE= disables it), so an unchanged
# test program is not compiled again.

NPROC     := $(shell getconf _NPROCESSORS_ONLN 2> /dev/null || echo 4)
CHECK_JOBS ?= $(NPROC)
JOBS      ?= 4
export JOBS
# the C compiler of the ASan + UBSan builds: clang if installed (faster
# under the sanitizers), else CC
ASAN_CC   := $(shell command -v clang > /dev/null 2>&1 && echo clang || echo $(CC))
export ASAN_CC
W_CCACHE  ?= $(CURDIR)/build/cc-cache
export W_CCACHE
OK         = build/ok
PAR        = $(MAKE) -j$(CHECK_JOBS) --output-sync=target --no-print-directory

# What the checks read (a check runs again when one of these changes).
W1_DEPS   := $(shell find compiler -path compiler/build -prune -o -type f -print)
CONF_DEPS := $(shell find tests -type f)
STD_DEPS  := $(shell find std -type f)
TOOL_DEPS := $(wildcard tools/*.sh)
SPEC       = docs/spec.md
BOOT_DEPS  = bootstrap/w1.c bootstrap/gen.sh bootstrap/check_fresh.sh
# the w1 suites (w1 is built by build/bin/w1)
W1_IN      = Makefile $(W1_DEPS) $(CONF_DEPS) $(STD_DEPS) $(TOOL_DEPS) bootstrap/w1.c

MAKE_W1     = $(MAKE) -C compiler

# ---- the quick check ----------------------------------------------------

# (longest first: make starts them in this order)
CHECK_OK = w1-test-native w1-conformance w1-test-c-smoke \
           w1-parse-all w1-check-valid w1-check-self w1-golden bootstrap-fresh \
           std-test-interp std-docs-fresh rule-ids coverage tutorial-check \
           w1-unit std-os-interp std-os-c std-os-native boot-fixpoint

# the first step of check and check-all, while compiler/build/w1 is built
# (and build/ok: a check waiting for it would start late)
FIRST = cc-cache-prune w1-bin $(OK)

check:
	$(PAR) $(FIRST)
	$(PAR) CHECK_PHASE=run check-run
	@echo "check: all quick checks passed (make check-all runs everything)"

# ---- everything ---------------------------------------------------------

# (longest first) and CHECK_OK but the C smoke test (test-c runs every
# program it runs)
CHECK_ALL_ONLY = w1-test-c-asan w1-test-c-emul boot-asan boot-c89only \
                 w1-test-c w1-self-native tour-check extract-examples
CHECK_ALL_OK = $(CHECK_ALL_ONLY) $(filter-out w1-test-c-smoke,$(CHECK_OK))

check-all:
	$(PAR) $(FIRST)
	$(PAR) CHECK_PHASE=run check-all-run
	@echo "check-all: all checks passed"

check-clean:
	rm -rf $(OK)

# the checks that passed, longest first, with the seconds each took
check-times:
	@for f in $(OK)/*.time; do [ -f "$$f" ] && printf '%6s s  %s\n' "$$(cat $$f)" "$$(basename $$f .time)"; done | sort -rn

# (the checks as prerequisites, so that make does not report each one that
# is up to date)
check-run: $(addprefix $(OK)/,$(CHECK_OK))
	@:
check-all-run: $(addprefix $(OK)/,$(CHECK_ALL_OK))
	@:

# ---- builds shared by several checks ------------------------------------
#
# check and check-all run in two steps: first (FIRST) the executables
# several checks use are built: build/bin/w1 and with it compiler/build/w1,
# by one sub-make (several sub-makes must not build the same files at
# once). Then the checks run
# (CHECK_PHASE=run), started in the order of CHECK_OK or CHECK_ALL_OK, as
# everything they share is built.

w1-bin: build/bin/w1
	$(MAKE_W1) build/w1

# compiler/build/w1 is a prerequisite of the w1 checks; the compiler's
# sub-make decides whether it is out of date.  While the checks run it is
# only a file (built in the first step).
ifneq ($(CHECK_PHASE),run)
compiler/build/w1: w1-bin
	@:
endif

.PHONY: check check-all check-clean check-times check-run check-all-run w1-bin

# ---- the checks ---------------------------------------------------------

$(OK):
	mkdir -p $@

# A check's recipe begins with $(BEGIN) and ends with $(END): the stamp gets
# the time the check started, so a file changed while it ran is newer, and
# NAME.time the seconds it took (wall clock; make check-times lists them).
BEGIN = @rm -f $@ $@.time && date +%s > $@.start
END   = @echo $$(($$(date +%s) - $$(cat $@.start))) > $@.time && mv -f $@.start $@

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
	JOBS=1 sh tools/std_test.sh compiler/build/w1 interp build/std-test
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
	JOBS=1 sh tools/std_test.sh compiler/build/w1 interp build/std-test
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
BOOT_JOBS  ?= 2
# the configurations of bootstrap-check, CFLAGS per name: native 64-bit
# integers, a C89-only host (emulated 64-bit integers, no POSIX), and
# ASan + UBSan (w1 may exit without freeing: no leak check)
BOOT_VARIANTS = c89only asan
BOOT_CFLAGS_c89only   = -O2 -DW_EMULATE_I64 -DW_NO_POSIX
BOOT_CFLAGS_asan      = -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
                        -fno-omit-frame-pointer -DW_NATIVE_I64
# what w1's translation of compiler/src reads (gen.sh hashes the sources)
BOOT_GEN_IN = Makefile $(BOOT_DEPS) $(W1_DEPS) $(STD_DEPS)
STALE = { echo "bootstrap/w1.c is stale or not a fixpoint: run 'make bootstrap-update'"; exit 1; }

bootstrap: build/bin/w1

build/bin/w1: bootstrap/w1.c
	@mkdir -p build/bin
	sh tools/cc_cached.sh $(CC) $(BOOT_WARN) -O2 -o $@ bootstrap/w1.c -lm

BOOT_CC_asan = $(ASAN_CC)
build/boot/w1-%: bootstrap/w1.c
	@mkdir -p build/boot
	$(or $(BOOT_CC_$*),$(CC)) $(BOOT_WARN) $(BOOT_CFLAGS_$*) -o $@.tmp bootstrap/w1.c -lm
	mv -f $@.tmp $@

# (not intermediate files: kept after the check)
.SECONDARY: $(addprefix build/boot/w1-,$(BOOT_VARIANTS))

$(OK)/boot-%: build/boot/w1-% $(BOOT_GEN_IN) | $(OK)
	$(BEGIN)
	ASAN_OPTIONS=detect_leaks=0 sh bootstrap/gen.sh build/boot/w1-$* build/boot/out-$*.c
	cmp build/boot/out-$*.c bootstrap/w1.c || $(STALE)
	@echo "bootstrap-check: w1 built with $(BOOT_CFLAGS_$*) reproduces bootstrap/w1.c"
	$(END)

# bootstrap/w1.c is a fixpoint of build/bin/w1 (compiled from it): the C
# that build/bin/w1 wrote for compiler/src, compiler/build/w1.c, is
# bootstrap/w1.c without its header comment (bootstrap/gen.sh)
$(OK)/boot-fixpoint: compiler/build/w1 $(BOOT_GEN_IN) | $(OK)
	$(BEGIN)
	sed '1,/^ \*\/$$/d' bootstrap/w1.c | cmp - compiler/build/w1.c || $(STALE)
	@echo "boot-fixpoint: build/bin/w1 reproduces bootstrap/w1.c"
	$(END)

# bootstrap/w1.c is not stale: compiler/build/w1 (built from the current
# sources) translates them into it (bootstrap/check_fresh.sh)
$(OK)/bootstrap-fresh: compiler/build/w1 $(W1_IN) $(BOOT_GEN_IN) | $(OK)
	$(BEGIN)
	sh bootstrap/check_fresh.sh compiler/build/w1
	$(END)

bootstrap-check-%: $(OK)/boot-%
	@:

bootstrap-check:
	$(MAKE) w1-bin
	$(MAKE) -j$(BOOT_JOBS) --output-sync=target CHECK_PHASE=run $(addprefix $(OK)/boot-,$(BOOT_VARIANTS) fixpoint) $(OK)/bootstrap-fresh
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
