# W: second simplicity audit

> **Decisions (user, 2026-12-31):** all four recommendations approved:
> (1) delete stage0 after M7 and S2 land (S1);
> (2) replace [v0]/[later] with a single [later] tag (L1b);
> (3) one value-formatting rule: enum member names and f32 at its own precision (L2);
> (4) fmt wrappers as function values (P1).
> Cleanup milestones CL6 to CL14 proceed as proposed in section 11.
> **Status:** the order of the milestones is kept in `docs/roadmap.md`. Each
> milestone deletes its part of this audit when it lands (CL6 is done), and
> CL14 deletes the file.

Date: 2026-12-31. Read-only audit of `main` at c4cba11 (after S1 and the
tutorial; M7 and S2 are in flight in other worktrees). Commands run:
`wc`, `grep`, `tools/rule_ids.sh`, `tools/coverage.sh [-v]`, and, in the
scratchpad, `w1 build --target=c` of a hello world with gcc timings, `w1
check` of `compiler/src` and of a copy of `compiler/tests/std_all` that
also imports five more modules, and `w1 test --all` of `compiler/src`.

## 1. Summary

The first audit's fixes held. There is one runtime in W for C and
native, and one backend core (`compiler/src/backend`). The scope
machinery, the X codes, the unsupported-construct path and `fmt_f64` are
all gone, and nothing has crept back. The macro machinery (`syn`, `ct`,
`check/macro.w`, `check/lint.w`, `interp/code.w`) is well separated, and
it reuses the checker's resolution, units and compile-time execution
rather than duplicating them. The language has little new accidental
complexity: macros took over exactly what design.md §8b said they would.

What has grown is **cost around the code**, not the code itself:

1. **stage0 is now pure overhead** (§4, S1). It fails 181 tests
   (frozen), and M7 adds more. Yet it still accounts for:
   - 10 of the 32 parallel checks in `check-all` (plus the serial
     `bench-check`), and `stage0-test` in `make check`;
   - the rule that Tier 0 std uses no `bytes` or macros;
   - the rule that w1's sources stay macro-free, which blocks M6.

   Its stamps depend on `tests/` and `std/`, so its six configurations
   rerun on every std or test change, which happens all the time during
   S-milestones. **Recommendation: delete it now** (user decision). Until
   then, stop testing the frozen compiler in five configurations (B1).
2. **check-all's time goes into repeated whole-program C builds and
   fixpoints** (B1–B5):
   - 6 full C-suite runs;
   - 8 fixpoint builds of a 261k-line C file (5 `boot-*`, `boot-stage0`,
     `self`, `self-native`);
   - every compile-error test (752 of them, plus 75 check tests) rerun on
     each backend configuration;
   - wall-clock timeouts that fire under load (exit 124 in
     `build/checkall-perf.log`).
3. **The spec's tags no longer mean anything precise** (L1):
   - §24 is [v0] while its syntax in §2, §3 and Appendix B is [later];
   - `bytes` and `build_option` are [later] but implemented;
   - §21 lists `raw.syscall` and the native backend as [later];
   - coverage.sh finds 8 [later] rules that have passing tests.
4. **The spec duplicates material that now lives elsewhere** (L3, L4):
   - 283 lines of std signatures in §18.4–18.8, which `conf.impl.std`
     already makes normative through the sources, and which `docs/std`
     generates again;
   - 637 lines of §22 examples, now taught by the tutorial and the tour.
5. **Hello world's C output grew back** from 7,553 lines (performance
   round) to 13,727 (P1). `fmt.write_any`'s type switch makes every S1
   wrapper (`Fixed` with its bignum, `Quoted`, `Pad`, `Hex`) and the float
   formatter reachable from any `fmt.print`. Every test program on the C
   target pays this, three times per check-all.
6. **Leftover duplication in the implementation** (I1–I6):
   - five by-name intrinsic tables;
   - 959 generated lines of C-in-strings (`cgen/rt.w`);
   - the interpreter's own heap, frame, trap and test glue, the last copy
     of the runtime;
   - a few small helpers.

Decisions needed from the user are collected in §9.

## 2. Metrics

### Lines (now vs the first audit)

| component | audit 1 | now | notes |
|---|---|---|---|
| `compiler/src` | 32,457 | 36,654 | +`syn` 2,795, `check` 7,389→9,269, `backend` 592 (new), `interp` 3,371→3,823; `cgen` 6,501→4,877 (rt.w 2,156→959), `native` 4,548→3,844 |
| `compiler/rt` | 2,151 | 954 | `body.c` 626, `head.h` 328 (a platform shim since CL5) |
| `std` | 3,946 | 12,634 | `std/rt` 3,143 (of which `flt` 672 and `report` 612); `str` 1,137, `fmt` 747, `encoding` 677 |
| `stage0` (all files) | ≈30.8 k | 44,377 | `src` 28,027, `rt` 2,900, `tests`+`bench` 12,765 |
| `bootstrap/w1.c` | 209,010 | 260,764 | 9.4 MB (decision 60 still says 6.3 MB, 174 k lines) |
| conformance suite | 1,024 tests | 1,211 tests / 1,284 `.w` | kinds: 752 compile-error, 75 check, 240 run, 80 trap, 10 test, 5 instr, 5 c-run |
| `docs/spec.md` | 3,676 | 3,903 | §18 (library) is 814 lines (21 %), §22 (examples) 637 (16 %) |
| docs | | | `design.md` 628 lines but 75 KB (decisions 73–78 are 1.9–2.9 KB paragraphs); tutorial 4,050; tour `content.py` 606 + 61 examples; `docs/std` 36 generated pages |

Largest W functions:

| lines | function |
|---|---|
| 325 | `lex/lex.w:395 lex` |
| 313 | `syn/text.w:147 node` |
| 306 | `cgen/cfunc.w:490 ins` |
| 287 | `check/call.w:745 builtin_call` (was 258) |
| 271 | `interp/prep.w:303 prep_ins` |
| 244 | `syn/syn.w:551 decode` |
| 239 | `cgen/cfunc.w:2464 intrinsic` |
| 202 | `ir/dump.w:133 dump_ins` |
| 172 | `syn/syn.w:1005 make` |
| 170 | `ast/dump.w:107 dnode` |

### Spec rules and codes

There are 805 rule IDs, up from 768. By section:

| § | 5 | 7 | 14 | 18 | 24 | 2 | 8 | 13 | 9 | 0 | 23 | 6 | 3 | 12 | 15 | 11 | 17 | 10 | 19, 20 | 16 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| rules | 107 | 69 | 61 | 58 | 50 | 48 | 46 | 43 | 42 | 38 | 31 | 30 | 28 | 27 | 25 | 22 | 21 | 19 | 10 each | 8 |

coverage.sh reports:

- [v0] rules: 745, of which 691 testable and 100 % covered;
- [later] rules: 60, of which **8 have tests**;
- codes: 217 (204 [v0], 13 [later]), all testable [v0] codes expected by
  some test.

Diagnostic codes by block:

| block | codes | [later] | notes |
|---|---|---|---|
| E00 | 5 | | |
| E01 | 21 | | |
| E02 | 18 | | |
| E03 | 23 | | |
| E04 | 58 | | 3 retired: E0404, E0423, E0424 |
| E05 | 36 | 10 | the [later] ones are parallel loops; E0530/E0531 go with M7 |
| E06 | 17 | | |
| E07 | 7 | | |
| E08 | 13 | | |
| E09 | 19 | 2 | |

Outliers:

- §5 is necessary mass.
- E05 is a third [later] or retiring.
- §18 has 58 rules, but 283 of its 343 lines in §18.4–18.8 are code blocks
  restating std (L3).
- There are 7 *Retired* rule tombstones inline (L5).

### check and check-all

- `check`: 13 stamps, `stage0-test` among them. `w1-test-c` (the whole
  suite at gcc -O2) dominates.
- `check-all`: 32 stamps plus a serial `stage0-bench-check`. Of these:
  - stage0: 10, plus `bench-check`;
  - whole-compiler fixpoint builds: 8, each a gcc of the 261k-line C
    file plus a regeneration;
  - full C-suite runs: 6 (w1 and stage0, each as `c`, `c-emul` and
    `c-asan`).
- One C test program is at least 13.7 k lines. gcc on hello world, at a
  load average of 9: -O0 1.1 s, -O1 1.6 s, -O2 2.9 s.
- Measured: `w1 check compiler/src` takes 233 ms; `w1 test --all` of
  `compiler/src` on w1's interpreter takes 1 s (21 passed).

## 3. Status of the first audit

**Held:**

- A1: scope machinery gone.
- A2: `compiler/known-failures.txt` and `stage0/known-failures.txt`.
- A3: one `flt`.
- A4: no unsupported path.
- A5: no X codes (`diag.w`).
- A6, D1, D8: `core.fs.errors`.
- A8.
- B1 steps 1–4: `std/rt` on both targets; `compiler/rt` a shim.
- B2: `backend.w` holds the worklist, SCCs and site tables.
- B5: development build from bootstrap.
- C1: no implementation names in the spec.
- D2: `v0.later.report`.
- D3: `TypeKind` gone.

**Partly held:**

- **A7.** `SPEC-GAPS.md` is condensed to 59 lines and `compiler/README`
  is organised by component. But:
  - `docs/ir.md:5–10` still says the details "are stage0's unless it
    says otherwise";
  - design.md §13.1 still describes stage0's `cgen.c` and a pre-CL5
    runtime layout (D1).
- **B3.** `ir.clean` is shared, but the check messages are still spelled
  out next to `ir.check_message` (`cgen/cfunc.w:2077`,
  `native/func.w:1938`; I5).
- **C2.** The milestone table now exists only in design.md §16.1, but
  §16.1 keeps full scope and test lists for finished milestones (D2).

**Not done, still valid:**

- B6: the largest functions grew.
- D4: `*_checked` as std generics.
- D6: code merges.
- D7: one error-ordering principle.
- The appendix nits on the interpreter's `#foreign` table
  (`interp/intrin.w:169`) and on IR goldens.

**Not done, superseded by this audit:** D5 (retire stage0) becomes S1.

## 4. stage0

### S1. Delete stage0 **[needs approval: strategic; no language change]**

*Evidence: it is not "lagging" any more; it has stopped.*

- **It fails 181 tests.** `stage0/known-failures.txt` has 188 lines: 67
  M2, 31 M1, 28 M3, 23 M0, 19 M4, 5 `bytes`, 3 `build_option`, 3 E0001
  order, 1 test selection. M7 removes `#zone` from the language, which
  stage0 keeps.
- **Its checks:**
  - in check-all: `stage0-test{,-asan,-emul,-c,-c-emul,-c-asan}`,
    `stage0-fuzz`, `w1-unit` (w1's tests interpreted by stage0),
    `w1-check-asan`, `boot-stage0`, and the serial `stage0-bench-check`;
  - in `make check`: `stage0-test`, which builds the stage0 executables
    first.
- **Its stamps rerun constantly.** They depend on `$(CONF_DEPS)
  $(STD_DEPS)` (Makefile `S0_IN`), so every test or std change reruns all
  six stage0 suites. Three of them are full C-suite runs.
- **What it blocks:**
  - M6 (w1's own sources may not use macros);
  - std Tier 0: no `bytes`, macros or tags (STYLE §13,
    `tools/std_w1_only.txt`, `std_test_modules.sh --stage0`);
  - tag-based intrinsic marking (I3);
  - the `[v0]` subset as a concept (L1b).

*What would be lost, and the replacement for each:*

| loss | replacement |
|---|---|
| The differential check: two independent compilers agree on w1's translation | `self-native`: a second, independent code generator (native) builds w1, which then writes the same C. Keep the tag `stage0-final` in git. |
| ASan on a large compile: `check-asan` runs stage0-asan over w1's sources | New `boot-asan`: `bootstrap/w1.c` built with `-fsanitize=address,undefined` regenerates itself (w1's own code under ASan, a better target than stage0's). About 15 Makefile lines. |
| A grammar and mutation fuzzer (`stage0/tests/fuzz.c`, against stage0's parser) | Port it as a W test driver over `lex`/`parse` (like `parse/tests.w`), about 200 lines; or accept the loss. Fuzzing a frozen parser finds bugs no one fixes. |
| `bench-check`, a throughput threshold | A threshold on `compiler/tests/bench.sh` for w1 (which is what matters). Note that threshold checks are flaky on a shared machine. |
| Benchmark programs (`stage0/bench/c/*.w`, `ptrsize/*`), used by `compiler/tests/native_bench.sh` and design.md §15 | Move the `.w` programs to `tests/bench/`. The C reference variants can go, or move to `tests/bench/ptrsize/` as data. |
| A C89 hand-written second opinion for spec gaps | The conformance suite and the spec. w1 itself showed rewritability. |

*What it takes:*

1. `git tag stage0-final` and `git rm -r stage0`.
2. **Top-level Makefile.** Delete:
   - `S0_*`, `stage0-bins*`, `S0_FIRST` and `BOOT_AFTER`;
   - the 10 stage0 checks and `bench-check`;
   - `W1_S0_IN`.

   The phase logic shrinks with them. Estimate: −90 of 372 lines.
3. **compiler/Makefile.** Replace `unit` with `cd src && ../build/w1 test
   --all .` (1 s, measured). Remove `check-asan`, `build/w1-stage0` and
   the stage0 columns of `bench.sh`, `interp_bench.sh` and `c_bench.sh`.
4. **std.** Delete `tools/std_w1_only.txt` and `--stage0` in
   `std_test_modules.sh`. Rewrite STYLE §13 (no tiers by implementation)
   and std/README's "Tier 0" and "How it runs".
5. **Docs** (about 85 references):
   - README "The two compilers";
   - design.md §13 "Role of stage0", §13.1 (drop it: compiler/README
     already describes w1's C target), decisions 60 and 65 (mark
     closed);
   - `docs/ir.md`: 12 references, and make w1 primary;
   - compiler/README: 20 references;
   - the tour: 3 references;
   - `tests/conformance/README.md`: 1 reference.

*Payoff:*

- −44,377 lines in the tree; −11 checks (about a third of check-all's
  work by my estimate, including 3 of the 6 C-suite runs); `make check`
  loses the stage0 build and suite;
- one compiler to keep in mind;
- M6, Tier 0 features and I3 unblocked.

*Risk:* low. The bootstrap seed is `bootstrap/w1.c`, verified by its
fixpoints. *Semantics:* none for W programs.

## 5. Build and test infrastructure

### B1. Stop testing the frozen compiler in five configurations (do now, even before S1)

- **Evidence.** stage0 is frozen ("bug fixes only"), but
  `stage0-test-{asan,emul,c,c-emul,c-asan}` and `stage0-fuzz` rerun on
  every test or std change (they depend on `S0_IN`). `stage0-bench-check`
  is "run alone, on an idle machine", which is never the case with three
  agents. It measures a compiler that does not change.
- **Proposal.** Remove these 7 checks from `CHECK_ALL_OK`. Keep
  `stage0-test` and `boot-stage0` until S1.
- **Size:** about −25 Makefile lines. **Risk:** none. **Semantics:**
  none.

### B2. Time limits that do not fire under load

- **Evidence.**
  - `tests/conformance/run.sh:51` wraps commands in `timeout 180`, which
    is wall clock.
  - `build/checkall-perf.log` has `exit status 124` failures for
    `09-functions/pure_mutual.w` (c-asan) and `12-generics/generics.w`
    under load; both pass when rerun.
  - gcc in `cbuild` is not limited at all.
- **Proposal.**
  - Limit CPU time, not wall time: `ulimit -t ${W_CPU_LIMIT:-120}` in the
    subshell that runs the compiler and the program, which load does not
    inflate.
  - Keep a generous wall-clock backstop (`timeout 1800`) against hangs
    that block, such as reading stdin.
  - Apply the same limits in `docs/tutorial/check.sh` and
    `tools/std_test.sh`.
- **Size:** +10 lines. **Risk:** low. A real infinite loop still fails,
  after 120 CPU seconds. **Semantics:** none.

### B3. Redundant fixpoint builds

- **Evidence.** check-all builds the whole compiler from C eight times:
  - `boot-{native-O0, native-O2, emul-O0, emul-O2, c89only}`;
  - `boot-stage0`;
  - `w1-self` (stage2 at -O1 must reproduce itself);
  - `w1-self-native`.

  When `bootstrap-fresh` passes (it is a check-all check), `self`
  compiles the same C as `boot-*` (`bootstrap/w1.c` equals what
  `build/w1` writes) and checks the same fixpoint, at -O1. Of the five
  `boot-*` variants, the -O0 builds add little beyond -O2: optimizer
  sensitivity to undefined behaviour shows at -O2, and `test-c-asan`
  covers undefined behaviour in generated code.
- **Proposal.**
  - Drop `w1-self` from check-all, keeping `make -C compiler self` for
    working on a stale bootstrap.
  - Reduce `BOOT_VARIANTS` to `native-O2 emul-O2 c89only`.
  - After S1, add `boot-asan` (S1's table).
- **Size:** about −10 lines. Payoff: 3 fewer whole-compiler gcc builds
  and regenerations per check-all.
- **Risk:** low. The bootstrap is then never tested at -O0; that would
  only matter for a gcc bug at -O0.

### B4. Backend runs repeat backend-independent tests

- **Evidence.** `run.sh` runs every test in every configuration. In
  `W_BACKEND=c` and `native` runs, the 752 compile-error and 75 check
  tests do exactly what the interpreter configuration does (`w check`):
  827 compiler runs × 4 extra w1 configurations (c, c-emul, c-asan,
  native), plus 3 stage0 ones.
- **Proposal.** With `W_BACKEND` set, run only the kinds `uses_c`
  accepts (run, trap, test, instr, c-run). The interpreter configuration
  (`make conformance`) keeps the full set. `parse-all` and `check-valid`
  are already backend-free.
- **Size:** +3 lines in `run.sh`, and the summary line says "N of M (the
  rest: interpreter configuration)". **Risk:** low. A compile-error test
  can only differ by backend through `build_option("target")`, and none
  does. Add one `13-comptime/build_option_target` diag test run with
  `--target`, if needed.

### B5. `make check` compiles the C suite at -O2

- **Evidence.** `w1-test-c` (in `check`) builds about 345 programs of at
  least 13.7 k lines each with gcc -O2: 2.9 s per hello world, against
  1.1 s at -O0 (measured).
- **Proposal.** Build `check`'s C suite with `-O0 -Wall -Wextra -Werror`
  (stamp `w1-test-c-O0`); check-all keeps `-O2` (`w1-test-c`).
- **Size:** +5 lines. Payoff: the quick check's largest item gets about
  2.5× faster when the cache misses, and it misses on every
  `std/rt`/cgen/fmt change, because each program contains the runtime.
- **Risk:** some `-Wmaybe-uninitialized` warnings only appear at -O2;
  check-all still runs -O2.

### B6. Hand-written lists that drift

- **`compiler/tests/std_all/all.w`.** It imports std modules by hand for
  `check-self`, and it is missing `derive`, `enums`, `flags`, `soa` and
  `lint`. I checked: adding them passes. Generate it in the Makefile
  (`find std -name '*.w' -not -path '*/rt/*' -not -name '*_test.w' -not
  -path '*/examples*'`, one import per module directory), or check each
  module with `w1 check --lib std/<m>`. −30 lines; no risk.
- **`CHECK_ALL_OK`.** It restates every `CHECK_OK` entry (13 of 32) in a
  "longest first" order. Write it as `$(CHECK_ALL_ONLY) $(CHECK_OK)`
  with only the extras ordered. Minor.
- **`compiler/Makefile test:`.** It is a third, serial copy of the w1
  list (with no stamps). Make it run the top-level stamps
  (`$(MAKE) -C .. check`), or say in its header that it is the unstamped
  form.

### B7. The tour is never checked

- **Evidence.** `docs/tour/gen.py` runs 61 examples and embeds whatever
  happens. Nothing compares against expectations (`gen.py:112` only
  records `returncode`), and it is not part of `check`. When M7 removes
  `#zone`, a tour example that uses it would show an error in the page,
  silently. The user wants the tour kept current.
- **Proposal.** `content.py` gives each example its expected exit status
  (default 0); `gen.py --check` fails on a mismatch; `tour-check` goes in
  `check`, as `tutorial-check` is (61 interpreter runs, seconds).
- **Size:** +25 lines. **Risk:** none.

## 6. Language and spec

### L1a. Stale [later] tags (no semantic change)

The tutorial NOTES (items 1 and 2) report some of these; the full list
follows. Each says [later] but w1 implements it:

- §2.6 `lex.directive.known`: `#insert`, `#quote` and `#tag`.
- §3.1 and §3.3: `MacroCall`, `TagItem`, `Quote`, `Unquote`, `Name`,
  `Str` and the `SwitchStmt` unquote.
- The §3.2 statement-shape table (lines 311–312).
- Appendix B notes 13–16.
- §0.4, line 45: "[later] Each module-scope macro invocation … is a unit
  too".
- §8.3 `stmt.expr.call`, line 927.
- §5.22 `bytes`, and the `bytes` rows at lines 469, 862–864, 870, 1305
  and 1359, and Appendix A's `len` row.
- §13.10 build options (`check/call.w:1133–1141` implements all three
  names), and Appendix A's `build_option` row.
- §21's [later] list: "build options", "`raw.syscall`" and "the native
  aarch64 backend".
- §13.8 `#insert` [later] is a heading over a retired rule only.

coverage.sh confirms 8 [later] rules with passing tests, among them
`type.bytes.form`, `type.bytes.ops`, `expr.conv.bytes` and the
`ct.build.*` rules.

**Proposal.**

1. Fix the tags. Leave §13.10, §13.11 and §23 to M7, which is changing
   them.
2. Make coverage.sh **fail** when a [later] rule is declared by a test
   that passes on w1. This needs no new data, because the tests already
   declare their `rules:`. It is the mechanism that keeps tags honest.

Size: about 30 spec edits and +10 lines in coverage.sh. Risk: none.

### L1b. Retire the "v0 subset" **[needs approval: changes the conformance definition]**

- **Evidence.**
  - "[v0]" was defined as "the subset stage0 implements so that w1 can
    be written" (§0.1, §21). It now means "what w1 implements", and §24
    is tagged [v0] although stage0 cannot parse it.
  - §21 is a second, drifting list of what is in.
  - The spec has about 80 `[v0]` tags and 118 `[later]` occurrences.
  - The tombstones `v0.later.syntactic`, `v0.later.checked` and
    `v0.later.order` remain.
- **Proposal (after S1).**
  - One tag, **[later]**: "specified, not yet implemented by the
    reference compiler"; everything untagged is required.
  - Delete the [v0] tags and §21's two lists. Keep `v0.parse.full` and
    `v0.later.report` as `conf.*` rules (renamed; the old IDs go to the
    retired table, L5).
  - coverage.sh's "[v0] coverage" becomes "required-rule coverage".
- **Size:** about −60 spec lines. **Risk:** low. **Semantics:** only the
  definition of conformance changes; no program behaves differently.

### L2. Two rules for formatting a value **[needs approval: visible output change]**

- **Evidence.**
  - `trap.format.values` (§17, for `assert` and `panic` messages)
    formats an enum by its member name and an `f32` "for the argument's
    own width".
  - `std.fmt.write_any` formats an enum as `<main.Suit>` and an `f32`
    "by converting it to f64 first" (`std/fmt/fmt.w:105`). So
    `fmt.print` of `0.1f32` prints `0.10000000149011612`, while an assert
    message prints `0.1`.
  - The tutorial works around the enum case (NOTES item 4).
- **Proposal.** One rule: `write_any` follows `trap.format.values` for
  every type that the latter covers, and adds the wrappers and
  `<type name>` for the rest.
  - **f32:** call `flt.format(x, 32, …)`. That is −1 line; the
    formatter already supports width 32 (`std/rt/flt/format.w:320`
    tests it).
  - **Enum names at run time:** these need the member names of an `any`'s
    type. The backends already emit member names for trap formatting.
    Expose them through a builtin `any_member_name(a) -> ?string` (or
    `meta.member_name`), backed by the type-name table that
    `any_type_name` uses.
- **Size:** about +40 compiler lines and +10 std lines. Spec: one rule
  instead of two. **Risk:** low. Several `.out` goldens and tutorial
  transcripts change.

### L3. §18 restates std **(no semantic change)**

- **Evidence.**
  - §18.4–18.8 are 343 lines, 283 of them code blocks of `pub`
    signatures with contracts (`std.core.api`: "provide at least these
    declarations"), for `mem`, `str`, `io`, `fs`, `fmt`, `list`, `map`,
    `pool` and others.
  - The same declarations are in `std/*/*.w` with doc comments, and are
    generated again into `docs/std`.
  - `conf.impl.std` already makes the shipped std sources part of
    conformance.
  - S0 and S1 each needed "spec §18 amendments" (commit 101016b) to keep
    the copies in step.
- **Proposal.**
  - Keep §18.1–18.3 (entry, `System`, capability types: the language
    needs them), §18.5 `std/raw`, §18.10–18.11 (`ast`, `lint`: the
    compiler implements them), and the semantic rules (`std.str.detail`,
    `core.fs.errors`, `std.map.order`, `std.fmt.write_any`, …).
  - Replace the signature blocks with one rule: "the API of a std module
    is its `pub` declarations and their contracts", with a link to
    `docs/std`.
  - This also removes the "Tier 0 is normative in §18, Tier 1 by the
    generated reference" split (STYLE §13).
- **Size:** about −280 spec lines. **Risk:** low; the API is no longer
  stated a second time independently, which is the point. **Timing:**
  after S2, which edits §18.

### L4. §22 Examples in the spec **(no semantic change)**

- **Evidence.** §22 is 637 informative lines (16 % of the spec). It is
  kept in step with `tests/conformance/22-examples` by
  `tools/extract_examples.sh` (100 lines, a check-all stamp). The
  tutorial (checked) and the tour now teach the same material.
- **Proposal.** Delete §22 from the spec, keeping a one-line pointer to
  the tutorial. The 32 files of `22-examples` stay as ordinary
  conformance tests. Delete `extract_examples.sh` and its stamp.
- **Size:** −640 spec lines, −100 script lines, −1 check. **Risk:**
  none.

### L5. Retired identifiers inline

- **Evidence.** 7 *Retired* rules sit in normative text:
  `type.opt.type`, `type.fn.no_type_result`, `ct.typekind.def`,
  `ct.typeinfo.offset`, `ct.insert.splice`, and `v0.later.*` ×3. 3 retired
  codes (E0404, E0423, E0424) sit in Appendix C.
  `generic.param.type_needs_dollar` (line 1195) now says the opposite of
  its name.
- **Proposal.** Add an appendix, "Retired identifiers": ID or code → what
  replaced it. IDs stay reserved (`rule_ids.sh` checks uniqueness across
  both). Rename `type_needs_dollar` (for example
  `generic.param.type_plain`) and retire the old ID.
- **Size:** about −5 lines net. **Risk:** none.

### L6. Builtins that are now expressible in std **[needs approval]**

- **D4 stands.** `add_checked`, `sub_checked` and `mul_checked` become
  `std/math` generics. `min`, `max` and `abs` stay builtins: their
  untyped-literal behaviour, `builtin.minmax.expected`, would change.
- **New:** `any_is(a, T)` is `any_id(a) == type_id(T)` and could be a
  `std/meta` function. That is low value; leave it unless Appendix A is
  being trimmed anyway.
- **Not needed:**
  - The 6 type-introspection builtins are one mechanism: comptime-known
    calls are evaluated by the interpreter's `ctinfo.w`, a single
    implementation.
  - `#run`, `assert` and contracts stay, by §8b.
- **Size:** about −60 checker and lowering lines for `*_checked`.
  **Risk:** medium (trap location moves to a `requires`).

### L7. `bytes` earns little so far **[decision; not a cleanup now]**

- **Evidence.**
  - In the compiler `bytes` is cheap (35 references), and std uses it in
    2 places (`bin_test.w:6`, `hex_test.w:11`).
  - Its API effect is the `bin.is_bytes` constraint: every reading
    function in `bin` and `hash` is generic over
    `[]u8 | string | bytes`, so it instantiates per argument type.
    Because `[]u8 → bytes` is unsafe-only (E0702), a `bytes` parameter
    cannot accept a caller's `[]u8`.
  - Since decision 71 made `bytes` a universe type, 24 parameters and
    locals are named `bytes` and shadow it, 6 of them in `pub`
    signatures (`core.Writer.write`, `io.write`, `fs.write`, …). STYLE
    §1 forbids shadowing a universe name.
- **Proposal.**
  - Rename those parameters (`data`) now; that is T3.
  - Revisit `bytes` after S3 and S4 (the decoders). Either make binary
    inputs `bytes` with a safe `[]u8 → bytes` view, or drop `bytes` and
    use `[]u8`/`string` (`is_bytes` over two types).
- **Semantics:** either option is visible.

### L8. Two E0001 paths **[needs approval, low priority]**

- **Evidence.** `v0.later.report` has two paths: syntactic constructs
  (`parallel`, `#unchecked`, `#system`, `#export`) are reported before
  checking, first per file, while checker-found ones are unit errors.
  After S1, only w1's own six unimplemented constructs remain.
- **Proposal.** Make every E0001 an ordinary error of its unit. The
  parser's 4 `later()` calls (`parse.w:674`, `921`; `expr.w:294`, `304`)
  then produce nodes that the checker rejects. This removes a reporting
  phase from the driver (compiler/README "Commands") and the
  `later_first_per_file` and `later_after_syntax` special cases.
- **Size:** about −40 lines. **Semantics:** which E0001 lines a file with
  several [later] constructs reports; about 8 `21-v0` tests are
  relabelled.

### L9. Traps inside std have no user location (tutorial NOTES 3) **[needs approval; usability, not simplicity]**

A `called from` line with the innermost non-std call site, for every trap
located in std, would generalise what leak reports already do. On native
the frame-pointer walk makes it free; on C it needs `w_us` outside test
builds as well. It is listed here because it is a spec rule
(`trap.report.*`). Size: about +60 lines.

## 7. Implementation

### I1. `cgen/rt.w`: 959 lines of generated C-in-strings

- **Evidence.**
  - `compiler/rt/{head.h,body.c}` (954 lines) are embedded into
    `src/cgen/rt.w` by `rt/embed.sh` (a Makefile rule; both committed).
  - The original justification was that no compile-time file read
    exists. But w1 already reads std's sources at build time through
    `sys.fs`.
  - Since CL5 the shim is the C half of the runtime, whose W half is
    `std/rt`.
- **Proposal.**
  - Move the shim to `std/rt/c/head.h` and `body.c`, and have cgen read
    them from the std directory the way it loads `std/rt/*.w`.
  - Delete `rt.w` and `embed.sh`.
  - `bootstrap/gen.sh` hashes `.w` files only; include `std/rt/c/*`.
  - Run `backend_tests.sh`'s `wf_` check on the new path.
- **Size:** −980 lines (generated), −1 Makefile rule, and one regenerate
  step fewer. `bootstrap/w1.c` loses about 1 k lines of string literals.
- **Risk:** low. `w1 build --target=c` already fails without std.
  **Timing:** after S2, which edits `body.c`.

### I2. Intrinsics are recognised by name in five places

- **Evidence.** Lowering decides that a std function is implemented by
  the compiler through string comparisons on module path and name:
  - `lexpr.w:978` and `1002`: `"std/raw"` + `ir.raw_intrin`
    (`INTRIN_NAMES`, `ir.w:193`);
  - `lexpr.w:1009`: `"std/rt"` + `ir.rt_intrin`;
  - `lexpr.w:1005`: a special case for `raw.syscall`;
  - `lexpr.w:979–986`: `"std/ast"` with five hard-coded tag functions,
    and `"std/lint"` `tag`;
  - `lcode.w:28 code_op`: `syn.OPS` and `syn.LINT_OPS`
    (`syn.w:1351`).

  The std sides are placeholder bodies: 18 `panic(…)` in `std/raw`, and
  stubs in `std/ast`, `std/lint` and `std/rt`.
- **Proposal.**
  - Resolve once. When the checker declares a function of `std/raw`,
    `std/rt`, `std/ast` or `std/lint`, look its name up in one table,
    (module, name) → (group, op), and store the result in `Func` (one
    `u16`).
  - `call_m`, `code_op` and the `lower.w:921` body hook read that field.
  - After S1, mark the declarations in std with a tag
    (`#tag raw.Intrinsic.{}`) so that the table is visible where the
    stubs are (the first audit's suggestion, now possible).
- **Size:** about −50 lines. **Risk:** low; the conformance suite covers
  every intrinsic. **Timing:** after M7, which adds `prof.now` and
  `prof.record`.

### I3. The interpreter is still a separate runtime **(investigate)**

- **Evidence.** These implement a heap with headers, a frame region, trap
  glue, the test runner and `System`:
  - `interp/host.w` 494, `trap.w` 443 and `instr.w` 128;
  - the heap and frame parts of `interp.w` (515).

  They mirror `std/rt/heap.w` (207), `frame.w` (65), `trap.w` (301),
  `test.w` (57) and `sys.w` (331). The report text is shared (CL4);
  this is the behaviour around it. `build_option("target")` already has
  the value `"interp"`.
- **Proposal.** A spike: run `std/rt`'s portable part in the
  interpreter, with an `"interp"` branch in `std/rt/os.w` whose
  primitives are host intrinsics. If allocation-heavy `w run` and
  compile-time evaluation stay within about 20 % of today's speed, delete
  about 800 interpreter lines; one runtime then serves all three
  backends.
- **Size:** L. **Risk:** medium: interpreter speed, and compile-time
  isolation (`ct.isolated`). **Timing:** after S2 and M7 (both edit
  `host.w` and `instr`).

### I4. ast/dump.w is a 170-line switch over node kinds

`ast/dump.w:107 dnode` is the only tree walk that does not use
`ast.SHAPES`. `syn/copy.w` (three walks) and `syn/text.w:581` do. Walk the
shape table, and keep per-kind code only for tokens and operators. About
−100 lines. Risk: low; parse goldens pin the output.

### I5. Small duplicates

- `sbytes` has three copies (`cgen.w:96`, `native.w:207`,
  `interp/trap.w:8`). Use one (`ir` or `backend`).
- "assertion failed" and "audit failed" are spelled out at
  `cgen/cfunc.w:2077` and `native/func.w:1938`, next to
  `ir.check_message`.
- `hash.rotl` (`hash.w:101`) duplicates `bits.rotl`.

About −25 lines. No risk.

### I6. Large functions (B6 of the first audit; opportunistic)

`builtin_call` grew to 287 lines. `syn/text.w node` (313) and
`syn.decode`/`make` (244 and 172) are new. Split them when touching
them; do not schedule this.

### P1. Every `fmt.print` program carries all wrappers and both float directions **[mild API change]**

- **Evidence: hello world** (`fmt.print("hi %\n", 1)`) is 13,727 lines of
  C, against 7,553 after the performance round:

  | part | lines |
  |---|---|
  | prelude | 3,533 |
  | `std/rt/flt` | 2,286 (`format` 544, and `float_literal` 522, called from `format`) |
  | `fmt.write_*` | 1,291 (`write_any` 325, `write_fixed` 234, `write_quoted` 142) |
  | `fmt.nat` (bignum for `Fixed`) | 457 |

  `write_any`'s type switch names `Hex`, `HexBytes`, `Pad`, `Fixed` and
  `Quoted`, so all of them are reachable from any `print`.
- **Proposal.**
  - Wrappers become one struct with a function value: `Wrapped { write:
    fn(w: *Writer, p: *Wrapped) -> Error; x: u64; i: int; s: string;
    args: []any }`. Each constructor (`hex`, `fixed`, …) stores its
    writer, so a wrapper's code is reachable only if the program calls
    its constructor. `write_any` gets one case instead of five.
  - Separately: make `flt.format` not depend on the parser, or accept
    the cost.
- **Size:** about −30 W lines, and about −2 k C lines per C test program.
  **Visible:** the wrapper type names (`fmt.Hex` …) in
  `std.fmt.wrappers`.

## 8. std and documentation

### T1. Stale statements about std/rt and the tiers

- STYLE §13 says "`std/rt` … is the runtime of the native target".
- std/README says "`rt` is the runtime of the native target", and "How
  it runs" lists five runtimes, including `compiler/rt/body.c` as "the w1
  C runtime". Both have been wrong since CL5.
- Fix these now, and rewrite the tier text with S1.

### T2. Overlapping helpers

- `str.find` and `str.count` (`str/str.w:182`, `text.w:40`) and
  `bin.index` (generic over `[]u8 | string | bytes`) are the same
  search. Make `str.find` call `bin.index` (possible once S1 lifts
  Tier 0's restriction), or the reverse.
- `bin.equal(x, y)` on two strings is `==`. Its doc should say it is for
  mixed types.
- `map.hash_*` is a separate mixer because Tier 0 `map` cannot import
  `hash`, which is w1-only. After S1, decide whether `map.STRING` uses
  `hash.xxh64` or keeps its own.

About −40 lines.

### T3. STYLE conformance nits

- Parameters named `bytes` shadow the universe type (L7): rename the 24.
- `io.discard(count: *int) -> Writer` is an adapter named as a verb; by
  STYLE §1 it would be `count_writer`.
- `testing.Faulty` has no constructor; its adapter is `faulty_reader`.
  That is consistent with §1, but `Faulty` has no constructor while
  `Failing` has one (`failing`).
- Otherwise the S1 surface follows STYLE: constructors, `_release`,
  `_into`, `show`, `unsupported` and iterators all check out against the
  `pub` lists of `str`, `io`, `bufio`, `fmt`, `mem`, `list`, `map`,
  `path`, `sort`, `fs`, `hash`, `encoding/*`, `unicode` and `testing`.
- `std/rt` is 3,143 lines across 9 files plus `flt` and `report`, with a
  clear platform layer (`os.w`). Its size is justified, and it needs no
  split.

### D1. Stale documentation

| where | stale text |
|---|---|
| README "Testing" | "check-all about 26 minutes" (the user sees more than 4 hours with three agents); "a 32k-line program" (36.6 k) |
| design.md decision 60 | "6.3 MB, 174k lines" (9.4 MB, 261 k) |
| design.md §13 bullet "Generated C" and §13.1 | a runtime "in the prelude … the heap on `malloc`" and stage0's `cgen.c`/`rt` layout (pre-CL5) |
| compiler/README "The C target" → "Files" | says `cgen.w` holds "the call graph (address-taken functions, SCCs …)" (it is in `backend`) and lists `w_Block` (gone in CL5) |
| compiler/README "The bootstrap" | "the runtime of `rt/` included" |
| compiler/README "Testing" | "Unit tests … run interpreted by stage0" |
| `docs/native-aarch64.md:20` and `:215` | `native.RT_NAMES` and `RT_*` (now `backend.RT_NAMES`) |
| `docs/ir.md:5–10` | stage0 is the primary description |
| std/README, STYLE §13 | see T1 |

Fixing them is about 40 edits.

### D2. The same thing described in several places

- **The checks.** They are described in four places: the top Makefile
  header (80 lines), README "Testing" (45), compiler/README "Testing"
  (60) and the compiler/Makefile header (45). Make the Makefile headers
  the single list; the READMEs get one paragraph and a link. About −100
  lines.
- **The bootstrap.** It is described in design.md §13, decision 60,
  compiler/README "The bootstrap", README "Building" and the Makefile
  header. Keep compiler/README's section and link to it. About −30
  lines.
- **design.md §16.1.** M0–M4 are done but keep full "Scope/Tests" lists
  (12 KB), which duplicate decisions 73–77 and the tests themselves.
  Reduce each finished milestone to one line with its decision number.
- **The decision log.** Decisions 73 and 75–78 are 2–3 KB paragraphs of
  "choices made while implementing", which are notes on w1. Keep the
  decision in one or two sentences and move the implementation notes to
  compiler/README.
- **std-plan.md §2** (202 lines) is "to become `std/STYLE.md`", which it
  has. Replace it with a pointer.
- **Tour and tutorial.** Both are wanted (the user asked for the tour).
  B7 keeps the tour honest. No merge is proposed.

Payoff: about −25 KB of prose. No risk.

## 9. Decisions for the user

1. **S1: delete stage0 now**, with `stage0-final` tagged and the
   replacements in S1's table. Recommended.
2. **L1b: replace [v0]/[later] with a single [later]** (after S1).
   Recommended.
3. **L2: one value-formatting rule**: `fmt` prints `f32` at its own width
   and enums by member name. Recommended. The f32 part is trivial.
4. **P1: wrappers as function values** (`fmt.Hex` and friends become one
   `fmt.Wrapped`). Recommended for C-suite and program size.
5. **L6 (D4): `*_checked` to `std/math`.** Optional.
6. **L7: the future of `bytes`.** Defer to after S3/S4. Recommended now:
   only the T3 renames.
7. **L8: E0001 as an ordinary unit error.** Optional, low.
8. **L9: `called from` for traps in std.** Usability; the user's call.

Everything else in this report is internal and needs no approval.

## 10. Ranking (value / cost)

| rank | item | value | cost | risk | visible |
|---|---|---|---|---|---|
| 1 | B1 stop frozen-stage0 configs | high (7 checks) | S | none | no |
| 2 | S1 delete stage0 | very high | M | low | no (approval: strategic) |
| 3 | B2 CPU-time limits | high (flakes) | S | low | no |
| 4 | B3 drop `self`, boot 5→3 | high | S | low | no |
| 5 | L1a tag fixes + coverage guard | medium | S | none | no |
| 6 | B4 backend runs skip diag kinds | medium | S | low | no |
| 7 | B5 `check` C suite at -O0 | medium | S | low | no |
| 8 | B6 generated `std_all`, list dedupe | medium (found drift) | S | none | no |
| 9 | L4 §22 out of the spec | medium | S | none | no |
| 10 | D1 stale docs | medium | S | none | no |
| 11 | I1 `rt.w` → read shim from std | medium | S–M | low | no |
| 12 | B7 tour-check | medium | S | none | no |
| 13 | L3 §18 signatures → std | medium | M | low | no |
| 14 | I2 one intrinsic table | medium | S–M | low | no |
| 15 | P1 fmt wrappers | medium | S–M | low | yes (minor) |
| 16 | L2 one formatting rule | medium | S–M | low | yes |
| 17 | D2 doc overlap | medium | M | none | no |
| 18 | L1b retire v0 | medium | S | low | conformance definition |
| 19 | I4, I5, T1–T3, L5 | low | S | none | no (T3 renames: no) |
| 20 | I3 interpreter on std/rt (spike) | high if it works | L | medium | no |
| 21 | L6, L8, L9 | low (L9: usability) | S–M | medium | yes |

## 11. Proposed cleanup milestones

M7 is editing:

- spec §13.10, §13.11 and §23;
- `check` and `lower` (zone, count, prof intrinsics);
- `interp/instr.w`, `std/rt/instr.w` and `23-instrumentation`;
- tutorial chapter 13.

S2 is editing:

- `std/fs`, `time`, `proc`, `testing` and the new modules;
- `std/rt/os.w` and `sys.w`, `interp/host.w` and `compiler/rt/body.c`;
- spec §18.

The milestones avoid those areas until they land. Each ends with
check-all green and, where w1 or std sources change, `make
bootstrap-update`.

### Wave 1 (now; three in parallel, disjoint files)

**CL6: build and test infrastructure.**

- Items: B1, B2, B3, B4, B5, B6, B7.
- Files: `Makefile`, `compiler/Makefile`, `tests/conformance/run.sh`,
  `tools/*.sh`, `compiler/tests/*`, `docs/tutorial/check.sh`,
  `docs/tour/gen.py`, `docs/tour/content.py` (expectations only), and the
  README/compiler README paragraphs that describe the changed targets.
- Size: about −60 lines net.
- Verify:
  - check and check-all green;
  - check-all's stamp count drops from 32 to 23;
  - record wall times of check-all before and after on the same load, in
    the commit message.

**CL7: spec hygiene without semantic change.**

- Items: L1a (except §13.10, §13.11 and §23, which belong to M7), L4, L5,
  and the coverage.sh guard.
- Files: `docs/spec.md` (§0, 2, 3, 5, 8, 13.8, 21 and the appendices),
  `tools/coverage.sh`, `tools/extract_examples.sh` (delete), the one
  `extract-examples` line in `Makefile` (coordinate with CL6: CL7 lands
  it after CL6, or CL6 removes the stamp), and the `22-examples` README
  note.
- Size: about −750 spec lines and −100 script lines.
- Verify: `rule_ids.sh` (no duplicates, retired IDs listed);
  `coverage.sh` passes with the new guard and with 0 [later] rules
  covered.

**CL8: small compiler cleanups and stale docs.**

- Items: I4, I5 (`sbytes`, check messages; `hash.rotl` is std, so leave
  it to CL11), and D1 for compiler/README, `docs/native-aarch64.md` and
  design.md decision 60. The stage0 parts of D1 wait for CL9.
- Files: `compiler/src/{ast,cgen,native,interp/trap.w}`,
  `compiler/src/parse/tests.w` (goldens), and those docs.
- Size: about −130 lines.
- Verify: conformance on all three backends; `bootstrap-check`; the
  parse unit tests give identical output.

### Wave 2 (after the stage0 decision, M7 and S2)

**CL9: delete stage0** (S1, and L1b if approved).

- Files: `stage0/` (deleted, with `.w` benchmarks moved to
  `tests/bench/`), `Makefile`, `compiler/Makefile`,
  `compiler/tests/*bench*`, `tools/std_test_modules.sh`,
  `tools/std_w1_only.txt`, STYLE §13, std/README, README, design.md §13,
  §13.1 and decision 65, `docs/ir.md`, compiler/README, the tour, and
  spec §0.1, §21 and the tags (L1b).
- Additions: `boot-asan` (and optionally the W fuzz driver as a follow-up
  CL9b).
- Size: −44.4 k lines in the tree; −90 Makefile lines; −60 spec lines.
- Verify:
  - check-all green;
  - `boot-asan` passes;
  - `self-native` still writes `bootstrap/w1.c`'s C;
  - grep finds no `stage0` outside history docs.

**CL10: compiler internals after M7 and S2.**

- Items: I1 (move the shim to `std/rt/c/`, read it at build time, delete
  `rt.w` and `embed.sh`, hash the shim in `gen.sh`) and I2 (one intrinsic
  table in `Func`; tags in std once CL9 has landed).
- Files: `compiler/src/{cgen,lower,check,ir,syn}`, `compiler/rt` → 
  `std/rt/c`, `bootstrap/gen.sh`, `std/raw`, `std/ast`, `std/lint`,
  `std/rt` (tags only).
- Size: about −1,030 lines (980 of them generated).
- Verify: `test-c`, `test-c-emul`, `test-c-asan`, `test-native`;
  `bootstrap-check`; `w1 build --target=c` with `--std` pointing at a
  copy of std.

**CL11: std consistency and formatting.**

- Items: T1, T2, T3, P1 and L2 (if approved; the f32 part even if only
  that).
- Files: `std/{fmt,str,bin,hash,io,testing,core}`, STYLE.md and
  std/README (non-tier parts), spec `std.fmt.write_any` and
  `trap.format.values` (the §18 text S2 has finished with), `docs/std`
  (regenerated), the affected `.out` goldens and tutorial transcripts,
  and the tour.
- Size: about −80 lines; the hello world C should drop to about 11.5 k
  lines.
- Verify: `std-test` on three backends, `std-docs-fresh`,
  `tutorial-check`, `tour-check`, and the hello-world line count in the
  commit message.

### Wave 3

- **CL12: documentation consolidation** (D2). Files: README,
  compiler/README, design.md (§16.1 and decisions 73–78), std-plan.md §2,
  and the Makefile headers (comments only). It runs in parallel with
  CL13 and CL14. Size: about −25 KB of prose.
- **CL13: L3**, §18 signatures to std, after S2. File: `docs/spec.md`
  §18 only. Verify `rule_ids.sh` and `coverage.sh` (moved rules keep
  their IDs).
- **CL14: the I3 spike.** Run `std/rt` in the interpreter on a branch,
  and measure `w run` of alloc-heavy benchmarks and `w1 check src`
  (compile-time evaluation). Merge only if within about 20 %; then
  delete about 800 interpreter lines. Files: `compiler/src/interp`,
  `std/rt/os.w`.

Optional, on approval: L6 (`*_checked`), L8 (E0001) and L9 (`called
from` in std). These are small, one agent each, and touch `check`,
`lower` and the spec.
