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
  C18, S17, B6, L17.
- **Fields.** Each item gives its area (the letter), **where** (locations,
  as of `main` 2027-01-01; compiler paths are relative to
  `compiler/src`; line numbers drift, names do not), the
  **problem**, the **fix** (the simpler design), **size** (S, M, L, with
  lines saved where known), **risk**, **status** and **source** (which
  audit found it). **Status** is one of: *scheduled* (with its
  milestone), *unscheduled*, *needs decision* (the user must decide before
  anyone works on it), *approved* (decided, with the date).

## Ranking

Value over cost and risk. The rows with a number in the last column keep
audit 3's ranking; the rest (from audit 2 and the first audit, and audit
3's unranked B3) follow in milestone order. A survey re-ranks.

| id | item | size | risk | status | a3 # |
|---|---|---|---|---|---|
| TD-C1 | one `finish_call` in the checker; fixes the false E0504 | S–M | low | CL8 | 1 |
| TD-C2 | compiler-provided generics typed by ordinary inference | M | low–med | CL10 | 2 |
| TD-C3 | seven hand-written sorts in the compiler → `std/sort` | S | low | CL15 | 3 |
| TD-L7 | remove `#insert` | S–M | low | CL17 | 4 |
| TD-S1 | `std/diag`'s write-only `Collector` | S | low | CL16 | 5 |
| TD-L9 | drop `static_count`/`static_at` | S | none | CL17 | 6 |
| TD-C4 | duplicated printers from MX | S | none | CL15 | 7 |
| TD-C5 | site texts twice; site-table stride in three places | S | low | CL15 | 8 |
| TD-S3 | `raw.init_header`: an intrinsic with no caller | S | none | CL10 | 9 |
| TD-C12 | 17 system headers → 228-name `HEADER_FUNCS` | S | low | CL18 | 10 |
| TD-S4 | six `Detail {offset}` types, five copies of `show` | S | low | CL16 | 11 |
| TD-C10 | `ValueHook`/`LintQ`: a 4-layer RPC for 14 lint queries | M | low–med | CL10 | 12 |
| TD-B1 | three transcript runners | S | none | CL18 | 13 |
| TD-B2 | `tests/std`: a fourth test kind with its own runner | S | low | CL18 | 14 |
| TD-C11 | parallel enum/name tables, hand-numbered constants | M | low | CL19 (constants), M6 (names) | 15 |
| TD-L10 | `#run e` as an unnamed constant | S | none | CL17 | 16 |
| TD-L11 | one materialisability rule; duplicate codes | S | low | CL17 (rules); codes need decision | 17 |
| TD-C13 | `syn.decode`/`make`: hand mapping between two tree shapes | M | medium | CL20 | 18 |
| TD-S2, S5, S6, S10 | std written as if it could not import | S | low | CL11 (S2, S10), CL16 (S5, S6) | 19 |
| TD-C14 | dead functions | S | none | CL15 | 20 |
| TD-L5 | stale documentation (design.md, READMEs, native-aarch64.md) | S | none | CL8 | 21 (with audit 2 D1) |
| TD-L8, L12, L13, S8, S9 | decisions and naming (decided 2027-01-01) | — | — | CL17, CL11 | 22 |
| TD-S7 | `fmt.Out` as the one first-error mechanism | S | low | CL11 | 22 |
| TD-B3 | a stale `build/bin/w1` gives false errors | S | none | CL18 | — |
| TD-B4 | coverage.sh fails when a [later] rule has tests | S | none | CL7 | — |
| TD-L1 | last stale [later] tags | S | none | CL7 | — |
| TD-L2 | §22 examples out of the spec | S | none | CL7 | — |
| TD-L3 | retired identifiers in an appendix | S | none | CL7 | — |
| TD-C6 | `ast/dump.w dnode` walks `ast.SHAPES` | S | low | CL8 | — |
| TD-C7 | `sbytes` three times | S | none | CL8 | — |
| TD-C8 | `cgen/rt.w`: the C shim embedded as strings | S–M | low | CL10 | — |
| TD-C9 | intrinsics recognised by name in five places | S–M | low | CL10 | — |
| TD-S11 | stale std docs (std/README, STYLE tiers) | S | none | CL11 | — |
| TD-S12 | overlapping search and hash helpers | S | low | CL11 | — |
| TD-S13 | 21 parameters named `bytes` shadow the universe type | S | none | CL11 | — |
| TD-S14 | fmt wrappers as function values | S–M | low | CL11 (approved) | — |
| TD-S15 | one value-formatting rule | S–M | low | CL11 (approved) | — |
| TD-S17 | traps inside std have no user location | S–M | low | CL11 (approved) | — |
| TD-L6 | the same thing described in several places | M | none | CL12 | — |
| TD-L4 | §18 restates std | M | low | CL13 | — |
| TD-C17 | the interpreter is a separate runtime (spike) | L | medium | CL14 | — |
| TD-C18, S16, B5, B6 | small leftovers | S | low | CL21 | — |
| TD-C15, C16 | opportunistic | S–M | low | C16 in CL20; C15 unscheduled | — |
| TD-L14, L15, L16, L17 | optional language changes | S–M | medium | L14 CL17; L15 declined; L16, L17 later | — |

## C: compiler

### TD-C1. One way to finish a call in the checker (fixes the false E0504)

- **Where:** `check/call.w:4 call` (tail at 84–106), `check/generic.w:378
  generic_call` (tail at 423–441), `check/call.w:390 generic_call1` (tail
  at 434–446); in lowering, `lower/lexpr.w:1091 call_args` and `1114
  inst_args`.
- **Problem.** Three functions each do the same bookkeeping after a call's
  arguments are checked, in a different order and with different
  omissions:

  ```
                   call()        generic_call()   generic_call1()
  unsafe E0701     before args   after infer      after args
  edge/preqs       yes           yes              edge only (to the *generic* fi)
  const_call_rec   yes           yes              no
  ct_use           yes           yes              no
  ct_call_result   yes           yes              no
  Opnd .value x=ft yes           **no**  <- E0504  yes
  ```

  `Opnd.x` doubles as "the callee's function type" for calls; its
  consumers (`check/stmt.w:249` and `455`, `check/macro.w:423`,
  `forward_detail` at `check/stmt.w:912`) depend on every producer setting
  it. `generic_call`'s one-result return (`check/generic.w:440`) does not,
  so `fn_detail(c, o.x)` finds no detail type and the `else` check falls
  through to the optional case:
  **bug:** a false E0504 for an `else` clause after a call *statement* of
  a *generic* error function (`g(1) else { … }` with `g :: fn(x: $T) ->
  Error`; `list.push(&l, x) else { … }` hits it; the define and assign
  forms work). Found by TU. The `generic_call1` column shows more silent
  divergence: no `const_call_record` or `ct_use` for the std/raw, ast and
  lint generics, and a purity edge to the generic declaration instead of
  an instantiation. In lowering, `call_args` and `inst_args` are identical
  except that `inst_args` skips `$` parameters.
- **Fix.** One helper that all three paths call, so the invariant is
  structural and the E0504 fix cannot regress:

  ```
  finish_call(c, n, nd, callee: int /* -1: indirect */, ft) -> Opnd
      unsafe check, edges, preqs, const_call_record, ct_use, ct_call_result,
      result Opnd (always x = ft)
  ```

  Give `Opnd` a named field for the callee type (`ft`), or document `x`
  per mode at `check/expr.w:26` (`x` and `y` are untyped slots today).
  Add a conformance test for the generic call statement with `else`. In
  lowering, one `call_args` with a "skip `$` parameters of `cf`" test
  (about −20 lines).
- **Size:** S–M, about −90 lines. **Risk:** low; the order of diagnostics
  can change where a call has both an unsafe error and an argument error:
  pin it with one test. **Status:** scheduled, CL8. **Source:** audit 3
  C1; the bug from TU (roadmap CL8).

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
  field TD-C9 adds. The call then goes through `finish_call` (TD-C1).
  `generic_call1` and `raw_generic` go; lowering keeps dispatching by the
  TD-C9 table.
- **Size:** M, about −100 lines. **Risk:** low–medium: the instantiation
  caches must not create functions for these; the std/raw, ast and lint
  tests cover them. **Status:** scheduled, CL10 (with or right after
  TD-C9). **Source:** audit 3 C2.

### TD-C3. Seven hand-written sorts in the compiler

- **Where:**

  | where | what | why hand-written |
  |---|---|---|
  | `diag/diag.w:106 sort_lines` | 40-line merge sort of `Line` | none: `Line` holds its whole key |
  | `native/ra.w:364 sort_by_start` | 32-line merge sort by `r.start[v]` | the key is outside the element |
  | `cgen/cfunc.w:1620` + `greater` at 1674 | insertion sort of i64, signed or unsigned | — |
  | `lower/lower.w:281` | insertion sort of (type, name) pairs in two vectors | key outside |
  | `syn/copy.w:429` | insertion sort of (node, pos) pairs by token | key outside |
  | `load/load.w:134` | insertion sort of file names | none |
  | `check/check.w:1116 assign_static_ids` + `static_less` (1132) | insertion sort of indices | key needs `c` |

- **Problem.** `std/sort` has `sort` (introsort) and `sort_stable` (in
  place, no allocation) with `$less: fn(a: T, b: T) -> bool`. The `$less`
  has no context, which explains the last five rows, but each can sort a
  small struct that holds its key (`{start: u32, v: u32}`, `{reg, key:
  string, i}`). Two of the insertion sorts are quadratic on inputs that
  can be large: registry keys and the names in `lower`. std has the same
  pattern (TD-S6).
- **Fix.** Every row calls `sort.sort` or `sort.sort_stable` over a key
  struct (w1 already imports `std/str` and `std/mem`).
- **Size:** S, about −150 lines. **Risk:** low: output order is pinned by
  goldens and `diag.format.order`. In `ra.w` keep ties stable
  (`sort_stable`) so register allocation, and so `bootstrap/w1.c`, does
  not change for that reason. **Status:** scheduled, CL15. **Source:**
  audit 3 C3.

### TD-C4. MX duplicated its printers

- **Where and problem.**
  - `write_quoted_byte` exists twice, verbatim: `check/generic.w:1084`
    and `syn/text.w:569`. The string loop of `write_ct_val`
    (`check/generic.w:960`, the `.str_` case) re-implements
    `syn.write_quoted` (`syn/text.w:550`); check already imports syn. The
    u64-above-i64 decimal loop in `write_ct_val` is a third local digit
    writer; `backend.put_dec` (`backend/backend.w:584`) is another.
  - "PATH:LINE:COL" is written by hand in 8 places: `check/macro.w:896
    write_pos`, `backend/backend.w:556–564`, `interp/trap.w:109`,
    `check/generic.w:1106 inst_chain`, `check/texpr.w:271` and `304`,
    `check/lint.w:327`, `diag.w` and `ir/dump.w`.
  - The code of an expansion is printed twice (items per line,
    `(nothing)` for an empty one): `driver/expand.w:95 write_one` and
    `check/macro.w:831 explain`/`852 explain_item`. Only the caret line
    and the indentation differ.
- **Fix.** Call `syn.write_quoted`/`write_quoted_byte`; one
  `source.write_pos(b, src, off)`; one `check.write_exp_code(c, e,
  indent, mark, b)`.
- **Size:** S, about −90 lines. **Risk:** none: goldens pin the text.
  **Status:** scheduled, CL15. **Source:** audit 3 C4.

### TD-C5. Site texts computed twice; check messages and the site-table stride spelled out in several places

- **Where and problem.**
  - `backend/backend.w:546 site_text` builds kind, location, function,
    condition and notes for the C and native tables;
    `interp/trap.w:137 raise` recomputes the same from `ir.Site`.
  - "Which kinds have a condition" (`assert_ || audit_ || requires_ ||
    ensures_`) is written twice: `backend/backend.w:568`,
    `interp/trap.w:145`. `kind = "assert"` for audits three times:
    `backend/backend.w:551`, `interp/trap.w:270` and `377`.
  - "assertion failed"/"audit failed" are spelled out at
    `cgen/cfunc.w:2057` and `native/func.w:1927`, next to
    `ir.check_message` (`ir/dump.w:14`), which says the same.
  - The stride: `backend.SITE_FIELDS :: 10` (`backend/backend.w:536`),
    under a doc comment that is two stale comments run together (lines
    529–535); `native/native.w:553` uses it; `std/rt/trap.w:19`
    hard-codes 40 bytes, and **the header at `std/rt/trap.w:5` says "8 u32
    per site"**, wrong since notes were added (10 u32: kind, location,
    function, condition and notes as offset/length pairs).
- **Fix.** `ir.site_parts(m, prog, k) -> (kind, loc, func, cond, notes)`
  as the one source, used by `backend.site_text` and the interpreter; the
  backends call `ir.check_message`. One stride constant that `std/rt`
  shares (by `build_option` or `#run`), or at least comments that name
  both places; fix the `trap.w:5` comment and the `SITE_FIELDS` comment
  now, whatever else lands.
- **Size:** S, about −35 lines. **Risk:** low. **Status:** scheduled,
  CL15 (the two comments may be fixed by anyone touching the files).
  **Source:** audit 3 C5; audit 2 I5 (check messages); first audit B3.

### TD-C6. `ast/dump.w` is a 170-line switch over node kinds

- **Where:** `ast/dump.w:107 dnode`.
- **Problem.** The only tree walk that does not use `ast.SHAPES`;
  `syn/copy.w` (three walks) and `syn/text.w:627` do.
- **Fix.** Walk the shape table; keep per-kind code only for tokens and
  operators. (M6 plans a derived AST dumper; whichever comes first.)
- **Size:** S, about −100 lines. **Risk:** low; the parse goldens
  (`compiler/src/parse/tests.w`) pin the output. **Status:** scheduled,
  CL8. **Source:** audit 2 I4.

### TD-C7. `sbytes` three times

- **Where:** `cgen/cgen.w:96`, `native/native.w:207`, `interp/trap.w:8`
  (and `std/testing/testing.w:602`, TD-S2).
- **Fix.** One copy, in `ir` or `backend`.
- **Size:** S, about −10 lines. **Risk:** none. **Status:** scheduled,
  CL8. **Source:** audit 2 I5.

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
  | `syn/syn.w:1406 OPS` [23] + 22 `OP_*`, `LINT_OPS` [15] + 14 `L_*` | nothing | enum, or TD-C10 |
  | `backend/backend.w:187` `INFO_*` (28 ints, one "unused" hole) | `std/rt` reads the same offsets | an enum shared by both |
  | `syn.V` + `ROLES` [71] (`syn/syn.w:568`) | std/ast `Node`'s variant order | TD-C13 |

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
  `cgen/cgen.w:778 HEADER_FUNCS` (228 names) and `header_declared`
  (`cgen.w:771`) exist only so that a `#foreign` declaration does not
  conflict with those headers.
- **Problem.** Since S2 only the OS shim (`body.c`, the `w_os_*`
  functions) needs the POSIX headers.
- **Fix.** If CL6c compiles the runtime as its own translation unit, the
  program's unit needs only `stddef`/`limits`/`float` (plus what the
  prelude macros use); every `#foreign` gets its own prototype and
  `HEADER_FUNCS` goes. Without a separate unit, moving the POSIX includes
  to the body still shrinks the list to the C89 headers.
- **Size:** S once CL6c has landed, about −250 lines, and faster gcc per
  test program. **Risk:** low: the `#foreign` tests exist. Confidence
  medium: it depends on which CL6c option lands. **Status:** scheduled,
  CL18. **Source:** audit 3 C6.

### TD-C13. `syn.decode` and `syn.make`: hand mappings between two tree shapes; large functions

- **Where:** the internal `ast.Kind` (78 kinds) + `ast.SHAPES`
  (`ast/ast.w:134`); std/ast's `Node` mirrored as `syn.V` (71) + `ROLES`
  (`syn/syn.w:568`). `syn/syn.w:624 decode` (244 lines) and `syn/syn.w:1086
  make` (172 lines).
- **Problem.** About two thirds of their cases are mechanical (`n` becomes
  `hnode`, `l` becomes `hlist`, `i` becomes `hname`, in field order);
  `one()` already covers 1-field cases. Other large functions, to split
  when touched rather than scheduled: `lex/lex.w lex` (325 lines),
  `syn/text.w node` (313), `cgen/cfunc.w ins` (306), `check/call.w:746
  builtin_call` (287), `interp/prep.w prep_ins` (271), `cgen/cfunc.w
  intrinsic` (239).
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
    `types/types.w:454 is_numeric`; `lower/lower.w:579 block_empty`,
    `lower/lower.w:678 kblob`; `cgen/cgen.w:391 c_string`;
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

- **Where:** `driver/driver.w`: 10 comparisons `o.cmd == "build"`,
  `"check"`, `"expand"`, ….
- **Fix.** An enum `Cmd`, parsed once in `main.w`.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL20. **Source:**
  audit 3 C12.

### TD-C17. The interpreter is still a separate runtime (spike)

- **Where:** `interp/host.w`, `interp/trap.w`, `interp/instr.w` and the
  heap and frame parts of `interp/interp.w` implement a heap with
  headers, a frame region, trap glue, the test runner and `System`. They
  mirror `std/rt/heap.w`, `frame.w`, `trap.w`, `test.w` and `sys.w`. The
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

- **Where:** `interp/intrin.w:180` (`strlen`, `memcpy`, `memset`, `puts`,
  `putchar`, `abs`; `docs/ir.md:466`).
- **Problem.** It exists only so that a few tests run under `w run`.
- **Fix.** Make `w run` of a `#foreign` program build through the C target
  when a C compiler is available, and drop the table; or keep it and
  accept the cost.
- **Size:** S. **Risk:** low (`build.driver.run_foreign`). **Status:**
  scheduled, CL21. **Source:** first audit (appendix), still open at
  audit 2.

## S: runtime and std

### TD-S1. `std/diag`'s `Collector` is write-only

- **Where:** `std/diag/diag.w:29–56`; users `std/diag/examples` and
  `tests/conformance/18-library/builder_arena.w:21–27`; spec §18.4's
  `std/diag` block (`docs/spec.md:2194`) and `std.diag.writer_sink`; the
  tour (`docs/tour/content.py:275`).
- **Problem.** `text`, `count` and `err` are private and nothing reads
  them. `std/lint` needs only `Loc`, `Sink` and `report`.
- **Fix.** Cut diag to those three, or fold it into lint; update the spec
  block, `std.diag.writer_sink` and the tour sentence; rewrite
  `builder_arena`.
- **Size:** S, about −45 std and −8 spec lines. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S1.

### TD-S2. `testing` copies `io`

- **Where:** `std/testing/testing.w:585–602` (`discard_writer`,
  `list_write`, `list_write_str`, `sbytes`).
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
  `std/path/path.w:170`, `std/encoding/base64/base64.w:42`,
  `std/encoding/hex/hex.w:22` and `std/str/str.w:23`, and in
  `std/encoding/utf16/utf16.w:18` as `index`. Five `show`s repeat a
  9-line decimal loop (`bin.w:163`, `path.w:178`, `hex.w:30`,
  `base64.w:50`, `utf16.w:26`).
- **Problem.** Their prefixes are inconsistent ("byte N", "hex: byte N",
  "varint at N", …; STYLE §5). `fs.op_name` and `proc.show` hand-write
  `@enums.to_string`.
- **Fix.** One `str.show_at(w, err, what, n)`; generate the op names.
- **Size:** S, about −60 lines. **Risk:** low (visible message text; the
  goldens change). **Status:** scheduled, CL16. **Source:** audit 3 S4.

### TD-S5. `std/fs` is written as if it could not import

- **Where:** `std/fs/fs.w`: `read_all` does raw
  `alloc`/`make_slice`/`free` where `mem.make` would do (around lines
  124–137, 172, 341); hand-written path joins (around 245–253, 273–287);
  hand-formatted hex (`HEX`, 296); `r.fill(r.data, …)` called directly
  (271), against STYLE §4, as are `w.write_str(w.data, …)` in `std/log`,
  `cli`, `time` and `proc` (22 calls).
- **Fix.** `mem.make`; `str.join` (not `path.join`, which cleans);
  `fmt`/`hex` for hex; the wrapper functions for readers and writers.
- **Size:** S, about −30 lines and 4 `unsafe` blocks fewer. **Risk:** low.
  **Status:** scheduled, CL16. **Source:** audit 3 S5.

### TD-S6. Directory listings are sorted twice, both in quadratic time

- **Where:** `std/rt/sys.w:296–305` and `std/testing/testing.w:381–390`.
- **Fix.** Sort once, in the `fs.list_dir` wrapper, with `sort.sort`, and
  make the order a `std.fs` rule.
- **Size:** S, about −25 lines. **Risk:** low (a spec rule added).
  **Status:** scheduled, CL16. **Source:** audit 3 S6.

### TD-S7. `fmt.Out` as the only "keep the first error" mechanism

- **Where:** `bufio.Output.err` (`std/bufio/bufio.w:176`),
  `log.Logger.first`, `diag.Collector.err` (TD-S1); 46 `if e == ok { e =
  … }` chains in std (cli 10, fs 8, log 6, …).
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
  - `rotl` three times: `std/hash/hash.w:101`, `std/random/random.w:76`,
    and `bits.rotl` (`std/bits/bits.w:39`); use `bits.rotl`.
  - `random.bits64` decodes little-endian by hand; use `bin.le_u64`.
  - The `fs.Random` re-export (`std/fs/fs.w:30`) exists only for
    `temp_dir`.
- **Size:** S, about −15 lines. **Risk:** none. **Status:** scheduled,
  CL11. **Source:** audit 3 S10; audit 2 I5 (`hash.rotl`).

### TD-S11. Stale std documentation

- **Where:** `std/README.md` "How it runs" (line 55) still names
  `compiler/rt/body.c` "the w1 C runtime" and `std/rt` "the native
  runtime" (wrong since CL5: `std/rt` is the runtime of both compiled
  targets). The tier wording in `std/STYLE.md` at lines 53, 250 and 274
  ("Tier 0 never imports Tier 1+", "Tests of Tier 0 modules", "Tier 0
  records no instrumentation zones"), and §13 "Tiers", which TD-L4 also
  changes.
- **Fix.** Rewrite them (CL9 already rewrote the rule that every module
  may use every feature).
- **Size:** S. **Risk:** none. **Status:** scheduled, CL11. **Source:**
  audit 2 T1; audit 3 S10.

### TD-S12. Overlapping helpers

- **Where and fix.**
  - `str.find` and `str.count` (`std/str/str.w:182`, `std/str/text.w:40`)
    and `bin.index` (`std/bin/bin.w:42`, generic over `[]u8 | string |
    bytes`) are the same search: make one call the other.
  - `bin.equal(x, y)` (`bin.w:27`) on two strings is `==`; its doc should
    say it is for mixed types.
  - `map.hash_*` (`std/map/map.w:74`) is a separate mixer because Tier 0
    `map` could not import `hash`. Decide whether `map.STRING` uses
    `hash.xxh64` or keeps its own.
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

- **Where:** `std/str/str.w:249–270` (8 `unsafe` blocks).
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

## B: build and tests

### TD-B1. Three transcript runners

- **Where:** `compiler/tests/golden.sh` (its runner, lines 37–62) is a
  copy of `docs/tutorial/check.sh:61 run_transcript`; both say "as in
  docs/tutorial" and both copy the "every program is named by a
  transcript" loop. `docs/tour/gen.py` runs its own commands and checks
  only exit statuses (`docs/tour/expected.txt`).
- **Fix.** `tools/transcripts.sh DIR [--update]` holds the runner and the
  "every example is named" check; the tutorial adds its Markdown-block
  check on top; golden becomes a one-line call. Optionally the tour's
  commands become transcripts too, so its output is checked.
- **Size:** S, about −70 lines. **Risk:** none. **Status:** scheduled,
  CL18. **Source:** audit 3 B1.

### TD-B2. `tests/std`: a fourth test kind, its own runner, three stamps

- **Where:** `tests/std/os/{clock,fs,proc,random}.w` and
  `tests/std/time/dates.w` with `.stdout` files; `tools/std_os_test.sh`;
  the `std-os-{interp,c,native}` stamps in `Makefile` (line 225).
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
  CL6c's shared job pool may already absorb this runner; check first.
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

### TD-B4. coverage.sh does not fail when a [later] rule has tests

- **Where:** `tools/coverage.sh` counts "[later] rules covered" (0 of 48
  today) and "[later] codes tested" (1 of 12), but never fails on them.
- **Fix.** Fail when a test that passes on w1 declares a [later] rule in
  its `rules:` (or expects a [later] code). It needs no new data, and it
  keeps the tags honest (TD-L1).
- **Size:** S, about +10 lines. **Risk:** none. **Status:** scheduled,
  CL7. **Source:** audit 2 L1a.

### TD-B5. w1 has no IR-dump tests

- **Where:** `ir/dump.w` (with `dump_ins`, 202 lines) is untested; no
  golden uses `dump-ir`.
- **Fix.** Add a few IR goldens to `compiler/tests/golden`, or call
  `dump-ir` a debugging aid in compiler/README.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL21. **Source:**
  first audit (A7).

### TD-B6. Hand-written check lists (remainder)

- **Where:** `CHECK_ALL_OK` in `Makefile` restates the `CHECK_OK` entries
  in a "longest first" order; `compiler/Makefile`'s `test:` is a third,
  serial, unstamped copy of the w1 list.
- **Fix.** `$(CHECK_ALL_ONLY) $(CHECK_OK)` with only the extras ordered;
  `test:` runs the top-level stamps or says in its header that it is the
  unstamped form. CL6c's job pool may subsume both; delete this item if
  it does.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL21 (check after
  CL6c). **Source:** audit 2 B6.

## L: language, spec and documentation

### TD-L1. The last stale [later] tags

- **Where:** CL9 fixed most of audit 2's list (§0.4, §2.6, §3, §21,
  `bytes`, build options, Appendix B). Left: the §13.8 heading
  "`#insert` [later]" (`docs/spec.md:1393`) over a retired rule that is
  itself tagged [later] (`ct.insert.splice`, line 1395).
- **Fix.** Fix these; leave §13.10, §13.11 and §23 as M7 left them;
  re-check the list with `tools/coverage.sh -v` and TD-B4's guard.
- **Size:** S. **Risk:** none. **Status:** scheduled, CL7. **Source:**
  audit 2 L1a.

### TD-L2. §22 Examples in the spec

- **Where:** `docs/spec.md` §22 (line 2783), about 640 informative lines,
  kept in step with `tests/conformance/22-examples` by
  `tools/extract_examples.sh` and the `extract-examples` check
  (`Makefile:205`).
- **Problem.** The tutorial (checked) and the tour teach the same
  material.
- **Fix.** Delete §22, keeping a one-line pointer to the tutorial. The
  `22-examples` tests stay as ordinary conformance tests (update their
  README note). Delete `extract_examples.sh` and its stamp.
- **Size:** S, about −640 spec lines, −100 script lines, −1 check.
  **Risk:** none. **Status:** scheduled, CL7. **Source:** audit 2 L4.

### TD-L3. Retired identifiers inline

- **Where:** *Retired* rules in normative text: `type.opt.type`,
  `type.fn.no_type_result`, `ct.typekind.def`, `ct.typeinfo.offset`,
  `ct.insert.splice`, `instr.zone.name`, `instr.count.name`, and
  `v0.parse.full` and `v0.later.*` in §21; retired codes E0404, E0423,
  E0424 (and E0530, E0531) in Appendix C.
  `generic.param.type_needs_dollar` (`docs/spec.md:1220`) now says the
  opposite of its name.
- **Fix.** An appendix "Retired identifiers": id or code → what replaced
  it. Ids stay reserved (`tools/rule_ids.sh` checks uniqueness across
  both). Rename `type_needs_dollar` (for example
  `generic.param.type_plain`) and retire the old id.
- **Size:** S, about −5 lines net. **Risk:** none. **Status:** scheduled,
  CL7 (verify with `rule_ids.sh` and `coverage.sh`). **Source:** audit 2
  L5.

### TD-L4. §18 restates std

- **Where:** `docs/spec.md` §18.4–18.8 (from line 1980): mostly code
  blocks of `pub` signatures with contracts (`std.core.api`: "provide at
  least these declarations"), which are also in `std/*/*.w` with doc
  comments and generated again into `docs/std`. `conf.impl.std` already
  makes the shipped std sources part of conformance. S0 and S1 each
  needed "spec §18 amendments" to keep the copies in step.
- **Fix.** Keep §18.1–18.3 (entry, `System`, capability types), §18.5
  `std/raw`, §18.10–18.11 (`ast`, `lint`), and the semantic rules
  (`std.str.detail`, `core.fs.errors`, `std.map.order`,
  `std.fmt.write_any`, …). Replace the signature blocks with one rule: the
  API of a std module is its `pub` declarations and their contracts, with
  a link to `docs/std`. This also removes the "Tier 0 is normative in
  §18, Tier 1 by the generated reference" split (`std/STYLE.md` §13,
  TD-S11).
- **Size:** M, about −280 spec lines. **Risk:** low. **Status:**
  scheduled, CL13 (moved rules keep their ids; verify with `rule_ids.sh`
  and `coverage.sh`). **Source:** audit 2 L3.

### TD-L5. Stale documentation

- **Where:**

  | where | stale text |
  |---|---|
  | design.md decision 60 (`docs/design.md:618`) | "6.3 MB, 174k lines" (about 9.4 MB, 261 k at audit 2) |
  | compiler/README "The C target" → "Files" (`compiler/README.md:425–427`) | `cgen.w` holds "the call graph (address-taken functions, SCCs …)" (it is in `backend`); lists `w_Block` (gone in CL5) |
  | compiler/README "The bootstrap" (`compiler/README.md:496`) | "the runtime of `rt/` included" |
  | `docs/native-aarch64.md:20` and `:215` | `RT_*` in `native.w` and `native.RT_NAMES` (now `backend.RT_NAMES`) |
  | `docs/design.md:10` | "fork-join `parallel` loops and task blocks as the concurrency constructs", against decision 81 |
  | `docs/design.md:36` | "code as data (§8a, later)": it is implemented |
  | `docs/design.md:494` | the open question on instrumentation uses the removed `#count`/`#zone` syntax |

- **Fix.** About 40 edits; std's stale docs are TD-S11. (Audit 2's README
  "Testing" row is fixed.)
- **Size:** S. **Risk:** none. **Status:** scheduled, CL8. **Source:**
  audit 2 D1 (CL9 fixed its stage0 parts); audit 3 L8.

### TD-L6. The same thing described in several places

- **Where and fix.**
  - The checks are described in four places: the top `Makefile` header,
    README "Testing", compiler/README "Testing" and the
    `compiler/Makefile` header. Make the Makefile headers the one list;
    the READMEs get a paragraph and a link. About −100 lines.
  - The bootstrap is described in design.md §13, decision 60,
    compiler/README "The bootstrap", README "Building" and the Makefile
    header. Keep compiler/README's section and link to it. About −30
    lines.
  - design.md §16.1 (`docs/design.md:512`): M0–M4 (and M7) are done but
    keep full "Scope/Tests" lists, which duplicate decisions 73–77 and the
    tests. One line per finished milestone with its decision number.
  - The decision log: decisions 62–63 and 73–80 (`docs/design.md:620–638`)
    are 2–3 KB paragraphs, mostly of choices made while implementing. Keep the
    decision in one or two sentences; move the implementation notes to
    compiler/README.
  - `docs/std-plan.md` §2 (line 245, about 200 lines) is "to become
    `std/STYLE.md`", which it has: replace it with a pointer.
  - Tour and tutorial: both are wanted; TD-B1 keeps the tour honest. No
    merge.
- **Size:** M, about −25 KB of prose. **Risk:** none. **Status:**
  scheduled, CL12. **Source:** audit 2 D2.

### TD-L7. Remove `#insert`

- **Where:** spec §24.4 (`macro.insert.operand`), §13.8, E0911,
  `macro.hyg.hidden`'s numbering, `lex.directive.known`; std/ast's
  `Node.insert` (`std/ast/ast.w:71`); in the compiler `InsertDecl`, the
  `#insert` operand, `check/macro.w write_inv_name` and `simple_call`,
  `unparen`/`expansion` in lowering. Used only by its own tests (11 files
  in `tests/conformance`); no use in std or the tutorial.
- **Fix.** `@f(...)` with a function that returns `code` or `(code,
  Error(D))` covers it: `#insert ast.parse_list("…")` is
  `@ast.parse_list("…")`. Remove it and increment `ast.VERSION`
  (ER2 takes it from 3 to 4, so after ER2 this makes it 5).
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
  - The E05xx heading (`docs/spec.md:3857`) still says
    "instrumentation".
- **Fix.** One materialisability rule with a where-table (codes kept);
  fix the E05xx heading. Merging codes is a normative change with test
  relabelling; decision 65 did not adopt the first audit's D6 ("low
  value"), so it needs the user again.
- **Size:** S, about −10 spec lines. **Risk:** low. **Status:** the rule and the heading scheduled, CL17; the code merges declined (user, 2027-01-01: the specific codes stay). **Source:** audit 3 L5/L6; first audit D6.

### TD-L12. §15 "task blocks" clash with decision 81's tasks

- **Where:** spec §15.1–15.4 (`docs/spec.md:1587`): `parallel`, `reduce`
  and `worker` reserve 3 keywords and 10 codes (E0550–E0559) for a
  surface no milestone schedules.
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
  calls: `parse/parse.w:674` and `946`, `parse/expr.w:294` and `304`;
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

### TD-L15. `*_checked` to `std/math`

- **Fix.** `add_checked`, `sub_checked`, `mul_checked` become `std/math`
  generics; `min`, `max`, `abs` stay builtins
  (`builtin.minmax.expected`). `any_is(a, T)` could become a `std/meta`
  function (low value). Decision 65 did not adopt this (the first audit's
  D4: they take the expected type and fold at compile time); audit 2
  raised it again.
- **Size:** S–M, about −60 checker and lowering lines. **Risk:** medium
  (the trap location moves to a `requires`). **Status:** declined 2027-01-01 (user): they stay builtins; remove this item at the next survey. **Source:** audit 2 L6; first audit D4.

### TD-L16. The future of `bytes`

- **Problem.** `bytes` is cheap in the compiler and std uses it in two
  places (`bin_test.w`, `hex_test.w`). Its API effect is the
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

## Considered and kept

Surveys need not re-examine these unless something changes:

- `#tag`, `build_option` and registries are three different things (inert
  per-declaration data, a driver input, whole-program interning).
- Lints and macros: reading typed programs vs generating syntax.
- The `if v := opt` and `else` guard forms.
- `@check.*` vs `assert`: built on top of it, as design.md §8b says.
- The 6 type-introspection builtins are one mechanism (the interpreter's
  `ctinfo.w`); `#run`, `assert` and contracts stay, by §8b.
- The tour and the tutorial are both wanted.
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
