# W roadmap

This is the one list of planned work: the milestones in their order, what
each covers, and the user decisions they depend on. It is the only place
where plans live. Design rationale that stays true belongs in
`design.md`, rules in `spec.md`, and how-tos in the tutorial and READMEs.

**Rules for this file and for planning documents:**

- When a milestone lands, delete its entry here. Its result is described by
  the spec, the tests, the tutorial, the std reference and the READMEs, not
  by this file.
- A planning document (a design proposal, a review, an audit) is kept only
  while a milestone listed here needs it. Each one says at its top which
  milestone retires it. The milestone that finishes the work deletes the
  document, or adapts what stays true into proper documentation.
- No document may contradict the code or another document. Where a planning
  document and the spec disagree, the spec wins, and the planning document
  gets fixed or deleted.

Planning documents and what retires them:

| Document | Retired by |
|---|---|
| `docs/plans/debugger.md` | sections as D1–D8 land; the file after D8 |
| `docs/plans/spec-gaps.md` | SG |
| `docs/plans/concurrency.md` | sections as T1–T3 land; the file after T3 |
| `docs/plans/errors.md` | sections as ER1–ER3 land; the file after ER3 |
| `docs/simplicity-audit-2.md` | CL14 (the last cleanup milestone; each CL milestone deletes its section) |
| `docs/macros-decision.md` | M6; what stays true moves to design.md, the rest is already the spec (§24) |
| `docs/std-plan.md` | its conventions (§2) are already `std/STYLE.md`; CL12 removes them here; the file after the last S milestone it plans |

## In progress

- **CL6c: a faster check-all, and fewer redundant tests** (item 0 below,
  started 2027-01-01).

## Next

0. **CL6c: a faster check-all, and fewer redundant tests** (user request
   2027-01-01; CL9 already removed stage0's suite and build). Today
   every C program the tests build carries the whole C runtime (about
   10 500 lines even for an empty `main`: 1.9 s of gcc at `-O2`, 5.9 s with
   sanitizers), three C configurations build every test, and the cache key
   is the whole C file, so it misses after nearly every commit. In order:
   - time each check (a duration next to each stamp in `build/ok`) and
     measure check-all before and after;
   - compile the runtime once per flag set and link it with each test
     program, or emit only the runtime a program uses (whichever is
     simpler; the second also shrinks users' C output);
   - one pool of jobs shared by the test suites, longest first, so the
     sanitizer suite does not run alone at the end;
   - remove tests that add no coverage: duplicates, tests whose rule is
     covered by another, backend tests that only repeat an interpreter
     test in one more configuration (for example, the emulated-i64 and
     sanitizer runs could keep only the programs that exercise what they
     check). No rule id loses its last test (the `rule-ids` and
     `coverage` checks); the suite must stay sufficient for a rewrite.
1. **SG: spec gaps for a rewrite** (`docs/plans/spec-gaps.md`): type ids and
   `std/rt` on compiled targets (`compiler/src/load/load.w`), a §18.0 on
   which std code is normative and which functions the compiler provides,
   driver behaviour, test-runner and leak details, tested resource-limit
   minimums, a paragraph on the bootstrap. Requirement (user): the spec and
   the conformance suite must be enough to rewrite the compiler.
2. **ER2: `else return`** (`docs/plans/errors.md` §7.2; user decisions
   2027-01-01): `x := f() else return` forwards the error and detail, and
   `else return .v` wraps the detail in variant `v`; the tutorial (ch. 7 and
   "Why not exceptions?"), the tour, spec §8.12 and §22.12, design.md
   decision 1 amended; the "log once, where the error is handled"
   convention in `std/STYLE.md` (§10). Independent of the rest.
3. **CL7: spec hygiene; CL8: small compiler cleanups**
   (`docs/simplicity-audit-2.md` §11). CL7 also retires the
   `extract-examples` check.
   CL8 also fixes a false E0504 for an `else` clause after a call
   *statement* of a *generic* error function (`g(1) else { … }` with
   `g :: fn(x: $T) -> Error`; `list.push(&l, x) else { … }` hits it; the
   define and assign forms work), found by TU. Cause:
   `compiler/src/check/generic.w` builds a generic call's single-result
   operand without `x = ft` (compare `call.w`), so `fn_detail` sees no
   function type; check whether detail forwarding by `return g(x)`
   (`stmt.w`, `forward_detail`) and `macro.w`'s use of `fn_detail` are hit
   too, and add conformance tests for all three.
4. **CL10: compiler internals** (`docs/simplicity-audit-2.md` §11): the C
   runtime shim read from a file, one intrinsic table.
5. **CL11: std consistency and formatting** (`docs/simplicity-audit-2.md`
   §11), plus the approved std ergonomics (user decisions 2026-12-31):
   - one value-formatting rule (enum member names, `f32` at its own
     precision), extended to the contents of optionals, arrays, structs and
     unions;
   - the fmt wrappers as function values;
   - `fmt.Out`, a writer that keeps its first error, checked once at the
     end;
   - a `called from` line naming the user's call site when a trap happens
     inside std (audit L9);
   - `@check.none`, `@check.some`, a fixture prefix for `@check.table`,
     `list.last`, `meta.field_count`/`member_count`/`variant_count`, an
     `expected` field in `str.Detail`;
   - document that `defer str.builder_release(&b)` is safe after `finish`.
6. **ER1: `std/errors`** (`docs/plans/errors.md` §4–§6, §10; after CL11,
   whose aggregate formatting `errors.show` falls back to): `errors.show`
   found through `#tag errors.shown_by(f)` (with the spec change that a
   type's tags may mention the type), `errors.Cause(D)` replacing the
   `inner: Error` convention, `errors.is`, `errors.find`, `errors.levels`,
   `errors.List(D)`; `log.failed`; std's detail types tagged.
7. **ER3: the error trace** (`docs/plans/errors.md` §3.1, §10): a ring of
   the last 32 error returns per task (per thread until T1), dropped when
   their error is handled (§3.1a),
   with origin markers, in every build (`--error-trace=off`); `errors.trace`
   and its printing; test reports, `log.failed` and `task.wait` carry it;
   contents normative and tested (spec §10.4 rewritten). Before D4, which
   adds `break error`.
8. **LX: a lint for `else` in enum and union switches** (user request
   2027-01-01). An `else` turns off `stmt.switch.exhaustive`: a member
   added later silently goes to it. Two uses, both from the command line
   without editing sources:
   - a survey, `lint.switch_else`: every switch on an enum or union with an
     `else`, in the program's own modules (not std), each report naming the
     members the `else` covers;
   - one type, `lint.switch_else_of(T)`: the same for switches on `T`,
     after changing `T`.

   A new flag `--lint-add=EXPR` (`check`, `build`, `run`, `test`) enables a
   lint for every module of the program for one run; `EXPR` is a W
   expression evaluated at compile time in the root module (the machinery
   DX also needs). `#lint` and `lint.deny` work as today; a tag on an
   intended `else` exempts it from both lints.
9. **Debugger D1, then D3, then D2** (`docs/plans/debugger.md`): the
   debugger core and command line on the interpreter; compile-time and
   macro stepping (`break @m`, `#run`, step into macro bodies); values,
   path expressions, conditional breakpoints and watches.
10. **DX: full expressions in watches and conditions**, in every mode (user
   decision 2026-12-31): checked in an isolated checker context, evaluated
   by the IR interpreter over a MemView (for `wdb`, the debugged process's
   memory; calls to program functions are interpreted from their IR).
11. **Debugger D4–D8**: traps, contracts and memory; C `-g`; DAP; native
    debug info; `wdb` for native programs (needs a `Tracee` capability).
12. **CL12: documentation consolidation; CL13: §18 signatures to std; CL14:
    `std/rt` in the interpreter spike** (`docs/simplicity-audit-2.md` §11).
13. **M5: macro tooling; M6: w1's own sources use macros** (scope in
    design.md §16.1; `docs/macros-decision.md`).
14. **T1: tasks in the runtime** (`docs/plans/concurrency.md` §12.3 steps
    1–3; design.md decision 81): stacks and frame regions per task, the
    switch on native, the interpreter's call stack per task, the C shim's
    switch; per-task limits with their own spec minimums.
15. **T2: `std/task`** (step 4): executor and event loop, timers, groups,
    `core.Canceled`, deadlines, `Chan`, the suspending `Net` and `Clock`,
    `@task.atomic`, the unjoined-group lint; spec §15 "Tasks".
16. **S3 and later std milestones** (`docs/std-plan.md` §4). S7's HTTP
    server is built on tasks from the start (user decision 2026-12-31,
    replacing std-plan Q4's poll-loop first step).
17. **T3: shared-nothing threads** (step 6): `std/thread` start/wait, a
    `System` per thread, `sendable`, `thread.Chan`, buffer handoff; spec §15
    "Threads". Then `Versioned`/`Locked` and io_uring (step 7) when needed.

## Later goals (not yet planned in detail)

- The immediate-mode UI library: SDF-based, producing a command buffer
  that a renderer consumes (design.md §10). Debugger D10 builds on it.
- Debugger D9: reverse stepping.
- Content-hashed check stamps, and a smaller C runtime per generated
  program (faster C-target checks).
