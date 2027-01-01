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
- Tech debt, simplicity findings and minor bugs live in one file,
  `docs/tech-debt.md`, with stable ids (`TD-C1` …); audits and surveys add
  to it instead of writing reports. The cleanup milestones (CL) below name
  the items they fix, and each deletes its items there when it lands.
- After each feature milestone, the next slot goes to a cleanup milestone
  (a group of tech-debt items). After every three merged milestones, a
  read-only survey (AU) updates `docs/tech-debt.md` and schedules the next
  groups here.

Planning documents and what retires them:

| Document | Retired by |
|---|---|
| `docs/plans/debugger.md` | sections as D1–D8 land; the file after D8 |
| `docs/plans/concurrency.md` | sections as T1–T3 land; the file after T3 |
| `docs/plans/errors.md` | sections as ER1–ER3 land; the file after ER3 |
| `docs/plans/error-trace.md` | ER3 |
| `docs/plans/ct-functions.md` | sections as ctfn M0–M4 land; the file after M4 |
| `docs/tech-debt.md` | never: the living list (each CL milestone deletes its items) |
| `docs/macros-decision.md` | M6; what stays true moves to design.md, the rest is already the spec (§24) |
| `docs/std-plan.md` | its conventions (§2) are already `std/STYLE.md`; CL12 removes them here; the file after the last S milestone it plans |

## In progress

- CL23 (entry 10 below), in its own worktree: done, being merged.
- ctfn M0 (entry 10b) done in its own worktree; ctfn M1 in progress.

## Next

9. **CL22: `called from` in std** (`docs/tech-debt.md`; approved
    2026-12-31, stopped in CL11 as compiler work): TD-S17 (a `called from`
    line for traps inside std). C cost decided (user, 2027-01-01): C
    builds give the line only in test builds, where `w_us` is already
    kept; native and the interpreter always give it.
10. **CL23: bugs, dead code and stale names** (`docs/tech-debt.md`;
    scheduled by AU5; moved up: it fixes bugs): TD-C26 (accept `main :: real_main`; decided),
    TD-C27 (unsupported flags are E0001), TD-S22 (`mem.Tracking`'s byte
    count), TD-S21 (a failed `stdout` flush at exit, as gnulib's
    `close_stdout`: a line on stderr and status 1 when `main` returned 0;
    `entry.main.exit_flush` and a `/dev/full` test per backend), TD-C28
    (dead fields and functions), TD-C29 (one core-type lookup), TD-C30
    (the interpreter uses ir's zero helpers), TD-C34 (stale comments),
    TD-C35 (no rule ids in messages), TD-S23 (small std fixes), TD-L19
    (stale std names in the spec, tutorial, STYLE and READMEs).
10b. **ctfn M0–M4: compile-time functions without colour**
    (`docs/plans/ct-functions.md`, the final design; model AS, chosen by
    the user as the best long-term design; its six decisions accepted
    2027-01-01). A `type` parameter is a compile-time parameter with or
    without `$`; a call with a constant type is specialised, a call with a
    type held in a variable runs the generic's shared body. M0: the TD-C25
    crash. M1: guards and reachability for today's `$T` generics (the D14
    trap rule). M2a: the definition check of every generic, report-only;
    **stop and ask the user** if a false positive cannot be removed by a
    rule adjustment, or a timing target is missed. M2b: enable it. M3: the
    model itself. M4: drop `$` on `type` parameters in std, the tutorial,
    the compiler and the spec. About +1 950 lines; each milestone is judged
    before the next starts.
10c. **Type parameters inferred from function-type arguments** (user,
    2027-01-01; after ctfn M3): with TD-C37 fixed first, so that
    `#tag errors.shown_by(show)` replaces `errors.shown_by(Detail, show)`
    in std and the docs.
11. **ER3: the error trace** (`docs/plans/error-trace.md`, the final
    design): a stack of the last 32 error records per thread of execution
    (per task from T1), held by handlers and cut by new errors, so records
    are dropped when their error is handled; origin/during/propagate/spawn
    kinds decided statically; in every build (`--error-trace=off`);
    `errors.trace`, `errors.write_trace`, `log.trace`, trap and test
    reports; contents normative and tested (spec §10.4 rewritten). Decided
    2027-01-01: A′ (an earlier test whose block calls nothing and returns
    no error keeps the trace), the limit B (an error not returned straight
    from its call starts a new trace), C-1 (`log.failed` plus `log.trace`),
    D-b (one test at every forwarding return, no delegation), E-b (two at a
    forwarding return with defers); zero success-path cost is required on
    native and the interpreter only, C is reported. Before it, on their
    own: the native `cbz`/`cbnz` fusion and the interpreter's 64-bit `br`.
    The gate is `error-trace.md` §7. Before D4, which adds `break error`.
12. **AU6: tech-debt survey** (the sixth; read-only; after ER1, CL22 and
    ER3). The whole tree against `docs/tech-debt.md`: verify the open
    items, drop those that no longer hold, add new findings, re-rank, and
    schedule the next CL groups here. It writes no report of its own, and
    places AU7 three milestones later.
13. **CL16: std written as if it could not import** (`docs/tech-debt.md`):
    TD-S1 (`std/diag`'s `Collector`), TD-S4 (one detail shape and its
    `show`), TD-S5 (`std/fs`), TD-S6 (directory listings sorted once).
14. **LX: a lint for `else` in enum and union switches** (user request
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
15. **CL17: spec simplifications** (`docs/tech-debt.md`; user decisions
    2027-01-01): TD-L7 (remove `#insert`; `ast.VERSION` 4 → 5), TD-L8 (`assert`/`audit` as builtins), TD-L9 (drop
    `static_count`/`static_at`), TD-L10 (`#run e` as an unnamed constant),
    TD-L11's rule part (one materialisability rule, the E05xx heading;
    the codes stay), TD-L12 (§15.4 renamed "parallel blocks", still
    [later]), TD-L13 (delete `#unchecked`; state the `#`/`@` rule), TD-L14
    (one E0001 path, after L12 and L13).
16. **Debugger D1, then D3, then D2** (`docs/plans/debugger.md`): the
    debugger core and command line on the interpreter; compile-time and
    macro stepping (`break @m`, `#run`, step into macro bodies); values,
    path expressions, conditional breakpoints and watches.
17. **CL18: build and tests after CL6c** (`docs/tech-debt.md`): TD-C12
    (the generated C's system headers and `HEADER_FUNCS`), TD-B2
    (`tests/std` into the conformance suite and std tests), TD-B1 (one
    transcript runner), TD-B3 (the stale-`w1` guard), TD-B7 (three
    duplicate tests), TD-B8 (the test scripts' repeated plumbing), TD-B9 (the
    `22-examples` names), TD-B10 (delete `make self`), TD-C21 (the
    generated C without GNU C).
18. **DX: full expressions in watches and conditions**, in every mode (user
    decision 2026-12-31): checked in an isolated checker context, evaluated
    by the IR interpreter over a MemView (for `wdb`, the debugged process's
    memory; calls to program functions are interpreted from their IR).
19. **CL19: enums for the compiler's numbered constants**
    (`docs/tech-debt.md` TD-C11, its first part): `RT_*` and `INFO_*`
    become enums (CL10 did `OP_*` and `L_*`); the name arrays wait for
    M6. With them TD-C31 (the error id 0 as an ordinary entry) and, after
    CL22, TD-C32 (one back-end setup and one info-field list for cgen and
    native).
20. **Debugger D4–D8**: traps, contracts and memory; C `-g`; DAP; native
    debug info; `wdb` for native programs (needs a `Tracee` capability).
21. **CL12: documentation consolidation; CL13: §18 signatures to std; CL14:
    `std/rt` in the interpreter spike** (`docs/tech-debt.md` TD-L6 with
    TD-L20 (std-plan's S0–S2 rows) and TD-L21 (delete
    `compiler/SPEC-GAPS.md`); TD-L4; TD-C17).
22. **M5: macro tooling; M6: w1's own sources use macros** (scope in
    design.md §16.1; `docs/macros-decision.md`). M6 also generates the
    compiler's name tables (TD-C11, its second part).
23. **CL20: tree mappings** (`docs/tech-debt.md`): TD-C13 (`syn.decode`
    and `make` driven by per-kind rows), TD-C16 and TD-C23 (the driver's
    command enum; one flag table in `main.w`).
24. **T1: tasks in the runtime** (`docs/plans/concurrency.md` §12.3 steps
    1–3; design.md decision 81): stacks and frame regions per task, the
    switch on native, the interpreter's call stack per task, the C shim's
    switch; per-task limits with their own spec minimums. TD-L12 (§15.4
    renamed "parallel blocks") lands in CL17, before T2 specifies tasks.
25. **CL21: small leftovers** (`docs/tech-debt.md`): TD-C18 (the
    interpreter's `#foreign` table), TD-B5 (IR goldens), TD-S16
    (`str.Builder` on `list.List(u8)`).
26. **T2: `std/task`** (step 4): executor and event loop, timers, groups,
    `core.Canceled`, deadlines, `Chan`, the suspending `Net` and `Clock`,
    `@task.atomic`, the unjoined-group lint; spec §15 "Tasks".
27. **S3 and later std milestones** (`docs/std-plan.md` §4). S7's HTTP
    server is built on tasks from the start (user decision 2026-12-31,
    replacing std-plan Q4's poll-loop first step). TD-L16 (the future of
    `bytes`) is decided after S4.
28. **T3: shared-nothing threads** (step 6): `std/thread` start/wait, a
    `System` per thread, `sendable`, `thread.Chan`, buffer handoff; spec §15
    "Threads". Then `Versioned`/`Locked` and io_uring (step 7) when needed.
29. **CL24: std and compiler duplicates** (`docs/tech-debt.md`; scheduled
    by AU5): TD-C33 (the compiler uses std's string, path and hash
    helpers), TD-S24 (`testing.mem_files` cleans paths), TD-S25 (pub
    functions without users), TD-S26 (one `NotAnEnum`, `derive.Unsupported` renamed
    `NoEquality`; approved).

After T2 and S3, the AU surveys fill the cleanup slot after each feature
milestone from `docs/tech-debt.md` (TD-C15, the `Checker` side channels,
stays opportunistic).

**Tech debt waiting for a user decision** (`docs/tech-debt.md`, status
"needs decision"): TD-S17's C cost (in CL22),
TD-L16 (the future of `bytes`, after S4) and TD-L17 (one ordering
principle, when the next ordering gap appears). Once decided, an item
joins a CL group.

## Later goals (not yet planned in detail)

- The immediate-mode UI library: SDF-based, producing a command buffer
  that a renderer consumes (design.md §10). Debugger D10 builds on it.
- Debugger D9: reverse stepping.
- Content-hashed check stamps, and a smaller C runtime per generated
  program (faster C-target checks).
