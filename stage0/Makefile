# stage0 - the C89 prototype compiler for W.
#
#   make            build build/w (optimised, -O2)
#   make debug      build build/w-debug (-O0 -g)
#   make asan       build build/w-asan (address + undefined sanitizers)
#   make test       build and run all tests
#   make test-asan  run all tests against the sanitizer build
#   make test-emul  run all tests against build/w-emul, built with
#                   -DW_EMULATE_I64 (the interpreter's portable 64-bit path)
#   make test-c     the conformance suite on the C target (run.sh
#                   W_BACKEND=c: w build --target=c, gcc -O2 -Wall -Wextra
#                   -Werror, run), the C interop test (tests/c_interop) and
#                   the std tests built as C test programs
#   make test-c-emul  the same with the generated C compiled -DW_EMULATE_I64
#   make test-c-asan  the same with the generated C compiled with
#                   -fsanitize=address,undefined
#                   (the known conformance failures: known-failures.txt)
#   make update-golden  rewrite expected test outputs (review the diff)
#   make bench      generate large files and report lex+parse and
#                   lex+parse+check throughput
#   make bench-c    interpreter vs C target (bench/run_c.sh)
#   make bench-ptrsize  pointer-size experiment (bench/ptrsize/run.sh)
#   make bench-check  fail if lex+parse+check of the 1M-line benchmark
#                   exceeds the threshold (bench/check.sh)
#   make fuzz       mutate the conformance sources and generate random
#                   programs; run them through build/w-asan (check, then run
#                   with a step limit); fail on crashes, sanitizer reports,
#                   hangs or exit statuses outside the spec's set.
#                   FUZZ_SEED=N (default 1), FUZZ_ITERS=N (default 2000,
#                   about 1.5 minutes), FUZZ_TIMEOUT=SECS (default 10);
#                   findings are saved in build/fuzz-findings/

CC       = gcc
STRICT   = -std=c89 -pedantic-errors -Wall -Wextra -Werror
CFLAGS  ?= -O2
BUILD    = build

SRCS = src/base.c src/arena.c src/intern.c src/u64.c src/token.c src/file.c \
       src/diag.c src/lexer.c src/ast.c src/parser.c src/osdir.c src/types.c \
       src/value.c src/load.c src/check.c src/check_type.c src/check_expr.c \
       src/check_call.c src/check_stmt.c src/check_decl.c src/check_ct.c \
       src/check_generic.c src/purity.c \
       src/fltfmt.c src/fltparse.c src/instr.c src/dump.c src/ir.c src/lower.c src/interp.c src/host.c src/cgen.c \
       src/main.c $(BUILD)/rt_text.c
LIBS = -lm
HDRS = $(wildcard src/*.h)
# the C target's runtime (rt/), embedded into the compiler as text
RT = rt/head.h rt/body.c src/fltfmt.c

all: $(BUILD)/w

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/rt_text.c: $(RT) rt/embed.sh | $(BUILD)
	sh rt/embed.sh $(RT) > $@

# The four builds of the compiler, each from its own object files
# ($(BUILD)/obj-NAME/, one per source file, so that make -j compiles them in
# parallel and a change recompiles only what it affects; every object
# depends on all headers):
#   w        $(CFLAGS)             the normal build
#   w-debug  -O0 -g
#   w-asan   address + undefined sanitizers
#   w-emul   -DW_EMULATE_I64      (the interpreter's portable 64-bit path)
VFLAGS_w       = $(CFLAGS)
VFLAGS_w-debug = -O0 -g
VFLAGS_w-asan  = -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all
VFLAGS_w-emul  = -O2 -DW_EMULATE_I64
OBJNAMES = $(notdir $(SRCS:.c=.o))
define variant
$(BUILD)/obj-$(1)/%.o: src/%.c $(HDRS) | $(BUILD)/obj-$(1)
	$$(CC) $$(STRICT) $$(VFLAGS_$(1)) -c -o $$@ $$<
$(BUILD)/obj-$(1)/rt_text.o: $(BUILD)/rt_text.c $(HDRS) | $(BUILD)/obj-$(1)
	$$(CC) $$(STRICT) $$(VFLAGS_$(1)) -Isrc -c -o $$@ $$<
$(BUILD)/obj-$(1):
	mkdir -p $$@
$(BUILD)/$(1): $(addprefix $(BUILD)/obj-$(1)/,$(OBJNAMES))
	$$(CC) $$(STRICT) $$(VFLAGS_$(1)) -o $$@ $$^ $$(LIBS)
endef
$(foreach v,w w-debug w-asan w-emul,$(eval $(call variant,$(v))))

$(BUILD)/u64_test: tests/u64_test.c src/u64.c src/u64.h | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/u64_test.c src/u64.c

$(BUILD)/fltfmt_test: tests/fltfmt_test.c src/fltfmt.c src/fltfmt.h | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/fltfmt_test.c src/fltfmt.c -lm

$(BUILD)/fltfmt_test_san: tests/fltfmt_test.c src/fltfmt.c src/fltfmt.h | $(BUILD)
	$(CC) $(STRICT) -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -o $@ tests/fltfmt_test.c src/fltfmt.c -lm

$(BUILD)/fltparse_test: tests/fltparse_test.c src/fltparse.c src/fltparse.h src/fltfmt.c src/fltfmt.h | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/fltparse_test.c src/fltparse.c src/fltfmt.c -lm

$(BUILD)/trace_check: tests/trace_check.c | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/trace_check.c

$(BUILD)/runner: tests/runner.c | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/runner.c

$(BUILD)/fuzz: tests/fuzz.c | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/fuzz.c

# each test target works in its own scratch directory $(WORK), so that
# several can run at once (make -j test test-asan ...)
WORK = $(BUILD)/work/$@
TESTS = tests/cases/*.txt tests/examples/*.w $(wildcard tests/programs/*/)
# the conformance suite (../tests/conformance, independent of stage0; the
# known failures of stage0 in known-failures.txt) and the stage0-only
# eval-consts self-test
RUNTESTS = XFAIL=$(CURDIR)/known-failures.txt sh ../tests/conformance/run.sh
define run_evalconsts
	@mkdir -p $(WORK); for t in tests/evalconsts/*.w; do $(1) eval-consts $$t > $(WORK)/evalconsts.out 2>&1 && cmp -s $(WORK)/evalconsts.out $${t%.w}.stdout || { echo "FAIL eval-consts $$t"; diff $${t%.w}.stdout $(WORK)/evalconsts.out | head -20; exit 1; }; done; echo "eval-consts tests passed"
endef
# the std modules with test blocks that stage0 can compile (../tools/std_test_modules.sh
# --stage0: not the w1-only ones of ../tools/std_w1_only.txt), run by `w test`
STDTESTS := $(shell sh ../tools/std_test_modules.sh --stage0)
define run_std_tests
	@mkdir -p $(WORK); for m in $(STDTESTS); do o=$(WORK)/std_$$(echo $$m | tr / _).out; $(1) test ../std/$$m > $$o 2>&1 || { cat $$o; exit 1; }; done; echo "std tests: $(STDTESTS) passed"
endef

debug: $(BUILD)/w-debug
asan: $(BUILD)/w-asan

test: $(BUILD)/w $(BUILD)/u64_test $(BUILD)/fltfmt_test $(BUILD)/fltparse_test $(BUILD)/runner $(BUILD)/trace_check
	$(BUILD)/u64_test
	$(BUILD)/fltfmt_test
	$(BUILD)/fltparse_test
	mkdir -p $(WORK)/tests
	$(BUILD)/runner $(BUILD)/w $(WORK)/tests $(TESTS)
	$(RUNTESTS) $(BUILD)/w
	$(call run_evalconsts,$(BUILD)/w)
	sh tests/instr_check.sh $(BUILD)/w $(BUILD)/trace_check $(CURDIR)/$(WORK)/instr
	$(call run_std_tests,$(BUILD)/w)

test-asan: $(BUILD)/w-asan $(BUILD)/u64_test $(BUILD)/fltfmt_test_san $(BUILD)/runner $(BUILD)/trace_check
	$(BUILD)/u64_test
	$(BUILD)/fltfmt_test_san
	mkdir -p $(WORK)/tests
	$(BUILD)/runner $(BUILD)/w-asan $(WORK)/tests $(TESTS)
	$(RUNTESTS) $(BUILD)/w-asan
	$(call run_evalconsts,$(BUILD)/w-asan)
	sh tests/instr_check.sh $(BUILD)/w-asan $(BUILD)/trace_check $(CURDIR)/$(WORK)/instr
	$(call run_std_tests,$(BUILD)/w-asan)

test-emul: $(BUILD)/w-emul $(BUILD)/runner $(BUILD)/trace_check
	mkdir -p $(WORK)/tests
	$(BUILD)/runner $(BUILD)/w-emul $(WORK)/tests $(TESTS)
	$(RUNTESTS) $(BUILD)/w-emul
	$(call run_evalconsts,$(BUILD)/w-emul)
	sh tests/instr_check.sh $(BUILD)/w-emul $(BUILD)/trace_check $(CURDIR)/$(WORK)/instr
	$(call run_std_tests,$(BUILD)/w-emul)

# The C compiler for the generated C of the tests: through the cache of
# ../tools/cc_cached.sh (an unchanged program is not compiled again) unless
# W_CCACHE is set empty
W_CCACHE ?= $(abspath ../build/cc-cache)
export W_CCACHE
CCW = $(if $(W_CCACHE),sh $(abspath ../tools/cc_cached.sh) $(CC),$(CC))
# The C target: the conformance suite through run.sh W_BACKEND=c, the C
# interop harness and the std tests, with the generated C compiled by
# $(CC) -std=c89 -pedantic-errors plus $(1) (run.sh adds nothing else).
CWARN = -Wall -Wextra -Werror
define run_c_tests
	@$(MAKE) --no-print-directory check-c-names
	W_BACKEND=c W_CC="$(CCW)" W_CFLAGS="$(1)" $(2) $(RUNTESTS) $(BUILD)/w
	CC=$(CC) CFLAGS_EXTRA="$(1)" sh tests/c_interop/run.sh $(BUILD)/w $(CURDIR)/$(WORK)/c_interop
	@mkdir -p $(WORK)/cstd; for m in $(STDTESTS); do o=$(WORK)/cstd/$$(echo $$m | tr / _); $(BUILD)/w build --target=c --test -o $$o.c ../std/$$m && $(CCW) -std=c89 -pedantic-errors $(1) -o $$o $$o.c -lm && $(2) $$o > $$o.out 2>&1 || { echo "FAIL std test $$m (C target)"; cat $$o.out; exit 1; }; done; echo "std tests (C target): $(STDTESTS) passed"
endef
# The C names of W functions begin with "wf_" (src/cgen.c FN_PREFIX); no
# identifier of the prelude, runtime or float formatter may (bug 002).
check-c-names:
	@if grep -n 'wf_' rt/head.h rt/body.c src/fltfmt.c; then echo "FAIL: the C prelude/runtime uses the prefix wf_ reserved for W functions"; exit 1; fi
	@echo "check-c-names: ok"

CSAN = -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
# detect_leaks=0: W programs may exit without freeing (not an error);
# detect_stack_use_after_return=0: the stack-overflow probe needs locals on
# the real C stack
CSAN_ENV = ASAN_OPTIONS=detect_leaks=0:detect_stack_use_after_return=0 W_CONFIG=c-asan

test-c: $(BUILD)/w
	$(call run_c_tests,-O2 $(CWARN))

test-c-emul: $(BUILD)/w
	$(call run_c_tests,-O2 -DW_EMULATE_I64 $(CWARN))

test-c-asan: $(BUILD)/w
	$(call run_c_tests,$(CSAN) $(CWARN),$(CSAN_ENV))

# Rewrites expected outputs from the current compiler.  Review the diff!
update-golden: $(BUILD)/w $(BUILD)/runner
	mkdir -p $(BUILD)/tests
	$(BUILD)/runner --update $(BUILD)/w $(BUILD)/tests $(TESTS)

bench: $(BUILD)/w
	sh bench/run.sh $(BUILD)/w
	sh bench/run_check.sh $(BUILD)/w
	sh bench/run_generic.sh $(BUILD)/w

bench-c: $(BUILD)/w
	sh bench/run_c.sh $(BUILD)/w 5

bench-ptrsize: $(BUILD)/w
	sh bench/ptrsize/run.sh $(BUILD)/w 5

# fails if lex+parse+check of the 1M-line benchmark is slower than the
# threshold in bench/check.sh (BENCH_CHECK_MAX=SECS overrides it)
bench-check: $(BUILD)/w
	sh bench/check.sh $(BUILD)/w

FUZZ_SEED    ?= 1
FUZZ_ITERS   ?= 2000
FUZZ_TIMEOUT ?= 10
fuzz: $(BUILD)/w-asan $(BUILD)/fuzz
	find ../tests/conformance -name '*.w' -size -64k | LC_ALL=C sort > $(BUILD)/fuzz-corpus.txt
	rm -rf $(BUILD)/fuzz-work
	ASAN_OPTIONS=detect_leaks=1 $(BUILD)/fuzz -s $(FUZZ_SEED) -n $(FUZZ_ITERS) -t $(FUZZ_TIMEOUT) \
	    -d $(BUILD)/fuzz-work -o $(BUILD)/fuzz-findings $(CURDIR)/$(BUILD)/w-asan $(BUILD)/fuzz-corpus.txt

clean:
	rm -rf $(BUILD)

.PHONY: all debug asan test test-asan test-emul test-c test-c-emul test-c-asan check-c-names bench-c bench-ptrsize update-golden bench bench-check fuzz clean
