# W tech debt

The one living list of tech debt, simplicity findings and minor bugs in
the language, the spec, the compiler, std and the build. It replaces the
per-audit reports (the first two simplicity audits and audit 3 are in git
history; everything they found that is still open is here).

**Process (user decision 2027-01-01):**

- **Fixing.** When an item is fixed, delete it from this file (and its
  row from the table below) in the same commit; do not mark it done. Git
  keeps the history. An item that is partly fixed is edited down to what
  is left.
- **Surveys.** A read-only survey of the whole tree runs after every three
  merged milestones (feature or cleanup). It adds its findings here, as
  new items or as edits to existing ones, verifies the open items against
  the code, drops those that no longer hold, and re-ranks the table. It
  does not write a separate report. `docs/roadmap.md` lists the next
  survey (AU*n*).
- **Cleanup slots.** After each feature milestone, the next agent slot
  goes to a tech-debt item or group. `docs/roadmap.md` schedules groups
  of items by id (the CL milestones); an item says which milestone it is
  in.
- **Small bugs** found on the way (a false diagnostic, a stale comment)
  go here too, unless they block the current milestone.
- **Ids are stable and never reused.** `TD-` + area letter + number:
  - **C**: compiler (`compiler/src`);
  - **S**: runtime and std (`std/`, `std/rt`);
  - **B**: build and tests (Makefiles, `tools/`, `tests/`, the check
    scripts);
  - **L**: language, spec and documentation (`docs/`, READMEs).

  Give a new item the next number of its area. Highest ids used so far:
  C35, S26, B10, L21.
- **Fields.** Each item gives its area (the letter), **where** (locations,
  as of `main` 2027-01-01; compiler paths are relative to
  `compiler/src`; line numbers drift, names do not), the
  **problem**, the **fix** (the simpler design), **size** (S, M, L, with
  lines saved where known), **risk**, **status** and **source** (which
  audit found it). **Status** is one of: *scheduled* (with its
  milestone), *unscheduled*, *needs decision* (the user must decide before
  anyone works on it), *approved* (decided, with the date).

## Ranking

Value over cost and risk, as ranked by AU5 (2027-01-01, after CL7, CL10,
CL11 and CL15); the next survey re-ranks. Bugs first, then the cheap
removals and the duplicates with the most lines behind them. The last rows
are the large or optional items. ER1 (`std/errors`, `log.failed`) and CL22
(TD-S15, TD-S17) were in progress when AU5 ran; the compile-time functions
redesign (spec §13.9, `check/generic.w`; variant AS) was in design.

| # | id | item | size | risk | status |
|---|---|---|---|---|---|
| 1 | TD-C26 | `main :: real_main` passes check, then fails in every back end (bug) | S | low | CL23 |
| 2 | TD-S22 | `mem.Tracking`'s byte count drifts after `finish`/`take` (bug) | S | low | CL23 |
| 3 | TD-C27 | unsupported driver flags accepted silently (bug) | S | low | CL23 |
| 4 | TD-S21 | a failed flush of `stdout` at exit is lost | S | low | approved; CL23 |
| 5 | TD-L19 | stale std names in the spec, tutorial, STYLE and READMEs | S | none | CL23 |
| 6 | TD-C28 | dead fields, flags and functions in the compiler | S | none | CL23 |
| 7 | TD-C25 | a local constant holding a `type` crashes the lowerer (bug) | S | low | with the compile-time functions milestone |
| 8 | TD-L7 | remove `#insert` | S–M | low | CL17 |
| 9 | TD-S1 | `std/diag`'s write-only `Collector` | S | low | CL16 |
| 10 | TD-L9 | drop `static_count`/`static_at` | S | none | CL17 |
| 11 | TD-C29, C30 | three core-type lookups; the interpreter's copies of ir's zero helpers | S | low | CL23 |
| 12 | TD-C34, C35 | stale compiler comments; rule ids in compiler messages | S | none | CL23 |
| 13 | TD-S23 | small std fixes (a false "Pure.", a dead check, a copy of `str.compare`) | S | none | CL23 |
| 14 | TD-C12 | 17 system headers → 228-name `HEADER_FUNCS` | S–M | low–med | CL18 |
| 15 | TD-S4 | six `Detail {offset}` types, five copies of `show` | S | low | CL16 |
| 16 | TD-B7 | three duplicate compile-error tests | S | none | CL18 |
| 17 | TD-B1 | two transcript runners | S | none | CL18 |
| 18 | TD-B2 | `tests/std`: a fourth test kind with its own runner | S | low | CL18 |
| 19 | TD-B3 | a stale `build/bin/w1` gives false errors | S | none | CL18 |
| 20 | TD-C11, C31, C32 | enum/name tables; `ok`'s four special cases; two back-end setups and info tables | M | low | CL19 (constants, C31, C32), M6 (names) |
| 21 | TD-L10 | `#run e` as an unnamed constant | S | none | CL17 (overlaps the compile-time functions redesign) |
| 22 | TD-L11 | one materialisability rule; the E05xx heading | S | low | CL17 (codes stay) |
| 23 | TD-C13 | `syn.decode`/`make`: hand mapping between two tree shapes | M | medium | CL20 |
| 24 | TD-S5, S6 | std written as if it could not import | S | low | CL16 |
| 25 | TD-L8, L12, L13 | decisions and naming (decided 2027-01-01) | — | — | CL17 |
| 26 | TD-C23 | the command line: flag facts in three lists; two small bugs | S | low | CL20 |
| 27 | TD-B8, B9, B10 | test-script plumbing; `22-examples` names; `make self` | S | low | CL18 |
| 28 | TD-C21 | the generated C without GNU C is not warning-clean | S | none | CL18 |
| 29 | TD-C33 | the compiler re-implements std helpers (FNV-1a four times, …) | S | low | CL24 |
| 30 | TD-S24, S25 | `testing.mem_files` paths; pub functions without users | S | low | CL24 |
| 31 | TD-L20, L21 | stale std-plan rows; the closed `compiler/SPEC-GAPS.md` | S | none | CL12 |
| 32 | TD-S15 | one value-formatting rule (enum names, aggregates) | M | low | approved; CL22 (in progress) |
| 33 | TD-S17 | traps inside std have no user location | S–M | low | approved; CL22 (in progress; C cost to decide) |
| 34 | TD-L6 | the same thing described in several places | M | none | CL12 |
| 35 | TD-L4 | §18 restates std | M | low | CL13 |
| 36 | TD-C17 | the interpreter is a separate runtime (spike) | L | medium | CL14 |
| 37 | TD-C18, S16, B5 | small leftovers | S | low | CL21 |
| 38 | TD-C15, C16 | opportunistic | S–M | low | C16 in CL20; C15 unscheduled |
| 39 | TD-S26 | the macro modules' error declarations | S | low | CL24 (approved) |
| 40 | TD-L14, L16, L17 | optional language changes | S–M | medium | L14 CL17; L16, L17 need decision |
| 41 | TD-C36 | a tag query in run-time code crashes the lowerer (bug) | S | low | with the compile-time functions milestone |
| 42 | TD-C37 | a compile-time evaluation in a generic's signature is stale in later instantiations (bug) | S–M | medium | with the compile-time functions milestone |

## C: compiler

### TD-C11. Parallel enum/name tables and hand-numbered constants

- **Where:**

  | table | parallel to | derivable by |
  |---|---|---|
  | `check/check.w:126 BUILTIN_NAMES` [38] | `enum B` | `@enums.to_string` |
  | `ir/ir.w:43 OP_NAMES` [68] | `enum Op` (`switch_`, `cast_` need a name tag) | same + tag |
  | `ir/ir.w INTRIN_NAMES` [41] (the IR dump) | `enum Intrin` | same |
  | `backend/backend.w:163 RT_NAMES` [33] + the `RT_*` int constants (`Prog.rt` is still `[36]u32`, `backend.w:39`) | nothing (ints) | make it an enum first |
  | `backend/backend.w:173` `INFO_*` (28 ints, one "unused" hole) | `std/rt` reads the same offsets | an enum shared by both |
  | `syn.V` + `ROLES` [71] (`syn/syn.w:567`) | std/ast `Node`'s variant order | TD-C13 |
  | `ast/dump.w:85 FLAG_NAMES` [16], `LABELS` [78] (CL8, ER2) | flag bits; `ast.Kind` | same; for now a check `len(LABELS) == len(ast.SHAPES)` |

- **Fix.** Now, without macros: turn the hand-numbered int families
  (`RT_*`, `INFO_*`; CL10 made the enum `syn.Op` of `OP_*` and `L_*`)
  into enums, which removes about 100 numbered lines and the off-by-one
  risk. The name arrays follow with M6
  ("generated keyword tables"). Names with a trailing `_` need a tag or an
  exception. `intern.w:13–30`'s hand-numbered `NUM_KEYWORDS`,
  `FIRST_DIRECTIVE` and `LAST_DIRECTIVE` go with M6 too (AU5).
- **Size:** M, about −150 lines. **Risk:** low. **Status:** scheduled:
  the enums in CL19, the name arrays in M6. **Source:** audit 3 C8.

### TD-C12. The generated C includes 17 system headers, which forces a 228-name list

- **Where:** `std/rt/c/head.h:16–33` includes stddef, stdio, stdlib,
  string, limits, float, math, setjmp, time, errno, sys/types, sys/stat,
  dirent, sys/resource, sys/wait, fcntl and unistd into every program;
  `cgen/cgen.w:736 HEADER_FUNCS` (228 names) and `header_declared`
  (`cgen.w:729`) exist only so that a `#foreign` declaration does not
  conflict with those headers.
- **Problem.** Since S2 only the OS shim (`body.c`, the `w_os_*`
  functions) needs the POSIX headers.
- **Fix.** In one translation unit a `#foreign` conflicts with any
  header that unit includes, wherever the include is, so the list shrinks
  only with the includes. CL6c kept the W half of the runtime in the
  program's unit (see "Considered and kept"), but the C shim (`body.c`,
  about 1.1 k fixed lines) can be its own unit, compiled once per flag
  set (cached like CL6c's compiles) and linked with each program. Then
  the program's unit needs only `stddef`/`limits`/`float` (plus what the
  prelude macros use), every `#foreign` gets its own prototype, and
  `HEADER_FUNCS` goes. `w build --target=c` would then write two files
  (or one program file plus the installed shim).
- **Size:** S–M, about −250 lines, and faster gcc per test program.
  **Risk:** low–medium: `--target=c`'s one-file output is visible
  (`ctarget.*`); the `#foreign` tests exist. Confidence medium: decide
  the output shape first. **Status:** scheduled, CL18 (CL10 moved the shim
  to `std/rt/c`). **Source:** audit 3 C6; AU4 (after CL6c).

### TD-C13. `syn.decode` and `syn.make`: hand mappings between two tree shapes; large functions

- **Where:** the internal `ast.Kind` (78 kinds) + `ast.SHAPES`
  (`ast/ast.w:136`); std/ast's `Node` mirrored as `syn.V` (71) + `ROLES`
  (`syn/syn.w:567`). `syn/syn.w:623 decode` (253 lines) and `syn/syn.w:1094
  make` (188 lines).
- **Problem.** About two thirds of their cases are mechanical (`n` becomes
  `hnode`, `l` becomes `hlist`, `i` becomes `hname`, in field order);
  `one()` already covers 1-field cases. Other large functions, to split
  when touched rather than scheduled: `lex/lex.w lex` (326 lines),
  `syn/text.w node_text` (320), `check/call.w:755 builtin_call` (290),
  `cgen/cfunc.w ins` (287), `interp/prep.w prep_ins` (268),
  `cgen/cfunc.w intrinsic` (255).
- **Fix.** A per-kind mapping row, (V, the field order of a/b/c/tok),
  drives a generic decode and make; hand code stays only for the
  irregular kinds (`if`/`while` with `cond_bind`, `for_head`, `fn_expr`
  records, `array_type`'s `_`, literals).
- **Size:** M, about −200 lines. **Risk:** medium; the code-value tests
  (`24-code`) cover it. **Status:** scheduled, CL20 (after M6, which may
  generate the rows). **Source:** audit 3 C9; audit 2 I6 and first audit
  B6 (large functions).

### TD-C15. Side-channel parameters on `Checker` (note)

- **Where:** `detail_node`/`detail_file`/`detail_ty`,
  `exp_call`/`exp_file`/`exp_res`, `fit_override` and `gen_sig` in
  `check/check.w:371 Checker` (about 112 lines of fields); the `Error(D)`
  case in `call()` (`check/call.w:38`) checks `n != c.detail_node ||
  c.file != c.detail_file`.
- **Problem.** Context passed to deep calls through fields is fragile.
- **Fix.** Pass it as parameters; broad, so only when touching those
  paths.
- **Size:** M. **Risk:** low. **Status:** unscheduled (opportunistic).
  **Source:** audit 3 C11.

### TD-C16. `driver` dispatches on `o.cmd` strings

- **Where:** `driver/driver.w`: 12 comparisons `o.cmd == "build"`,
  `"check"`, `"expand"`, …; `main.w` has 11 more
  (`cmd ==`/`!=`, lines 69–72 and 200–209).
- **Fix.** An enum `Cmd`, parsed once in `main.w`.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL20. **Source:**
  audit 3 C12.

### TD-C17. The interpreter is still a separate runtime (spike)

- **Where:** `interp/host.w`, `interp/trap.w`, `interp/instr.w` and the
  heap and frame parts of `interp/interp.w` implement a heap with
  headers, a frame region, trap glue, the test runner and `System`. They
  mirror `std/rt/heap.w`, `frame.w`, `trap.w`, `test.w`, `sys.w` and
  `instr.w`. The
  report text is shared (CL4); this is the behaviour around it.
  `build_option("target")` already has the value `"interp"`.
- **Fix.** A spike on a branch: run `std/rt`'s portable part in the
  interpreter, with an `"interp"` branch in `std/rt/os.w` whose
  primitives are host intrinsics. Measure `w run` of allocation-heavy
  benchmarks and `w1 check compiler/src` (compile-time evaluation). Merge
  only if within about 20 % of today's speed; then delete about 800
  interpreter lines, and one runtime serves all three backends.
- **Size:** L. **Risk:** medium: interpreter speed, compile-time isolation
  (`ct.isolated`). **Status:** scheduled, CL14. **Source:** audit 2 I3.

### TD-C18. The interpreter's fixed `#foreign` table

- **Where:** `interp/intrin.w:176 FOREIGN_NAMES` (`strlen`, `memcpy`,
  `memset`, `puts`, `putchar`, `abs`; `docs/ir.md:469`).
- **Problem.** It exists only so that a few tests run under `w run`.
- **Fix.** Make `w run` of a `#foreign` program build through the C target
  when a C compiler is available, and drop the table; or keep it and
  accept the cost.
- **Size:** S. **Risk:** low (`build.driver.run_foreign`). **Status:**
  scheduled, CL21. **Source:** first audit (appendix), still open at
  audit 2.

### TD-C21. The generated C without GNU C is not warning-clean

- **Where:** `std/rt/c/head.h:36–60`: without `__GNUC__`/`__clang__`,
  `W_RT` (the `unused` attribute on runtime entry points,
  `cgen/cfunc.w:25`), `W_NORET` and the `#pragma GCC diagnostic` lines
  are empty.
- **Problem.** Verified on a trivial program with the GNU branch forced
  off: 8 `-Wunused-function` (the `wr_mb_*` runtime functions it does not
  use), 19 `-Wunused-variable` (the pragma hid them) and 1 `-Wreturn-type`
  (`wf_std_raw_syscall`, a stub after a noreturn call) under `-Wall
  -Wextra -Werror`. compiler/README "The C target" claims warning-free
  output only for gcc, and a non-GNU compiler does not take these flags,
  so no check fails; but the fallback path is untested for warnings
  (error-design cost review r5 N5).
- **Fix.** Emit only the runtime functions the program reaches (as for
  W functions), or reference the rest; end stub bodies with a return the
  compiler can see; and state in compiler/README (and
  `mem.target.c_requirements` if it says more) that the warning-clean
  guarantee is for GNU C and clang. Not worth more: the wlang toolchain
  is what matters (user, 2027-01-01).
- **Size:** S. **Risk:** none. **Status:** scheduled, CL18 (with TD-C12,
  which changes the same prelude). **Source:** error-design cost review
  r5 N5; verified AU4.

### TD-C23. The command line: flag facts in three lists, two name splitters

- **Where:** `main.w`: what a flag is lives in `takes_value` (41),
  `flag_for` (71) and the `if name == …` chain (about 131–200); `flag_name`
  repeats the `=` split. Two small bugs there (both still there at AU5):
  `--depth` is parsed without an overflow guard (`w1 run
  --depth=99999999999999999999999 x.w` traps w1 at `main.w:195`;
  `--ct-steps` has one), so a long digit string traps w1; and
  `driver/driver.w:101–105` exits with 2 (usage) for every
  `load.find_root` error, also for I/O errors such as permission denied.
- **Fix.** One table of rows `{name, takes_value, commands}` driving all
  three, one `split_flag`, one saturating `parse_count` for both numeric
  flags; exit 2 only for `NoFiles`, `NotFound` and `NotDirectory` (the set
  `load.find_module` tests). With TD-C16 (the `Cmd` enum).
- **Also (AU5): option values are normalised twice.**
  `driver.w:78 instrument_option` maps `""` to `"off"` and
  `check/call.w:1092` maps it again; `driver.w:87 build_target` returns
  `""` for interpreted runs, which `call.w:1100` maps to `"interp"`; and
  `--target=linux-x86_64` passes the value check at `main.w:147`, then gets
  a different rejection message later in `main.w`. The driver passes the
  final values and the checker returns them as given (about −6 lines).
- **Size:** S, about −45 lines. **Risk:** low (the `20-driver` tests).
  **Status:** scheduled, CL20. **Source:** AU4.

### TD-C25. A local constant whose evaluation holds a `type` crashes the lowerer

- **What:** `lower: internal error (expr)` at `lower/lexpr.w:350` for this program. The same constant at module scope (`N :: run_b()`) correctly gives E0485.

  ```
  b :: fn(t: type) -> int { return 1 }
  run_b :: fn() -> int { u := int; return b(u) }
  a :: fn() -> int {
      K :: run_b()
      return K
  }
  N :: a()
  main :: fn(sys: *System) -> int { return N - 1 }
  ```
- **Fix:** check a block-scope constant's initialiser for compile-time-only calls like a module-scope one (E0485), so it never reaches lowering; add the program as a conformance test. It may be subsumed by the compile-time functions redesign (`t: type` parameters), so fix it there or first, whichever lands sooner.
- **Size:** S. **Risk:** low. **Status:** bug; unscheduled (with the compile-time functions milestone; still reproduces at AU5). **Source:** review of the compile-time functions design, round 2 (2027-01-01).

### TD-C26. `main :: real_main` passes check, then fails in every back end (bug)

- **Where:** `check/check.w check_main` (about 2120–2181) finds `main` by
  its scope symbol and accepts a constant bound to any function of the
  right type; `lower/lower.w:1216 main_func` scans `c.fns` for a function
  whose *own* symbol is named `main`.
- **Problem.** `real_main :: fn(sys: *System) -> int { return 3 }` with
  `main :: real_main`: `w1 check` exits 0; `w1 run` exits 134 with no
  output at all (`run_main` gets function 0 and an empty trap report);
  `w1 build` (both targets) says "the program has no main function".
  Verified AU5.
- **Fix.** Record main's function once in the checker (`c.main_fn`; the
  checker already computes it locally) and have `lower.main_func` use it,
  so the alias works. Decided 2027-01-01 (user: accept): one sentence in
  `entry.main.sig` says a constant naming a function of the right
  signature is accepted as `main`; a conformance test on every backend.
- **Size:** S, about −10 lines. **Risk:** low. **Status:** bug; CL23
  (decided: accept). **Source:** AU5.

### TD-C27. Unsupported driver flags are accepted silently (bug)

- **Where:** `main.w:148` accepts `--instrument=functions`; `main.w` about
  203 ("accepted and ignored") takes `--profile=…` and
  `--profile-compiler=…`.
- **Problem.** `conf.later.report` says these are E0001 before the
  program is read; `w1 check --instrument=functions x.w` and `w1 check
  --profile=x x.w` exit 0 (verified AU5).
- **Fix.** Report E0001 for them, with `20-driver` tests. (TD-C23's flag
  table will carry this later; the fix does not wait for it.)
- **Size:** S. **Risk:** low. **Status:** bug; CL23. **Source:** AU5.

### TD-C28. Dead fields, flags and functions

- **Where** (each grepped over `compiler/src` and `std`, comments
  stripped): `check/check.w:435 core_system` (never referenced; its
  comment, "System and Allocator", is stale), `check.w:368 result_syms`
  (never referenced), `check.w:434 universe_n` (written at 816, never
  read), `check.w:142 F_HAS_BODY` and `check.w:98 S_FOREIGN` (unused;
  `F_FOREIGN` is the one in use); `lower/lower.w:93 main_fn` (written, never
  read: `Prog.main_f` holds it), `lower.w:195 sym_name` (no callers);
  `interp/interp.w:154 trapped` (written at 482, 512 and `trap.w:137`,
  never read); `load/load.w:58 Module.dir` (only set); `native/a64.w:187–188
  tbz`/`tbnz` (no callers; `branch patch` at 197 keeps a `tbz` case).
- **Fix.** Delete them. CL15's dead-code pass (the old TD-C14) looked only for functions.
- **Size:** S, about −20 lines. **Risk:** none. **Status:** CL23.
  **Source:** AU5.

### TD-C29. Three copies of the `std/core` type lookup

- **Where:** `check/check.w:1053 system_type`, `1066 nodetail_type`,
  `1081 staticid_type`, about 12 identical lines each; `system_type`
  re-resolves (save, resolve, restore) on every call, because its cache
  field is the dead `core_system` (TD-C28).
- **Fix.** One `core_type(c, name, cache: *u32)`.
- **Size:** S, about −22 lines. **Risk:** low. **Status:** CL23.
  **Source:** AU5.

### TD-C30. The interpreter copies ir's zero-value helpers

- **Where:** `interp/prep.w:225 zero_into` and `247 needs_fill` copy
  `ir/opt.w:203 needs_fill` and `219 zero_ones`, differing only in taking
  `it`. cgen (`cgen.w:620`) and native (`native.w:422`) use the ir
  versions.
- **Fix.** `ir.needs_fill`, and `ir.zero_ones` followed by writing
  all-ones words at the offsets it returns. (CL15's duplicate pass missed
  this pair.)
- **Size:** S, about −30 lines. **Risk:** low (the zero-value tests).
  **Status:** CL23. **Source:** AU5.

### TD-C31. The error id 0 (`ok`, "no error") is special-cased four times

- **Where:** `ir/ir.w:244–245` pushes an empty span at index 0 of
  `err_name`/`err_msg`; so `std/rt/trap.w:271, 279` special-case id 0
  through `INFO_OK`/`INFO_NOERR`, which both back ends emit
  (`cgen.w:309–310`, `native.w:538–539`), and the interpreter special-cases
  id 0 again (`interp/trap.w:372`, `interp/intrin.w:108`).
- **Fix.** Seed index 0 with `ok` / `no error` in `ir.init` and drop the
  id-0 branches and the two info fields (leave their slots as holes, like
  17, because `bootstrap/w1.c` builds against the same `std/rt`).
- **Size:** S, about −20 lines. **Risk:** low–medium (the runtime and
  compiler share the info layout; regenerate the bootstrap). **Status:**
  CL19, with the `INFO_*` enum. **Source:** AU5.

### TD-C32. cgen and native repeat their setup and their info table

- **Where:** `cgen.Options`/`Result` (`cgen/cgen.w:35, 179`) and
  `native.Options`/`Result` (`native/native.w:35, 43`) have the same fields
  (cgen adds `head`/`body`); the `generate` prologue (init, roots, close)
  is the same; `cgen.w:282 info_table` and `native.w:480–542` fill the
  same 22 `INFO_*` fields by hand, so a new field is added twice.
- **Fix.** `backend.Options`/`Result`, a `backend.start`, and one
  `backend.info_fields(p)` list of `{key, kind (address or number),
  value}` that each target only encodes. After CL22, which adds a type
  descriptor table to the same back ends, and with TD-C11's `INFO_*` enum.
- **Size:** M, about −50 lines. **Risk:** low. **Status:** CL19 (after
  CL22). **Source:** AU5.

### TD-C33. The compiler re-implements std helpers

- **Where:** `load/load.w:96 ends_with` and `main.w:27 starts_with`
  (`std/str` has both); `load.w:102 split_path` and `111 join` (overlap
  `std/path`); FNV-1a four times (`intern/intern.w:42 hash_bytes`, `48
  hash_string`, `ir/ir.w:302 hash_bytes` with literal constants,
  `types/types.w:213–216`); two string quoters with different escapes
  (`ir/dump.w:92 quoted`, `syn/text.w:557 write_quoted`); `driver/run.w:3
  sources` repeats the loop of `driver.w:187 write_diags`.
- **Fix.** Use std, or the one compiler copy (`intern.hash_bytes`). Check
  `path.join`'s cleaning against `load.join` first: display paths are in
  the goldens.
- **Size:** S, about −40 lines. **Risk:** low (medium for the path
  helpers). **Status:** CL24. **Source:** AU5.

### TD-C34. Stale compiler comments

- **Where:** `driver/driver.w:204–207`, two stacked comments on
  `std_root`, the first naming `compiler/build` (it is `build/bin`);
  `main.w:6–7`, the usage header shows only `build --target=c` (the
  default is a cc-compiled executable, and `linux-aarch64` exists);
  `lower/lower.w:952` cites `fn.ensures.old`, which the spec does not have
  (the only one of about 230 rule-id citations in the compiler that does
  not resolve); `backend/backend.w:283 rt_calls` lists `.lt/.le/.gt/.ge`
  for strings, which the checker rejects (E0446).
- **Fix.** Correct them. (The `core_system` comment goes with TD-C28.)
- **Size:** S. **Risk:** none. **Status:** CL23. **Source:** AU5.

### TD-C35. Spec rule ids in the compiler's messages

- **Where:** `native/native.w:275 FOREIGN_MSG` (`mem.target.native_foreign`),
  `check/stmt.w:626` and `check/expr.w:1035` (`type.rune.ops`),
  `check/macro.w:647` (`limit.macro.depth`) and `654`
  (`limit.macro.nodes`), `check/generic.w:684` (`limit.inst.depth`).
- **Problem.** User-facing text describes directly; rule ids belong in
  comments, tests and docs (user decision). `compiler/tests/backend_tests.sh:125`
  greps the output for `mem.target.native_foreign`. Conformance tests use
  `--diag-format=codes`, so no `.diag` file changes.
- **Fix.** Drop the parenthesised ids (keep them in a comment); update
  `backend_tests.sh`. The `generic.w` message may move with the
  compile-time functions redesign: change only its text.
- **Size:** S. **Risk:** low. **Status:** CL23. **Source:** AU5.

### TD-C36. A tag query in run-time code crashes the lowerer

- **What:** `lower: internal error (tag_call)` at `lower/lcode.w:56` for
  `if i := ast.type_tag(Point, Info) { … }` in a function body that runs
  at run time. The arguments are comptime-known, so `ct.typeinfo.known`
  allows the call; the query is lowered only for compile-time code. Through
  a local constant (`I :: ast.type_tag(Point, Info)`, as `errors.show`
  does) it works.
- **Fix:** fold a tag query with comptime-known arguments to its value in
  the checker (like `type_info`'s accessors), or reject it with a
  diagnostic; add a conformance test. Possibly subsumed by the
  compile-time functions redesign.
- **Size:** S. **Risk:** low. **Status:** bug; unscheduled (with the
  compile-time functions milestone). **Source:** ER1 (2027-01-01).

### TD-C37. Compile-time evaluations in a generic's signature are stale

- **What:** in the signature of a generic function, a type or length
  computed by compile-time execution keeps the value of the first
  instantiation. `b :: fn(x: $F) -> [size_of(param_info(F, 0))]u8`
  called as `b(fb)` with `fb: fn(bool)` and then `b(fi)` with
  `fi: fn(int)` gives the second instance the result type `[1]u8`, and
  its body (checked per instantiation) then fails with E0450. The same
  for `-> Box(param_info(F, 0))`. Types the checker folds itself
  (`[size_of(F)]u8`) are right.
- **Fix:** find what the signature's evaluation reuses across
  instantiations (the annotations of the generic's own node range, or of
  its scratch set, read when the expression is lowered for compile-time
  execution) and make it per instantiation; add the program as a
  conformance test. ER1 wanted `errors.shown_by(show)` with the result
  type `ShownBy(param_info(F, 2))` and took `shown_by(Detail, show)`
  instead.
- **Size:** S–M. **Risk:** medium (instantiation). **Status:** bug;
  unscheduled (with the compile-time functions milestone). **Source:**
  ER1 (2027-01-01).

## S: runtime and std

### TD-S1. `std/diag`'s `Collector` is write-only

- **Where:** `std/diag/diag.w:29–56`; users `std/diag/examples` and
  `tests/conformance/18-library/builder_arena.w:21–27`; spec §18.4's
  `std/diag` block (`docs/spec.md:2238`) and `std.diag.writer_sink`
  (2314).
- **Problem.** `text`, `count` and `err` are private and nothing reads
  them. `std/lint` needs only `Loc`, `Sink` and `report`.
- **Fix.** Cut diag to those three, or fold it into lint; update the spec
  block and `std.diag.writer_sink`; rewrite
  `builder_arena`.
- **Size:** S, about −45 std and −8 spec lines. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S1.

### TD-S4. One detail shape, many copies

- **Where:** `Detail :: struct { offset: int }` in `std/bin/bin.w:156`,
  `std/path/path.w:169`, `std/encoding/base64/base64.w:42`,
  `std/encoding/hex/hex.w:22` and `std/str/str.w:23`, and in
  `std/encoding/utf16/utf16.w:18` as `index`. Five `show`s repeat a
  9-line decimal loop (`bin.w:164`, `path.w:177`, `hex.w:30`,
  `base64.w:50`, `utf16.w:26`).
- **Problem.** Their prefixes are inconsistent ("byte N", "hex: byte N",
  "varint at N", …; STYLE §5). `fs.op_name` and `proc.show` hand-write
  `@enums.to_string` (`fs.w:299`, `proc.w:132`). `str.show`
  (`str.w:33`) already uses a private `str.format_int` (`str.w:328`), and
  `fmt.write_int` (`fmt/fmt.w:137`) is a third copy of the same loop. (`cli.Detail`,
  `std/cli/cli.w:36`, has another shape and stays.)
- **Fix.** One `str.show_at(w, err, what, n)` over a pub
  `str.format_int` (which `fmt.write_int` then uses); generate the op names.
- **Size:** S, about −60 lines. **Risk:** low (visible message text; the
  goldens change). **Status:** scheduled, CL16. **Source:** audit 3 S4.

### TD-S5. std written as if it could not import

- **Where:** `std/fs/fs.w`: `read_all` does raw
  `alloc`/`make_slice`/`free` where `mem.make` would do (lines 127–138,
  172, 318; 6 `unsafe` blocks); `r.fill(r.data, …)` called directly (267),
  against STYLE §4. The same raw pattern: `std/c/c.w:20–32 cstring`
  (`mem.make` zeroes, so the NUL is free), `str.map_ascii`
  (`std/str/text.w:233`) and `hex.encode` (`hex.w:81`). Direct
  `w.write_str(w.data, …)`-style calls outside the wrapper functions:
  about 41, most in TD-S4's `show` functions; the others are
  `bufio/bufio.w:55, 78, 195, 209, 226` (bufio imports only core; it may
  import io), `fmt/out.w:39, 45`, `time/time.w:280`, `random/random.w:29`
  and `io/io.w:66, 99, 123, 126` (io can call its own `read`/`write`).
  (CL11 removed the hand-formatted hex and path joins, and the calls in
  log, cli and proc.)
- **Fix.** `mem.make`; the wrapper functions for readers and writers.
- **Size:** S, about −35 lines and 8 `unsafe` blocks fewer. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S5; AU5 (the other
  sites).

### TD-S6. Directory listings are sorted twice, both in quadratic time

- **Where:** `std/rt/sys.w:297–306` and `std/testing/testing.w:389–398`.
- **Fix.** Sort once, in the `fs.list_dir` wrapper, with `sort.sort`, and
  make the order a `std.fs` rule.
- **Size:** S, about −25 lines. **Risk:** low (a spec rule added).
  **Status:** scheduled, CL16. **Source:** audit 3 S6.

### TD-S15. Two rules for formatting a value

- **Where:** `trap.format.values` (§17, assert and panic messages) formats
  an enum by member name; `std.fmt.write_any` formats it as `<main.Suit>`,
  and every optional, array, slice, struct and union as `<type name>`.
  (CL11 made `write_any` format an `f32` at its own width.)
- **Fix (approved, user 2026-12-31).** One rule: `write_any` follows
  `trap.format.values` for every type it covers and adds the wrappers and
  `<type name>` for the rest; extended to optionals, arrays, structs and
  unions (the ergonomics proposal's item 5: `none` or the value, `[1, 2]`,
  `.{x = 1, y = 2}`, `.v(payload)`, recursively; pointers, `any` and
  function values stay `<*main.P>`), with `E0612` retired for those types
  in `assert` messages and `@check.*`.
- **Found in CL11 (stopped there).** Both halves need a run-time type
  descriptor per type id that reaches `any` (kind; enum member values and
  names; field names, offsets and type ids; element type id and length;
  variant names and payload ids), emitted by both code generators and
  read by the interpreter, with a builtin to query it. Enum names alone
  (`any_member_name(a) -> ?string`, the entry's first estimate of +40
  compiler lines) are one column of that table; doing them first and the
  table later would design it twice. The ergonomics proposal's estimate
  for the whole is about +200 compiler lines (the table in the shared
  back end, `cgen`, `native`, the interpreter, a builtin through check,
  lower and the IR) and +80 in `std/fmt`, plus spec rules (Appendix A, a
  new builtin; §17 and §18 one rule) — M, and all of it in
  `compiler/src` (the back ends, `interp`, `check/call.w`), beside CL15.
  Scheduled as CL22. `errors.show`'s fallback form (ER1,
  `std.errors.show`) writes structs, unions, optionals and arrays itself,
  in the same form, so that it can leave out causes and fields it cannot
  read; it uses `fmt` for the other values, so CL22 changes only how it
  writes enums there.
- **Size:** M, about +200 compiler and +80 std lines; one spec rule
  instead of two. **Risk:** low; `.out` goldens and tutorial transcripts
  change. **Status:** approved; CL22, in progress at AU5.
  **Source:** audit 2 L2.

### TD-S16. `str.Builder`'s growth code duplicates `list.List(u8)`

- **Where:** `std/str/str.w:246–266` (`reserve`, `append_raw`; the
  `Builder` code has 8 `unsafe` blocks).
- **Fix.** Build `Builder` on `list.List(u8)`. Measure hello world's C
  size before and after.
- **Size:** S. **Risk:** low. **Status:** scheduled, CL21 (optional:
  drop it if the measurement shows no gain). **Source:** audit 3 (S,
  optional).

### TD-S17. Traps inside std have no user location

- **Where:** `trap.report.*`; the tutorial's notes.
- **Fix (approved, user 2026-12-31).** A `called from` line with the
  innermost non-std call site for every trap located in std, generalising
  what leak reports do. On native the frame-pointer walk makes it free; on
  C it needs `w_us` outside test builds too.
- **Found in CL11 (stopped there).** The work is in the back ends, not
  in std, and it has a cost decision in it:
  - native: the call table already marks each call as user or std
    (`std/rt/trap.w`, `CALL_USER`); the trap path would walk the
    frame-pointer chain to the innermost user call (in `std/rt`, about +20
    lines, free until a trap).
  - C: `w_us`, the current user call site, is kept only in test builds
    and only by non-std functions (`cgen/cfunc.w:409`, `g.usesw`). Keeping
    it in every build is one store before each call of user code that
    calls, in every C program: a run-time cost to decide, not a detail.
  - interpreter: the frames are known (`interp/trap.w`); about +15 lines.
  - spec: `trap.report.called_from` says the line is present exactly for
    `requires`; it changes to add traps located in std, with a test per
    backend.
  That is `compiler/src` work (cgen, interp) beside CL15's, and the C
  cost needs a user decision: keep `w_us` in every build (one store per
  user call), or give C builds the line only in test builds.
- **Size:** S–M, about +60 lines. **Risk:** low. **Status:** approved;
  needs the C-cost decision; CL22, in progress at AU5.
  **Source:** audit 2 L9.

### TD-S21. A failed flush of `stdout` at exit is not reported

- **Where:** `entry.main.exit_flush` (spec §18.1) says the runtime
  flushes `stdout` and `stderr` when `main` returns, not what happens
  when that fails; every backend drops the error and exits with main's
  status. `w1 run p.w > /dev/full` of a program that prints through
  `fmt.Out` and checks `fmt.out_error` exits 0: the runtime's writer
  buffers, so the program's own writes succeed (found in CL11, writing the
  tutorial's `fmt.Out` example).
- **Fix (decided 2027-01-01: the standard practice).** Do what C
  programs using gnulib's `close_stdout` (coreutils and most GNU tools)
  do. When the runtime's flush or close of `stdout` at exit fails, it writes
  `<program>: write error: <reason>` to `stderr` and, if `main` returned 0,
  exits with status 1 instead; a non-zero status from `main` is kept. This
  also covers the other buffered output streams. A broken pipe is
  not treated specially, because W's runtime does not ignore `SIGPIPE`.
  The rule goes in `entry.main.exit_flush`. Tests: a program writing to
  `/dev/full` on each backend, where the platform has it.
- **Size:** S. **Risk:** low (exit statuses). **Status:** approved
  2027-01-01 (user: the standard practice); CL23.
  **Source:** CL11.

### TD-S22. `mem.Tracking`'s byte count drifts after `finish`, `take`, `clean` or `read_all` (bug)

- **Where:** `str.finish` (`std/str/str.w:352`) makes a string of `b.n`
  bytes over a block of `cap` bytes; `list.take` (`list/list.w:179`)
  returns `buf[..count]`; `path.clean` (`path.w:89`) and `io.read_all`
  (`io.w`, about 108) also return a prefix of their block. `str.free` and
  `mem.free_slice` then free a block whose `size` is the prefix length,
  and `tracking_free` (`mem/mem.w:273`) subtracts `block.size`.
- **Problem.** `builder`, `append("abc")`, `finish`, `free` leaves
  `live_blocks 0, live_bytes 13`; `list.push`, `take`, `free_slice` leaves
  `live_bytes 8` (verified AU5). The runtime heap ignores the size, so only
  `Tracking`, and any user allocator that trusts `size`, is wrong; but
  `core.alloc.resize` already requires "the size of the last alloc".
- **Fix.** Either the functions that return a prefix keep the block's size
  (free the original block, or record the capacity), or the allocator
  contract (§14.8) says that `free` may receive a shorter size and
  `Tracking` reads the real one from the block. The first keeps the
  contract as written; prefer it unless it costs a field. A regression test
  of both sequences.
- **Size:** S, about +10 lines. **Risk:** low. **Status:** bug; CL23.
  **Source:** AU5.

### TD-S23. Small std fixes

- **Where and fix.**
  - `std/cli/cli.w:43–49`: `parse`'s comment says "Pure." but it writes
    `flags[i].count` and `.text` (an `assert` calling it gives E0602).
    Drop the word; `index`, `given`, `text` and `int_value` are pure.
  - `std/log/log.w` (about 45): `if t.date.year >= 0 && t.date.year <=
    9999` cannot fail (an `i64` nanosecond count gives years 1677–2262),
    and if it did, the line would start with a lone space. Delete it.
  - `std/sort/sort.w:273–280 less_string` re-implements `str.compare`
    (its comment says so); sort may import `str`. `return str.compare(a,
    b) < 0`.
- **Size:** S, about −10 lines. **Risk:** none. **Status:** CL23.
  **Source:** AU5.

### TD-S24. `testing.mem_files` treats paths differently from `Fs`

- **Where:** `std/testing/testing.w:122–126, 195–211`.
- **Problem.** The real `Fs` accepts `"d/"`, `"./d"` and `"d//"` for
  `list_dir` and `"./d/x"` and `"d//x"` for `stat`; the fake returns
  `NotFound` for all of them (verified AU5). It is documented ("paths are
  names"), but a test of code that builds paths with a trailing slash
  fails against the fake for the wrong reason.
- **Fix.** Clean each incoming path in `mf_find`/`mf_check` (testing may
  import `path`), or reject a non-clean path with `InvalidArgument` so the
  test fails loudly. Recommended: clean, as the real one behaves.
- **Size:** S, about +15 lines. **Risk:** low. **Status:** CL24.
  **Source:** AU5.

### TD-S25. pub functions without users or tests

- **Where:** `testing.attempts` (`testing.w:74`): no user, no test, not
  used by STYLE §12's allocation-failure sweep; `bufio.read_until`
  (`bufio.w:129`) and `bufio.input_reader` (163): used only inside bufio,
  untested; `log.level_name` (`log.w`, about 98): used only inside log.
- **Fix.** Drop `attempts` (or use it in the sweep's example); tests or
  examples for the two bufio functions; `level_name` private unless a
  user needs it.
- **Size:** S. **Risk:** low. **Status:** CL24. **Source:** AU5.

### TD-S26. The macro modules' error declarations

- **Where:** `NotAnEnum` is declared twice, as two distinct errors with the
  same message (`std/enums/enums.w:12`, `std/flags/flags.w:13`);
  `derive.Unsupported` (`derive.w:19`) reuses `core.Unsupported`'s name for
  another condition (a part without equality or hash), against STYLE §5;
  three messages name their module, against STYLE §1 (`prof.w:28, 30`,
  `check.w:113`).
- **Fix.** One `NotAnEnum` (in `meta`, re-exported by both); rename the
  derive error (recommended `NoEquality`), which changes spec
  `std.macro.derive`; reword the three messages.
- **Size:** S, about −5 lines and one spec rule. **Risk:** low; goldens
  with those messages change. **Status:** approved 2027-01-01
  (user: as recommended), CL24. **Source:** AU5.

## B: build and tests

### TD-B1. Two transcript runners

- **Where:** `compiler/tests/golden.sh` (its runner, lines 41–67) is a
  copy of `docs/tutorial/check.sh:61 run_transcript` (it says "as in
  docs/tutorial", line 10), and both have the "every program is named by
  a transcript" loop (`golden.sh:69`, `check.sh:100`).
- **Fix.** `tools/transcripts.sh DIR [--update]` holds the runner and the
  "every example is named" check; the tutorial adds its Markdown-block
  check on top; golden becomes a one-line call.
- **Size:** S, about −70 lines. **Risk:** none. **Status:** scheduled,
  CL18. **Source:** audit 3 B1.

### TD-B2. `tests/std`: a fourth test kind, its own runner, three stamps

- **Where:** `tests/std/os/{clock,fs,proc,random}.w` and
  `tests/std/time/dates.w` with `.stdout` files; `tools/std_os_test.sh`;
  the `std-os-{interp,c,native}` stamps in `Makefile` (one rule, line 242).
- **Problem.** `std_os_test.sh` re-implements the interp/c/native
  build-and-run of `run.sh` and `std_test.sh`. The conformance "run" kind
  is exactly "program + expected stdout", and `18-library` already holds
  OS tests (`fs_helpers.w`, `proc_spawn.w`).
- **Fix.** Move `os/*` into `18-library` (or into the std modules' own
  tests where they need no real OS), and `dates.w` into `std/time`'s
  tests. Delete `std_os_test.sh` and the three stamps.
- **Size:** S, about −50 lines and −3 checks. **Risk:** low: the programs
  assume `/bin/sh` and `/bin/cat`; keep them where the emulated-C
  configuration's known-failures already handle that. Confidence medium:
  CL6c only put the three stamps in its job pool; the runner stays.
  **Status:** scheduled, CL18. **Source:** audit 3 B2.

### TD-B3. A stale `build/bin/w1` gives false errors

- **Where:** `build/bin/w1` is remade only from `bootstrap/w1.c`.
- **Problem.** After a std change that needs a newer compiler, it fails
  until `bootstrap-update` (seen: a false E0803 at `std/mem/mem.w:38` for
  programs importing `std/mem` or `std/ast`). Expected (`bootstrap-fresh`
  guards it), but a foot-gun: agents test with the wrong binary.
- **Fix.** A note in compiler/README, or a `w1 --version` stamp check in
  the tools that pick a w1.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL18. **Source:**
  audit 3 B3.

### TD-B5. w1 has no IR-dump tests

- **Where:** `ir/dump.w` (371 lines, `dump_ins` about 196) is untested;
  no golden or test uses `dump-ir`.
- **Fix.** Add a few IR goldens to `compiler/tests/golden`, or call
  `dump-ir` a debugging aid in compiler/README.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL21. **Source:**
  first audit (A7).

### TD-B7. Three duplicate compile-error tests

- **Where:** `tests/conformance/08-statements`: `stmt_for_ref_string`
  (identical to `for_ref_string`, E0522), `stmt_error_ignored_multi`
  (`error_ignored_call` with a block body, E0501), `stmt_missing_return`
  (`term_missing`, which also declares `stmt.term.def`, E0513). They
  differ only in whitespace, the kind CL6c removed twelve of.
- **Fix.** Delete the three with their `.diag` files.
- **Size:** S, −6 files. **Risk:** none (`coverage.sh` still counts each
  rule). **Status:** scheduled, CL18. **Source:** AU4.

### TD-B8. Test-script plumbing written several times

- **Where and fix.**
  - `compiler/tests/check_valid.sh:14 header()` is a copy of
    `tests/conformance/run.sh:96`, and it repeats run.sh's test listing
    and work-directory setup: one sourced `tests/conformance/lib.sh` (or
    `run.sh --list`).
  - `run.sh:271–277` compiles `c-run` tests a second way, reached only
    with `UPDATE=1`: use `cbuild` (135) there too.
  - "aarch64 Linux host, else skip" in four scripts
    (`tools/std_test.sh:53`, `tools/std_os_test.sh:15`,
    `compiler/tests/backend_tests.sh:54`, `compiler/tests/self_native.sh:13`)
    and the `$CC -std=c89 -pedantic-errors …` line six times: one helper.
  - `CC ?= gcc` (`compiler/Makefile:73`) and `CC ?= cc` (`Makefile:277`)
    never take effect (make defines `CC`), so compiler/Makefile's header
    "CC (default gcc)" is wrong; the scripts default to `gcc`, `run.sh` to
    `cc`. One default, stated once.
  - `compiler/Makefile:162 bootstrap-fresh` duplicates the top level's
    stamp, and `Makefile:330 bootstrap-check-%` is undocumented: delete
    or document them.
  - `docs/tutorial/check.sh:104`, "every example is run", matches a
    substring (`sum.w` would count as run by `checksum.w`): `grep -qwF`.
- **Size:** S, about −50 lines. **Risk:** low. **Status:** scheduled,
  CL18 (with TD-B1 and TD-B2). **Source:** AU4.

### TD-B9. The `22-examples` tests are named after spec sections that no longer exist

- **Where:** `tests/conformance/22-examples/run_22_{1..12}.w` and
  `ok_ex_22_9_completed.w`, named after spec §22.N, which CL7 reduced to a
  pointer to the tutorial; the names are repeated in
  `compiler/known-failures.txt:7` (`run_22_10`),
  `compiler/tests/c_smoke.txt:41`, `std/fmt/fmt.w:15` (and the generated
  `docs/std/fmt.md:17`) and `docs/std-plan.md:148`.
- **Fix.** Descriptive names (`hello.w`, `ini.w`, …) and the five places.
- **Size:** S. **Risk:** none. **Status:** CL18. **Source:** AU5.

### TD-B10. `make self`, a fifth proof of the same fixpoint

- **Where:** `compiler/Makefile:146–159` and its header (53–58);
  `compiler/README.md:29–31` and 618–622.
- **Problem.** The files say it is "not a check: bootstrap-check and
  bootstrap-fresh prove the same fixpoint"; its stated use, a stale
  bootstrap, is what `bootstrap-update` does.
- **Fix.** Delete the target, `SELF_CFLAGS` and the README lines.
- **Size:** S, about −20 lines. **Risk:** none (someone may run it by
  hand). **Status:** CL18. **Source:** AU5.

## L: language, spec and documentation

### TD-L4. §18 restates std

- **Where:** `docs/spec.md` §18.4–18.8 (lines 2012–2434): mostly code
  blocks of `pub` signatures with contracts (`std.core.api`: "provide at
  least these declarations"), which are also in `std/*/*.w` with doc
  comments and generated again into `docs/std`. `conf.impl.std` already
  makes the shipped std sources part of conformance. S0 and S1 each
  needed "spec §18 amendments" to keep the copies in step.
- **Fix.** Keep §18.0 (library sources, SG), §18.1–18.3 (entry,
  `System`, capability types), §18.5 `std/raw`, §18.10–18.13 (`ast`,
  `lint`, `prof`, the standard macros), and the semantic rules
  (`std.str.detail`, `core.fs.errors`, `std.map.order`,
  `std.fmt.write_any`, …). Replace the signature blocks with one rule: the
  API of a std module is its `pub` declarations and their contracts, with
  a link to `docs/std`. This also removes the "Tier 0 is normative in
  §18, Tier 1 by the generated reference" split (`std/STYLE.md` §13).
- **Size:** M, about −280 spec lines. **Risk:** low. **Status:**
  scheduled, CL13 (moved rules keep their ids; verify with `rule_ids.sh`
  and `coverage.sh`). **Source:** audit 2 L3.

### TD-L6. The same thing described in several places

- **Where and fix.**
  - The checks: the top `Makefile` header is now the one list and README
    "Testing" points to it; left are compiler/README "Testing"
    (lines 561–638 of per-check detail) and the `compiler/Makefile`
    header (1–70). About −80 lines.
  - The bootstrap is described in design.md §13, decision 60,
    compiler/README "The bootstrap", README "Building" and the Makefile
    header. Keep compiler/README's section and link to it. About −30
    lines.
  - design.md §16.1 (`docs/design.md:512`): M0–M4 (and M7) are done but
    keep full "Scope/Tests" lists, which duplicate decisions 73–77 and the
    tests. One line per finished milestone with its decision number.
  - The decision log: decisions 62–63 and 73–85 (`docs/design.md:620–643`)
    are 2–3 KB paragraphs, mostly of choices made while implementing. Keep the
    decision in one or two sentences; move the implementation notes to
    compiler/README.
  - `docs/std-plan.md` §2 (line 245, about 200 lines) is "to become
    `std/STYLE.md`", which it has: replace it with a pointer.
  - Stale present tense in the decision log (AU5): decision 66
    (`design.md:624`, "the docs and tour"; the Tour is deleted), 78 (7)
    (`:636`, "Tier 1 and stage0 … stay v0") and 80 (8) (`:638`, "stage0
    stays frozen"; stage0 is deleted). stage0's history is told five times
    (`README.md:104–106`, `compiler/README.md:678–688`, `design.md:255`,
    `:432`, `std-plan.md:30`): keep `design.md:432`, point the others at
    it.
- **Size:** M, about −25 KB of prose. **Risk:** none. **Status:**
  scheduled, CL12. **Source:** audit 2 D2.

### TD-L7. Remove `#insert`

- **Where:** spec §24.4 (`macro.insert.operand`), §13.8, E0911,
  `macro.hyg.hidden`'s numbering, `lex.directive.known`; std/ast's
  `Node.insert` (`std/ast/ast.w:73`) and its cases in `std/lint/lint.w`
  (58, 65, 218, 239); in the compiler `InsertDecl`, the
  `#insert` operand, `check/macro.w write_inv_name` and `simple_call`,
  `unparen`/`expansion` in lowering. Used only by its own tests (11 files
  in `tests/conformance`); no use in std or the tutorial.
- **Fix.** `@f(...)` with a function that returns `code` or `(code,
  Error(D))` covers it: `#insert ast.parse_list("…")` is
  `@ast.parse_list("…")`. Remove it and increment `ast.VERSION`
  (4 since ER2, so this makes it 5).
- **Size:** S–M, about −25 spec and −60 impl lines. **Risk:** low;
  visible: syntax. **Status:** approved 2027-01-01 (user), CL17. **Source:** audit 3 L1.

### TD-L8. `assert`/`audit` as builtins, like `panic`

- **Fix.** Same formatting, purity and trap path as `panic`; removes a
  keyword pair, a production (`AssertStmt`), a node and the
  `code.ast.format` special case. `requires audit` keeps `audit`
  contextual.
- **Size:** S–M. **Risk:** medium (the parse of `requires audit`);
  visible: `assert` becomes shadowable. **Status:** approved 2027-01-01 (user), CL17. **Source:** audit 3 L2.

### TD-L9. Drop `static_count` and `static_at`

- **Where:** spec §13.11 and E0905's extension; tests
  `13-comptime/registry_{order,bounds,ct_whole}`; `check/check.w`,
  `check/call.w`, `lower/lexpr.w`.
- **Problem.** No user besides those three tests; the runtime reads the
  key table directly. They bring a bounds trap and E0905's extension.
  (The `ct_whole` trap site kind, `ir/ir.w:119`, stays: `type_id` uses it
  too.)
- **Fix.** Remove them from the spec, the checker and lowering.
- **Size:** S, about −40 impl and −8 spec lines. **Risk:** none.
  **Status:** approved 2027-01-01 (user), CL17. **Source:** audit 3 L3.

### TD-L10. Define `#run e` as an unnamed constant

- **Problem.** Constant initialisers are already evaluated at compile
  time; five `ct.*` rules carry a "for `#run`, its operand" special case.
  `CRC32_TABLE :: #run …` (`std/hash/hash.w:35`) shows the redundant form
  is common.
- **Fix.** State `#run e` as an unnamed constant initialised by `e` and
  drop the special cases.
- **Size:** S, about −6 spec lines. **Risk:** none (no semantic change).
  **Status:** scheduled, CL17. Overlaps the compile-time functions
  redesign (AS makes pending constants and `#run` immutable locals in
  shared bodies): whichever lands second rebases its `ct.*` wording on the
  other. **Source:** audit 3 L4.

### TD-L11. One materialisability rule; duplicate diagnostic codes

- **Problem.**
  - Materialisability is stated four times, with two wordings:
    `decl.const.no_refs` E0327, `ct.materialise.refs` E0906,
    `decl.tag.value` E0912, `generic.param.ct_type` E0813.
  - Codes that differ only by sub-reason: "condition not bool" is E0503,
    E0601 and E0609; misplaced `import`/`error` is E0316, E0317, E0321 vs
    E0325; the first audit's D6 also listed E0441–E0444, E0602–E0604,
    E0508/E0510 and E0474/E0475.
  - The E05xx heading (`docs/spec.md:3267`) still says
    "instrumentation".
- **Fix.** One materialisability rule with a where-table (codes kept);
  fix the E05xx heading. Merging codes is a normative change with test
  relabelling; decision 65 did not adopt the first audit's D6 ("low
  value"), so it needs the user again.
- **Size:** S, about −10 spec lines. **Risk:** low. **Status:** the rule and the heading scheduled, CL17; the code merges declined (user, 2027-01-01: the specific codes stay). **Source:** audit 3 L5/L6; first audit D6.

### TD-L12. §15 "task blocks" clash with decision 81's tasks

- **Where:** spec §15.1–15.4 (`docs/spec.md:1602–1668`): `parallel`, `reduce`
  and `worker` reserve 3 keywords and 10 codes (E0550–E0559) for a
  surface no milestone schedules. "Task block" also appears at spec
  27, 332, 1649, 2554, 3107 and 3166, and design.md 10, 341, 351, 440,
  508, 589; `docs/std-plan.md:101` (the `thread` row) and S6's "needs"
  column (865) still plan the task-block and worker API.
  `[par.longlived]` (spec 1604) still says long-lived concurrency "is to
  be decided as a language question", against decision 81 (design.md
  §15, "DECIDED 2026-12-31"): point it to decision 81.
- **Fix.** At least rename them "parallel blocks"; decide whether
  §15.1–15.4 move to a plans document. Do it before T2 adds spec §15
  "Tasks".
- **Size:** S. **Risk:** low. **Status:** approved 2027-01-01 (user): rename §15.4 "parallel blocks", keep it [later]; CL17. **Source:**
  audit 3 L7.

### TD-L13. `#` vs `@`, and `#unchecked`

- **Problem.** `#` is a compiler form and `@` a user function: principled,
  but unstated. `#unchecked` is the same kind of escape hatch as the
  keyword `unsafe`; it is [later] with no milestone, and it is the reason
  for `build.mode.checks` and part of the E0001 path. (`#foreign` and
  `#export` are fine as boundary constructs.)
- **Fix.** State the rule in `lex.directive.known`; decide whether to
  delete `#unchecked`.
- **Size:** S. **Risk:** low. **Status:** approved 2027-01-01 (user): delete `#unchecked`, state the rule; CL17. **Source:** audit 3 L9.

### TD-L14. Two E0001 paths

- **Where:** `conf.later.report`: syntactic constructs (`parallel`,
  `#unchecked`, `#system`, `#export`) are reported before checking, first
  per file; checker-found ones are unit errors. The parser's `later()`
  calls: `parse/parse.w:674` and `958`, `parse/expr.w:294` and `304`;
  the file's first one is recorded at `parse/parse.w:123`.
- **Fix.** Every E0001 an ordinary error of its unit: the parser produces
  nodes that the checker rejects. This removes a reporting phase from the
  driver (compiler/README "Commands") and the first-per-file special case
  of `conf.later.report`. Simpler still if TD-L12 and TD-L13 remove most
  of these constructs.
- **Size:** S, about −40 lines. **Risk:** low; visible: which E0001 lines
  a file with several [later] constructs reports; about 8 `21-later` tests
  relabelled. **Status:** approved 2027-01-01 (user), CL17, after TD-L12 and TD-L13. **Source:**
  audit 2 L8.

### TD-L16. The future of `bytes`

- **Problem.** `bytes` is cheap in the compiler and std uses it in five
  places, all tests and examples (`cast(bytes, …)` in `bin_test.w`,
  `hex_test.w`, `hash_test.w` and the bin and hash examples). Its API effect is the
  `bin.is_bytes` constraint: every reading function in `bin` and `hash`
  is generic over `[]u8 | string | bytes` and instantiates per argument
  type; because `[]u8 → bytes` is unsafe-only (E0702), a `bytes`
  parameter cannot accept a caller's `[]u8`.
- **Fix.** After S3 and S4 (the decoders), either make binary inputs
  `bytes` with a safe `[]u8 → bytes` view, or drop `bytes` and use
  `[]u8`/`string` (`is_bytes` over two types). (CL11 renamed std's
  parameters named `bytes`.)
- **Size:** M. **Risk:** visible either way. **Status:** needs decision, after S4 (user, 2027-01-01). **Source:** audit 2 L7.

### TD-L17. One ordering principle for a unit's first error

- **Problem.** `diag.report.per_unit` uses checking order, refined by
  separately pinned decisions: call order (the callee's
  argument-independent conditions precede the arguments),
  `expr.op.order`, `ct.cycle.report`, `lex.literal.order` and
  `lex.num.order`.
- **Fix.** One stated principle from which they follow ("the earliest
  primary location in source order, ties by code", or "post-order with
  these exceptions").
- **Size:** M, with test relabelling. **Risk:** medium; visible: the
  reported error in some multi-error units. **Status:** needs decision, when the next ordering gap appears (user, 2027-01-01). **Source:** first audit D7.

### TD-L19. Stale std names in the spec, tutorial, STYLE and READMEs

- **Where and fix.**
  - `docs/spec.md:2113` (§18.4) still has `pub discard :: fn(count: *int)
    -> Writer`; CL11 renamed it `io.count_writer` (`io.w:137`, decision
    86). It is the only §18.4–18.8 signature that does not match std.
  - `docs/tutorial/15-project.md:561`: "`fmt.quote` quotes a string"; it
    is `fmt.quoted` (`std/fmt/wrap.w:99`). Prose, so `tutorial-check` does
    not see it.
  - `std/STYLE.md` §13 ("Tier 0 is the modules of spec §18") and
    `std/README.md` leave out `ast`, `lint`, `prof` (§18.10–18.12) and
    `check`, `derive`, `enums`, `flags`, `soa` (§18.13), though `docs/std`
    has a page for each. Spec §18.9 lists `std/math` as [later], though
    `std.math.api` (§18.4) makes it normative.
  - `compiler/README.md:609–611` lists the modules with unit tests as
    "`vec`, `intern`, `source`, `diag`, `load`, `check`"; `check` has no
    `test` blocks, `types` has (`types/types.w:759, 792`).
- **Size:** S, about 15 lines. **Risk:** none. **Status:** CL23.
  **Source:** AU5.

### TD-L20. `docs/std-plan.md` describes the finished S0–S2 work wrongly

- **Where:** the `fmt` row (`docs/std-plan.md:92`: `pad(v, width)`, it is
  `pad(width, v)`; `pad_left`, `bytes_hex` and `custom(to_any(&v)…)` do
  not exist as written); `:389` (`write_any` recognises `fmt.Hex`,
  `fmt.Pad`, …; since CL11 one type, `Wrapped`); `:106` (`log.err(&lg)` as
  the first-error getter; `log.err` logs at the error level); `:107`
  (`mem_fs`, `fixed_random`; the code has `mem_files`, …); the `diag` row
  (`:97`, `collector_free` aliases, gone).
- **Problem.** The roadmap's rule: no document may contradict the code.
  TD-L6 covers only std-plan §2.
- **Fix.** Collapse the rows and §2.12 bullets of the landed S0–S2 to
  "done; see `docs/std`"; keep S3 and later.
- **Size:** S–M, about −60 lines. **Risk:** none. **Status:** CL12 (with
  TD-L6's std-plan part). **Source:** AU5.

### TD-L21. `compiler/SPEC-GAPS.md` is a closed index

- **Where:** `compiler/SPEC-GAPS.md`: every gap is resolved and the file
  says the full entries are in git history; its last paragraph is about
  stage0. Referenced by `compiler/README.md:9`, `docs/ir.md:376` (G27),
  `lex/lex.w:20`, `parse/expr.w:416`, `lower/lower.w:303` (G26) and
  `check/generic.w:956` (G30). Not in the roadmap's table of planning
  documents.
- **Fix.** Point the six references at the rule ids the index gives, then
  delete the file (SG retired `docs/plans/spec-gaps.md` the same way).
- **Size:** S, about −60 lines. **Risk:** none. **Status:** CL12.
  **Source:** AU5.

## Considered and kept

Surveys need not re-examine these unless something changes:

- `#tag`, `build_option` and registries are three different things (inert
  per-declaration data, a driver input, whole-program interning).
- Lints and macros: reading typed programs vs generating syntax.
- The `if v := opt` and `else` guard forms.
- `@check.*` vs `assert`: built on top of it, as design.md §8b says.
- The 6 type-introspection builtins are one mechanism (the interpreter's
  `ctinfo.w`); `#run`, `assert` and contracts stay, by §8b.
- `std/rt`'s size is justified, with a clear platform layer (`os.w`); no
  split.
- No overlap worth merging between diag, check, lint and testing beyond
  TD-S1, nor between fmt/str or io/bufio.
- `fmt.Out` is std's mechanism for "keep the first error" over a
  `Writer` (cli, fs, log and proc use it or one `fmt.print`). Kept apart:
  `bufio.Output`'s sticky error, which must survive to `flush` of a
  buffer that sits below `fmt`; `log.Logger.first`, which keeps the first
  error of many lines while still trying each line; `diag.Collector.err`
  (TD-S1 deletes it); the builder chains of `str` and `path` (a
  `Builder`'s errors, and `str` cannot import `fmt`); and the `show`
  functions that TD-S4 replaces (CL11).
- `bin.index` and `str.find` are the same search, but `str` (spec §18)
  imports only §18 modules (`std/STYLE.md` §2), and `bin.index` is generic
  over bytes-like types. `map.STRING` keeps its own FNV-1a, which spec
  `std.map.hashes` pins, rather than importing `hash`. `bufio.write` and
  `write_str` stay two loops (a string is not a `[]u8` without `unsafe`).
  `fs.Random` re-exports the core type of `temp_dir`'s parameter, as
  STYLE §2 asks (CL11).
- Compiling the C runtime once per flag set and linking it with each
  test (measured in CL6c): only about 1.1 k of a program's 10.5 k runtime
  lines are the fixed C shim; about 6.3 k are `std/rt` W code compiled
  with the program, tied to its program-wide type and error numbering.
  CL6c's caching and job pool got check-all from 97 to 38 minutes instead.
- `std/thread` (a 7-line stub re-exporting `core.ThreadPool`, required
  by `std.thread.pool`) and `std/c` (the C type aliases, `cstring`,
  `addr`; `c.longlong` is unused but in the spec) match the spec (AU5).
- The three back ends agree on error names and messages, `type_name`,
  integer `/` and `%`, overflow traps, zero values of niche optionals in
  arrays, string `==`, `cast` and `truncate` (AU5 probe; only
  `build_option("target")` differs, as it should).
- `limit.nest.depth` is over-specified for a limit no real program
  approaches, but pinned by tests and harmless.
