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
  C24, S21, B8, L18.
- **Fields.** Each item gives its area (the letter), **where** (locations,
  as of `main` 2027-01-01; compiler paths are relative to
  `compiler/src`; line numbers drift, names do not), the
  **problem**, the **fix** (the simpler design), **size** (S, M, L, with
  lines saved where known), **risk**, **status** and **source** (which
  audit found it). **Status** is one of: *scheduled* (with its
  milestone), *unscheduled*, *needs decision* (the user must decide before
  anyone works on it), *approved* (decided, with the date).

## Ranking

Value over cost and risk, as ranked by AU4 (2027-01-01); the next survey
re-ranks. Bugs first, then the cheap removals and the duplicates with the
most lines behind them. The last rows are the large or optional items.
CL7 and CL10 were in progress when AU4 ran.

| # | id | item | size | risk | status |
|---|---|---|---|---|---|
| 1 | TD-L7 | remove `#insert` | S–M | low | CL17 |
| 2 | TD-S1 | `std/diag`'s write-only `Collector` | S | low | CL16 |
| 3 | TD-L9 | drop `static_count`/`static_at` | S | none | CL17 |
| 4 | TD-C12 | 17 system headers → 228-name `HEADER_FUNCS` | S–M | low–med | CL18 |
| 5 | TD-S4 | six `Detail {offset}` types, five copies of `show` | S | low | CL16 |
| 6 | TD-B7 | three duplicate compile-error tests | S | none | CL18 |
| 7 | TD-B1 | two transcript runners | S | none | CL18 |
| 8 | TD-B2 | `tests/std`: a fourth test kind with its own runner | S | low | CL18 |
| 9 | TD-C11 | parallel enum/name tables, hand-numbered constants | M | low | CL19 (constants), M6 (names) |
| 10 | TD-L10 | `#run e` as an unnamed constant | S | none | CL17 |
| 11 | TD-L11 | one materialisability rule; the E05xx heading | S | low | CL17 (codes stay) |
| 12 | TD-C13 | `syn.decode`/`make`: hand mapping between two tree shapes | M | medium | CL20 |
| 13 | TD-S5, S6 | std written as if it could not import | S | low | CL16 |
| 14 | TD-L8, L12, L13 | decisions and naming (decided 2027-01-01) | — | — | CL17 |
| 15 | TD-C23 | the command line: flag facts in three lists; two small bugs | S | low | CL20 |
| 16 | TD-B8 | test-script plumbing written several times | S | low | CL18 |
| 17 | TD-B3 | a stale `build/bin/w1` gives false errors | S | none | CL18 |
| 18 | TD-C21 | the generated C without GNU C is not warning-clean | S | none | CL18 |
| 19 | TD-S15 | one value-formatting rule (enum names, aggregates) | M | low | approved; CL22 |
| 20 | TD-S17 | traps inside std have no user location | S–M | low | approved; CL22 (C cost to decide) |
| 21 | TD-L6 | the same thing described in several places | M | none | CL12 |
| 22 | TD-L4 | §18 restates std | M | low | CL13 |
| 23 | TD-C17 | the interpreter is a separate runtime (spike) | L | medium | CL14 |
| 24 | TD-C18, S16, B5 | small leftovers | S | low | CL21 |
| 25 | TD-C15, C16 | opportunistic | S–M | low | C16 in CL20; C15 unscheduled |
| 26 | TD-L14, L16, L17 | optional language changes | S–M | medium | L14 CL17; L16, L17 need decision |
| 27 | TD-S21 | a failed flush of `stdout` at exit is lost | S | low | approved; to schedule |
| 28 | TD-C25 | a local constant holding a `type` crashes the lowerer (bug) | S | low | with the compile-time functions milestone |

## C: compiler

### TD-C11. Parallel enum/name tables and hand-numbered constants

- **Where:**

  | table | parallel to | derivable by |
  |---|---|---|
  | `check/check.w:126 BUILTIN_NAMES` [38] | `enum B` | `@enums.to_string` |
  | `ir/ir.w:43 OP_NAMES` [68] | `enum Op` (`switch_`, `cast_` need a name tag) | same + tag |
  | `ir/ir.w INTRIN_NAMES` [41] (the IR dump) | `enum Intrin` | same |
  | `backend/backend.w:177 RT_NAMES` [36] + the `RT_*` int constants | nothing (ints) | make it an enum first |
  | `backend/backend.w:187` `INFO_*` (28 ints, one "unused" hole) | `std/rt` reads the same offsets | an enum shared by both |
  | `syn.V` + `ROLES` [71] (`syn/syn.w:568`) | std/ast `Node`'s variant order | TD-C13 |
  | `ast/dump.w:91 FLAG_NAMES` [16], `167 LABELS` [78] (CL8, ER2) | flag bits; `ast.Kind` | same; for now a check `len(LABELS) == len(ast.SHAPES)` |

- **Fix.** Now, without macros: turn the hand-numbered int families
  (`RT_*`, `INFO_*`; CL10 made the enum `syn.Op` of `OP_*` and `L_*`)
  into enums, which removes about 100 numbered lines and the off-by-one
  risk. The name arrays follow with M6
  ("generated keyword tables"). Names with a trailing `_` need a tag or an
  exception.
- **Size:** M, about −150 lines. **Risk:** low. **Status:** scheduled:
  the enums in CL19, the name arrays in M6. **Source:** audit 3 C8.

### TD-C12. The generated C includes 17 system headers, which forces a 228-name list

- **Where:** `std/rt/c/head.h:17–34` includes stddef, stdio, stdlib,
  string, limits, float, math, setjmp, time, errno, sys/types, sys/stat,
  dirent, sys/resource, sys/wait, fcntl and unistd into every program;
  `cgen/cgen.w:771 HEADER_FUNCS` (228 names) and `header_declared`
  (`cgen.w:764`) exist only so that a `#foreign` declaration does not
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
  the output shape first. **Status:** scheduled, CL18 (after CL10's
  TD-C8 moves the shim). **Source:** audit 3 C6; AU4 (after CL6c).

### TD-C13. `syn.decode` and `syn.make`: hand mappings between two tree shapes; large functions

- **Where:** the internal `ast.Kind` (78 kinds) + `ast.SHAPES`
  (`ast/ast.w:136`); std/ast's `Node` mirrored as `syn.V` (71) + `ROLES`
  (`syn/syn.w:568`). `syn/syn.w:624 decode` (253 lines) and `syn/syn.w:1095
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
  `check/check.w:357 Checker` (about 112 lines of fields); the `Error(D)`
  case in `call()` (`check/call.w:38`) checks `n != c.detail_node ||
  c.file != c.detail_file`.
- **Problem.** Context passed to deep calls through fields is fragile.
- **Fix.** Pass it as parameters; broad, so only when touching those
  paths.
- **Size:** M. **Risk:** low. **Status:** unscheduled (opportunistic).
  **Source:** audit 3 C11.

### TD-C16. `driver` dispatches on `o.cmd` strings

- **Where:** `driver/driver.w`: 14 comparisons `o.cmd == "build"`,
  `"check"`, `"expand"`, … (12 `==`, 2 `!=`); `main.w` has 11 more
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

- **Where:** `interp/intrin.w:182 FOREIGN_NAMES` (`strlen`, `memcpy`,
  `memset`, `puts`, `putchar`, `abs`; `docs/ir.md:469`).
- **Problem.** It exists only so that a few tests run under `w run`.
- **Fix.** Make `w run` of a `#foreign` program build through the C target
  when a C compiler is available, and drop the table; or keep it and
  accept the cost.
- **Size:** S. **Risk:** low (`build.driver.run_foreign`). **Status:**
  scheduled, CL21. **Source:** first audit (appendix), still open at
  audit 2.

### TD-C21. The generated C without GNU C is not warning-clean

- **Where:** `compiler/rt/head.h:37–60`: without `__GNUC__`/`__clang__`,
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

- **Where:** `main.w`: what a flag is lives in `takes_value` (38),
  `flag_for` (68) and the `if name == …` chain (118–190); `flag_name`
  (46–51) repeats the `=` split at 88–96. Two small bugs there:
  `--depth` is parsed without an overflow guard (182–183; `--ct-steps`,
  159–168, has one), so a long digit string traps w1; and
  `driver/driver.w:102–106` exits with 2 (usage) for every
  `load.find_root` error, also for I/O errors such as permission denied.
- **Fix.** One table of rows `{name, takes_value, commands}` driving all
  three, one `split_flag`, one saturating `parse_count` for both numeric
  flags; exit 2 only for `NoFiles`, `NotFound` and `NotDirectory` (the set
  `load.find_module` tests). With TD-C16 (the `Cmd` enum).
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
- **Size:** S. **Risk:** low. **Status:** bug; unscheduled (with the compile-time functions milestone). **Source:** review of the compile-time functions design, round 2 (2027-01-01).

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

- **Where:** `Detail :: struct { offset: int }` in `std/bin/bin.w:155`,
  `std/path/path.w:169`, `std/encoding/base64/base64.w:42`,
  `std/encoding/hex/hex.w:22` and `std/str/str.w:23`, and in
  `std/encoding/utf16/utf16.w:18` as `index`. Five `show`s repeat a
  9-line decimal loop (`bin.w:163`, `path.w:177`, `hex.w:30`,
  `base64.w:50`, `utf16.w:26`).
- **Problem.** Their prefixes are inconsistent ("byte N", "hex: byte N",
  "varint at N", …; STYLE §5). `fs.op_name` and `proc.show` hand-write
  `@enums.to_string` (`fs.w:321`, `proc.w:129`). (`cli.Detail`,
  `std/cli/cli.w:36`, has another shape and stays.)
- **Fix.** One `str.show_at(w, err, what, n)`; generate the op names.
- **Size:** S, about −60 lines. **Risk:** low (visible message text; the
  goldens change). **Status:** scheduled, CL16. **Source:** audit 3 S4.

### TD-S5. `std/fs` is written as if it could not import

- **Where:** `std/fs/fs.w`: `read_all` does raw
  `alloc`/`make_slice`/`free` where `mem.make` would do (lines
  127–137, 171, 340); hand-written path joins (245–247, 273–281);
  hand-formatted hex (`HEX`, 295); `r.fill(r.data, …)` called directly
  (270), against STYLE §4, as are the `w.write_str(w.data, …)`-style
  calls in `std/log`, `cli`, `time` and `proc` (29 calls; 78 in all of
  std outside tests, most of the rest in the `show` functions of TD-S4).
- **Fix.** `mem.make`; `str.join` (not `path.join`, which cleans);
  `fmt`/`hex` for hex; the wrapper functions for readers and writers.
- **Size:** S, about −30 lines and 6 `unsafe` blocks fewer. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S5.

### TD-S6. Directory listings are sorted twice, both in quadratic time

- **Where:** `std/rt/sys.w:296–305` and `std/testing/testing.w:381–390`.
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
  Scheduled as CL22; ER1's `errors.show` falls back to it.
- **Size:** M, about +200 compiler and +80 std lines; one spec rule
  instead of two. **Risk:** low; `.out` goldens and tutorial transcripts
  change. **Status:** approved; scheduled, CL22.
  **Source:** audit 2 L2.

### TD-S16. `str.Builder`'s growth code duplicates `list.List(u8)`

- **Where:** `std/str/str.w:247–268` (`reserve`, `append_raw`; the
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
  needs the C-cost decision; scheduled, CL22.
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
  2027-01-01 (user: the standard practice); unscheduled (AU5 schedules it).
  **Source:** CL11.

## B: build and tests

### TD-B1. Two transcript runners

- **Where:** `compiler/tests/golden.sh` (its runner, lines 41–67) is a
  copy of `docs/tutorial/check.sh:60 run_transcript` (it says "as in
  docs/tutorial", line 10), and both have the "every program is named by
  a transcript" loop (`golden.sh:70`, `check.sh:97`).
- **Fix.** `tools/transcripts.sh DIR [--update]` holds the runner and the
  "every example is named" check; the tutorial adds its Markdown-block
  check on top; golden becomes a one-line call.
- **Size:** S, about −70 lines. **Risk:** none. **Status:** scheduled,
  CL18. **Source:** audit 3 B1.

### TD-B2. `tests/std`: a fourth test kind, its own runner, three stamps

- **Where:** `tests/std/os/{clock,fs,proc,random}.w` and
  `tests/std/time/dates.w` with `.stdout` files; `tools/std_os_test.sh`;
  the `std-os-{interp,c,native}` stamps in `Makefile` (lines 246–248).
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

- **Where:** `ir/dump.w` (351 lines, `dump_ins` about 196) is untested;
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
  - `CC ?= gcc` (`compiler/Makefile:71`) and `CC ?= cc` (`Makefile:281`)
    never take effect (make defines `CC`), so compiler/Makefile's header
    "CC (default gcc)" is wrong; the scripts default to `gcc`, `run.sh` to
    `cc`. One default, stated once.
  - `compiler/Makefile:159 bootstrap-fresh` duplicates the top level's
    stamp, and `Makefile:334 bootstrap-check-%` is undocumented: delete
    or document them.
  - `docs/tutorial/check.sh:101`, "every example is run", matches a
    substring (`sum.w` would count as run by `checksum.w`): `grep -qwF`.
- **Size:** S, about −50 lines. **Risk:** low. **Status:** scheduled,
  CL18 (with TD-B1 and TD-B2). **Source:** AU4.

## L: language, spec and documentation

### TD-L4. §18 restates std

- **Where:** `docs/spec.md` §18.4–18.8 (lines 2024–2434): mostly code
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
    (lines 527–604 of per-check detail) and the `compiler/Makefile`
    header (1–66). About −80 lines.
  - The bootstrap is described in design.md §13, decision 60,
    compiler/README "The bootstrap", README "Building" and the Makefile
    header. Keep compiler/README's section and link to it. About −30
    lines.
  - design.md §16.1 (`docs/design.md:512`): M0–M4 (and M7) are done but
    keep full "Scope/Tests" lists, which duplicate decisions 73–77 and the
    tests. One line per finished milestone with its decision number.
  - The decision log: decisions 62–63 and 73–84 (`docs/design.md:620–642`)
    are 2–3 KB paragraphs, mostly of choices made while implementing. Keep the
    decision in one or two sentences; move the implementation notes to
    compiler/README.
  - `docs/std-plan.md` §2 (line 245, about 200 lines) is "to become
    `std/STYLE.md`", which it has: replace it with a pointer.
- **Size:** M, about −25 KB of prose. **Risk:** none. **Status:**
  scheduled, CL12. **Source:** audit 2 D2.

### TD-L7. Remove `#insert`

- **Where:** spec §24.4 (`macro.insert.operand`), §13.8, E0911,
  `macro.hyg.hidden`'s numbering, `lex.directive.known`; std/ast's
  `Node.insert` (`std/ast/ast.w:72`) and its cases in `std/lint/lint.w`
  (57, 64, 202, 223); in the compiler `InsertDecl`, the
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
  (The `ct_whole` trap site kind, `ir/ir.w:118`, stays: `type_id` uses it
  too.)
- **Fix.** Remove them from the spec, the checker and lowering.
- **Size:** S, about −40 impl and −8 spec lines. **Risk:** none.
  **Status:** approved 2027-01-01 (user), CL17. **Source:** audit 3 L3.

### TD-L10. Define `#run e` as an unnamed constant

- **Problem.** Constant initialisers are already evaluated at compile
  time; five `ct.*` rules carry a "for `#run`, its operand" special case.
  `CRC32_TABLE :: #run …` (`std/hash/hash.w:34`) shows the redundant form
  is common.
- **Fix.** State `#run e` as an unnamed constant initialised by `e` and
  drop the special cases.
- **Size:** S, about −6 spec lines. **Risk:** none (no semantic change).
  **Status:** scheduled, CL17. **Source:** audit 3 L4.

### TD-L11. One materialisability rule; duplicate diagnostic codes

- **Problem.**
  - Materialisability is stated four times, with two wordings:
    `decl.const.no_refs` E0327, `ct.materialise.refs` E0906,
    `decl.tag.value` E0912, `generic.param.ct_type` E0813.
  - Codes that differ only by sub-reason: "condition not bool" is E0503,
    E0601 and E0609; misplaced `import`/`error` is E0316, E0317, E0321 vs
    E0325; the first audit's D6 also listed E0441–E0444, E0602–E0604,
    E0508/E0510 and E0474/E0475.
  - The E05xx heading (`docs/spec.md:3909`) still says
    "instrumentation".
- **Fix.** One materialisability rule with a where-table (codes kept);
  fix the E05xx heading. Merging codes is a normative change with test
  relabelling; decision 65 did not adopt the first audit's D6 ("low
  value"), so it needs the user again.
- **Size:** S, about −10 spec lines. **Risk:** low. **Status:** the rule and the heading scheduled, CL17; the code merges declined (user, 2027-01-01: the specific codes stay). **Source:** audit 3 L5/L6; first audit D6.

### TD-L12. §15 "task blocks" clash with decision 81's tasks

- **Where:** spec §15.1–15.4 (`docs/spec.md:1605`): `parallel`, `reduce`
  and `worker` reserve 3 keywords and 10 codes (E0550–E0559) for a
  surface no milestone schedules. "Task block" also appears at spec
  27, 332 and 3746, and design.md 10, 341, 351, 440, 508, 589.
  `[par.longlived]` (spec 1607) still says long-lived concurrency "is to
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
- `limit.nest.depth` is over-specified for a limit no real program
  approaches, but pinned by tests and harmless.
