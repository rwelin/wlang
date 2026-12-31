> **Planning input** for the roadmap milestone "SG: spec gaps for a rewrite"
> (`docs/roadmap.md`). A read-only survey of main at 46c8b8a (2026-12-31).
> Repro files it names were not kept. **Retire:** delete this file when SG
> is done (the fixes are spec rules and conformance tests).

# Can a team rewrite w1 from docs/spec.md and tests/conformance alone?

A read-only survey (2026-12-31, main at 46c8b8a). I probed w1 with `build/bin/w1` on small programs in this directory, with `W_STD=std`. The probe files are next to this report.

## What is already specified, and needs nothing

These surfaces are specified to the byte, and the tests check them:

- **Diagnostics:** codes and primary locations (§0.4, Appendix C), the sort order and deduplication of `--diag-format=codes`, and the lint lines. Message text is explicitly informative.
- **Trap reports:** the line format, the message table, `condition:` and `called from` (§17.2–17.3).
- **Number formatting:** the float format, including correct rounding for `f32`.
- **`w test` output and leak lines** (§19).
- **Instrumentation output:** the profile summary, and the fields of the trace JSON (§23.6).
- **Usage errors:** exit status 2.
- **Deterministic values:** the hashes (FNV-1a, `derive.hash`), and the algorithms that assign error ids and type ids.

The places where implementations may differ are named in the spec: generation numbers, the order of `map.keys`, resource-trap messages, the dynamic type names of host data, and backtraces. The runner masks or avoids each of them.

The gaps below are what remains. They are ranked by how likely a rewrite is to diverge from w1.

---

## 1. HIGH: type ids differ between the interpreter and the C target, and the spec does not say which types are numbered

- **Spec:** `generic.any.ids` (§12.5) and `err.id.order` (§10.2) number "all types that reach to_any…" and "error declarations of the whole program". The spec never says which modules make up "the program". It never mentions `std/rt`. On compiled targets w1 compiles `std/rt` with every program (`compiler/src/load/load.w:226`), and `std/rt` and `std/rt/report` call `to_any` on their own types (`Buf`, `Host`, `Fixed`).
- **Evidence** (`tid/`, a module `zz` and `str.Builder`):
  ```
  w1 run tid                                  -> 30 22 7   (zz.Z, str.Builder, int)
  w1 build --target=c tid; cc; ./tidc         -> 33 25 7
  ```
  This breaks `conf.impl.behaviour`. Every type whose canonical name sorts after `std/rt` shifts by 3 on the C target: any `std/s…`, `std/t…` or project module named after "std".
- **Why the tests miss it:** every type-id test compares ids relative to each other and uses only `main.*` types, which sort before `std/`.
- **Why a rewrite diverges:** a rewrite would match w1 on only one backend, or on neither.
- **Fix:**
  - Spec, `generic.any.ids` and `err.id.order`: "The program's modules are the root module, the modules reachable from it by imports, and `std/core`. Code an implementation adds to run the program (its runtime) is not part of the program: its types and errors get no ids in this numbering."
  - w1: exclude the runtime modules from the numbering, or give them ids from a reserved range, as `HOST_TID` already is.
  - Test: `12-generics/any_ids_absolute`, a directory test with a module `zz` that prints `type_id(zz.Z)` and `type_id(str.Builder)` as absolute numbers. The suite already runs it on the C backend with `W_BACKEND=c`.

## 2. HIGH: features tagged [later] are required by the suite and implemented by w1

- **Spec:**
  - `build_option` is in §13.10, which is tagged [later]. E0913 is marked [later] in Appendix C. §21 tells a v0 implementation to reject `build_option` with E0001 (`v0.later.report`).
  - `bytes` is in §5.22, which is tagged [later].
  - `raw.syscall` is listed as [later] in §21, but `std.raw.syscall` sits in the [v0] section §18.5 and counts as a covered v0 rule.
- **Evidence:**
  - These tests expect the features to work: `08-statements/if_static`, `13-comptime/build_option_values`, `13-comptime/build_option_unknown` (expects E0913), and `05-types/bytes_*` (5 tests).
  - They are absent from `compiler/known-failures.txt`. stage0 lists them as "reports E0001".
  - `tools/coverage.sh` reports "[later] rules covered: 8 of 60". By my count, 7 of those are `ct.build.option`, `ct.build.target` and the five `type.bytes.*` rules.
  - The v0 rule `stmt.if.static` is defined in terms of `build_option`.
- **Why a rewrite diverges:** a team that follows §21 rejects these programs with E0001 and fails 8 tests. A team that follows the tests contradicts the spec. Either way, the [v0]/[later] tags do not describe w1's feature set: v0 + M0–M4 + `bytes` + `build_option`, part of M7.
- **Fix:**
  - Retag §5.22, §13.10, E0913 and `std.raw.syscall` as [v0], and the `expr.conv.bytes` rows with them.
  - Remove `build_option` and `raw.syscall` from §21's [later] list and from the E0001 list of `v0.later.report`.
  - Alternatively, define a named profile ("w1 = v0 + …") that the suite targets.

## 3. MED-HIGH: the spec does not say which std code is normative and which functions the compiler must provide

- **Spec:** `conf.impl.std` says "compiles those sources as the std package". §18.5 marks the `std/raw` functions as intrinsics. No other compiler-provided functions are listed.
- **Evidence:**
  - **`std/ast`:** about 20 functions have placeholder bodies (`node`, `make`, `count`, `at`, `ident`, `fresh`, `format`, `parse`, `with_pos`, `decl_of`, `doc`, the `*_tag` functions…). w1 recognises them by name (`compiler/src/syn/syn.w` `OPS`). The source comment says "the functions whose body only returns a placeholder", but `present`, `cat` and `join` are W, so that test is ambiguous.
  - **`std/lint`:** the compiler implements 14 functions (`LINT_OPS`). These include 7 private hooks that the spec never mentions (`items`, `item`, `path`, `target_of`, `position`, `emit`, `heap`). There is also a driver protocol: the compiler calls the private `run_lint(l, m)` once per module.
  - **`std/rt`:** described in the sources as "the runtime of the compiled targets" (§3 of this report has the details). Its intrinsics (`tp`, `set_tp`, `fp`, `ctx_save`, `ctx_restore`, `info`, all tied to w1's IR) and the C shim `compiler/rt/body.c` are w1's own. Yet the normative `std/fmt` imports `std/rt/flt`, the float formatting.
- **Why a rewrite diverges:** a rewrite that reuses std unchanged has to reverse-engineer the hook protocol and the placeholder list. A rewrite that writes its own `std/lint` internals is allowed to, but it then changes "the std package" the spec defines.
- **Fix:** add a §18.0 "Library sources and the implementation":
  - **(a)** List the normative modules.
  - **(b)** List the internal modules an implementation may replace (`std/rt`, `std/rt/report`) or must keep (`std/rt/flt`, used by `fmt`).
  - **(c)** Give, per module (`std/raw`, `std/ast`, `std/lint`), the exact list of functions whose bodies the compiler supplies.
  - **(d)** Either specify the lint driver hooks, or declare that an implementation may rewrite the private part of `std/lint`.

## 4. MEDIUM: driver behaviour that neither the spec nor the tests pin down

The `20-driver` tests cover only `--audit`, `--release`, `--ct-steps`, value spellings, and exit statuses 1, 2 and 134. These cases are unspecified:

| Case | w1 | Spec |
|---|---|---|
| `w check nope.w`, an empty directory, or `x.txt` | exit 1, a free-text line, no code even with `--diag-format=codes` | silent: not a usage error ("missing `<prog>`" means absent), and has no code; E0319 covers imports only |
| `w check prog.w extra junk`, `w check t.w --lib` | arguments after `<prog>` silently ignored, including flags | `flag_order` covers only `w run` |
| `--release`, `--target=c` or `--all` on `check`; `--lib` on `run` | accepted | flags are annotated "(check)", "(build)"…, but a misplaced flag is not called a usage error |
| a repeated flag (`--diag-format codes --diag-format=human`) | last one wins | silent |
| `w build --test` | supported; `run.sh` uses it for `W_BACKEND=c` test runs | named only in `test.decl.selected`; missing from the §20.2 table, so under `build.driver.usage` it is a usage error |

- **Why a rewrite diverges:** in each case, exit 2 against exit 1 or 0. For `--test`, a rewrite that obeys `build.driver.usage` cannot run the suite with `W_BACKEND=c`.
- **Fix:**
  - Add `--test` (on `build`) to the §20.2 table, with its meaning: an executable that runs the selected tests, prints the §19 output and exits as `w test` does.
  - Add a rule: "a `<prog>` that is not a readable `.w` file or a directory with at least one `.w` file: the driver writes a message, exits 1 [or 2]".
  - Add a rule for arguments after `<prog>` on `check`, `test` and `build`, for misplaced flags, and for repeated flags.
  - Add one `20-driver` test for each, with `stderr: ignore`.

## 5. MEDIUM: test-runner and leak-report details

- **A test that traps after allocating:** w1 prints the trap report and no leak lines (`t1.w`, `iso.w`). §19 lists "after a FAIL caused by a trap" and "caused by leaks" separately, but never says that leaks are not checked after a trap. Fix: "a trapping test is not leak-checked". Test: `19-tests/trap_and_leak`.
- **`SIZE` in `  SIZE bytes allocated at …` is undefined.** w1 reports the size requested from `alloc` (8 for an `f64`, 32 for a list of capacity 4), not the size class (design.md §13 heap) and not the size with the 16-byte header. The test `leak_report.stdout` relies on this. Fix: "SIZE is the `size` argument of the `alloc` call".
- **Where trap reports go under `w test`:** they go to standard output, not to file descriptor 2 as `trap.path.report` says. This is only implied by `test.output.format`. One sentence would fix it.

## 6. MEDIUM: the resource-limit minimums are never tested, and two of them conflict

- `limit.rt.calls` (10 000) and `limit.rt.frames` (65 536 invocations, 64 MiB): `stack_overflow.w` and `frame_region.w` only exceed the limits. No test checks that the minimum works. A rewrite with a 1 000-call stack passes the suite, then fails real programs (the compiler itself recurses deeply). w1 handles 9 999 plain calls and 65 535 boxed calls (`deep.w`), and its interpreter's limit is 100 000.
- **Contradiction:** 65 536 nested invocations with boxed locals cannot be guaranteed when nested calls need only reach 10 000.
- **Fix:** raise `limit.rt.calls` to 65 536, or lower the frames minimum to at most the calls minimum. Add `17-traps/limits_ok` (a `run` test at each minimum, kept small in bytes).

## 7. MEDIUM-LOW: rules covered only nominally

I sampled about 40 rules, weighted to generics, comptime, macros, errors, memory, contracts and traps.

**Well exercised** (the tests check the interesting cases):
- `err.id.order`, `err.detail.eval`, `err.detail.forward`
- `generic.infer.twice`, `generic.inst.cycle`, `generic.inst.depth`, `generic.typefn.created`, `generic.infer.order`
- `ct.cycle.report` (6 tests), `ct.typeinfo.complete`, `ct.materialise.refs`
- `stmt.switch.exhaustive` (11), `stmt.switch.one_else`, `stmt.defer.return_order`, `stmt.defer.trap`
- `fn.contract.indirect`, `fn.placeholder.trap`, `fn.ensures.error_fn`, `fn.old.operand`
- `trap.report.condition`, `trap.format.float`, `trap.format.float.exact`, `trap.loc.rules`
- `mem.alloc.nozero`, `mem.static.free`
- `code.ast.roundtrip`, `code.quote.eval`, `macro.hyg.hidden`, `macro.loc.rule`, `macro.phase.module`
- `std.map.keys`, `std.map.hashes`
- `instr.zone.trap` (including under `w test`), `test.output.format`

**Nominal or partial**, each with the test to add:

| Rule | Gap | Add |
|---|---|---|
| `mem.check.string_eq` | Only the equal-length case is tested. w1 does not check generations when the lengths differ: a stale `t == "abc"` returns false (`se.w`). A rewrite that always checks would trap. | a run test comparing a stale string with one of a different length, and one with `""` |
| `ct.once` | `materialise_ok` has no observable "once" | a type function returning a fresh `struct`, called twice; check type identity and the canonical name |
| `macro.splice.once` | only per-instantiation expansion is tested | an invocation in a constant used twice, with expansion counting through `--profile-compiler-summary` [later], or through the nominal type identity of a generated struct |
| `test.run.isolated` | only "the run continues" is tested | a test after `stack overflow` or `frame region` that recurses deeply (`iso.w`: w1 passes) |
| `macro.hyg.mark` | identifiers that already carry a mark are not tested | a nested macro whose result contains another expansion's quote-context identifiers |
| `lint.no_effect` | only lints on is tested | the same program with `--lint=off`, with identical stdout |
| `trap.path.flush` | does not tell the runtime's buffer from a user buffer | a `bufio` writer with unflushed data, then a trap: its data must not appear |
| `instr.out.trace` | listed untestable, but its structure is testable | normalise `"ts"` and `"dur"` numbers and the event order, then compare |
| `mem.box.retire` | retirement at `0xFFFFFFFF` is impractical to test | move it to `untestable.txt` with that reason, so it is not counted as covered |
| `generic.any.ids` | relative ids only | see gap 1 |

## 8. LOW: implementation choices the spec leaves open but w1 makes deterministically

- **Errors per unit:** `diag.report.per_unit` allows more than one error per unit, and `diag.report.cascade` lets dependent units go unchecked. w1 reports exactly the first error of each unit (`multi.w`). For w1-identical diagnostics, tighten the rule to "exactly the first error of each erroneous unit".
- **Compile-time step counting:** `limit.ct.steps` and `limit.ct.clause` are counted in an implementation-defined way. The spec acknowledges it (`limit.ct.deterministic`), but it means the same program can be a compile error under one implementation and a runtime trap under another (`fn.requires.const_limit`). To reproduce w1, define steps by `ir.md` instructions, or accept the difference.
- **Already masked or avoided, nothing to do:** generation numbers (start value, `bump_gen`), resource-trap messages (w1: "more than 100000 nested calls…"), the order of `map.keys` (follows from `std/map`'s source when std is reused), and `any_type_name` of host data (`HOST_TID`).

## 9. LOW: stale or contradictory text

- `tests/conformance/README.md`, "Layout", lists `15-concurrency`, but no such directory exists.
- The §21 library list omits `std/bits` and `std/math`, which have [v0] API rules (`std.bits.api`, `std.math.api`), and `std/check`, `std/enums`, `std/derive`, `std/flags` and `std/soa` (§18.13 [v0]).
- `raw.syscall` and `build_option`: see gap 2. Limits: see gap 6.
- §0.2 says std is compiled "as the std package", but `std/rt` is w1-internal and full of w1 IR intrinsics: see gap 3.
- I found no contradiction between spec.md and design.md in the areas I checked: reference and header layout, generations, the frame region, the M7 plan. design.md marks build options as "later, M7" in the same way the spec does, which shares the problem of gap 2.

## 10. The bootstrap (`bootstrap/w1.c`)

- **What is documented:** the spec never mentions it. README.md and the file's own header explain it: generated by `w1 build --target=c compiler/src`, includes a hash of the `compiler/src` and `std` sources, built with `cc -std=c89 -O2 -o w1 bootstrap/w1.c -lm`, finds std through `--std`, `W_STD` or `../../std`. A team would understand it as:
  - (a) a reference binary to run the suite and their own programs against;
  - (b) the bootstrap compiler, if the rewrite is written in W.
- **What it hides:** w1's C runtime shim (`compiler/rt/head.h`, `body.c`) and its use of `std/rt`. Both are w1-specific, and neither is a model for a rewrite's C target.
- **Fix:** one paragraph, in §0.2 or a top-level `docs/rewriting.md`, listing the artifacts:
  - normative: spec, `tests/conformance`, std except `std/rt`;
  - informative: design.md, ir.md, `docs/std`;
  - w1's own: `compiler/`, `compiler/rt`, `std/rt`, `bootstrap/`;
  - and saying that `bootstrap/w1.c` is the oracle, but tests must be written from the spec and not regenerated with `UPDATE=1` from w1 or the rewrite.
