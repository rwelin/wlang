# Top-level checks for the W repository.
#
#   make check-all   everything below, in order; fails on the first failure
#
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
	@echo "check-all: all checks passed"

.PHONY: check-all
