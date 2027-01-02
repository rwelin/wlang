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
| `docs/plans/ct-functions.md` | sections as ctfn M0–M4 land (M0 and M1 still to delete, TD-L23); the file after M4 |
| `docs/plans/c-shim-unit.md` | the user's decision on TD-C12 makes it CL18's plan; CL18 deletes it |
| `docs/tech-debt.md` | never: the living list (each CL milestone deletes its items) |
| `docs/std-plan.md` | its conventions (§2) are already `std/STYLE.md`; CL12 removes them here; the file after the last S milestone it plans |

## In progress

- The compile-time functions redesign (spec §13.9, `check/generic.w`):
  in its own worktree. M0 (TD-C25), M1 (static reachability and
  dependent traps for `$` generics, spec §8 `stmt.reach.static` and
  §12.4.1) and M2a (the definition check, report-only; its record is
  TD-C40) are done; M2b (the check enabled) is in progress.

## Next

The order below was set by AU6 (2027-01-02): a cleanup slot after each
feature milestone, the bugs first (CL26), then the build items that cost
check time (CL29) and the cheap removals (CL27).

1. **ctfn M2b–M4: compile-time functions without colour**
   (`docs/plans/ct-functions.md`, the final design; model AS, chosen by
   the user as the best long-term design; its six decisions accepted
   2027-01-01). A `type` parameter is a compile-time parameter with or
   without `$`; a call with a constant type is specialised, a call with a
   type held in a variable runs the generic's shared body. M2b: enable
   the definition check (TD-C40). M3: the model itself (with TD-C39, and
   TD-C36 if the model covers it). M4: drop `$` on `type` parameters in
   std, the tutorial, the compiler and the spec. Each milestone deletes
   its sections of the plan (TD-L23) and is judged before the next starts.
2. **CL26: bugs found by AU6** (`docs/tech-debt.md`; part 1, TD-C42,
   TD-S29, TD-S32 and the `--depth` overflow of TD-C23, is done). Left,
   after ctfn M2b, which edits `check/generic.w`: TD-C43 (the
   instantiation cache and `-0.0`), and TD-C36 if ctfn M3 has not fixed
   it by then.
3. **AU7: tech-debt survey** (the seventh; read-only) after three more
   merged milestones: ctfn M2b, CL26 and ctfn M3. It writes no report of
   its own, and places AU8 three milestones later.
4. **CL25: ER3's lints and gate tools** (`docs/tech-debt.md`; the cleanup
   slot after ctfn M3): TD-C41 (the lints `errors.trace_lost` and
   `errors.trace_unheld`; the gate tools themselves are deleted, TD-B13) and TD-S28 (std's write chains that start
   new traces). Optional: TD-C44's `lint.unused_private`.
5. **CL29: build and tests** (`docs/tech-debt.md`; the cleanup slot
   after ctfn M4): TD-B11 (stamps that depend on docs and unused tools),
   TD-B12 (`bootstrap-fresh`), TD-B13 (ER3's gate tools and the one-off
   scripts), TD-B14 (`untestable.txt`), TD-B15 (the native `#foreign`
   check as a golden), TD-B16 (the bench scripts), TD-B5 (IR goldens),
   and TD-B17 (delete `check-valid`; user, 2027-01-02).
6. **Type parameters inferred from function-type arguments** (user,
   2027-01-01; after ctfn M3; TD-C37, which blocked it, was fixed in M1):
   `#tag errors.shown_by(show)` replaces `errors.shown_by(Detail, show)`
   in std and the docs.
7. **CL27: dead code** (`docs/tech-debt.md`): TD-C44 (dead fields,
   functions and aliases), TD-C45 (`inserti` and `RELOC_POISON_FN`),
   TD-C51 (stale compiler comments), TD-L24 (docs/ir.md).
8. **CL16: std written as if it could not import** (`docs/tech-debt.md`):
   TD-S1 (`std/diag`'s `Collector`), TD-S4 (one detail shape and its
   `show`, through `fmt` in the Tier 1 modules), TD-S5 (`std/fs`), TD-S6
   (directory listings sorted once), TD-S33 (small std inconsistencies).
9. **CL17: spec simplifications** (`docs/tech-debt.md`; user decisions
   2027-01-01): TD-L7 (remove `#insert`; `ast.VERSION` 5 → 6), TD-L8
   (`assert`/`audit` as builtins), TD-L9 (drop
   `static_count`/`static_at`), TD-L10 (`#run e` as an unnamed constant),
   TD-L11's rule part (one materialisability rule, the E05xx heading;
   the codes stay), TD-L12 (§15.4 renamed "parallel blocks", still
   [later]), TD-L13 (delete `#unchecked`; state the `#`/`@` rule), TD-L14
   (one E0001 path, after L12 and L13).
10. **Debugger D1, then D3, then D2** (`docs/plans/debugger.md`): the
    debugger core and command line on the interpreter; compile-time and
    macro stepping (`break @m`, `#run`, step into macro bodies); values,
    path expressions, conditional breakpoints and watches.
11. **CL18: the C target's system headers** (`docs/tech-debt.md`):
    TD-C12 (the generated C's system headers and `HEADER_FUNCS`): two
    files, the program and the runtime shim (user, 2027-01-02; option A
    of `docs/plans/c-shim-unit.md`).
12. **DX: full expressions in watches and conditions**, in every mode (user
    decision 2026-12-31): checked in an isolated checker context, evaluated
    by the IR interpreter over a MemView (for `wdb`, the debugged process's
    memory; calls to program functions are interpreted from their IR).
    Start from `--lint-add`'s machinery (design.md decision 92): an
    expression parsed alone into a file of a chosen module and checked in
    that module's scope, with `std/N` for names it does not declare.
13. **CL19: back-end tables** (`docs/tech-debt.md`): TD-C11's first part
    (`RT_*`, `INFO_*`, `T_*`, `H_*` become enums, with the `XOp` check;
    CL10 did `OP_*` and `L_*`; the name arrays wait for M6), TD-C31 (the
    error id 0 as an ordinary entry), TD-C32 (one back-end setup and one
    info-field list for cgen and native), TD-C47 (one table of intrinsic
    facts) and TD-C48 (the trace ops).
14. **Debugger D4–D8**: traps, contracts and memory; C `-g`; DAP; native
    debug info; `wdb` for native programs (needs a `Tracee` capability).
15. **CL28: one writer for trap messages and the trace** (`docs/tech-debt.md`):
    TD-C46 (trap-message formatting in cgen, native and the interpreter),
    TD-S30 (the UTF-8 and integer writers of `str`, `rt/value` and
    `rt/report`), TD-S31 (the trace block's layout and its two readers),
    TD-C52 (`ltrace.strip` vs `unparen`).
16. **CL12: documentation consolidation; CL13: §18 signatures to std; CL14:
    `std/rt` in the interpreter spike** (`docs/tech-debt.md` TD-L6 with
    TD-L20 (std-plan's S0–S2 rows), TD-L21 (delete
    `compiler/SPEC-GAPS.md`) and TD-L25 (rule ids in prose); TD-L4;
    TD-C17).
17. **M5: macro tooling; M6: w1's own sources use macros** (design.md
    §8a; M0–M4 and M7 are done). `w1 expand [--at] [--depth]` and
    `--trace-ct` exist already (`driver/expand.w`, goldens `expand`,
    `trace_ct`).
    - M5, not started: `--profile-compiler` (spec §23.8
      `instr.compiler.profile`; w1 accepts the flag only to report E0001,
      `20-driver/later_flag_profile_compiler`), with zones for phases,
      compile-time evaluations, instantiations, expansions and lint runs,
      and counters for nodes, memo hits and lint reports;
      `--profile-compiler-summary` (`instr.compiler.summary`; not in w1's
      flag list, so today a usage error rather than E0001); the
      cross-build cache for `#run` results, expansions and lint runs
      (spec §13.5 [later], `lint.inputs`). Tests: `23-instrumentation`
      summary lines (`expand`, `lint`) for a fixed program; `20-driver`
      usage errors for the new flags.
    - Blocked on other work: `--instrument-only=PREFIX` (§23.4) needs
      `--instrument=functions`, itself [later] (E0001,
      `20-driver/later_flag_instrument`); the test that output does not
      depend on `--jobs` needs parallel checking, and parallel lint runs
      need parallel compile-time evaluation (w1 has neither, and no
      `--jobs` flag). `ast.Parallel` decodes as absent until parallel
      statements exist.
    - M6, not started (w1's sources invoke no macro): the compiler's name
      tables derived from their enums (TD-C11, its second part:
      `check.w` `BUILTIN_NAMES`, `ir.w` `OP_NAMES` and `INTRIN_NAMES`,
      `ast/dump.w` `FLAG_NAMES` and `LABELS`, `types.w` `INFO_VARIANTS`,
      `lex.w` `kind_name`, intern's hand-numbered keyword counts), a
      derived AST dumper, and `@prof.zone` for the compiler's
      self-profiling. No new conformance tests; `bootstrap/w1.c` is
      regenerated. CL20 (TD-C13) follows, and may use M6's derived rows.
    - Stays [later]: JIT compilation of compile-time code; project-wide
      lint policy in the build program.
18. **CL20: tree mappings** (`docs/tech-debt.md`): TD-C13 (`syn.decode`
    and `make` driven by per-kind rows), TD-C16 and TD-C23 (the driver's
    command enum; one flag table in `main.w`, with the flags of spec
    §20.2).
19. **T1: tasks in the runtime** (`docs/plans/concurrency.md` §12.3 steps
    1–3; design.md decision 81): stacks and frame regions per task, the
    switch on native, the interpreter's call stack per task, the C shim's
    switch; per-task limits with their own spec minimums; a trace block per
    task (spec §10.4 `err.trace.stack`; the copy at `wait`,
    `err.trace.task`, comes with T2). TD-L12 (§15.4
    renamed "parallel blocks") lands in CL17, before T2 specifies tasks.
20. **CL21: small leftovers** (`docs/tech-debt.md`): TD-C18 (the
    interpreter's `#foreign` table), TD-S16 (`str.Builder` on
    `list.List(u8)`).
21. **T2: `std/task`** (step 4): executor and event loop, timers, groups,
    `core.Canceled`, deadlines, `Chan`, the suspending `Net` and `Clock`,
    `@task.atomic`, the unjoined-group lint; spec §15 "Tasks".
22. **S3 and later std milestones** (`docs/std-plan.md` §4). S7's HTTP
    server is built on tasks from the start (user decision 2026-12-31,
    replacing std-plan Q4's poll-loop first step). TD-L16 (the future of
    `bytes`) is decided after S4.
23. **CL24: std and compiler duplicates** (`docs/tech-debt.md`; scheduled
    by AU5, extended by AU6): TD-C33 (the compiler uses std's string,
    path, hash, equality and UTF-8 helpers), TD-C49 (the parser's entry
    points), TD-C50 (the hand-written hash tables; measure first), TD-S24
    (`testing.mem_files` cleans paths), TD-S25 (pub functions without
    users), TD-S26 (one `NotAnEnum`, `derive.Unsupported` renamed
    `NoEquality`; approved).
24. **T3: shared-nothing threads** (step 6): `std/thread` start/wait, a
    `System` per thread, `sendable`, `thread.Chan`, buffer handoff; spec §15
    "Threads". Then `Versioned`/`Locked` and io_uring (step 7) when needed.

After T2 and S3, the AU surveys fill the cleanup slot after each feature
milestone from `docs/tech-debt.md` (TD-C15, the `Checker` side channels,
stays opportunistic; TD-C38, TD-S27 and TD-C39 wait for a slot).

**Tech debt waiting for a user decision** (`docs/tech-debt.md`, status
"needs decision"): TD-L16 (the future of `bytes`, after S4) and TD-L17 (one ordering
principle, when the next ordering gap appears). Once decided, an item
joins a CL group.

## Later goals (not yet planned in detail)

- The immediate-mode UI library: SDF-based, producing a command buffer
  that a renderer consumes (design.md §10). Debugger D10 builds on it.
- Debugger D9: reverse stepping.
- Content-hashed check stamps, and a smaller C runtime per generated
  program (faster C-target checks).
