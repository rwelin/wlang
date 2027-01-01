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
  - **C**: compiler (`compiler/src`, the C shim `compiler/rt`);
  - **S**: runtime and std (`std/`, `std/rt`);
  - **B**: build and tests (Makefiles, `tools/`, `tests/`, the check
    scripts);
  - **L**: language, spec and documentation (`docs/`, READMEs).

  Give a new item the next number of its area. Highest ids used so far:
  C24, S20, B8, L18.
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
| 1 | TD-S19 | `fs.remove_all` follows symbolic links (data loss) | S | low | CL11 |
| 2 | TD-S18 | leaks and a dropped error on std's failure paths | S | none | CL11 |
| 3 | TD-C2 | compiler-provided generics typed by ordinary inference | M | low–med | CL10 |
| 4 | TD-C20 | the unreachable `build --lib` C library mode | S | none | CL15 (approved) |
| 5 | TD-C3 | eleven hand-written sorts in the compiler → `std/sort` | S | low | CL15 |
| 6 | TD-L7 | remove `#insert` | S–M | low | CL17 |
| 7 | TD-S1 | `std/diag`'s write-only `Collector` | S | low | CL16 |
| 8 | TD-L9 | drop `static_count`/`static_at` | S | none | CL17 |
| 9 | TD-C4 | duplicated printers from MX | S | none | CL15 |
| 10 | TD-C5 | site texts twice; site-table stride in three places | S | low | CL15 |
| 11 | TD-S3 | `raw.init_header`: an intrinsic with no caller | S | none | CL10 |
| 12 | TD-C12 | 17 system headers → 228-name `HEADER_FUNCS` | S–M | low–med | CL18 |
| 13 | TD-S20 | forwarding sites that can use `else return` | S | none | CL11 (std, tutorial), CL15 (compiler) |
| 14 | TD-S4 | six `Detail {offset}` types, five copies of `show` | S | low | CL16 |
| 15 | TD-C10 | `ValueHook`/`LintQ`: a 4-layer RPC for 14 lint queries | M | low–med | CL10 |
| 16 | TD-B7 | three duplicate compile-error tests | S | none | CL18 |
| 17 | TD-C24 | small copies in the compiler (byte appends, union tag type) | S | none | CL15 |
| 18 | TD-C22 | `else_return` repeats three checks of `return` | S | none | CL15 |
| 19 | TD-B1 | two transcript runners | S | none | CL18 |
| 20 | TD-B2 | `tests/std`: a fourth test kind with its own runner | S | low | CL18 |
| 21 | TD-C11 | parallel enum/name tables, hand-numbered constants | M | low | CL19 (constants), M6 (names) |
| 22 | TD-L10 | `#run e` as an unnamed constant | S | none | CL17 |
| 23 | TD-L11 | one materialisability rule; the E05xx heading | S | low | CL17 (codes stay) |
| 24 | TD-L18 | stale statements in the docs | S | none | CL15 |
| 25 | TD-C13 | `syn.decode`/`make`: hand mapping between two tree shapes | M | medium | CL20 |
| 26 | TD-S2, S5, S6, S10 | std written as if it could not import | S | low | CL11 (S2, S10), CL16 (S5, S6) |
| 27 | TD-C14 | dead functions | S | none | CL15 |
| 28 | TD-C19 | runtime-only instantiations found by their first site (latent) | S | low | CL15 |
| 29 | TD-L8, L12, L13, S8, S9 | decisions and naming (decided 2027-01-01) | — | — | CL17, CL11 |
| 30 | TD-S7 | `fmt.Out` as the one first-error mechanism | S | low | CL11 |
| 31 | TD-C23 | the command line: flag facts in three lists; two small bugs | S | low | CL20 |
| 32 | TD-B8 | test-script plumbing written several times | S | low | CL18 |
| 33 | TD-B3 | a stale `build/bin/w1` gives false errors | S | none | CL18 |
| 34 | TD-C21 | the generated C without GNU C is not warning-clean | S | none | CL18 |
| 35 | TD-C8 | `cgen/rt.w`: the C shim embedded as strings | S–M | low | CL10 |
| 36 | TD-C9 | intrinsics recognised by name in five places | S–M | low | CL10 |
| 37 | TD-S11 | stale std docs (std/README, STYLE tiers) | S | none | CL11 |
| 38 | TD-S12 | overlapping search, hash and write helpers | S | low | CL11 |
| 39 | TD-S13 | 21 parameters named `bytes` shadow the universe type | S | none | CL11 |
| 40 | TD-S14 | fmt wrappers as function values | S–M | low | CL11 (approved) |
| 41 | TD-S15 | one value-formatting rule | S–M | low | CL11 (approved) |
| 42 | TD-S17 | traps inside std have no user location | S–M | low | CL11 (approved) |
| 43 | TD-L6 | the same thing described in several places | M | none | CL12 |
| 44 | TD-L4 | §18 restates std | M | low | CL13 |
| 45 | TD-C17 | the interpreter is a separate runtime (spike) | L | medium | CL14 |
| 46 | TD-C18, S16, B5 | small leftovers | S | low | CL21 |
| 47 | TD-C15, C16 | opportunistic | S–M | low | C16 in CL20; C15 unscheduled |
| 48 | TD-L14, L16, L17 | optional language changes | S–M | medium | L14 CL17; L16, L17 need decision |

## C: compiler

### TD-C2. Compiler-provided generics typed by ordinary inference

- **Where:** `check/generic.w:380–386` (a special path by module path and
  name), `check/call.w:330 raw_generic` (50 lines), `check/call.w:390
  generic_call1` (57 lines).
- **Problem.** Generics in `std/raw`, `std/ast` and `std/lint.tag` are
  typed without instantiation. `generic_call1` is a second copy of
  `call_args` with its own variadic and `$` handling, and `raw_generic`
  computes result types by name (`load` → `T`, `make_ptr` → `*T`,
  `make_slice` → `[]T`, `*_tag` → `?Tag`), which the std declarations
  already state (`std/raw/raw.w:28 load`, `raw.w:48 make_ptr`,
  `std/ast/ast.w:495 type_tag`).
- **Fix.** Run ordinary inference (`gen_init`, `infer`, `inst_signature`)
  and stop: there is no body to check. This needs a `Func` flag
  "provided by the compiler, do not instantiate the body", which is the
  field TD-C9 adds. `generic_call1` already ends in `finish_call`
  (`check/call.w`), with the generic declaration as the callee.
  `generic_call1` and `raw_generic` go; lowering keeps dispatching by the
  TD-C9 table.
- **Size:** M, about −100 lines. **Risk:** low–medium: the instantiation
  caches must not create functions for these; the std/raw, ast and lint
  tests cover them. **Status:** scheduled, CL10 (with or right after
  TD-C9). **Source:** audit 3 C2.

### TD-C3. Eleven hand-written sorts in the compiler

- **Where:**

  | where | what | why hand-written |
  |---|---|---|
  | `diag/diag.w:106 sort_lines` | 40-line merge sort of `Line` | none: `Line` holds its whole key |
  | `native/ra.w:364 sort_by_start` | 32-line merge sort by `r.start[v]` | the key is outside the element |
  | `cgen/cfunc.w:1620` + `greater` at 1674 | insertion sort of i64, signed or unsigned | — |
  | `native/func.w:1668 enum_check` + its own `greater` (1718) | a verbatim copy of the cgen one | — |
  | `lower/lower.w:287 number_types` (loop 316) | insertion sort of (type, name) pairs in two vectors | key outside |
  | `lower/lower.w:228 number_errors` (loop 249) | insertion sort of (id, name) pairs | key outside |
  | `syn/copy.w:425 unquotes` (loop 433) | insertion sort of (node, pos) pairs by token | key outside |
  | `load/load.w:128 list_w_files` (136) | insertion sort of file names | none |
  | `check/check.w:1116 assign_static_ids` + `static_less` (1132) | insertion sort of indices | key needs `c` |
  | `interp/host.w:648 sort_leaks` | insertion sort of `Leak` by `.seq` | none |
  | `check/check.w:999–1011` | tests inserted in order, shifting 4 parallel vectors | key outside |

  (`lower/lower.w:374 add_type` also de-duplicates by a linear search.)

- **Problem.** `std/sort` has `sort` (introsort) and `sort_stable` (in
  place, no allocation) with `$less: fn(a: T, b: T) -> bool`. The `$less`
  has no context, which explains the rows marked "key outside", but each can sort a
  small struct that holds its key (`{start: u32, v: u32}`, `{reg, key:
  string, i}`). Several insertion sorts are quadratic on inputs that can
  be large: registry keys, the names in `lower`, the tests. std has the same
  pattern (TD-S6).
- **Fix.** Every row calls `sort.sort` or `sort.sort_stable` over a key
  struct (w1 already imports `std/str` and `std/mem`).
- **Size:** S, about −200 lines. **Risk:** low: output order is pinned by
  goldens and `diag.format.order`. In `ra.w` keep ties stable
  (`sort_stable`) so register allocation, and so `bootstrap/w1.c`, does
  not change for that reason. **Status:** scheduled, CL15. **Source:**
  audit 3 C3.

### TD-C4. MX duplicated its printers

- **Where and problem.**
  - `write_quoted_byte` exists twice, verbatim: `check/generic.w:1071`
    and `syn/text.w:577`. The string loop of `write_ct_val`
    (`check/generic.w:947`, the `.str_` case) re-implements
    `syn.write_quoted` (`syn/text.w:558`); check already imports syn. The
    u64 decimal loop in `write_ct_val` (984) copies `syn.write_u64`
    (`syn/text.w:540`); `backend.put_dec` (`backend/backend.w:584`) is a
    third.
  - "PATH:LINE:COL" is written by hand in about 10 places, and
    "LINE:COL" in 3 more: `check/macro.w:896 write_pos`,
    `backend/backend.w:557 site_text`, `interp/trap.w:101 site_text`,
    `check/generic.w:1093 inst_chain`, `check/texpr.w:246 fn_display`
    and `285 nominal_name`, `lower/lower.w:482 write_display` (a copy of
    texpr's `.fn@LINE:COL`), `check/lint.w:397 write_code`,
    `diag/diag.w:202 write_one`, `ct/ct.w:380` and `390` (`L_POSITION`,
    `L_EMIT`) and `ir/dump.w:313`.
  - The code of an expansion is printed twice (items per line,
    `(nothing)` for an empty one): `driver/expand.w:95 write_one` and
    `check/macro.w:831 explain`/`852 explain_item`. Only the caret line
    and the indentation differ.
- **Fix.** Call `syn.write_quoted`/`write_quoted_byte`; one
  `source.write_pos(b, src, off)`; one `check.write_exp_code(c, e,
  indent, mark, b)`.
- **Size:** S, about −100 lines. **Risk:** none: goldens pin the text.
  **Status:** scheduled, CL15. **Source:** audit 3 C4; AU4 (the extra
  sites).

### TD-C5. Site texts computed twice; check messages and the site-table stride spelled out in several places

- **Where and problem.**
  - `backend/backend.w:546 site_text` builds kind, location, function,
    condition and notes for the C and native tables;
    `interp/trap.w:129 raise` recomputes the same from `ir.Site`.
  - "Which kinds have a condition" (`assert_ || audit_ || requires_ ||
    ensures_`) is written twice: `backend/backend.w:568`,
    `interp/trap.w:137`. `kind = "assert"` for audits three times:
    `backend/backend.w:551`, `interp/trap.w:262` and `369`.
  - "assertion failed"/"audit failed" are spelled out at
    `cgen/cfunc.w:2062 trap_op` and `native/func.w:1927`, next to
    `ir.check_message` (`ir/dump.w:12`; the interpreter already uses it), which says the same.
  - The stride: `backend.SITE_FIELDS :: 10` (`backend/backend.w:533`);
    `native/native.w:545` uses it; `std/rt/trap.w:20 site_field`
    hard-codes 40 bytes (the comments of both now name the other). The
    comment at `native/native.w:498` still says "8 u32 per site".
- **Fix.** `ir.site_parts(m, prog, k) -> (kind, loc, func, cond, notes)`
  as the one source, used by `backend.site_text` and the interpreter; the
  backends call `ir.check_message`. One stride constant that `std/rt`
  shares (by `build_option` or `#run`).
- **Size:** S, about −35 lines. **Risk:** low. **Status:** scheduled,
  CL15.
  **Source:** audit 3 C5; audit 2 I5 (check messages); first audit B3.

### TD-C8. `cgen/rt.w`: the C shim embedded as generated strings

- **Where:** `compiler/rt/head.h` and `body.c`, embedded into
  `compiler/src/cgen/rt.w` (1,143 lines, up from 959 at audit 2) by
  `compiler/rt/embed.sh`, a Makefile rule; both committed.
- **Problem.** The original reason was that no compile-time file read
  existed, but w1 reads std's sources at build time through `sys.fs`.
  Since CL5 the shim is the C half of the runtime, whose W half is
  `std/rt`.
- **Fix.** Move the shim to `std/rt/c/head.h` and `body.c`; cgen reads
  them from the std directory as it loads `std/rt/*.w`. Delete `rt.w`
  and `embed.sh`. `bootstrap/gen.sh` hashes `.w` files only: include
  `std/rt/c/*`. Run `backend_tests.sh`'s `wf_` check on the new path.
  Coordinate with TD-C12.
- **Size:** S–M, about −1,150 lines (generated), one Makefile rule and one
  regeneration step fewer; `bootstrap/w1.c` loses about 1 k lines of
  string literals. **Risk:** low: `w1 build --target=c` already fails
  without std. **Status:** scheduled, CL10. Verify with `test-c`,
  `test-c-emul`, `test-c-asan`, `test-native`, `bootstrap-check`, and `w1
  build --target=c` with `--std` pointing at a copy of std. **Source:**
  audit 2 I1.

### TD-C9. Intrinsics are recognised by name in five places

- **Where:** lowering decides that a std function is provided by the
  compiler by string comparisons on module path and name:
  `lower/lexpr.w:1008` and `1031` (`"std/raw"` + `ir.raw_intrin`,
  `INTRIN_NAMES` at `ir/ir.w:194`); `lexpr.w:1043` (`"std/rt"` +
  `ir.rt_intrin`); `lexpr.w:1034` (a special case for `raw.syscall`);
  `lexpr.w:1009–1017` (`"std/ast"` with hard-coded tag functions, and
  `"std/lint"` `tag`); `lower/lcode.w code_op` (`syn.OPS` and
  `syn.LINT_OPS`, `syn/syn.w:1406` and `1439`). The std sides are
  placeholder bodies: 18 `panic(…)` stubs in `std/raw`, and stubs in
  `std/ast`, `std/lint` and `std/rt`.
- **Fix.** Resolve once: when the checker declares a function of
  `std/raw`, `std/rt`, `std/ast` or `std/lint`, look its name up in one
  table, (module, name) → (group, op), and store the result in `Func`
  (one `u16`). `call_m`, `code_op` and the body hook in `lower.w` read
  that field. Mark the declarations in std with a tag
  (`#tag raw.Intrinsic.{}`), so the table is visible where the stubs are.
  TD-C2 and TD-C10 build on the field and the table.
- **Size:** S–M, about −50 lines. **Risk:** low: the conformance suite
  covers every intrinsic. **Status:** scheduled, CL10. **Source:** audit
  2 I2; first audit (the tag).

### TD-C10. The lint and code queries go through a 4-layer RPC

- **Where:** `interp/code.w:11 ValueHook`, `interp/code.w:26 LintQ`,
  `ct/ct.w:87` and `ct/ct.w:317 lint_cb`, `check/check.w:238 CtHooks`,
  `syn/syn.w:1406–1460` (`OPS`, `LINT_OPS`, the `OP_*` and 14 `L_*`
  constants).
- **Problem.** One `std/lint` call:

  ```
  std/lint fn (stub) --lower--> Intrin.code op LINT_OP+i   (syn.LINT_OPS names + 14 L_* consts)
    --interp/code.w--> pack registers into LintQ {h,i,j,s[3] -> rh,rt,rb,ri,rj,rs}
    --ValueHook.lint(any)--> ct.lint_cb switch (ct.w:317) --> check.lint_*(c, …)
  ```

  `ValueHook` has 4 `any`-context callbacks (`f`, `decl`, `tag`, `lint`);
  `CtHooks` and `interp.lower_fn` are two more. The spec permits import
  cycles (`mod.import.cycles`): the layering is a design choice, not a
  constraint of the language.
- **Fix.** Keep check independent of the back ends, but collapse the
  plumbing: interp gets one hook, `host_op(ctx, op, regs)`; `ct`
  implements every compiler-provided compile-time function in one place,
  table-driven from the TD-C9 table, whose entry holds the handler, not
  only an op number. `LintQ`, the `L_*` and the `OP_*` constants go.
- **Size:** M, about −80 lines. **Risk:** low–medium (`--lint-trace`
  output). **Status:** scheduled, CL10 (after TD-C9). **Source:** audit 3
  C7.

### TD-C11. Parallel enum/name tables and hand-numbered constants

- **Where:**

  | table | parallel to | derivable by |
  |---|---|---|
  | `check/check.w:126 BUILTIN_NAMES` [38] | `enum B` | `@enums.to_string` |
  | `ir/ir.w:43 OP_NAMES` [68] | `enum Op` (`switch_`, `cast_` need a name tag) | same + tag |
  | `ir/ir.w:194 INTRIN_NAMES` [42], `raw_intrin`/`rt_intrin` loops by index range | `enum Intrin` | same, + `from_string` |
  | `backend/backend.w:177 RT_NAMES` [36] + the `RT_*` int constants | nothing (ints) | make it an enum first |
  | `syn/syn.w:1422 OPS` [23] + 22 `OP_*`, `LINT_OPS` (1456) [15] + 14 `L_*` | nothing | enum, or TD-C10 |
  | `backend/backend.w:187` `INFO_*` (28 ints, one "unused" hole) | `std/rt` reads the same offsets | an enum shared by both |
  | `syn.V` + `ROLES` [71] (`syn/syn.w:568`) | std/ast `Node`'s variant order | TD-C13 |
  | `ast/dump.w:91 FLAG_NAMES` [16], `167 LABELS` [78] (CL8, ER2) | flag bits; `ast.Kind` | same; for now a check `len(LABELS) == len(ast.SHAPES)` |

- **Fix.** Now, without macros: turn the hand-numbered int families
  (`RT_*`, `OP_*`, `L_*`, `INFO_*`) into enums, which removes about 100
  numbered lines and the off-by-one risk. The name arrays follow with M6
  ("generated keyword tables"). Names with a trailing `_` need a tag or an
  exception.
- **Size:** M, about −150 lines. **Risk:** low. **Status:** scheduled:
  the enums in CL19, the name arrays in M6. **Source:** audit 3 C8.

### TD-C12. The generated C includes 17 system headers, which forces a 228-name list

- **Where:** `compiler/rt/head.h:17–34` includes stddef, stdio, stdlib,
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

### TD-C14. Dead functions

- **Where:** no reference anywhere in `compiler/src` or `tools/stddoc`:
  - `native/a64.w`: `arith_imm` (262), `asri`, `bicr`, `csinv`, `fsqrt`,
    `lsli`, `subsx`, `subx`;
  - `ast/dump.w:30 dump_node`; `check/value.w:229 float_exact`;
    `interp/interp.w:310 get_u64`; `native/func.w:977 int_to`;
    `types/types.w:454 is_numeric`; `lower/lower.w:610 block_empty`,
    `lower/lower.w:709 kblob`; `cgen/cgen.w:384 c_string`;
    `syn/syn.w:229 tok_info`.
- **Fix.** Delete them. The a64 encoders may be kept as a complete
  encoder set; say so in a comment if they are.
- **Size:** S, about −60 lines. **Risk:** none. **Status:** scheduled,
  CL15. **Source:** audit 3 C10.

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

### TD-C19. Runtime-only instantiations are recognised by their first site

- **Where:** `lower/lower.w:218 inst_in_runtime` (used by
  `number_types`, 287); `site_file`, set once when an instantiation is
  created (`check/generic.w:694`) and not updated on a cache hit
  (653–676).
- **Problem.** Type ids number the program's types before the runtime's
  (spec `mod.program`, SG). An instantiation counts as the runtime's when
  the root of its chain was first needed in a file of `std/rt`. Files are
  loaded and resolved program first (`load/load.w:213–235`), but
  instantiation bodies go to the end of the job queue
  (`generic.w:727`) and program test bodies are checked after the first
  `run_jobs` (`check/check.w:552`), both after every runtime body. So if
  `std/rt` calls a generic `g(X)` that the program reaches only through
  another generic or from a test, `g(X)` is counted as the runtime's, and
  a type only its body passes to `to_any`/`type_id` gets a runtime-range
  id on the compiled targets and a program-range id under `w run` (which
  loads no runtime). Latent: today `std/rt` calls only std/raw's stub
  generics and its own runtime-only modules' (verified AU4).
- **Fix.** Record, per instantiation, whether any program-rooted site
  needs it (set on a cache hit too), or number the types reached from the
  program's call graph. Add a test when `std/rt` first calls a shared
  generic.
- **Size:** S. **Risk:** low. **Status:** scheduled, CL15 (latent; any
  milestone that makes `std/rt` call a shared generic must fix it
  first). **Source:** SG; AU4 (the queue order).

### TD-C20. The `build --lib` C library interface is unreachable

- **Where:** `main.w flag_for` allows `--lib` only for `check` (since SG,
  `build.driver.flag_command`); `driver/driver.w:70` sets `o.lib` for
  `build` only together with `test_build`, so `lib = o.lib &&
  !o.test_build` (`driver/build.w:20`) is always false. Behind it:
  `cgen/cgen.w:42 Options.lib` and the `#define W_LIB` (272),
  `cgen/cfunc.w:22` (`static` unless lib), the `lib` branches of
  `backend.roots` (`backend/backend.w:117–123`) and `backend.runtime`
  (245–247), `RT_LIB_INIT`/`RT_LIB_SYSTEM`/`RT_LIB_FLUSH` (172–174) and
  their `RT_NAMES` entries, which force `std/rt/rt.w:259–270`
  (`lib_init`, `lib_system`, `lib_flush`) to exist; `compiler/rt/body.c:790
  #if W_LIB` and `head.h:6`. Docs: compiler/README lines 54, 113 and 408
  (`build … | --lib`, `W_LIB`), design.md §13 ("`static` unless `--lib`").
- **Problem.** A whole C-host mode, kept alive by three runtime functions
  that no program can reach; `w check --lib` (no `main` required) is the
  only `--lib` left.
- **Fix.** Delete it (`N_RT` becomes 33). If a C-host library mode is
  wanted later, it comes back with a spec rule and tests.
- **Size:** S, about −60 lines of W and C plus docs. **Risk:** none
  (unreachable). **Status:** approved 2027-01-01 (user: delete it), CL15. **Source:** AU4.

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

### TD-C22. `else_return` repeats three checks of `return`

- **Where:** `check/stmt.w:549–566 else_return` against `return_stmt`
  and `forward_detail` (`stmt.w:875–882`, `969–978`): the E0512 detail
  test and message, the E0510 `defer` test and the "in a test body" test
  (`c.fc.fn_ < 0 && c.fc.ty == 0`).
- **Fix.** One `detail_forward_ok(c, theirs, v) -> bool` over a detail
  type (not an `Opnd`) and one `return_ok(c, tok)`, used by both.
- **Size:** S, about −12 lines. **Risk:** none (the `08-statements`
  tests). **Status:** scheduled, CL15. **Source:** AU4 (ER2).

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

### TD-C24. Small copies in the compiler

- **Where and fix.**
  - Byte-buffer appends four times: `cgen/cgen.w:96 bput`/`bs`,
    `interp/trap.w:7 apb`/`ap`/`apu` (`apu` is another decimal writer,
    next to TD-C4's), and 10 hand loops `for ch in ir.sbytes(s) {
    vec.push(…) }` (`native/func.w` ×8, `native/elf.w:93`, `107`). One
    `push_str`/`push_dec` in `vec` (or next to `ir.sbytes`).
  - The union tag type (`T_U8`, or `T_U16` when `ir.union_tag_size` is 2)
    worked out three times: `lower/lexpr.w:666`, `763` (`union_value`,
    ER2), `lower/lstmt.w:682`. One `ir.union_tag_type`.
- **Size:** S, about −35 lines. **Risk:** none. **Status:** scheduled,
  CL15 (with TD-C4). **Source:** AU4.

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

### TD-S2. `testing` copies `io`

- **Where:** `std/testing/testing.w:585–607` (`discard_writer`,
  `list_write`, `list_write_str`, `sbytes`; CL8's "one sbytes" merged
  only the compiler's copies).
- **Problem.** The cause is STYLE §2's "std has no import cycles"
  (`std/STYLE.md:54`; `io_test.w` imports testing), which the language
  does not require.
- **Fix.** The rule ignores `_test.w` imports, and testing imports io.
- **Size:** S, about −23 lines. **Risk:** low. **Status:** scheduled,
  CL11. **Source:** audit 3 S2.

### TD-S3. `raw.init_header`: an intrinsic with no caller

- **Where:** `std/raw/raw.w:36`, spec `docs/spec.md:2294`; `ir/ir.w:176`
  and `195`, `ir/opt.w:331`, `lower/lexpr.w:1198`, `cgen/cfunc.w:2511`,
  `native/func.w:2251`, `interp/intrin.w:39`; `docs/std/raw.md`
  (generated). `std/rt/heap.w` writes headers itself.
- **Fix.** Delete it. Also fix `docs/ir.md:214` ("the 17 `std/raw`
  functions": there are 18 today, 17 after this), or drop the count.
- **Size:** S, about −40 lines. **Risk:** none. **Status:** scheduled,
  CL10. **Source:** audit 3 S3; first audit (the ir.md count).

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

### TD-S7. `fmt.Out` as the only "keep the first error" mechanism

- **Where:** `bufio.Output.err` (`std/bufio/bufio.w:176`),
  `log.Logger.first` (`std/log/log.w:29`), `diag.Collector.err` (TD-S1);
  56 `if e == ok { e = … }` chains in std outside tests and examples
  (cli 10, fs 8, log 6, testing 4, path 4, …).
- **Fix.** When CL11 adds `fmt.Out` (approved), move these onto it.
- **Size:** S, about −60 lines. **Risk:** low. **Status:** scheduled,
  CL11. **Source:** audit 3 S7.

### TD-S8. `proc.run` takes an `Fs` that must match the `Process`

- **Where:** `std/proc/proc.w:89 run(p, f: *fs.Fs, …)`; pipe handles
  belong to the process's own Fs (`std/testing/testing.w:492`).
- **Problem.** A mismatch silently reads the wrong handles.
- **Fix.** Put the `Fs` in `Child`, set by `spawn`.
- **Size:** S. **Risk:** medium (spec `core.proc.*`, a visible API
  change). **Status:** approved 2027-01-01 (user), CL11. **Source:** audit 3 S8.

### TD-S9. Naming of the testing fakes and adapters

- **Where:** `std/testing/testing.w`: `failing`/`failing_allocator`; a
  `Faulty` literal (no constructor, line 86) + `faulty_reader` (98);
  `fake_process_state` (504, against STYLE §1) + `fake_process` (518).
  `std/io/io.w:138 discard(count: *int) -> Writer` is an adapter named as
  a verb (by STYLE §1, `count_writer`).
- **Fix.** Constructors named for their type, adapters for their
  capability (`testing.fs(&m)`, `testing.clock(&c)`, …); rename
  `io.discard`.
- **Size:** S, about 65 call sites, mechanical. **Risk:** low (visible
  names). **Status:** approved 2027-01-01 (user), CL11. **Source:**
  audit 3 S9; audit 2 T3.

### TD-S10. Small copies in std

- **Where and fix.**
  - `rotl` three times: `std/hash/hash.w:101`, `std/random/random.w:75`,
    and `bits.rotl` (`std/bits/bits.w:39`); use `bits.rotl`.
  - `random.bits64` decodes little-endian by hand; use `bin.le_u64`.
  - The `fs.Random` re-export (`std/fs/fs.w:30`) exists only for
    `temp_dir`.
  - `splitmix` three times: `std/random/random.w:67`, `std/rt/sys.w:411`
    and `compiler/src/interp/host.w:371`; one copy where both std/rt and
    random can import it (`std/bits`), or comments naming the twins.
- **Size:** S, about −20 lines. **Risk:** none. **Status:** scheduled,
  CL11. **Source:** audit 3 S10; audit 2 I5 (`hash.rotl`).

### TD-S11. Stale std documentation

- **Where:** `std/README.md` "How it runs" (lines 53–58) still names
  `compiler/rt/body.c` "the w1 C runtime" and `std/rt` "the native
  runtime" (wrong since CL5: `std/rt` is the runtime of both compiled
  targets). The tier wording in `std/STYLE.md` at lines 53, 267 and 291
  ("Tier 0 never imports Tier 1+", "Tests of Tier 0 modules", "Tier 0
  records no instrumentation zones"), and §13 "Tiers" (272), which TD-L4 also
  changes.
- **Fix.** Rewrite them (CL9 already rewrote the rule that every module
  may use every feature).
- **Size:** S. **Risk:** none. **Status:** scheduled, CL11. **Source:**
  audit 2 T1; audit 3 S10.

### TD-S12. Overlapping helpers

- **Where and fix.**
  - `str.find` and `str.count` (`std/str/str.w:181`, `std/str/text.w:40`)
    and `bin.index` (`std/bin/bin.w:42`, generic over `[]u8 | string |
    bytes`) are the same search: make one call the other.
  - `bin.equal(x, y)` (`bin.w:27`) on two strings is `==`; its doc should
    say it is for mixed types.
  - `map.hash_*` (`std/map/map.w:74`) is a separate mixer because Tier 0
    `map` could not import `hash`. Decide whether `map.STRING` uses
    `hash.xxh64` or keeps its own.
  - `bufio.write` and `write_str` (`std/bufio/bufio.w:203–235`) are the
    same 12 lines for `[]u8` and `string` (optional: measure the C size).
- **Size:** S, about −40 lines. **Risk:** low. **Status:** scheduled,
  CL11. **Source:** audit 2 T2.

### TD-S13. Parameters named `bytes` shadow the universe type

- **Where:** about 21 parameters and locals in std (`grep -rn
  "(bytes:\|bytes: \[\]u8" std`), some in `pub` signatures
  (`core.Writer.write`, `io.write`, `fs.write`, …). STYLE §1 forbids
  shadowing a universe name.
- **Fix.** Rename them (`data`). The future of `bytes` itself is TD-L16.
- **Size:** S. **Risk:** none (parameter names only). **Status:**
  scheduled, CL11. **Source:** audit 2 T3/L7.

### TD-S14. Every `fmt.print` program carries every wrapper and both float directions

- **Where:** `std/fmt/fmt.w` `write_any`, whose type switch names `Hex`,
  `HexBytes`, `Pad`, `Fixed` and `Quoted`, so all of them (and `Fixed`'s
  bignum `fmt.nat`) are reachable from any `print`. Hello world was 13,727
  lines of C at audit 2 (7,553 after the performance round): prelude
  3,533, `std/rt/flt` 2,286 (`format` 544 and `float_literal` 522, called
  from `format`), `fmt.write_*` 1,291, `fmt.nat` 457.
- **Fix (approved, user 2026-12-31).** Wrappers become one struct with a
  function value: `Wrapped { write: fn(w: *Writer, p: *Wrapped) -> Error;
  x: u64; i: int; s: string; args: []any }`. Each constructor (`hex`,
  `fixed`, …) stores its writer, so a wrapper's code is reachable only if
  the program calls its constructor; `write_any` gets one case instead of
  five. Separately, make `flt.format` not depend on the parser, or accept
  the cost.
- **Size:** S–M, about −30 W lines and −2 k C lines per C test program.
  **Risk:** low; visible: the wrapper type names in `std.fmt.wrappers`.
  **Status:** approved; scheduled, CL11 (record the hello-world C line
  count in the commit). **Source:** audit 2 P1.

### TD-S15. Two rules for formatting a value

- **Where:** `trap.format.values` (§17, assert and panic messages) formats
  an enum by member name and an `f32` at its own width;
  `std.fmt.write_any` formats an enum as `<main.Suit>` and an `f32` by
  converting to f64 (`std/fmt/fmt.w:106`), so `fmt.print` of `0.1f32`
  prints `0.10000000149011612` while an assert prints `0.1`.
- **Fix (approved, user 2026-12-31).** One rule: `write_any` follows
  `trap.format.values` for every type it covers and adds the wrappers and
  `<type name>` for the rest; extended to optionals, arrays, structs and
  unions (roadmap CL11). f32: `flt.format(x, 32, …)` (the formatter
  supports width 32). Enum names at run time: a builtin
  `any_member_name(a) -> ?string` (or `meta.member_name`), backed by the
  type-name table that `any_type_name` uses.
- **Size:** S–M, about +40 compiler and +10 std lines; one spec rule
  instead of two. **Risk:** low; `.out` goldens and tutorial transcripts
  change. **Status:** approved; scheduled, CL11. **Source:** audit 2 L2.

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
- **Size:** S–M, about +60 lines. **Risk:** low. **Status:** approved;
  scheduled, CL11. **Source:** audit 2 L9.

### TD-S18. Leaks and a dropped error on std's failure paths

- **Where and fix.**
  - `std/testing/testing.w:372–375` (`mf_list_dir`): inside `if err !=
    ok`, the `if err == ok { str.free(a, s) }` can never run, so `s`
    leaks when `list.push` fails. Free `s` when the clone succeeded and
    the push failed (test `err` of the push separately).
  - `std/rt/sys.w:316–317` (`rt_list`): when a name's allocation fails,
    `arr`'s block (309) and the names already copied leak. Free
    `arr[..i]` and the block before returning.
  - `std/testing/testing.w:181` (`mem_files_add`): `_ = f.close(…)`, the
    only std helper that drops a close error (harmless today: `mf_close`
    cannot fail). Keep the first error, as `fs.write_all` does.
- **Size:** S, about +10 lines; a `testing.failing` test for the first
  two. **Risk:** none. **Status:** scheduled, CL11. **Source:** AU4 (the
  first one found during ER2).

### TD-S19. `fs.remove_all` follows symbolic links

- **Where:** `std/fs/fs.w:235–258`. It calls `stat`, which follows links
  (spec `core.fs.*`, `std/rt/os.w:307` `NEWFSTATAT` with flags 0,
  `compiler/rt/body.c:482` `stat()`), and recurses when the kind is
  `.dir`.
- **Problem.** A symbolic link to a directory inside the tree makes
  `remove_all` empty the directory it points to, outside the tree, before
  unlinking the link. A data-loss bug in a function whose purpose is
  deletion.
- **Fix.** Try `remove(f, path)` first; list and recurse only if that
  fails and `stat` says directory (`remove` unlinks a link without
  touching its target), or give `Fs` a stat that does not follow links.
  State the rule in `std.fs.helpers` and add an `18-library` test with a
  link.
- **Size:** S, about 10 lines and a test. **Risk:** low. **Status:**
  scheduled, CL11 (first). **Source:** AU4.

### TD-S20. Forwarding sites that can use `else return`

- **Where:** ER2 converted a representative set. Left, as plain one-line
  forwards (`x, err := f()` then `if err != ok { return _, err[, d] }`):
  28 in std (`fmt/fmt.w` 4, `pool/pool.w` 4, `fmt/wrap.w` 3,
  `bufio/bufio.w` 3, `str/str.w` 3, `mem/mem.w` 2, one each in ast, bin,
  c, hex, fs, io, map, `str/text.w`); about 5 in the compiler
  (`load/load.w` 161, 299, 343, `driver/build.w:95`, `diag/diag.w:196`);
  two tutorial examples after chapter 7 teaches the form
  (`docs/tutorial/09-capabilities.md:44` and `374`, with
  `examples/09-capabilities/wc.w` and `fakefs.w`). The compiler mostly
  panics on allocation failure, so it gains little; `docs/plans/errors.md`
  counted 94 one-line forwards before E1, 21 are left.
- **Not these:** sites that return their own detail (6 in
  `std/testing`), wrap it (`load.w:260`, `335`), return a partial result
  that callers read (`load.w:209–232`) or are part of an `if e == ok`
  chain (TD-S7).
- **Fix.** Convert them; stale counts in `docs/plans/errors.md:90` go
  with TD-L18.
- **Size:** S, mechanical, about −35 lines. **Risk:** none (detail types
  are identical or `NoDetail` at every site). **Status:** scheduled: std
  and the tutorial in CL11 (which touches the same files), the compiler
  sites in CL15. **Source:** AU4 (ER2).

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
  §18, Tier 1 by the generated reference" split (`std/STYLE.md` §13,
  TD-S11).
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
  `[]u8`/`string` (`is_bytes` over two types). The renames are TD-S13.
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

### TD-L18. Stale statements in the docs

- **Where and fix.**
  - `docs/std-plan.md:14`: "Status: design proposal, nothing
    implemented", inputs include `docs/tour/content.py` (the Tour is
    gone) and probes in a `try/` directory that does not exist. Say that
    S0–S2 landed and drop the two references.
  - `docs/plans/errors.md:90–93`: the site counts of before E1 (233
    `if err != ok {`, 94 one-line forwards, 25 `else` clauses); today about
    183, 21 and 91. Drop the numbers or date them.
  - `docs/native-aarch64.md:19–33`: the file table has no row for
    `std/rt/os.w`, and says `std/rt/rt.w` holds the system calls, which
    are in `os.w`.
  - compiler/README "The C target" (about line 417) names only gcc as
    warning-free; since CL6c clang `-Wall -Wextra -Werror` is too.
  - `Makefile:65`: "check-all: everything check does, and …", but
    `CHECK_ALL_OK` leaves out `w1-test-c-smoke`.
  - README "Layout" omits `tests/std`, `docs/plans/`, `docs/std-plan.md`
    and `docs/macros-decision.md`; its `tools/` row says "spec-example
    checks", which CL7 removes.
  - design.md decision 66 and `README.md:34`/`roadmap.md:21` name the
    Tour and the deleted id TD-C1 as examples: harmless, change when near.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL15. **Source:**
  AU4.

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
  TD-S1, nor between fmt/str or io/bufio beyond TD-S2 and TD-S7.
- Compiling the C runtime once per flag set and linking it with each
  test (measured in CL6c): only about 1.1 k of a program's 10.5 k runtime
  lines are the fixed C shim; about 6.3 k are `std/rt` W code compiled
  with the program, tied to its program-wide type and error numbering.
  CL6c's caching and job pool got check-all from 97 to 38 minutes instead.
- `limit.nest.depth` is over-specified for a limit no real program
  approaches, but pinned by tests and harmless.
