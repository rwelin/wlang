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
  C52, S33, B17, L25.
- **Fields.** Each item gives its area (the letter), **where** (locations,
  as of `main` 2027-01-02; compiler paths are relative to
  `compiler/src`; line numbers drift, names do not), the
  **problem**, the **fix** (the simpler design), **size** (S, M, L, with
  lines saved where known), **risk**, **confidence** (since AU6: how
  sure the finding is, and how it was verified), **status** and
  **source** (which audit found it). **Status** is one of: *scheduled* (with its
  milestone), *unscheduled*, *needs decision* (the user must decide before
  anyone works on it), *approved* (decided, with the date).

## Ranking

Value over cost and risk, as ranked by AU6 (2027-01-02, after ER1, CL22,
CL23, ER3, LX, CL18 and ctfn M0–M2a); the next survey re-ranks. Bugs
first, then the build items that cost check time, then the cheap removals
and the duplicates with the most lines behind them. The last rows are the
large or optional items. ctfn M2b (the definition check enabled) was in
progress when AU6 ran.

| # | id | item | size | risk | status |
|---|---|---|---|---|---|
| 1 | TD-C42 | a `none` of `?string`/`?[]T` in a tag value reads back as `some("")` (bug) | S | low | CL26 |
| 2 | TD-C43 | the instantiation cache treats `0.0` and `-0.0` as one argument (bug) | S | low | CL26 |
| 3 | TD-S29 | `str.builder_writer` rejects UTF-8 split across writes (bug) | S | low | CL26 |
| 4 | TD-C23 (bugs), S32 | `--depth` overflow trap; exit 2 for I/O errors; `bufio`'s line limit | S | low | CL26 |
| 5 | TD-C36 | a tag query in run-time code crashes the lowerer (bug) | S | low | with ctfn M3, else CL26 |
| 6 | TD-B11, B12 | check stamps depend on docs and unused tools; `bootstrap-fresh` repeats `boot-fixpoint` | S | low | CL29 |
| 7 | TD-C44, C45 | dead fields, functions, aliases; the IR op `inserti` and `RELOC_POISON_FN` | S | none | CL27 |
| 8 | TD-L7 | remove `#insert` | S–M | low | CL17 |
| 9 | TD-L9 | drop `static_count`/`static_at` | S | none | CL17 |
| 10 | TD-S1 | `std/diag`'s write-only `Collector` | S | low | CL16 |
| 11 | TD-L22 | `docs/macros-decision.md` and design.md §16: documents no milestone reads | L (−1 350 doc lines) | none | needs decision, then CL12 |
| 12 | TD-L23 | the ctfn plan keeps landed text and cites machine-local rules | M | low | ctfn M2b–M4; the machine-local lines at once |
| 13 | TD-C46 | trap-message formatting written three times (cgen, native, interp) | M | low–med | CL28 |
| 14 | TD-C47, C48 | intrinsic facts in four switches; five trace ops, three numberings | M | low | CL19 |
| 15 | TD-C11, C31, C32 | enum/name tables; `ok`'s special cases; two back-end setups and info tables | M | low | CL19 (constants, C31, C32), M6 (names) |
| 16 | TD-S4, S30 | one detail shape; three UTF-8 encoders and integer writers | S | low | S4 CL16, S30 CL28 |
| 17 | TD-S31 | the trace block's layout in five places, read twice | S | low | CL28 |
| 18 | TD-B13, B14 | ER3's gate tools run by no check; `untestable.txt` lists covered rules | S | low | CL29 |
| 19 | TD-L24, L25 | docs/ir.md out of date; rule ids in prose that do not exist | S | none | L24 CL27, L25 CL12 |
| 20 | TD-L10 | `#run e` as an unnamed constant | S | none | CL17 (overlaps the compile-time functions redesign) |
| 21 | TD-L11 | one materialisability rule; the E05xx heading | S | low | CL17 (codes stay) |
| 22 | TD-S5, S6, S33 | std written as if it could not import; small API inconsistencies | S | low | CL16 |
| 23 | TD-L8, L12, L13 | decisions and naming (decided 2027-01-01) | — | — | CL17 |
| 24 | TD-C49 | the parser's three entry points repeat setup; errors stored twice | S | low | CL24 |
| 25 | TD-C33 | the compiler re-implements std helpers (FNV-1a five times, …) | S | low | CL24 |
| 26 | TD-C13 | `syn.decode`/`make`: hand mapping between two tree shapes | M | medium | CL20 |
| 27 | TD-C23, C16 | the command line: flag facts in three lists; flags against spec §20.2 | S | low | CL20 |
| 28 | TD-C12 | 17 system headers → 228-name `HEADER_FUNCS` | M | low–med | needs decision, then CL18 |
| 29 | TD-B15, B16, B5 | the native `#foreign` check as a golden; bench scripts; IR goldens | S | none | CL29 |
| 30 | TD-B17 | `check-valid` may repeat the conformance run | S | low–med | needs decision (in CL29) |
| 31 | TD-L20, L21 | stale std-plan rows; the closed `compiler/SPEC-GAPS.md` | S | none | CL12 |
| 32 | TD-L6 | the same thing described in several places | M | none | CL12 |
| 33 | TD-L4 | §18 restates std | M | low | CL13 |
| 34 | TD-C41, S28 | ER3's trace lints and gate; std's write chains | M | low | CL25 |
| 35 | TD-C51, C52 | stale compiler comments; `ltrace.strip` vs `unparen` | S | none | C51 CL27, C52 CL28 |
| 36 | TD-S24, S25, S26 | `testing.mem_files` paths; pub functions without users; macro modules' errors | S | low | CL24 |
| 37 | TD-C50 | seven hand-written hash tables; duplicate-name checks differ | M | low–med | CL24 (measure first) |
| 38 | TD-C17 | the interpreter is a separate runtime (spike) | L | medium | CL14 |
| 39 | TD-C18, S16 | small leftovers | S | low | CL21 |
| 40 | TD-C15 | `Checker` side channels | M | low | unscheduled (opportunistic) |
| 41 | TD-S27 | C target: a failed flush of an unclosed `Fs` file at exit is lost | S | low | unscheduled |
| 42 | TD-C38 | 223 `else`s in switches on enums and unions in compiler/src (a survey to triage) | M | low | unscheduled |
| 43 | TD-C39 | a failing evaluation in a generic's parameter type is not reported at the boundary call | S–M | low | with ctfn M3 |
| 44 | TD-L14, L16, L17 | optional language changes | S–M | medium | L14 CL17; L16, L17 need decision |
| 45 | TD-C40 | the latent errors the definition check finds (the ctfn M2a record) | S | low | ctfn M2b |

## C: compiler

### TD-C11. Parallel enum/name tables and hand-numbered constants

- **Where:**

  | table | parallel to | derivable by |
  |---|---|---|
  | `check/check.w:132 BUILTIN_NAMES` [38] | `enum B` | `@enums.to_string` |
  | `ir/ir.w:46 OP_NAMES` [73] | `enum Op` (`switch_`, `cast_` need a name tag) | same + tag |
  | `ir/ir.w:242 INTRIN_NAMES` [46] (the IR dump) | `enum Intrin` | same |
  | `backend/backend.w:184 RT_NAMES` [42] + 43 `RT_*` int constants (`Prog.rt` is `[42]u32`, `backend.w:39`) | nothing (ints) | make it an enum first |
  | `backend/backend.w:195` `INFO_*` (27 ints, one "unused" hole at 17), copied as `std/rt/rt.w:~175–200` | `std/rt` reads the same offsets | an enum shared by both |
  | `syn.V` + `ROLES` [71] (`syn/syn.w:578`) | std/ast `Node`'s variant order | TD-C13 |
  | `ast/dump.w:85 FLAG_NAMES` [16], `LABELS` [78] (CL8, ER2) | flag bits; `ast.Kind` | same; for now a check `len(LABELS) == len(ast.SHAPES)` |
  | `types/types.w:36–62` 25 hand-numbered `T_*`, `PREDECLARED` [26] and `PREDECLARED_KINDS` [26] (`:148`, `:154`) (AU6) | each other | rows `{name, kind}` indexed by id |
  | `types/types.w:82 Info` + `INFO_VARIANTS` [20] (AU6) | the variant names | `@enums.to_string` |
  | `lex/lex.w:1073 kind_name` (40 keyword and directive cases) (AU6) | `intern.KEYWORDS`/`DIRECTIVES` and `Tok` | derive from intern's tables |
  | `interp/host.w:10–31 H_*` (22 ints) + `interp/trace.w:76 HOST_MEMBERS` [23]; `O_*` (`host.w:34`) (AU6) | by index only | a `Host` enum and a switch |
  | `interp/prep.w:9–25 XOp` (re-lists 66 ops; `prep.w:297` casts `Op` to `XOp`) (AU6) | `ir.Op`'s order, unchecked | at least a compile-time assert on `unreachable` and the count; better an explicit map |

- **Fix.** Now, without macros: turn the hand-numbered int families
  (`RT_*`, `INFO_*`; CL10 made the enum `syn.Op` of `OP_*` and `L_*`)
  into enums, which removes about 100 numbered lines and the off-by-one
  risk. The name arrays follow with M6
  ("generated keyword tables"). Names with a trailing `_` need a tag or an
  exception. `intern.w:13–30`'s hand-numbered `NUM_KEYWORDS`,
  `FIRST_DIRECTIVE` and `LAST_DIRECTIVE` go with M6 too (AU5).
- **Size:** M, about −200 lines (AU6's rows included). **Risk:** low.
  **Status:** scheduled: the enums (AU6's rows included, and the `XOp`
  assert) in CL19, the name arrays in M6. **Source:** audit 3 C8; AU6
  (the last five rows).

### TD-C12. The generated C includes 17 system headers, which forces a 228-name list

- **Where:** `std/rt/c/head.h:18–35` includes stddef, stdio, stdlib,
  string, limits, float, math, setjmp, time, errno, sys/types, sys/stat,
  dirent, sys/resource, sys/wait, fcntl and unistd into every program;
  `cgen/cgen.w:751 HEADER_FUNCS` (228 names) and `header_declared`
  (`cgen.w:744`) exist only so that a `#foreign` declaration does not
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
- **Size:** M, about line-neutral (the design note counts it), and about
  7 % faster gcc per small test program when the shim object is reused.
  **Risk:** low–medium: `--target=c`'s one-file output is visible
  (`ctarget.*`); the `#foreign` tests exist. Confidence medium: decide
  the output shape first. **Status:** needs decision: the options, with
  measurements, are in `docs/plans/c-shim-unit.md` (two files or one; the
  list today lacks POSIX names such as `pipe`, whose `#foreign` fails to
  compile); scheduled in CL18 once decided (CL10 moved the shim to
  `std/rt/c`). **Source:** audit 3 C6; AU4 (after CL6c).

### TD-C13. `syn.decode` and `syn.make`: hand mappings between two tree shapes; large functions

- **Where:** the internal `ast.Kind` (78 kinds) + `ast.SHAPES`
  (`ast/ast.w:136`); std/ast's `Node` mirrored as `syn.V` (71) + `ROLES`
  (`syn/syn.w:578`). `syn/syn.w:634 decode` (255 lines) and `syn/syn.w:1106
  make` (190 lines).
- **Problem.** About two thirds of their cases are mechanical (`n` becomes
  `hnode`, `l` becomes `hlist`, `i` becomes `hname`, in field order);
  `one()` already covers 1-field cases. Other large functions, to split
  when touched rather than scheduled: `lex/lex.w lex` (326 lines),
  `syn/text.w node_text` (321), `check/call.w:658 builtin_call` (289),
  `cgen/cfunc.w ins` (289), `interp/prep.w prep_ins` (284),
  `cgen/cfunc.w intrinsic` (272), `ir/dump.w dump_ins` (215),
  `check/check.w const_decl` (178), `main.w main` (177). Also
  `check/ctexec.w:21–96 ct_scan` repeats `k := ct_scan(…); if k == 2
  { return 2 }; if k > r { r = k }` five times (AU6: a `worst` helper).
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
  `exp_call`/`exp_file`/`exp_res` and `fit_override` in
  `check/check.w:398 Checker` (about 121 lines of fields; `gen_sig`
  moved to the checking mode, `c.md.gen_sig`, in ctfn M1); the `Error(D)`
  case in `call()` (`check/call.w:38`) checks `n != c.detail_node ||
  c.file != c.detail_file`.
- **Problem.** Context passed to deep calls through fields is fragile.
- **Fix.** Pass it as parameters; broad, so only when touching those
  paths.
- **Size:** M. **Risk:** low. **Status:** unscheduled (opportunistic).
  **Source:** audit 3 C11.

### TD-C16. `driver` dispatches on `o.cmd` strings

- **Where:** `driver/driver.w`: 12 comparisons `o.cmd == "build"`,
  `"check"`, `"expand"`, …; `main.w` has more (`cmd ==`/`!=` in
  `flag_for`, 76–80, at 232–241, and `known_command`, 262).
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

- **Where:** `interp/intrin.w:200 FOREIGN_NAMES` (`strlen`, `memcpy`,
  `memset`, `puts`, `putchar`, `abs`; `docs/ir.md` §7.4, about 583).
- **Problem.** It exists only so that a few tests run under `w run`.
- **Fix.** Make `w run` of a `#foreign` program build through the C target
  when a C compiler is available, and drop the table; or keep it and
  accept the cost.
- **Size:** S. **Risk:** low (`build.driver.run_foreign`). **Status:**
  scheduled, CL21. **Source:** first audit (appendix), still open at
  audit 2.

### TD-C23. The command line: flag facts in three lists, two name splitters

- **Where:** `main.w`: what a flag is lives in `takes_value` (44),
  `flag_for` (75) and the `if name == …` chain (about 136–223); `flag_name`
  repeats the `=` split. Two small bugs there (both reproduced at AU6;
  CL26 fixes them ahead of the rest): `--depth` is parsed without an
  overflow guard (`w1 run --depth=99999999999999999999999 x.w` traps w1
  at `main.w:215`; `--ct-steps` has one), so a long digit string traps
  w1; and `driver/driver.w:104–108` exits with 2 (usage) for every
  `load.find_root` error, also for I/O errors such as permission denied
  (`w1: cannot load d: permission denied`, status 2).
- **Fix.** One table of rows `{name, takes_value, commands}` driving all
  three, one `split_flag`, one saturating `parse_count` for both numeric
  flags; exit 2 only for `NoFiles`, `NotFound` and `NotDirectory` (the set
  `load.find_module` tests). With TD-C16 (the `Cmd` enum).
- **Also (AU5): option values are normalised twice.**
  `driver.w:81 instrument_option` maps `""` to `"off"` and
  `check/call.w:1124` maps it again; `driver.w:91 build_target` returns
  `""` for interpreted runs, which `call.w:1136` maps to `"interp"`; and
  `--target=linux-x86_64` passes the value check at `main.w:161`, then gets
  a different rejection message later in `main.w`. The driver passes the
  final values and the checker returns them as given (about −6 lines).
- **Also (AU6): the flags differ from spec §20.2** (`build.driver.flags`,
  `docs/spec.md:2995`). `w1 check --error-trace=off m.w` exits 0,
  although the spec lists `--error-trace` for `run`, `test` and `build`
  only (`build.driver.flag_command` makes it a usage error);
  `--profile-compiler-summary=PATH` and `--instrument-only=…`, [later]
  flags of the table, get "flag … takes no value" (status 2) instead of
  E0001, and `conf.later.report` lists only three unsupported flags; the
  expand-only `--at` and `--depth` are accepted by `check`. The one
  table gets these rows (and the spec's list the two flags, or the table
  drops them). Verified with w1 (AU6).
- **Size:** S, about −45 lines. **Risk:** low (the `20-driver` tests).
  **Status:** scheduled, CL20. **Source:** AU4.

### TD-C31. The error id 0 (`ok`, "no error") is special-cased in six places

- **Where:** `ir/ir.w:291–292` pushes an empty span at index 0 of
  `err_name`/`err_msg`; so `std/rt/trap.w:309, 317` special-case id 0
  through `INFO_OK`/`INFO_NOERR`, which both back ends emit
  (`cgen.w:323–324`, `native.w:601–602`), and the interpreter special-cases
  id 0 again, now in four places (`interp/trap.w:405` and `:469`,
  `interp/intrin.w:118`, `interp/trace.w:113 err_text`, which gives `"?"`).
- **Fix.** Seed index 0 with `ok` / `no error` in `ir.init` (the
  interpreter already interns both strings, `interp/interp.w:199–200`) and drop the
  id-0 branches and the two info fields (leave their slots as holes, like
  17, because `bootstrap/w1.c` builds against the same `std/rt`).
- **Size:** S, about −25 lines. **Risk:** low–medium (the runtime and
  compiler share the info layout; regenerate the bootstrap). **Status:**
  CL19, with the `INFO_*` enum. **Source:** AU5.

### TD-C32. cgen and native repeat their setup and their info table

- **Where:** `cgen.Options`/`Result` (`cgen/cgen.w:35, 181`) and
  `native.Options`/`Result` (`native/native.w:36, 46`) have the same fields
  (cgen adds `head`/`body`); the `generate` prologue (init, roots, close)
  is the same; `cgen.w:294 info_table` and `native.w:576–602` fill the
  same `INFO_*` fields by hand (22 in cgen), so a new field is added twice.
- **Fix.** `backend.Options`/`Result`, a `backend.start`, and one
  `backend.info_fields(p)` list of `{key, kind (address or number),
  value}` that each target only encodes, with TD-C11's `INFO_*` enum
  (CL22, which added the value table to the same back ends, is done).
- **Size:** M, about −50 lines. **Risk:** low. **Status:** CL19.
  **Source:** AU5.

### TD-C33. The compiler re-implements std helpers

- **Where:** `load/load.w:98 ends_with` and `main.w:30 starts_with`
  (`std/str` has both); `load.w:104 split_path` and `113 join` (overlap
  `std/path`); FNV-1a five times (`intern/intern.w:42 hash_bytes`, `48
  hash_string`, `ir/ir.w:349 hash_bytes` with literal constants,
  `types/types.w:213–216`, and the 64-bit prime in `lower/ltrace.w:128
  trace_copy`); two string quoters with different escapes
  (`ir/dump.w:108 quoted`, `syn/text.w:560 write_quoted`); `driver/run.w:3
  sources` repeats the loop of `driver.w:230 write_diags`. AU6 adds:
  byte-slice equality three times (`intern.w:78 same`, `ir/ir.w:375
  same`, `check/expr.w:1495 bytes_eq`; std has `bin.equal`); UTF-8
  decoding twice (`lex/lex.w:990 decode`, `interp/intrin.w:179
  utf8_decode`; std has `str.decode`); little-endian get/put three times
  (`ct/ct.w:171, 459`, `interp/interp.w:383, 387`, `lower/lexpr.w:81`);
  `load.w:293–294` copies text to bytes by hand (`str.to_bytes`); the same
  `to_bytes` helper in `lex/tests.w:5` and `parse/tests.w:6`;
  `ct/ct.w:454 module_path` repeats the `.path` case at 374; and
  `check/value.w:57 mk_val`, a pub alias of `new_val`.
- **Fix.** Use std, or the one compiler copy (`intern.hash_bytes`); the
  quoters can use `std/rt/value`'s `write_quoted` (`fmt.quoted`'s escapes). Check
  `path.join`'s cleaning against `load.join` first: display paths are in
  the goldens.
- **Size:** S, about −85 lines. **Risk:** low (medium for the path
  helpers). **Status:** CL24. **Source:** AU5; AU6 (the second half).

### TD-C36. A tag query in run-time code crashes the lowerer

- **What:** `lower: internal error (tag_call)` at `lower/lcode.w:56`
  (reproduced at AU6) for
  `if i := ast.type_tag(Point, Info) { … }` in a function body that runs
  at run time. The arguments are comptime-known, so `ct.typeinfo.known`
  allows the call; the query is lowered only for compile-time code. Through
  a local constant (`I :: ast.type_tag(Point, Info)`, as `errors.show`
  does) it works.
- **Fix:** fold a tag query with comptime-known arguments to its value in
  the checker (like `type_info`'s accessors), or reject it with a
  diagnostic; add a conformance test. Possibly subsumed by the
  compile-time functions redesign.
- **Size:** S. **Risk:** low. **Status:** bug; with ctfn M3 (the model
  of shared bodies decides how such queries run); if M3 does not fix it,
  CL26. **Source:** ER1 (2027-01-01).

### TD-C38. `else` clauses in the compiler's enum and union switches

- **What:** `w1 check --lint-add=lint.switch_else compiler/src` reports
  223 `else` clauses (215 at LX; counted again at AU6) in switches on enums and unions (LX, design.md
  decision 92). It is a survey to triage, not 215 bugs: many are intended
  (a switch over `ast.Kind` or `Tok` that handles a few kinds), and some
  may hide a member added later that should have been handled.
- **Fix:** go through the reports module by module: list the members
  where the switch should be exhaustive, and tag the intended ones
  `#tag lint.intended_else` (which needs `lint :: import "std/lint"` in
  the module); then the survey shows only new `else`s.
- **Size:** M (mechanical, many files). **Risk:** low. **Status:**
  unscheduled. **Source:** LX (2027-01-02).

### TD-C39. Failures in a generic's parameter types do not reach the boundary call

- **What:** a parameter type that calls an invalid instantiation, as in
  `h :: fn($T: type, x: [g(T)]u8)` with `g(int)` failing its clause, is
  evaluated while the arguments are bound (`gen_param_type`, called in
  `bind_args` under `gen_enter`), before the instantiation exists. Its
  failure is reported there, at `g(T)`, even for a dependent call of
  `h(T)` under a run-time condition, which per `ct.trap.fail` should be
  a run-time trap (or E0607 at a boundary call). Clauses and result
  types already behave that way (ctfn M1). The pre-M0 compiler behaves
  the same. Reproducer: `f3_sig6.w` of the M1 verification review.
- **Fix:** capture the evaluation while binding (`cap_begin`), carry the
  captured failure to `instantiate`, then mark the instantiation invalid
  and call `invalid_call`. The binding happens before there is an
  instantiation to mark, so this is not a local change.
- **Size:** S–M. **Risk:** low. **Status:** unscheduled (with ctfn M2
  or M3, which rework generic checking). **Source:** ctfn M1
  verification review (2027-01-02).

### TD-C40. The latent errors found by the definition check (ctfn M2a record)

- **What:** the record of milestone M2a of `docs/plans/ct-functions.md`
  (§5.3, §6): the definition check of every generic, run in report mode
  (`w1 check --def-check=report`, `check/defchk.w`) over the corpus, and
  the latent errors it found, which M2b must fix before it enables the
  check.
- **Corpus run** (2027-01-02, `tools/defcheck_corpus.sh`, under the lock,
  rerun after the M2a review): 1569 programs: every std module (through a
  program that imports it), w1 (`compiler/src`), and every conformance
  program, the witness tests below included. Each is checked with and
  without the flag; the flag changed nothing but the report lines (no
  crash, the same stderr and exit status). The first run had hidden three
  aborts of the lowerer on valid programs (`13-comptime/
  dep_trap_guard_test`, `12-generics/tpos_fn_literal`, `23-instrumentation/
  ok_zone_names`: 92 generics unchecked), since its script kept neither
  stderr nor exit status.
- **Procedure** (§6, in order, first match wins): (1) *w1 bug*: the report
  names `<unknown>`, or its expected type is pending; (2) *latent*: the
  reported node's pending set and its expected type's are empty; (3)
  *latent with a witness*: the error holds for every binding, and an
  instantiation reproduces the same code at the same line and column;
  (4) *false positive*: everything else. Steps 1 and 2 are automatic in
  the script; step 3 was done by hand.
- **Tally** of the rerun: 18 distinct reports. std: 0. w1: 0.
  - Step 1, w1 bugs: 0 (three kinds were found on std before the corpus
    runs and fixed in M2a: an unknown expected type did not bind a
    result pattern, E0806 in `vec.make`; a pending type name was a value,
    E0467 in `bits.bswap`; an unknown binding of an inferred name had an
    erroneous type, E0401 in `core.shown_by` and `pqueue`).
  - Step 2, latent: 8, all in conformance tests: `12-generics/dollar_result`
    (7:8), `local_scope` (5:36), `local_scope_const` (9:36),
    `reach_static_switch` (12:13 and 23:13, `[-1]int` in a clause no
    instantiation selects: invalid for every binding),
    `13-comptime/dep_clause_pattern` (11:22),
    `incomplete_query_eval_errors` (8:10), `query_runtime_arg` (6:62).
  - Step 3, latent with a witness: 6 reports, with 4 more in the witness
    tests themselves:
    - `13-comptime/dep_trap_bindings` 16:35 (E0453, `MemberInfo` has no
      `value`): `12-generics/defchk_witness_member_value`;
    - `13-comptime/dep_trap_if_binding` 6:44 (E0453, `FieldInfo` has no
      `ty`): `12-generics/defchk_witness_field_ty`;
    - `24-macro/cascade_bad_type_arg` 14:65 and 16:48 (E0453, `TypeInfo`
      has no variant `size`): `12-generics/defchk_witness_info_size`;
    - `13-comptime/fold_runtime_local` 9:13 and
      `while_binding_not_const` 16:14 (E0486): the tests themselves,
      whose instantiations report the same.
  - Step 4, false positives: 0 left. The first run had 5 (E0486 in
    `reach_static_switch`, `reach_static_switch_kinds` and
    `while_binding_not_const` 9:14): the binding of `if v := e` and of a
    union switch clause with a pending operand was a variable. D8 already
    makes it a constant; w1 now does so in definition checks. It also
    counted 2 as latent that are false positives: E0513 at 7:1 and 11:1
    of `13-comptime/reach_static_return`, whose ends are unreachable for
    `K` true (its "witness" with `K` false is now the ordinary test
    `12-generics/term_missing_per_inst`). The review found the same in
    `if` and `switch` forms. They are removed by the one rule adjustment
    of M2a, `generic.def.select` (plan §3.5 and §5.4): under a pending
    selection, termination assumes the most favourable branch, and a
    `break` there does not make its loop complete. The plan records the
    survey of the other branch-dependent checks (none needed one).
- **Timing** (medians of 7 runs, under the lock; plan §4
  targets: under 5% of check time for w1, under 15% for a small program):
  w1 4.1 ms of 183 ms (2.2%); `22-examples/hello` 1.1 ms of 19 ms (5.7%);
  `22-examples/stack_generic` 1.4 ms of 22 ms (6.6%). All met.
- **Stop point** (§6): not reached. No false positive is left, and the
  timing targets are met.
- **For M2b:** the step 2 and 3 reports are errors once the check is on.
  Three of the tests are `kind: run` tests that pass today
  (`reach_static_switch`, `dep_trap_bindings`, `dep_trap_if_binding`):
  `reach_static_switch` tests that an instantiation does not check what
  it does not select, with code that is invalid for every binding, which
  the definition check rejects. Their fix changes those tests.
  `24-macro/cascade_bad_type_arg.diag` gains its two lines; the other
  compile-error tests already expect the reported line.
- **Not covered by M2a:**
  - a local generic declared in a generic's body that no instantiation
    checks is not declared, so it gets no definition check (in a generic
    never instantiated, `inner :: fn($U: type) -> int` that uses the
    enclosing `T` misses E0811);
  - reports located at a token that no node starts with (E0513 at `}`)
    print `pending={?}`;
  - `generic.def.select` is conservative: a loop whose every `break` is
    under a pending selection (`while true { if K { break } else
    { break } }`) counts as never completing, so its E0513, which every
    instantiation reports, is missed;
  - a local function of the check is pending on every name, also when it
    uses none (`four :: fn() -> int { return 4 }`, then `[four() - 5]u8`
    misses E0408);
  - `generic.def.rtdep` under-reports: a constant whose value depends on
    a run-time parameter through a call (`K :: helper(y)` with `y: $T` a
    run-time parameter) is not reported, since the call's pending set
    tracks compile-time names only; its instantiations report E0486. M2b
    must track run-time dependence in the pending sets, or leave these to
    the instantiations.
- **Size:** S (the test changes of M2b). **Risk:** low. **Status:**
  scheduled (ctfn M2b). **Source:** ctfn M2a corpus run (2027-01-02).

### TD-C41. ER3's unbuilt parts: the trace lints and the rest of its gate

- **What:** ER3 (design.md decision 91) landed without the two lints of
  its design and without part of its acceptance gate: `errors.trace_lost`
  (a `return` of a new error whose operand came from a call on some path,
  "test it in that block" when a guarded block lies between) and
  `errors.trace_unheld` (a trace read inside an `if`/`switch` on an `Error`
  local that is not a handler); of the gate, `--trace-test-twice` and
  `--trace-count` (splitting a self-compile's ON − OFF into success-path
  tests and error-path work), `--pad-text`, and the stub-contract
  programs. What was measured instead: `tools/asmdiff.py` over w1 and the
  trace tests (against `w1 dump-ir --target=linux-aarch64`, which gives
  each block's code offset: success-path blocks gain only the tested
  ops' `cbnz` and one `ldr`, the shared code has the same registers,
  slots and frame, so the register allocation is that of
  `--error-trace=off`, in place of the design's `w1 dump-alloc`), and
  `tools/pmu_count.c` (a self-compile retires 226 583 more
  instructions with traces on, of 4.209 × 10⁹, 0.005 %). On the C target
  the ops are plain calls of the runtime's W functions, without the
  design's `W_OPAQUE`/`W_NONZERO` and cold functions (C costs were
  informational). Also open from the design: E-a (re-emitting a return's
  defers in the stub area, so a forwarding return with defers pays one
  test, not two).
- **Fix:** the lints (~80 lines, `std/lint`), run over std and w1 (TD-S28);
  the gate tools (~135 lines) if a profile ever points at the trace.
  AU6: the gate tools that exist (`tools/asmdiff.py`, `trace_gate.sh`,
  `pmu_count.c`) are run by no check (TD-B13); decide there whether they
  stay before building more.
- **Size:** M. **Risk:** low. **Status:** scheduled, CL25. **Source:**
  ER3 (2027-01-02).

### TD-C42. A `none` of a slice-like optional in a tag value reads back as `some("")`

- **Where:** `ct/ct.w:305 tag` (at 336, `if v != 0 {…}` with the comment
  "none: zero bytes (the niches of ?T are zero too)"); `ct/ct.w:465
  put_val`: `.opt_none` writes nothing, and `v == 0` and `agg` with
  `val.b == 0` leave zero bytes. The niche rule is also written twice:
  `types/types.w:615 has_niche` (pub, one use at 539) and `ir/ir.w:470
  opt_niche` (0/1/2, 16 uses).
- **Problem.** The comment is wrong for the optionals whose niche is the
  length (`?string`, `?[]T`): their `none` is length `0xFFFF…`
  (`type.zero.bits`), which `lower/lexpr.w write_zero` gets right. Zero
  bytes read back as an empty `some`. Reproduced: `ast.type_tag(Other,
  string)` on a type with no tag is `some("")`, not `none`; `#tag
  Info.{ n = 1, name = none }` with `name: ?string` reads back with
  `name` set, both at compile time and at run time. `?int` and a plain
  constant `Info.{…, name = none}` are right. `lint.tag` reads the same
  encoding.
- **Fix.** One zero/none writer that follows the niche rule, used by
  `put_val` (`opt_none`, zero values, zero aggregates) and by `tag` for an
  absent tag; better, share the value encoder with `lower/lexpr.w
  write_val`/`write_zero` (the same walk into another sink). One
  `types.niche(t) -> 0|1|2` for layout, ir and ct. A conformance test for
  both forms.
- **Size:** S (+10 lines, or about −40 if shared with the lowerer).
  **Risk:** low. **Confidence:** high (reproduced with w1). **Status:**
  bug; scheduled, CL26. **Source:** AU6.

### TD-C43. The instantiation cache treats `0.0` and `-0.0` as the same argument

- **Where:** `check/generic.w:237 same_ct_val` falls through to
  `check/expr.w:634 val_eq`, which compares floats with `==`.
- **Problem.** `f :: fn($x: f64) -> f64 { return 1.0 / x }`: `f(0.0)`
  then `f(-0.0)` prints `inf inf`; in the other order `-inf -inf`; the
  non-generic function gives `-inf inf`. The result depends on call
  order, and every NaN argument makes a new instantiation. Spec
  `generic.inst.cache` says "values by value (strings by content)".
- **Fix.** Compare `.float_` values by bit pattern in `same_ct_val`, state
  it in `generic.inst.cache`, and add a test.
- **Size:** S (+2 lines and a test). **Risk:** low. **Confidence:** high
  (reproduced). **Status:** bug; scheduled, CL26 (after ctfn M2b, which
  edits `generic.w`). **Source:** AU6.

### TD-C44. Dead fields, functions and aliases

- **Where** (each checked by grep over compiler/src and std: written or
  declared, never read or called):
  - `load/load.w:38 Root.single` and `:84 Program.single` (set at 150 and
    199); `load.w:70 File.ok` (set at 282 and 300); `load.w:365 canon :=
    path`, an alias that canonicalises nothing;
  - `check/check.w:358 Loop.label_tok` and `:360 Loop.infinite` (set
    only at `stmt.w:913`; `loop_stmt` uses its local `infinite`);
  - `interp/exec.w:282 enter` (about 20 lines; the main loop inlined it
    at `exec.w:215`, with the same stack-overflow check);
  - `native/func.w:1634 above` (from milestone 7a);
  - `ir.Module.audits` and `.instrument`, only written
    (`lower/lower.w:148–149, 176–177`; readers use the `Lowerer`'s);
  - aliases: `Op :: ir.Op` (`cgen/cgen.w:33`, `native/native.w:34`),
    `Buf :: vec.Vec(u8)` (`backend/backend.w:22`), `T_RAWPTR` and `T_F64`
    (`lower/lower.w:46, 48`).
- **Problem.** CL15 deleted 17 dead functions (TD-C14); these were left or
  came back, because nothing finds them.
- **Fix.** Delete them. Consider a lint `lint.unused_private` (std/lint,
  beside CL25's lints) run over w1 and std by `make check`, so the next
  ones are reported.
- **Size:** S, about −50 lines (the lint about +40). **Risk:** none.
  **Confidence:** high (grep). **Status:** scheduled, CL27. **Source:** AU6.

### TD-C45. Two IR forms without a producer: `inserti` and `RELOC_POISON_FN`

- **Where:** `inserti`: `ir/ir.w:33, 52`, `ir/opt.w:16, 41`,
  `ir/dump.w:271`, `cgen/cfunc.w:625` and the `put` half of `elem_op`
  (about 1807–1850), `native/func.w:906, 1825`, `interp/prep.w:16, 447`,
  `interp/exec.w:375`, `docs/ir.md:179`; nothing in lower, ct or check
  emits it (`extracti` is emitted at `lexpr.w:528`, `lstmt.w:706`).
  `RELOC_POISON_FN` (`ir/ir.w:192`): produced only at `lower/lexpr.w:210`,
  with its own branch in `cgen/cgen.w:600`, `native/native.w:465`,
  `interp/prep.w:270`, `ir/dump.w:225` and `backend/backend.w:483`.
- **Problem.** Three back ends carry code for an op no one emits. IR
  function 0 is the poison function (ir.md §7.1), and every consumer
  already maps `RELOC_FN` with target 0 to it, so the fourth relocation
  kind only duplicates a branch in each.
- **Fix.** Remove `inserti` from `Op`, `OP_NAMES`, `XOp`, the roles, the
  dump, the three back ends and ir.md §4.4 (`elem_op` loses `put`; mind
  `XOp`'s order, TD-C11). Emit `RELOC_FN` with target 0 in `write_poison`
  and delete `RELOC_POISON_FN` and its branches.
- **Size:** S, about −55 lines. **Risk:** none. **Confidence:** high
  (grep; every consumer read). **Status:** scheduled, CL27. **Source:** AU6.

### TD-C46. Trap-message formatting is written three times

- **Where:** `cgen/cfunc.w` `trap_op` (about 2047), `chunk` (2093) and
  `format_arg` (2104–2208), about 160 lines; `native/func.w` `trap_op`
  (1972), `chunk` (2020) and `format_arg` (2028–2105), about 135 lines;
  `interp/trap.w:355 explicit_trap` and `:391 format_arg`, about 70.
- **Problem.** All three walk the format, split on `%` with `%%` as the
  escape, pick a writer by the argument's kind (floats, bool, rune,
  string, `Error`, enum, aggregate, integer), compare an enum against
  every member inline with a signed/unsigned fallback, and write
  `<TypeName>` for the rest. cgen and native differ only in how they
  encode the calls; the inline enum chain emits N compares at each trap
  site with an enum argument, although `ir/values.w:77` already describes
  enums (`VK_ENUM`) for `mb_value`.
- **Fix.** One `backend.msg_parts(p, site, args)` giving a list of text
  spans and (writer, register, signedness/width); cgen and native only
  encode it. Enums through the value table (`mb_value`, or an
  `mb_enum(x, node)`), which removes both enum chains. The `%` walk as
  one iterator in `ir`, also for the interpreter.
- **Size:** M, about −90 lines. **Risk:** low–medium (the trap goldens
  and the three back ends' conformance runs; on native an enum in a
  register needs a slot for `mb_enum`). **Confidence:** high for the
  duplication, medium for the `mb_enum` detail. **Status:** scheduled,
  CL28. **Source:** AU6.

### TD-C47. The facts about an intrinsic live in four switches

- **Where:** `ir/opt.w:117 pure` (the pure intrinsics), `ir/opt.w:367`
  in `clean` (the ones that start a new check epoch),
  `backend/backend.w:312–328 rt_calls` (intrinsic → `RT_*`),
  `native/ra.w:69 is_call` (the ones that clobber caller-saved
  registers: the same 11 runtime calls plus `ctx_save`/`ctx_restore`);
  and hand-written runtime calls in `cgen/cfunc.w intrinsic`
  (2600–2690: `type_name`, `static_key`, `prof_now`, `trace_block`,
  `trace_site`, `prof_record`, `error_name`, `error_message`) and
  `native/func.w` (2380–2420).
- **Problem.** An intrinsic that calls the runtime is added by hand to
  each list; forgetting `ra.is_call` is a silent register-clobber bug.
  The lists already differ without a stated reason: `clean` treats
  `type_name`/`error_name` as barriers but not `static_key`,
  `trace_site` or `prof_record`.
- **Fix.** One table in `ir`, `intrin_info(k) -> {rt (or none), pure,
  barrier, clobbers}`, read by all four; one generic "call `RT_k` with
  the arguments" branch in cgen and native for the plain runtime-call
  intrinsics. Decide the barrier question for the three on the way.
- **Size:** M, about −60 lines. **Risk:** low. **Confidence:** high (all
  sites read). **Status:** scheduled, CL19 (with the `RT_*` enum).
  **Source:** AU6.

### TD-C48. Five trace ops, four runtime calls, three numberings

- **Where:** `interp/trace.w:11–14 TS_RET/EXIT/ENTER/RELEASE`,
  `native/native.w:383–386 TW_*` (`call_rt(g, backend.RT_TR_RET + w)` at
  403), `backend/backend.w:176–179 RT_TR_*` and 308–311.
  `trace_release_ok` is special-cased in `cgen/cfunc.w:2735`,
  `native/func.w:1003, 1014`, `interp/prep.w:170, 569`, `backend.w:311`,
  `ir/dump.w:248` and `ir/opt.w:31`.
- **Problem.** `trace_release_ok` is `trace_release` with the test the
  other way round (`a == ok`). Each back end rebuilds the same pair
  (which runtime function, which polarity) from five op names, in three
  parallel 0..3 numberings that must follow `RT_TR_*`'s order.
- **Fix.** Four ops (or one `trace` op whose kind is `RT_TR_RET + kind`),
  with the polarity a flag `IRI_IFOK` beside `IRI_TESTED`; one
  `backend.trace_rt(x)` for cgen, native and the interpreter; drop
  `TS_*`/`TW_*`.
- **Size:** S–M, about −30 lines and one op. **Risk:** low (the trace
  tests; `tools/asmdiff.py` for native). **Confidence:** high.
  **Status:** scheduled, CL19. **Source:** AU6.

### TD-C49. The parser's three entry points repeat their setup; its errors are stored twice

- **Where:** `parse/parse.w:74 parse`, `:101 parse_code`, `:137
  parse_lint_add`: each builds the same `Parser.{…}` and `ast.init`, sets
  `p.k`, runs the same E0225 splice loop, frees the same two vectors and
  copies `ecode`/`eoff`/`emsg` into `out.err_*`. `Parser.ecode/eoff/emsg`
  (67–69) duplicate `Parsed.err_code/err_off/err_msg`, and the parser
  already holds `out: *Parsed`. `fail` (210) is `fail_at(p, cur(p), msg)`
  written out.
- **Fix.** `start(…) -> Parser` and `finish(p)`; `record` writes into
  `p.out`; `fail` calls `fail_at`.
- **Size:** S, about −35 lines. **Risk:** low (`parse/tests.w`,
  `03-syntax`). **Confidence:** high. **Status:** scheduled, CL24.
  **Source:** AU6.

### TD-C50. Seven hand-written hash tables; duplicate names checked two ways

- **Where:** `syn/syn.w:483–538 Map` (a u64 → u32 map, also used by
  `check/stmt.w:1560` for `c.marks`), `check/macro.w:69–100 exp_tab`,
  the scope table (`check/check.w:927–950`), a duplicate-variant set
  (`check/texpr.w:516–533`), `intern`, `types.w:250` and `ir.w:359`; no
  compiler module imports `std/map`. Duplicate union variants use a hash
  set ("unions can be large"); fields (`texpr.w:391`), enum members
  (`:444`) and parameters (`:149`) are checked by quadratic scans, though
  enums are as large (`Tok` has about 140 members).
- **Fix.** `syn.Map` becomes `map.Map(u64, u32, map.U64)` (about −55
  lines), then try `exp_tab` the same way; one `dup_name` helper for
  fields, members, variants, parameters and results. Keep `intern` (the
  lexer precomputes its hash) and the scope table unless a measurement
  says otherwise.
- **Size:** M, about −80 lines. **Risk:** low–medium (the speed of `w1
  check compiler/src`: measure before and after). **Confidence:** medium
  (code read; speed not measured). **Status:** scheduled, CL24.
  **Source:** AU6.

### TD-C51. Stale compiler comments

- **Where:** `parse/parse.w:14–16` ("[later]-ness needs types (string
  switches, type_info, offset_of, C variadic #foreign)": `type_info` is
  implemented and `offset_of` is not in the spec; the string switch and
  C variadic `#foreign` remain, `check/stmt.w:1206`, `expr.w:808`);
  `check/check.w:4–15` "Structure" omits `trap.w` and `defchk.w`;
  `driver/driver.w:39` (the `Options.cmd` comment omits `expand`);
  `cgen/cfunc.w:2725` (the comment of `rtcall`, 2754, sits above
  `trace_op`).
- **Fix.** Correct them.
- **Size:** S. **Risk:** none. **Confidence:** high. **Status:**
  scheduled, CL27. **Source:** AU6.

### TD-C52. `ltrace.strip` and `lexpr.unparen` see through different things (a question)

- **Where:** `lower/ltrace.w:453 strip` skips parentheses only;
  `lower/lexpr.w:969 unparen` also looks through macro and `#insert`
  expansions, and `err_call` (`ltrace.w:293`) uses `unparen`. The error
  tests' subjects (`subj_of`, `test_subjects`, `else_subject`,
  `lhs_var`) use `strip`.
- **Problem.** `if @m() != ok`, or a macro that expands to a tracked
  local, may be traced differently from the same code written out. If
  intended, say so; if not, use `unparen` and drop `strip`.
- **Fix.** A reproducer first; then one function.
- **Size:** S, about −5 lines. **Risk:** low. **Confidence:** low (code
  read only). **Status:** scheduled, CL28 (with TD-C48). **Source:** AU6.

## S: runtime and std

### TD-S1. `std/diag`'s `Collector` is write-only

- **Where:** `std/diag/diag.w:29–56`; users `std/diag/examples` and
  `tests/conformance/18-library/builder_arena.w:21–27`; spec §18.4's
  `std/diag` block (`docs/spec.md:2392–2403`) and `std.diag.writer_sink`
  (2499).
- **Problem.** `text`, `count` and `err` are private and nothing reads
  them. `std/lint` needs only `Loc`, `Sink` and `report`.
- **Fix.** Cut diag to those three (since ER3 `errors.Entry.loc` uses
  `diag.Loc`, `errors.w:242, 289–295`, so `Loc` stays where it is, or
  moves with its users), or fold it into lint; update the spec
  block and `std.diag.writer_sink`; rewrite
  `builder_arena`.
- **Size:** S, about −45 std and −8 spec lines. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S1.

### TD-S4. One detail shape, many copies

- **Where:** `Detail :: struct { offset: int }` in `std/bin/bin.w:157`,
  `std/path/path.w:170`, `std/encoding/base64/base64.w:43`,
  `std/encoding/hex/hex.w:23` and `std/str/str.w:24`, and in
  `std/encoding/utf16/utf16.w:19` as `index`; `ast.ParseDetail {offset,
  message}` (`std/ast/ast.w:445`) is a seventh. Five `show`s repeat a
  9-line decimal loop (`bin.w:165`, `path.w:178`, `hex.w:31`,
  `base64.w:51`, `utf16.w:27`).
- **Problem.** Their prefixes are inconsistent ("byte N", "hex: byte N",
  "varint at N", …; STYLE §5). `str.show` (`str.w:34`) uses a private
  `str.format_int` (`str.w:329`); `fmt.write_int` (`fmt/fmt.w:138`) now
  forwards to `std/rt/value`'s `write_int` (`value.w:253`), a pub
  formatter `str` may import (STYLE §2). (`cli.Detail`, `std/cli/cli.w:36`,
  has another shape and stays.) The op names moved to `core`
  (`core.fs_op_name`, `core.w:282`; `core.show_proc`, 262; a shared
  `core.show_op`, 272); `core` imports only `raw`, so they cannot use
  `@enums` (a cycle through ast, fmt and str) and stay a switch.
- **Fix** (AU6: simpler than the former `str.show_at`). bin, path, hex,
  base64 and utf16 are Tier 1 and may import `fmt`: each `show` becomes
  one `fmt.print(w, "varint at %: %", d.offset, error_message(err))`;
  `str.show` uses `value.write_int`, and `str.format_int` goes
  (TD-S30). Choose the prefixes on the way (one wording per kind of
  position). Give `ast.ParseDetail` a formatter (TD-S33).
- **Size:** S, about −65 lines. **Risk:** low (visible message text; the
  goldens change). **Status:** scheduled, CL16. **Source:** audit 3 S4.

### TD-S5. std written as if it could not import

- **Where:** `std/fs/fs.w`: `read_all` does raw
  `alloc`/`make_slice`/`free` where `mem.make` would do (lines 128–142,
  173–175, 304; 6 `unsafe` blocks); `r.fill(r.data, …)` called directly
  (270), against STYLE §4, but its wrapper `random.fill` is in Tier 1,
  which fs (Tier 0) may not import: exempt the call, or move `fill` to
  core. The same raw pattern: `std/c/c.w:20–32 cstring`
  (`mem.make` zeroes, so the NUL is free), `str.map_ascii`
  (`std/str/text.w:233`) and `hex.encode` (`hex.w:81`). Direct
  `w.write_str(w.data, …)`-style calls outside the wrapper functions:
  about 45, most in TD-S4's `show` functions (the 5 in `core.show_op`,
  `core.w:273–277`, must stay: core has no wrappers); the others are
  `bufio/bufio.w:55, 78, 195, 209, 226` (bufio imports only core; it may
  import io), `fmt/out.w:39, 45`, `time/time.w:280`, `random/random.w:29`
  and `io/io.w:66, 99, 123, 126` (io can call its own `read`/`write`),
  and, since ER1, `errors/errors.w:110, 210`.
  (CL11 removed the hand-formatted hex and path joins, and the calls in
  log, cli and proc.)
- **Fix.** `mem.make`; the wrapper functions for readers and writers.
- **Size:** S, about −35 lines and 8 `unsafe` blocks fewer. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S5; AU5 (the other
  sites).

### TD-S6. Directory listings are sorted twice, both in quadratic time

- **Where:** `std/rt/sys.w:309–318` and `std/testing/testing.w:391–400`.
- **Fix.** Sort once. The former fix (in the `fs.list_dir` wrapper with
  `sort.sort`) breaks STYLE §2: `sort` is Tier 1 and `fs` Tier 0. So
  keep the runtime's sort (made O(n log n) if listings get large), make
  the order a `std.fs` rule, and have `testing` call `sort.sort(xs,
  sort.less_string)` (testing is Tier 1).
- **Size:** S, about −8 lines (more if the runtime's sort is shared).
  **Risk:** low (a spec rule added).
  **Status:** scheduled, CL16. **Source:** audit 3 S6.

### TD-S16. `str.Builder`'s growth code duplicates `list.List(u8)`

- **Where:** `std/str/str.w:248–268` (`reserve`, `append_raw`; the
  `Builder` code has 8 `unsafe` blocks; `str → list → mem → core` has no
  cycle).
- **Fix.** Build `Builder` on `list.List(u8)`. Measure hello world's C
  size before and after.
- **Size:** S. **Risk:** low. **Status:** scheduled, CL21 (optional:
  drop it if the measurement shows no gain). **Source:** audit 3 (S,
  optional).

### TD-S24. `testing.mem_files` treats paths differently from `Fs`

- **Where:** `std/testing/testing.w:123–126` (the doc), `195–203`
  (`mf_find`), `217` (`mf_check`).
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
  untested (AU6: `log.level_name`, listed here by AU5, is tested,
  `log_test.w:23`, and stays).
- **Fix.** Drop `attempts` (or use it in the sweep's example); tests or
  examples for the two bufio functions (TD-S32 found their line limit
  documented wrongly).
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

### TD-S27. C target: a failed flush of an unclosed `Fs` file at exit is lost

- **Where:** `std/rt/c/body.c` (`w_os_open`, `w_files`): on the C target
  an `Fs` file is a stdio `FILE`, buffered by the C library, and
  `w_os_write` flushes only the standard streams. A file the program
  never closes is flushed by `exit()`, and a failure there (a full disk)
  is silent. Natively, file writes are system calls, so nothing is lost.
- **Problem.** `entry.main.exit_flush` (TD-S21, CL23) reports a failed
  write of `stdout` only, by user decision (2027-01-01: stdout only, the
  runtime's one buffered stream); a C build can still lose file output
  without a trace, unlike the native build.
- **Fix.** Either flush each open `w_files` entry at exit and report a
  failure like stdout's (`PROGRAM: write error: REASON`, status 1 for 0),
  or make `w_os_open` unbuffered (`setvbuf(f, 0, _IONBF, 0)`), as the
  native runtime is, so every write's error reaches the program.
- **Size:** S. **Risk:** low. **Status:** unscheduled. **Source:** CL23.


### TD-S28. std's `if e == ok { e = … }` chains start new traces

- **Where:** `std/errors/errors.w:210–213` (`show_list`) and the
  generated chains (`at_cause`'s `.show`, `put`, `any_of`),
  `std/core/core.w:276–277` (`show_op`); the six TD-S4 `show`s have the
  same chains, which TD-S4 removes. (`testing.w:370, 381, 410, 455`,
  listed before, are error mappings after `mf_check` and allocation
  chains, not write chains: the same trace class, lower value.)
- **Problem:** a chain of writes kept in one `Error` variable
  (`if e == ok { e = w.write_str(…) }`) returns an error that is not an
  error source (spec `err.trace.source`), so a failing write starts a new
  trace at the `return` instead of continuing the writer's.
- **Fix:** `w.write_str(…) else return` per write, or `fmt.Out`; find the
  cases with `errors.trace_lost` (TD-C41).
- **Size:** S. **Risk:** low. **Status:** scheduled, CL25. **Source:** ER3
  (2027-01-02).

### TD-S29. `str.builder_writer` rejects valid UTF-8 split across writes

- **Where:** `std/str/str.w:374–380` (`builder_write` checks each chunk
  with `valid_utf8`); spec `docs/spec.md:2257` documents the per-write
  check.
- **Problem.** Any writer that cuts bytes at arbitrary points fails on
  non-ASCII text: `io.copy` of `"héllo"` into a `builder_writer` with a
  2-byte buffer returns `copied 0`, `InvalidUtf8` (reproduced), and so
  does a `bufio.Output` flushing at its buffer boundary. A `Builder` is
  not usable as a general `Writer` sink.
- **Fix.** Keep an incomplete trailing sequence (at most 3 bytes), check
  it with the next write, and fail only on bytes that are invalid
  whatever follows; `finish` needs a rule for a pending tail (an error or
  a trap). Or state the restriction and point to `io.list_writer` +
  `str.from_bytes` for byte streams. Recommended: the first.
- **Size:** S, about +15 lines. **Risk:** low (a spec rule changes).
  **Confidence:** high on the behaviour, medium on the preferred fix.
  **Status:** bug; scheduled, CL26. **Source:** AU6.

### TD-S30. Three UTF-8 encoders and three integer writers

- **Where:** UTF-8: `str.encode_rune` (`std/str/str.w:301–326`),
  `value.encode` (`std/rt/value/value.w:324–348`), `report.put_rune`
  (`std/rt/report/out.w:73–96`), the same code. Integers:
  `str.format_int` (`str.w:329–345`), `value.write_int`/`write_uint`
  (`value.w:253–289`), `report.put_int`/`put_uint` (`out.w:36–55`).
  `value.w:9–10` says numbers and runes are "written here once".
- **Fix.** `value` may import `str` (str imports only flt, raw and core),
  so `value` uses `str.encode_rune`; `str` appends integers through a
  buffer form exported by `value` (TD-S4 drops `str.format_int`);
  `report/out` calls the same two if its trap-path constraint (no boxed
  locals) allows, else says why it keeps its copy.
- **Size:** S, about −50 lines. **Risk:** low. **Confidence:** high
  (diffed). **Status:** scheduled, CL28 (with TD-C46, which changes who
  writes trap messages). **Source:** AU6.

### TD-S31. The trace block's layout is written in five places and read twice

- **Where:** `std/rt/report/trace.w:21–28` (68 words, `W_N` … `W_DEPTH`,
  `CAP`); `std/rt/etrace.w:60` (`mfill(…, 272)`); `std/rt/rt.w:164`
  (`tb: [34]u64`); `interp/trace.w:8 TB_SIZE : 272`;
  `std/errors/errors.w:248–305`: `trace` reads the block by byte offsets
  (256, 260, 264, `8 * (k % 32)`, `sk & 3`, `sk & 4`, `sk >> 9`) and
  `parse_loc`/`digits` parse `FILE:LINE:COL` back out of
  `value.trace_site`'s text. `report.write_held` (`trace.w:140–189`)
  walks the held chain the same way (held − 1, the lost check against
  lo/n, stop at the origin or the `ends` bit) and writes the same text as
  `errors.write_trace` (`errors.w:313`); `log.w:88–101` calls
  `errors.trace` with a one-entry buffer only to get the code for its
  header line, a third copy of `trace.w:156`. `Kind.spawn` and
  `write_trace`'s `task %` branch have no producer (tasks are [later]).
- **Fix.** Export the size from `std/rt/report` and use it in etrace,
  rt and (as a constant the compiler reads) the interpreter; one reader
  of the held record, in `std/rt/value` (which errors may import), for
  `write_held` and `errors.trace`; `trace_site` returns numbers, not
  text; `errors.write_trace` writes the header line too, so `log.trace`
  is `start` + `write_trace`. Keep `Kind.spawn` for T1 if the spec names
  it, else add it with T1.
- **Size:** S–M, about −60 lines. **Risk:** low (the trace text is
  implementation-defined except its header). **Confidence:** high for the
  duplication, medium for where the reader goes. **Status:** scheduled,
  CL28. **Source:** AU6 (std and back-end surveys).

### TD-S32. `bufio.read_until`'s line limit is off by one from its doc

- **Where:** `std/bufio/bufio.w:36` ("A line is at most len(buf) bytes
  long") and 129–147.
- **Problem.** With a 16-byte buffer (reproduced): a 15-byte line with
  LF is read; a 16-byte line with LF is `LimitExceeded`; a 16-byte last
  line without LF is `LimitExceeded` too, though the last piece "need not
  end with delim": `fill` refuses a full buffer before it sees the end.
- **Fix.** State "a line and its delimiter fit in `len(buf)`" (the
  function is untested, TD-S25; add the test).
- **Size:** S. **Risk:** none. **Confidence:** high. **Status:**
  scheduled, CL26. **Source:** AU6.

### TD-S33. Small std inconsistencies

- **Where and fix:**
  - `std/proc/proc.w:17` imports `fmt` and never uses it (since `show`
    moved to `core.show_proc`): delete the line. The only unused import
    in std outside `rt`.
  - `std/fs/fs.w:42` and `std/proc/proc.w:43` declare `Writer ::
    core.Writer` without `pub`, though `fs.show` and `proc.show` take a
    `*Writer`; the 14 other modules with a `Writer` in their API make it
    pub (STYLE §2): make both pub, and add them to the spec blocks.
  - `std/ast/ast.w:443–445`: `SyntaxError` with `ParseDetail {offset,
    message}` has no formatter, so `errors.show` writes `syntax error
    .{offset = 3, message = "…"}`: tag it with a `show` ("byte N:
    MESSAGE"). (Whether `SyntaxError` and `cli.InvalidValue`,
    `cli.w:23`, should be `core.InvalidData`, STYLE §5, is a judgement;
    nothing branches on them.)
  - `errors.ShownBy`/`shown_by` (`errors.w:44, 53`) re-export
    `core.ShownBy`/`shown_by` (`core.w:39, 45`), as STYLE §2 asks, but
    spec §18.4 lists both pairs (2407–2408, 2423–2424): list them once.
  - `std/STYLE.md` "Exceptions" lists the modules with compiler-supplied
    bodies (raw, ast, lint, prof, rt) but not `std/rt/value` (`words`,
    `names`, `trace_block`, `trace_site`), and not that `std/raw` itself
    writes `#tag supplied` (spec `std.src.supplied` says so).
- **Size:** S, about −10 lines. **Risk:** none (one message changes).
  **Confidence:** high (each read or grepped; the unused import by a
  scripted scan). **Status:** scheduled, CL16. **Source:** AU6.

## B: build and tests

### TD-B5. IR dumps have one golden line

- **Where:** `ir/dump.w` (412 lines, `dump_ins` about 215). ER3 added
  `compiler/tests/golden/dump_cond.w`, whose transcript checks one line of
  `w1 dump-ir … | grep requires`; `tools/asmdiff.py` and `trace_gate.sh`
  read `dump-ir --target`, so the format now has users (TD-B13).
- **Fix.** A golden of one whole small function's dump (and one with
  `--target=linux-aarch64`'s offsets, if TD-B13 keeps the gate), or call
  `dump-ir` a debugging aid in compiler/README and ir.md §6 (TD-L24).
- **Size:** S. **Risk:** none. **Status:** scheduled, CL29. **Source:**
  first audit (A7); AU6 (edited down).

### TD-B11. Every check's stamp depends on files no check reads

- **Where:** `Makefile:129` (`W1_DEPS := find compiler … -type f`), `:133`
  (`CONF_DEPS := find tests -type f`), `:135` (`TOOL_DEPS :=
  $(wildcard tools/*.sh)`), `:139` (`W1_IN`), `:288` (`BOOT_GEN_IN`); also
  `STD_DEPS` (`find std -type f`: std/README and STYLE.md too, unless
  a check reads them; check stddoc first).
- **Problem.** An edit of `compiler/README.md`, `compiler/SPEC-GAPS.md`,
  `tests/conformance/README.md`, or of a tool no check runs
  (`tools/trace_gate.sh`, `defcheck_corpus.sh`), makes every stamp stale,
  so the next `make check-all` (about 2 CPU hours on the reference
  machine) reruns everything, the bootstrap configurations included.
- **Fix.** `W1_DEPS` and `CONF_DEPS` without `*.md`; `TOOL_DEPS` as the
  tools the checks run (lib.sh, slot.sh, cc_cached.sh, std_test.sh,
  std_test_modules.sh, transcripts.sh, rule_ids.sh, coverage.sh,
  std_docs.sh).
- **Size:** S (about 3 lines changed). **Risk:** low (a missed dependency
  gives a stale stamp; `make check-clean` resets). **Confidence:** high
  (the Makefile read). **Status:** scheduled, CL29. **Source:** AU6.

### TD-B12. `bootstrap-fresh` repeats `boot-fixpoint`

- **Where:** `bootstrap/check_fresh.sh` (18 lines); `Makefile:322–327`
  and `337–338`; the Makefile header (28–29, 62); `bootstrap/gen.sh:16–27`
  (the sha256 of the sources in the header); compiler/README "The
  bootstrap".
- **Problem.** `boot-fixpoint` checks that `build/bin/w1` (from
  `bootstrap/w1.c`) translates the current sources into
  `bootstrap/w1.c`'s body. If it does, `compiler/build/w1` is the same
  program, so `check_fresh.sh`'s regeneration can differ only in the
  header's hash of the sources. The second check adds one failure mode:
  a comment-only edit of any `.w` file fails `make check` until the
  100 k-line file is regenerated to change one hash line.
- **Fix.** Drop the hash from the header (it is informational) and delete
  `check_fresh.sh` and the `bootstrap-fresh` check and target; or keep
  the hash and let `boot-fixpoint` compare the whole file. Update the
  header and the READMEs.
- **Size:** S, about −40 lines and one check. **Risk:** low (the lost
  case, a C compiler that miscompiles `w1.c` at one flag set only, is
  covered by `boot-c89only` and `boot-asan`). **Confidence:** medium–high
  (reasoned from the scripts, not run). **Status:** scheduled, CL29.
  **Source:** AU6.

### TD-B13. ER3's gate tools are run by no check; one-off scripts

- **Where:** `tools/asmdiff.py` (353 lines), `tools/trace_gate.sh` (32),
  `tools/pmu_count.c` (39): referenced only by design.md decision 91
  (`design.md:661–677`), TD-C41 and comments in
  `tests/conformance/10-errors/trace_gate_jumps.w`, `trace_gate_split.w`
  and `trace_continue.w`. `tools/defcheck_corpus.sh` (120 lines) serves
  ctfn M2a and M2b only.
- **Problem.** Neither Makefile runs them. `asmdiff.py` parses `objdump`
  output against today's aarch64 code shape, so it breaks silently with
  the next code-generator change; `pmu_count.c` was a one-off whose
  result is recorded in decision 91; the `trace_gate_*` tests are
  fixtures of a w1-specific gate inside a suite that its README calls
  implementation-independent.
- **Fix.** Either a `trace-gate` check in `check-all` (aarch64 hosts with
  python3 and objdump), or delete `asmdiff.py` and `trace_gate.sh`,
  keep the numbers in decision 91 and move the two fixtures to
  `compiler/tests/golden` (or reword their comments to their rule ids).
  Delete `pmu_count.c` either way. Record in TD-C40 (or the ctfn plan)
  that M2b deletes `defcheck_corpus.sh` after its last run (TD-C40 is
  M2b's to edit). Update TD-C41 with the outcome.
- **Size:** S–M, −40 (pmu_count) to −545 lines (all four). **Risk:** low
  (a manual gate becomes no gate, or an automatic one). **Confidence:**
  high (grep of both Makefiles and every script). **Status:** scheduled,
  CL29; keeping the gate as a check would be a user call (recommended:
  delete, the numbers are recorded). **Source:** AU6.

### TD-B14. `untestable.txt` lists rules the suite tests

- **Where:** `tests/conformance/untestable.txt:43` (`ffi.memory.c`, its
  reason "the #foreign functions … return no C memory" is false:
  `14-memory/c_libc.w` calls `malloc`), `:46` (`std.map.order`, tested by
  `18-library/map_ops.w`), `:42` (`mem.target.frame_pointers`: "native
  targets are [later]", false since milestone 7a; the real reason is that
  frame pointers are not observable).
- **Problem.** `tools/coverage.sh` prints "note: listed as untestable but
  covered by a test: ffi.memory.c, std.map.order", but a note fails
  nothing.
- **Fix.** Delete the two lines, reword the third, and make that note an
  error like coverage.sh's other cross-checks.
- **Size:** S. **Risk:** none. **Confidence:** high (coverage.sh run).
  **Status:** scheduled, CL29. **Source:** AU6.

### TD-B15. The native `#foreign` rejection is a heredoc in `backend_tests.sh`

- **Where:** `compiler/tests/backend_tests.sh:107–126`;
  `untestable.txt:57` points to it.
- **Problem.** It writes a program, greps the message and checks that no
  file is written, only inside `test-native` (aarch64 hosts), though a
  build for `linux-aarch64` needs no aarch64 host; the goldens
  (`tools/transcripts.sh`) exist for w1's own message texts.
- **Fix.** `compiler/tests/golden/foreign_native.w` with a transcript
  (`w1 build --target=linux-aarch64 -o f foreign_native.w`, then `test !
  -e f`); delete the block and repoint `untestable.txt:57`.
- **Size:** S, about −18 lines. **Risk:** low. **Confidence:** medium (a
  non-aarch64 host not tried). **Status:** scheduled, CL29.
  **Source:** AU6.

### TD-B16. The bench scripts repeat one function; `c_bench.sh` is a subset of `native_bench.sh`

- **Where:** `best()` in `compiler/tests/bench.sh:11–19`,
  `c_bench.sh:14–22` and `native_bench.sh:18–26`; `ms()` in
  `interp_bench.sh:9`. `make bench` runs `c_bench.sh`, `make
  bench-native` `native_bench.sh`, which also has the C −O2 column and
  the w1 row.
- **Fix.** `best` in `tools/lib.sh`; drop `c_bench.sh`, with
  `native_bench.sh` skipping its native columns off aarch64
  (`native_host`).
- **Size:** S, about −45 lines. **Risk:** none (benchmarks, not checks).
  **Confidence:** high. **Status:** scheduled, CL29. **Source:** AU6.

### TD-B17. `check-valid` may repeat the conformance run

- **Where:** `compiler/tests/check_valid.sh` (50 lines);
  `compiler/Makefile:19–20, 105–106`; `Makefile:148, 233`;
  compiler/README "Testing".
- **Problem.** It runs `w1 check` on every run, trap, test, instr and
  c-run program of the suite and requires an empty stderr.
  `w1-conformance` already runs each through `w1 run`, `w1 test` or a C
  build and compares stderr exactly, so an error or lint warning fails
  there too. Its header's reason ("since milestone 6c-2 there are no
  temporary X diagnostics either") says its first purpose is gone. What
  is left is the `check` command's own path (test blocks that `run` does
  not check, for example).
- **Fix.** Decide whether check/run parity is worth a walk of the suite
  in every `make check`; if not, delete the script and the target, or
  keep only its `test`-block part.
- **Size:** S, about −60 lines and one check. **Risk:** low–medium.
  **Confidence:** medium (no diverging program tried). **Status:** needs
  decision (in CL29; recommended: delete unless a test that only `check`
  catches is found). **Source:** AU6.

## L: language, spec and documentation

### TD-L4. §18 restates std

- **Where:** `docs/spec.md` §18.4–18.8 (lines 2177–2627): mostly code
  blocks of `pub` signatures with contracts (`std.core.api`: "provide at
  least these declarations"), which are also in `std/*/*.w` with doc
  comments and generated again into `docs/std`. `conf.impl.std` already
  makes the shipped std sources part of conformance. S0 and S1 each
  needed "spec §18 amendments" to keep the copies in step. (AU6
  compared every signature: all in step today, except the [later]
  `mem.Profiling` trio, `fs.temp_dir`'s `*core.Random` vs `*Random`, and
  the named results of `time.date_of`, `from_unix` and `from_unix_ns`.)
- **Fix.** Keep §18.0 (library sources, SG), §18.1–18.3 (entry,
  `System`, capability types), §18.5 `std/raw`, §18.10–18.13 (`ast`,
  `lint`, `prof`, the standard macros), and the semantic rules
  (`std.str.detail`, `core.fs.errors`, `std.map.order`,
  `std.fmt.write_any`, …). Replace the signature blocks with one rule: the
  API of a std module is its `pub` declarations and their contracts, with
  a link to `docs/std`. This also removes the "Tier 0 is normative in
  §18, Tier 1 by the generated reference" split (`std/STYLE.md` §13).
- **Size:** M, about −400 spec lines. **Risk:** low. **Status:**
  scheduled, CL13 (moved rules keep their ids; verify with `rule_ids.sh`
  and `coverage.sh`). **Source:** audit 2 L3.

### TD-L6. The same thing described in several places

- **Where and fix.**
  - The checks: the top `Makefile` header is now the one list and README
    "Testing" points to it; left are compiler/README "Testing"
    (lines 620–695 of per-check detail) and the `compiler/Makefile`
    header (1–65). About −80 lines.
  - The bootstrap is described in design.md §13, decision 60,
    compiler/README "The bootstrap", README "Building" and the Makefile
    header. Keep compiler/README's section and link to it. About −30
    lines.
  - design.md §16.1: see TD-L22 (AU6: delete §16 rather than shorten it).
  - The decision log: decisions 62–63, 73–85, and since AU5 86, 88 and 92
    (2.2–3.6 KB each) (`docs/design.md:620–670`)
    are 2–3 KB paragraphs, mostly of choices made while implementing. Keep the
    decision in one or two sentences; move the implementation notes to
    compiler/README.
  - `docs/std-plan.md` §2 (line 245, about 200 lines) is "to become
    `std/STYLE.md`", which it has: replace it with a pointer.
  - Stale present tense in the decision log (AU5): decision 66
    (`design.md:624`, "the docs and tour"; the Tour is deleted), 78 (7)
    (`:636`, "Tier 1 and stage0 … stay v0") and 80 (8) (`:638`, "stage0
    stays frozen"; stage0 is deleted). stage0's history is told five times
    (`README.md:103–105`, `compiler/README.md:739–745`, `design.md:255`,
    `:432`, `std-plan.md:30`): keep `design.md:432`, point the others at
    it. AU6 adds: `design.md:605` (decision 47: "Both compilers convert …
    stage0 `src/fltparse.c`"), `design.md:523` (cites
    `21-v0/expr_type_info_later`; the directory is `21-later`) and
    `std-plan.md:406` (§2.14: "Until then std uses `#zone`/`#count`"; M7
    removed them), which the std-plan §2 part removes.
- **Size:** M, about −25 KB of prose. **Risk:** none. **Status:**
  scheduled, CL12. **Source:** audit 2 D2.

### TD-L7. Remove `#insert`

- **Where:** spec §24.4 (`macro.insert.operand`), §13.8, E0911,
  `macro.hyg.hidden`'s numbering, `lex.directive.known`; std/ast's
  `Node.insert` (`std/ast/ast.w:73`) and its cases in `std/lint/lint.w`
  (60, 67, 229, 250, 375); in the compiler `InsertDecl`, the
  `#insert` operand, `check/macro.w write_inv_name` and `simple_call`,
  `unparen`/`expansion` in lowering. Used only by its own tests (11 files
  in `tests/conformance`); no use in std or the tutorial.
- **Fix.** `@f(...)` with a function that returns `code` or `(code,
  Error(D))` covers it: `#insert ast.parse_list("…")` is
  `@ast.parse_list("…")`. Remove it and increment `ast.VERSION`
  (5 since LX's case tags, `std/ast/ast.w:19`, so this makes it 6).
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
  `check/call.w`, `lower/lexpr.w`, and since ER3 `lower/ltrace.w`.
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
  - The E05xx heading (`docs/spec.md:3484`) still says
    "instrumentation".
- **Fix.** One materialisability rule with a where-table (codes kept);
  fix the E05xx heading. Merging codes is a normative change with test
  relabelling; decision 65 did not adopt the first audit's D6 ("low
  value"), so it needs the user again.
- **Size:** S, about −10 spec lines. **Risk:** low. **Status:** the rule and the heading scheduled, CL17; the code merges declined (user, 2027-01-01: the specific codes stay). **Source:** audit 3 L5/L6; first audit D6.

### TD-L12. §15 "task blocks" clash with decision 81's tasks

- **Where:** spec §15.1–15.4 (`docs/spec.md:1744–1806`): `parallel`, `reduce`
  and `worker` reserve 3 keywords and 10 codes (E0550–E0559) for a
  surface no milestone schedules. "Task block" also appears at spec
  27, 333, 1742, 1787, 3323 and 3382, and design.md 10, 341, 351, 440,
  508, 589; `docs/std-plan.md:101` (the `thread` row) and S6's "needs"
  column (865) still plan the task-block and worker API.
  `[par.longlived]` (spec 1742) still says long-lived concurrency "is to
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
  calls: `parse/parse.w:713` and `997`, `parse/expr.w:294` and `304`;
  the file's first one is recorded in the `later` field
  (`parse/parse.w:40`, set at 259).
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

### TD-L20. `docs/std-plan.md` describes the finished S0–S2 work wrongly

- **Where:** the `fmt` row (`docs/std-plan.md:92`: `pad(v, width)`, it is
  `pad(width, v)`; `pad_left`, `bytes_hex` and `custom(to_any(&v)…)` do
  not exist as written); `:389` (`write_any` recognises `fmt.Hex`,
  `fmt.Pad`, …; since CL11 one type, `Wrapped`); `:106` (`log.err(&lg)` as
  the first-error getter; `log.err` logs at the error level; now `:118`);
  `:120` (`mem_fs`, `fixed_random`; the code has `mem_files`, …); the
  `diag` row (`:95`, `collector_free` aliases, gone).
- **Problem.** The roadmap's rule: no document may contradict the code.
  TD-L6 covers only std-plan §2.
- **Fix.** Collapse the rows and §2.12 bullets of the landed S0–S2 to
  "done; see `docs/std`"; keep S3 and later.
- **Size:** S–M, about −60 lines. **Risk:** none. **Status:** CL12 (with
  TD-L6's std-plan part). **Source:** AU5.

### TD-L21. `compiler/SPEC-GAPS.md` is a closed index

- **Where:** `compiler/SPEC-GAPS.md`: every gap is resolved and the file
  says the full entries are in git history; its last paragraph is about
  stage0. Referenced by `compiler/README.md:9`, `docs/ir.md:480` (G27),
  `lex/lex.w:20`, `parse/expr.w:416`, `lower/lower.w:320` (G26) and
  `check/generic.w:1134` (G30); and (AU6) design.md decisions 47–59
  (`design.md:605–617`) cite about 20 gap numbers (G15–G17, G19, G20,
  G22, G24, G28–G37). Not in the roadmap's table of planning
  documents.
- **Fix.** Point the references at the rule ids the index gives (the
  decisions' "Gnn" may stay as plain labels), then
  delete the file (SG retired `docs/plans/spec-gaps.md` the same way).
- **Size:** S, about −60 lines. **Risk:** none. **Status:** CL12.
  **Source:** AU5.

### TD-L22. `docs/macros-decision.md` and design.md §16: documents no milestone reads

- **Where:** `docs/macros-decision.md` (1306 lines); `docs/design.md:498–554`
  (§16, whose note says "CL12 retires this section"); references in
  `docs/roadmap.md` (the table and entry M5/M6), `spec.md:3136`,
  `design.md:245, 621`, `std-plan.md:272, 392, 419, 423, 637`,
  `README.md:36` and `compiler/README.md:744`.
- **Problem.** macros-decision.md still opens with "Status: proposal …
  Nothing here is implemented"; M0–M4 and M7 are done and spec §24 is
  normative. It describes stage0 parsing the syntax, `#zone` as current
  and a `23-instr/` directory that does not exist. The roadmap retires it
  with M6, but M6's scope is one paragraph of design.md §16.1 and M5's
  about six lines, so no milestone reads the 1 300 lines. And §16 is to
  be retired by CL12, before M5/M6, whose roadmap entry points to "scope
  in design.md §16.1": the pointer would dangle.
- **Fix.** Move M5's and M6's scope (about 10 lines) into their roadmap
  entry; delete design.md §16 (decisions 63 and 73–79 record M0–M7);
  delete macros-decision.md, with a 3–5 line pointer in design.md §8a to
  the rejected alternatives "in git history"; fix the references and the
  roadmap's table. If the user wants the rationale and the language
  comparisons kept in the tree, move those parts to design.md §8a
  instead.
- **Size:** L in lines (about −1 350 doc lines), S in work. **Risk:** none
  (docs). **Confidence:** high (every reference grepped). **Status:**
  needs decision (it retires an approved design record before M6, the
  point the roadmap names; recommended: delete), then CL12. **Source:**
  AU6.

### TD-L23. The ctfn plan keeps what M0 and M1 landed, and cites machine-local rules

- **Where:** `docs/plans/ct-functions.md:152–340` (§3.2, §3.3), `:738–884`
  (§5.1 M0, §5.2 M1), `:885–956` (§5.3 M2a, whose record is TD-C40);
  `:10`, `:733` (`~/.local/share/wlang-designs/ctfn/…`, a directory in
  one user's home); `:19–21`, `:726`, `:899`, `:1185` ("This machine's
  rules apply throughout (`CLAUDE.local.md`)", "under the lock"); the
  same wording in `docs/plans/c-shim-unit.md:73`,
  `docs/plans/debugger.md:647`, `tools/defcheck_corpus.sh:12` and TD-C40.
- **Problem.** The plan's own rule is that each milestone moves its part
  of §3 into the spec; all 14 rule ids of §3.2–3.3 are in the spec, yet
  the text stays, a second copy. The machine's rules are meant to stay
  out of tracked files, and the design files the plan points to exist on
  one machine only. (`:1185` also says the corpus script is "+20" lines;
  it has 120.)
- **Fix.** Delete §3.2, §3.3, §5.1 and §5.2 (diff them against the spec
  first: some "(changed)" notes may not have moved word for word); cut
  §5.3 to a pointer to TD-C40; say "a full-suite run" instead of the
  lock and `CLAUDE.local.md`; drop the `~/.local` paths or commit what
  is needed of the design.
- **Size:** M, about −400 lines. **Risk:** low. **Confidence:** high for
  the ids and the references, medium that the prose landed verbatim.
  **Status:** scheduled with the ctfn milestones (M2b, which is editing
  the plan and TD-C40, or the next to touch it; each later milestone
  deletes its own sections); the machine-local sentences in the first
  commit that touches those files. **Source:** AU6.

### TD-L24. `docs/ir.md` does not match the code

- **Where and fix:**
  - §1: "the native fast tier allocates one stack slot per register";
    native uses linear scan (`native/ra.w`; §9 of the same file).
  - §7.2 (about 541–543): 64-bit integers as `unsigned long`,
    `-DW_EMULATE_I64` "tested by `make test-emul`" and the `u64` module
    describe the old C interpreter; the interpreter is W code and the
    target is `test-c-emul` (about the C target); "never recurses in C"
    should say "in the host". "XIns: … five 32-bit operands": it has seven
    (a–f and t, `interp/prep.w:32`).
  - §7.4: stdio, `fopen`/`fread` and `clock_gettime` for `System`; the
    interpreter forwards to the compiler's own `System`
    (`interp/host.w:1–7`).
  - §6 (480): "w1's has no tests": `dump_cond` (TD-B5), and
    `tools/asmdiff.py` reads `dump-ir --target`.
  - §3: the flags list lacks `IRF_STD`, `IRF_FOREIGN`, `IRF_BUSY`,
    `IRF_CALL` and `IRF_NOTRACE`; the `Module` block lacks `tid_type` and
    `keys`; `RELOC_POISON_FN` and §4.4's `inserti` go with TD-C45.
  - §4.7: the intrinsic list lacks `code` and `value_fmt`.
- **Size:** S (docs). **Risk:** none. **Confidence:** high (each checked
  against the code). **Status:** scheduled, CL27 (with TD-C45, which edits
  the same sections). **Source:** AU6.

### TD-L25. Rule ids cited in prose that do not exist; the README's tools row

- **Where:** `docs/native-aarch64.md:335` cites `entry.main.exit` (the
  rule is `entry.main.run`, spec about 1989);
  `tests/conformance/12-generics/term_missing_per_inst.w:6` cites
  `generic.def.select`, a rule of the ctfn plan (§3.5) not yet in the
  spec (M2b may add it); `README.md:46`'s row for `tools/` omits
  `transcripts.sh`, `slot.sh`, `unicode_tables.py` and the ER3 and ctfn
  tools.
- **Problem.** `tools/coverage.sh` checks only the `rules:` headers of
  tests, so ids in prose and comments are never checked.
- **Fix.** Correct them (the README row after TD-B13 decides which tools
  stay). Optional: let `rule-ids` grep backticked `area.rule` tokens in
  `docs/*.md` (minus plans) and test comments, with an allow-list for std
  names such as `mem.make`.
- **Size:** S. **Risk:** none. **Confidence:** high (every cited token
  compared with `rule_ids.sh`'s list). **Status:** scheduled, CL12.
  **Source:** AU6.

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
- AU6 checked and found clean: `docs/std` is what `tools/stddoc`
  writes; no Tier 0 module imports a Tier 1 module; no unused private
  declaration in std outside `rt`; std/README's tables match the modules;
  coverage is complete (every testable rule and code has a test, no test
  names an unknown rule); conformance tests that look identical differ in
  kind or flags on purpose; `tests/conformance/lib.sh` and `tools/lib.sh`
  do not overlap; `make std-test` overlaps `test-c`/`test-native` but the
  tutorial cites it.
- `limit.nest.depth` is over-specified for a limit no real program
  approaches, but pinned by tests and harmless.
