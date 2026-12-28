# stage0 - the C89 prototype compiler for W.
#
#   make            build build/w (optimised, -O2)
#   make debug      build build/w-debug (-O0 -g)
#   make asan       build build/w-asan (address + undefined sanitizers)
#   make test       build and run all tests
#   make test-asan  run all tests against the sanitizer build
#   make test-emul  run all tests against build/w-emul, built with
#                   -DW_EMULATE_I64 (the interpreter's portable 64-bit path)
#   make update-golden  rewrite expected test outputs (review the diff)
#   make bench      generate large files and report lex+parse and
#                   lex+parse+check throughput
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
       src/fltfmt.c src/instr.c src/dump.c src/ir.c src/lower.c src/interp.c src/host.c src/main.c
LIBS = -lm
HDRS = $(wildcard src/*.h)

all: $(BUILD)/w

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/w: $(SRCS) $(HDRS) | $(BUILD)
	$(CC) $(STRICT) $(CFLAGS) -o $@ $(SRCS) $(LIBS)

$(BUILD)/w-debug: $(SRCS) $(HDRS) | $(BUILD)
	$(CC) $(STRICT) -O0 -g -o $@ $(SRCS) $(LIBS)

$(BUILD)/w-asan: $(SRCS) $(HDRS) | $(BUILD)
	$(CC) $(STRICT) -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -o $@ $(SRCS) $(LIBS)

$(BUILD)/w-emul: $(SRCS) $(HDRS) | $(BUILD)
	$(CC) $(STRICT) -O2 -DW_EMULATE_I64 -o $@ $(SRCS) $(LIBS)

$(BUILD)/u64_test: tests/u64_test.c src/u64.c src/u64.h | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/u64_test.c src/u64.c

$(BUILD)/fltfmt_test: tests/fltfmt_test.c src/fltfmt.c src/fltfmt.h | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/fltfmt_test.c src/fltfmt.c -lm

$(BUILD)/fltfmt_test_san: tests/fltfmt_test.c src/fltfmt.c src/fltfmt.h | $(BUILD)
	$(CC) $(STRICT) -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -o $@ tests/fltfmt_test.c src/fltfmt.c -lm

$(BUILD)/trace_check: tests/trace_check.c | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/trace_check.c

$(BUILD)/runner: tests/runner.c | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/runner.c

$(BUILD)/fuzz: tests/fuzz.c | $(BUILD)
	$(CC) $(STRICT) -O2 -o $@ tests/fuzz.c

TESTS = tests/cases/*.txt tests/examples/*.w $(wildcard tests/programs/*/)
# the conformance suite (../tests/conformance, independent of stage0) and the
# stage0-only eval-consts self-test
RUNTESTS = sh ../tests/conformance/run.sh
define run_evalconsts
	@for t in tests/evalconsts/*.w; do $(1) eval-consts $$t > $(BUILD)/evalconsts.out 2>&1 && cmp -s $(BUILD)/evalconsts.out $${t%.w}.stdout || { echo "FAIL eval-consts $$t"; diff $${t%.w}.stdout $(BUILD)/evalconsts.out | head -20; exit 1; }; done; echo "eval-consts tests passed"
endef
# std modules with test blocks, run by `w test`
STDTESTS = mem list map pool
define run_std_tests
	@for m in $(STDTESTS); do $(1) test ../std/$$m > $(BUILD)/std_$$m.out 2>&1 || { cat $(BUILD)/std_$$m.out; exit 1; }; done; echo "std tests: $(STDTESTS) passed"
endef

debug: $(BUILD)/w-debug
asan: $(BUILD)/w-asan

test: $(BUILD)/w $(BUILD)/u64_test $(BUILD)/fltfmt_test $(BUILD)/runner $(BUILD)/trace_check
	$(BUILD)/u64_test
	$(BUILD)/fltfmt_test
	mkdir -p $(BUILD)/tests
	$(BUILD)/runner $(BUILD)/w $(BUILD)/tests $(TESTS)
	$(RUNTESTS) $(BUILD)/w
	$(call run_evalconsts,$(BUILD)/w)
	sh tests/instr_check.sh $(BUILD)/w $(BUILD)/trace_check $(CURDIR)/$(BUILD)/instr
	$(call run_std_tests,$(BUILD)/w)

test-asan: $(BUILD)/w-asan $(BUILD)/u64_test $(BUILD)/fltfmt_test_san $(BUILD)/runner $(BUILD)/trace_check
	$(BUILD)/u64_test
	$(BUILD)/fltfmt_test_san
	mkdir -p $(BUILD)/tests
	$(BUILD)/runner $(BUILD)/w-asan $(BUILD)/tests $(TESTS)
	$(RUNTESTS) $(BUILD)/w-asan
	$(call run_evalconsts,$(BUILD)/w-asan)
	sh tests/instr_check.sh $(BUILD)/w-asan $(BUILD)/trace_check $(CURDIR)/$(BUILD)/instr
	$(call run_std_tests,$(BUILD)/w-asan)

test-emul: $(BUILD)/w-emul $(BUILD)/runner $(BUILD)/trace_check
	mkdir -p $(BUILD)/tests
	$(BUILD)/runner $(BUILD)/w-emul $(BUILD)/tests $(TESTS)
	$(RUNTESTS) $(BUILD)/w-emul
	$(call run_evalconsts,$(BUILD)/w-emul)
	sh tests/instr_check.sh $(BUILD)/w-emul $(BUILD)/trace_check $(CURDIR)/$(BUILD)/instr
	$(call run_std_tests,$(BUILD)/w-emul)

# Rewrites expected outputs from the current compiler.  Review the diff!
update-golden: $(BUILD)/w $(BUILD)/runner
	mkdir -p $(BUILD)/tests
	$(BUILD)/runner --update $(BUILD)/w $(BUILD)/tests $(TESTS)

bench: $(BUILD)/w
	sh bench/run.sh $(BUILD)/w
	sh bench/run_check.sh $(BUILD)/w
	sh bench/run_generic.sh $(BUILD)/w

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

.PHONY: all debug asan test test-asan test-emul update-golden bench bench-check fuzz clean
