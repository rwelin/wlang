> **Plan (approved 2026-12-31).** The user approved recommendations 1–7 and 9.
> Decision 8 was changed: watches and conditional breakpoints get **full W
> expressions** in every mode in the end. The path language of §3.5 ships first
> (D2) as a strict subset of W, and a later milestone (DX, after D2) checks
> expressions in an isolated checker context and evaluates them with the IR
> interpreter over a MemView. Milestones and order: `docs/roadmap.md`.
> **Retire:** each milestone moves what it implements into the spec (§20,
> one informative sentence), `w1 help`, and user documentation (a debugger
> chapter in docs/tutorial), and deletes the matching sections here; the
> file is deleted when D8 is done. `file:line` references are to main at
> 46c8b8a and drift.

# A debugger for W: compile-time code, macros, and programs

References are `file:line` in `compiler/src` unless a path says otherwise.

## 0. Summary

One debugger core serves compile-time evaluation, macro expansion and
`w1 run`. It is built from four pieces, and each piece is also used for
something other than the debugger:

1. **Statement markers.** A new IR instruction, `line`, comes before each
   statement and each loop test. Lowering emits it only when debugging is
   requested. The interpreter stops on it, the native backend turns it into
   a line table, and the C backend turns it into `#line`. With debugging
   off, the IR is exactly what it is today, so the cost is zero.
2. **Debug tables.** These record which register or box holds each local,
   and over which range of markers. Lowering already knows this
   (`symreg`/`symbox`, lower/lower.w:108-109). The tables are produced
   under the same flag.
3. **The quote origin of synthetic tokens.** This is a side table in `syn`
   that records which quote token each spliced token came from. The
   diagnostic note that spec §24.7 asks for ("written by the quote at …")
   needs the same table. So do `w1 expand` and the debugger's "quote
   position".
4. **An event hook on compile-time evaluation** (`ct.eval_cb`,
   ct/ct.w:80). It fires "evaluation begins / ends / traps / restarts",
   with the query kind (`expr`, `call`, `macro`, `macro_expr`). Four things
   use it: the debugger's macro and `#run` breakpoints, `w1 expand`, and
   later `--profile-compiler-summary` (spec §23.8).

The debugger itself is a new module, `compiler/src/dbg`. It holds
breakpoints, stepping, frames, a value printer and a small expression
language, and has two front ends: a line-oriented REPL (first) and DAP
over stdio (second). The interpreter reaches it through a hook struct, the
way it already reaches the checker through `ValueHook` (interp/code.w:11).
`interp` therefore does not import `dbg`.

Native programs come later. w1's ELF writer would emit a DWARF line and
frame subset, so gdb, perf and addr2line work, plus a W-specific
`.w_debug` section with variables and types. A W-written debugger, `wdb`,
would reuse `dbg`'s printer and REPL over a ptrace "target".

## 1. Principles and constraints

- **Zero cost when off.** Without `--debug`, the following are identical
  to today: lowering, the IR, prepared code and the main loop. The only
  checks that remain are on cold paths: a nil check in `raise`
  (interp/trap.w:137), and one per compile-time evaluation in
  `ct.eval_cb`.
- **One mechanism.** The same markers serve breakpoints, stepping, native
  line tables and C `#line`. The same type walk prints values in the
  interpreter and in `wdb`. The same event hook serves macro debugging,
  `w1 expand` and compiler profiling.
- **No dependencies, and C89 bootstrap unaffected.** The debugger is W code
  in w1. `bootstrap/w1.c` contains it like the rest of w1, and stage0 is
  untouched (decision 65 D5).
- **Debugging does not change behaviour** (`build.mode.same_behaviour`).
  `line` has no effect and charges no steps (`limit.ct.step_count` is
  unchanged), and allocation ids and expansion order are unchanged. The
  only exceptions are commands that intentionally change state (`set`,
  later `call`).
- **Deterministic.** Compile-time evaluation is deterministic (spec §13.5).
  The debugger uses this to make transcripts testable and, later, to offer
  reverse stepping by re-execution (§9, D9).

## 2. The mechanism: markers and debug tables

### 2.1 The `line` instruction

- **IR (`ir/ir.w:21`, `docs/ir.md` §4.9).** Add the op `line` with no
  operands. Its `site` is a site of a new kind, `SiteKind.stmt`
  (ir/ir.w:118), whose position is the statement's first token. With
  `aux = 1` it marks function entry. The dump shows it as
  `line !stmt L:C`. `ir.clean` (ir/opt.w:271) treats it as having an
  effect, so it is not deleted and does not move.
- **Lowering.** `Lowerer` gets `pub lines: bool`, next to `instrument`
  (lower/lower.w:83). When `lines` is set:
  - `stmts` emits `line` at lower/lstmt.w:59, where it already sets
    `l.stmt_tok`. It skips `const_decl`, and skips blocks, which emit their
    own markers.
  - `loop` (lower/lstmt.w:361) emits it before the condition or iteration
    test, so `next` stops on the loop line at every iteration.
  - `lower_func` emits an entry marker (`aux = 1`, at the function's name)
    before the `requires` checks. A function breakpoint can then show the
    arguments of a call whose precondition is about to fail.
  - The statement of an expansion (lower/lstmt.w:79-82) gets one marker at
    the invocation, and the spliced statements get their own markers. By
    `macro.loc.rule` those markers mostly carry the invocation's position,
    which is what `next` needs (§3.2).
- **Interpreter preparation (interp/prep.w:155, :164).** `prepare` already
  skips `nop`. It skips `line` the same way unless `it.dbg` is set. In
  debug mode it prepares `line` as `XOp.line`, with `e` = site, `a` = the
  marker's ordinal in the function, and `v` = 0 (disarmed) or 1 (armed).
- **The main loop (interp/exec.w:110-262).** Add one case to the switch:

  ```
  case .line:
      if x.v != 0 || it.dmode != 0 {
          if !dbg_line(it, pc -% 1) { return fin(it, cnt, false) }
          code = code_ptr(it); xlp = …; pfp = …; npf = …; sg = segs_of(it)   // as after host_call (:189-195)
      }
  ```

  `dbg_line` decides whether to stop (§3.2). If it stops, it calls the
  hook, which runs the REPL synchronously. The interpreter is frozen with
  its frames intact. The reload of cached pointers after the call is the
  pattern host calls already use: a stop may prepare functions (to resolve
  a breakpoint) or allocate. `it.dmode` is the step mode, 0 when merely
  running.

**Cost.** Off, there are no markers and the switch is unchanged. With
`--debug` and nothing armed, each statement costs one dispatch and two
compares; interpreting is expected to slow by about 5–15%. Armed
breakpoints cost nothing extra: they are a field patched in place in
`it.code`, and `XIns` is never reallocated during a stop. Patching `v`
instead of replacing the instruction means no "original instruction"
table is needed.

**Rejected:** a per-instruction check in every case. That costs on every
instruction even with debugging on, and needs a position for
non-trapping instructions, which the IR does not have (ir.md §3: only
trapping instructions and calls have sites). Also rejected: a second copy
of `exec` for debugging, since two loops would drift apart.

### 2.2 Debug tables (`ir.Module.dvars`, under `lines`)

| Table | Entries | Source |
|---|---|---|
| `dvars` | `{func, name, type, reg, box, lo, hi, kind}`: `kind` is param, local or binding; `reg` is an IR register (0 if boxed); `box` is a box offset + 1; `[lo, hi)` is the range of marker ordinals over which the local is in scope | `declare_var` (lower/lstmt.w:145) records `lo` = the current marker count, and `pop_scope` (lower/lstmt.w:16) closes `hi` for the scope's locals; parameters cover the whole function |
| sites of kind `stmt` | positions of markers | `site()` (lower/lower.w:680) |

The interpreter's register offsets (`it.roff`, discarded after
`prepare`, interp/prep.w:131-136) are kept per function in debug mode, as
an `xl` list in `PFn`. That maps `dvars.reg` to frame bytes. A boxed local
is at `Frame.box + box - 1` in the frame segment.

There are no "globals": W has no module variables (decision 8). The
debugger shows module constants from the checker's values (`print
mod.NAME`), which is enough.

### 2.3 Quote origins (`syn`)

The checker locates spliced code at the invocation (decision 75(2)): every
synthetic token gets `cp.pos` in `synth` (syn/copy.w:259). The store token
it was copied from still knows its origin `TokInfo{file, tok}`
(syn/syn.w:46), which is the quote template's token in the macro's file,
but this is lost at the splice.

Proposed: `synth` records `(dst token, origin file, origin token)` in a
per-file `origins` vector. Tokens are appended, so the vector is sorted by
token and is searched by binary search. The cost is about 12 bytes per
synthetic token, only during expansion. It can stay on always, because
diagnostics want it too (§4.4). `syn.origin(f, tok) -> ?Pos` is the
query. Together with the expansion registry (`c.exps`, `Exp{file, node,
inst, root, lo, hi, depth}`, recorded by `exp_add` at check/macro.w:522), every spliced node has:

- the chain of invocations;
- the quote position that wrote it.

## 3. The debugger core (`compiler/src/dbg`)

```
dbg/dbg.w     Session: breakpoints, step state, the stop loop, commands
dbg/frames.w  frames and locations (interp target), checker pseudo-frames
dbg/show.w    values by type: the printer (TypeView + MemView, shared with wdb)
dbg/expr.w    the path-expression language: watches, conditions, print
dbg/repl.w    the CLI front end (script mode for tests)
dbg/dap.w     the DAP front end (later)
```

The interpreter side is small:

```
pub DbgHook :: struct { ctx: any; stop: fn(ctx: any, it: *Interp, why: Stop, pc: int) -> bool }
pub Stop :: enum u8 { line; entry; trap; done; restart }
Interp.dbg: ?DbgHook;  Interp.dmode: u8;  Interp.ddepth: int;  Interp.dline: u32
```

### 3.1 Breakpoints

| Kind | Command | Mechanism |
|---|---|---|
| file:line | `break shapes.w:12` | Arms (`v = 1`) every prepared `line` whose site is on that line. Functions not yet prepared are armed in `prepare` by looking up the pending breakpoints of their file; the lookup is a sorted list scanned by file. If no marker is on the line, the breakpoint moves to the next line that has one (as gdb does). |
| function | `break geom.area`, `break main.f.fn@3:9` | Arms the entry marker of the IR functions with that display name (`IrFunc.name`), including every instantiation of a generic function. |
| trap | `break trap`, `break trap bounds,stale`, `break requires` | Stop at the end of `raise` (interp/trap.w:137), before `rec_close_all` at :177, with frames still live and the report text written. After `continue`, the trap proceeds; a trap cannot be resumed past. |
| macro expansion | `break @derive.hash`, `break @*` | Uses the ct event hook (§4.1): stops when an expansion begins whose callee is that function. |
| `#run` / ct | `break #run`, `break ct shapes.w:30` | Uses the event hook: stops when an evaluation of kind `expr` begins at a `#run` operand (or at any constant position on that line). |
| expansion failure | `break fail` | Stops on an E0921 failure (`failed`, check/macro.w:301, called at :398), before the diagnostic. |
| leak / stale | `break leak` | Runtime only (§6). |

**Conditional breakpoints.** `break L if EXPR` evaluates `EXPR`
(§3.5) in the stopping frame on each hit, and resumes silently if it is
false. `ignore N K` skips the first K hits. Hit counts are kept per
breakpoint.

### 3.2 Stepping

Stepping uses the step state `(dmode, ddepth = it.frames.n, dline = the
marker's line)` and is decided entirely in `dbg_line`:

- **`step`:** stop at the next marker whose line differs, or at any
  marker after a call or return (the depth changed).
- **`next`:** stop at the next marker at depth ≤ `ddepth` whose line
  differs, or at the same marker again (the next loop iteration).
- **`finish`:** stop at the first marker at depth < `ddepth`. Its value
  is printed from the frame of the returned call:
  - the `ret` list of results is still in the callee's frame bytes;
  - `dbg` reads it before the next marker by recording the callee's frame
    offset at `finish` time.
- **Returning to the host.** If a step reaches the `ret` to the host
  (exec.w:236, `cpc < 0`), `call_func` (interp/interp.w:496) fires
  `Stop.done`. For a compile-time evaluation that is "evaluation of
  `#run` at x.w:4 = 42"; for a macro, it is the result code (§4.2).

All three compare only frame depth and site lines, so they cost nothing
beyond the marker check. **Spliced code is one line by default:** its
markers carry the invocation's position, so `next` over `@check.eq(a, b)`
is one step. `step` *into* an expansion uses the quote origins (§2.3) as
the line, which steps through the code the quote wrote, shown at the
quote position in the macro's source. This is the "step through spliced
code" view (`set step-quote on` makes it the default).

### 3.3 Frames and locations

`bt` lists `it.frames` (interp/interp.w:96-105) from the top:

- the current position: the top frame's last marker site, or the trap
  site;
- for each caller: `call_site(it, i)` (interp/trap.w:128), the same
  positions trap reports use. This covers through spliced code by
  `macro.loc.rule` (`trap.loc.generated`).

Each frame shows:

```
#1  geom.area (shapes.w:12:5)   in the expansion of @derive.hash at shapes.w:3:1,
                                written by the quote at std/derive/derive.w:41:13
```

The expansion chain comes from `c.exps` (each spliced token's node lies in
some `[lo, hi)`), and the quote position from `syn.origin`. Thunks
(`IRF_THUNK`) are shown as `<constant at FILE:L:C>`, `<#run at …>`,
`<expansion of @m at …>`.

**Compile-time evaluation also adds checker pseudo-frames** under the
interpreter frames, from `c.evals` (`EvalFrame{file, tok, unit}`,
check/ctexec.w:110):

```
[checker] evaluating the constant N at a.w:3
[checker] expanding @m at b.w:9
```

These show why the checker is running this code: a nested evaluation
triggered by checking another body. `up` and `down` move between frames;
pseudo-frames have no locals.

### 3.4 Values

`dbg/show.w` prints a value from `(MemView, TypeView, address or register
bytes, type)`:

- `MemView` for the interpreter is `interp.view` (interp/interp.w:294).
- `TypeView` for the interpreter is `types.Table` and `types.layout`.
  `wdb` gets both from `.w_debug` (§5.2). This is the only abstraction the
  printer needs.

| Type | Output |
|---|---|
| integers, floats, bool, rune | integers in decimal (`/x` for hex), floats by `trap.format.float`, bool as `true`/`false`, a rune as a character literal |
| enums, `Error` | member name; `error_name` |
| struct, array | `T.{ f = …, … }`; arrays and slices limited to 16 elements (`set print-elements N`) |
| union, optional | `.variant(payload)`; `none` or the payload, decoded by niche (decision 5) |
| `string` | quoted, up to 200 bytes; a stale string is shown as stale, not read |
| `*T`, `[]T` | `*T @heap#12+16 gen 3 → T.{…}`. A **stale** reference: `STALE (expects gen 3, heap header has gen 4: freed at pool.w:40 in pool.release ← main.run)`, from the debug allocation history (§6). Poison: `poison`. |
| `any` | `any(T) → value`, by the type id (in the ct module, the type index, ir.md §8) |
| `code` (ct) | `code#123 = <ast.format text>` via syn's canonical formatter (`syn.write_node`, used at lower/lower.w:691); `print/node c` shows one level as `ast.Node` |
| `type` (ct) | the canonical type name (`types.name`) |
| function value | its display name |

`locals` shows the `dvars` in scope at the frame's marker ordinal.
`args` shows the parameters, and `print X` shows one of either.

### 3.5 Expressions: watches, conditions, `print`

**Proposal:** a small path language evaluated by the debugger over the
`MemView`. It is not W compiled by the checker.

```
expr  := cmp | path
cmp   := path ("==" | "!=" | "<" | "<=" | ">" | ">=") (literal | path)
path  := NAME ( "." NAME | "[" INT "]" | ".*" | ".len" )*   | "mod.CONST"
```

This takes about 300 lines and has no side effects. It cannot trap the
program. It works the same in `wdb`, and it is safe in the middle of
checking. Evaluating W expressions with the checker would mean
re-entering the checker in the middle of a unit with a frame's scope,
lowering a thunk with the frame's registers by reference, and running it
nested. During compile-time debugging, the checker is exactly the code
that is suspended. That is a large, fragile surface, rejected for now and
**user decision 8** for later. The later version would apply to `w1 run
--debug` only, after checking has finished.

- **`watch PATH`** re-evaluates at every marker while it is set, and
  stops when the value's bytes change. Showing the old and new values,
  this is a data breakpoint without hardware. It costs one evaluation per
  marker, which is acceptable in debug mode.
- **`display PATH`** prints at every stop.

## 4. Compile-time and macro debugging

### 4.1 The event hook

`check.CtHooks` (check/check.w:228) gains no new fields. The hook lives in
`ct`, which already sees every evaluation, so `dbg` is wired in the
driver:

- `ct.Ct` gets `pub events: ?CtEvents`. These are callbacks
  `begin(q)`, `end(q, status, value)` and `restart(q, need)`.
- `begin` fires in `eval_cb` before `call_func` (ct/ct.w:97).
- `end` fires after `to_val`/the report (ct/ct.w:98-104).
- `restart` fires when `ct_run` re-runs an evaluation after `.need`
  (check/ctexec.w:126-141). This is signalled through `q`, with a new
  `q.round` counter that `ct_run` increments; `eval_cb` reports
  `restart` when it is greater than 0.
- `q.kind` tells `#run` and constants (`expr`), constant-argument calls
  and clauses (`call`), and macros (`macro`, `macro_expr`) apart. The
  location is `q.file`, plus `c.evals`'s top `tok` for the invocation.

The same callbacks drive `w1 expand` (D0) and, later,
`--profile-compiler-summary` (spec §23.8), so the hook is not
debugger-only.

### 4.2 What the user sees at an expansion

```
$ w1 check --debug shapes
(wdb) break @derive.hash
(wdb) run
expansion of @derive.hash at shapes.w:3:1  (depth 1, in module main)
  T    = Point                          ($ argument)
  opts = code#41  `.{ seed = 7 }`
(wdb) step                              # into the macro body
std/derive/derive.w:88  ti := type_info(T)
(wdb) next 5
(wdb) print items
items = []code len 2: [`h = combine(h, v.x)`, `h = combine(h, v.y)`]
(wdb) finish
result (before splicing, 7 nodes):
  hash_Point :: fn(seed: u64, v: Point) -> u64 { … }
spliced at shapes.w:3:1 as nodes 912..919; hidden names: hash_Point@1
(wdb) continue
```

- **The arguments as code.** These are `q.args`. A `code` parameter is a
  view handle and prints with `ast.format`. Other parameters are checker
  values, printed through `ct.to_val`'s inverse, the value text the
  `ValueHook` already produces (interp/code.w:14).
- **The result before splicing.** This is the `end` event's value (a
  `code` handle). For a `(code, Error(ast.Failure))` macro, the failure
  and its `at` are shown, with `at` located by `macro.loc.rule`.
- **After splicing.** An optional `spliced(file, lo, hi)` callback at
  check/macro.w:496 reports the node range, and `suits` failures
  (E0922, :485) stop with the category that was wrong. This is the one
  hook in the checker itself (a field on `Checker.opt`, nil when off).
- **Nested expansions** (an expansion that produces invocations) appear
  as nested `begin` events with depth (`depth_of`, check/macro.w:474).

### 4.3 Interaction with checking

- **Units and suspension.** A breakpoint hit in an evaluation that is
  then abandoned (`.need`: the evaluation called a function whose body was
  not checked yet) is hit again when the evaluation re-runs. The debugger
  prints `restart: evaluation needs geom.area checked first (round 2)`.
  `set skip-restarts on` suppresses stops in rounds already seen at the
  same marker count.
  - The checker may run other evaluations in between, while checking
    `geom.area`. They appear as their own `begin`/`end` with checker
    pseudo-frames.
- **Parallel checking (`--jobs`, later).** `--debug` implies `--jobs=1`
  in the first version. The design keeps the cost of multiple jobs low
  later:
  - the session (breakpoints, settings) is separate from per-`Interp`
    step state;
  - each worker's `Interp` has its own hook context;
  - a stop on one worker parks the others at their next marker or
    evaluation boundary;
  - DAP's thread model maps one worker to one thread.

  Expansion order is deterministic (decision 76(3)), so a transcript is
  the same under any number of jobs once workers are serialised for the
  debugger.
- **Step limits.** Time spent stopped does not count; steps are counted
  in `jmp`/`br`/`call` only (exec.w:148, :151, :184). `--debug` keeps
  `--ct-steps`, and `break steps` stops at an E0902 with the stack, through
  the same `raise` path, since `step_trap` (interp/trap.w:348) ends in it.

### 4.4 Spin-offs that need no debugger (milestone D0)

- **`w1 expand <prog>`.** This prints each expansion in canonical form, in
  expansion order, with the invocation location, its arguments and the
  result. The spec §24.7 note already allows such a command. It is the
  cheapest, highest-value macro diagnosis tool, and it is testable like
  `dump-ir`. Flags: `--expand-only=@m`, `--depth=N`.
- **Expansion notes in diagnostics.** These are
  `in the expansion of @m at a.w:3:1, written by the quote at m.w:41:13`,
  from `c.exps` and `syn.origin`. Human format only; codes are unchanged
  (`diag.format`).
- **`--trace-ct`.** A one-line-per-evaluation log from the same events
  (`ct expr a.w:4 ok 1203 steps`). It is cheap, and useful in
  `--diag-format=codes` CI runs where an interactive debugger is not
  possible.

## 5. Debugging programs at run time

### 5.1 Phase 1: `w1 run --debug`, `w1 test --debug`

This is the same core. `driver/run.w:60` creates `lower.init(…)` with
`lines = o.debug` and sets `it.dbg`. Program and debugger share stdio, so:

- **Commands.** `--debug-commands=FILE` reads commands from a file (the
  test mode, §7), or from stdin otherwise. Then the program's stdin is
  `/dev/null` unless `--debug-stdin=FILE` is given.
- **Output.** The program's stdout and stderr stay the driver's
  (`build.driver.stdout`). The REPL writes to stderr, prefixed `(wdb)`.
- **`w1 test --debug`.** `break test "name"` arms the test thunk's entry
  marker (`IRF_TEST`). A failing test stops on the trap before the runner
  resets (host.w test runner, `interp.reset` at interp/interp.w:508).

### 5.2 Phase 2: native executables

**Emitting.** `w1 build --target=linux-aarch64 -g`:

- Lowering uses `lines`.
- `native/func.w` emits no code for `line`. It records `(code offset,
  site)` into a line table.
- Under `-g`, IR registers that are variables (`rflag = 1`,
  lower/lower.w:107) are homed in frame slots at fixed `x29`-relative
  offsets: `ra.w` does not allocate them, as at -O0. Every `dvar` then has
  one location for its whole range, so there are no DWARF location lists.
  **User decision 3**, since it changes the code of `-g` builds (not
  behaviour).
- `elf.w` writes unloaded sections after the segment, next to `.symtab`
  (docs/native-aarch64.md §2).

**Format.** Recommended: **both, generated from one table**.

- **DWARF subset (interop):** `.debug_line` (v5 line program: files,
  rows at each marker, `is_stmt`) and `.debug_frame` (one CIE: CFA =
  x29 + 16, x29 at CFA − 16, x30 at CFA − 8, which is true of every
  function by the fixed prologue, docs/native-aarch64.md §4). Optionally,
  later, `.debug_info` with subprograms only. This is about 350 lines and
  gives gdb, lldb, perf and addr2line file:line, line breakpoints and
  unwinding.
  - Rejected for now: DWARF types and variables. W references, slices,
    optionals with niches, unions and `any` would print as raw structs in
    gdb anyway. Pretty-printers would need Python in gdb, an external
    dependency.
- **`.w_debug` (fidelity):** a small versioned binary table:
  - functions → marker table (pc, site);
  - `dvars` with frame offsets;
  - a **serialised type table** in the shape of `type_info` (spec §13.7:
    kind, size, align, fields `{name, offset, type}`, members, variants,
    niche);
  - a pointer to the site and text tables already in the image.

  `wdb`'s `TypeView` reads it. Documenting it in
  `docs/native-aarch64.md` keeps "the spec and docs suffice to rewrite the
  compiler".

Alternatives: **DWARF only** costs much more DWARF (types and locations)
for worse W display. **W-only** loses gdb and perf, which are free value.
**User decision 2.**

**`wdb` (`tools/wdb`, W, built for linux-aarch64).** It has a `Target`
interface with two implementations, so the core's printer, expressions,
REPL and DAP are shared:

```
Target :: struct { read: fn(…), regs: fn(…), set_break: fn(pc), cont: fn(), step: fn(), … }
```

- The interpreter target wraps `Interp`, so `dbg` itself is written
  against `Target` from D1 on. It is a thin layer.
- The ptrace target uses:
  - `fork` + `PTRACE_TRACEME` + `execve`;
  - `BRK #0` (0xD4200000) planted at the line-table pcs;
  - `PTRACE_GETREGSET NT_PRSTATUS`;
  - `PTRACE_SINGLESTEP` to step off a breakpoint;
  - `process_vm_readv` or `PTRACE_PEEKDATA` to read memory.

  Line stepping plants temporary breakpoints at the next markers of the
  current function and at the return address (the frame record at
  `[x29+8]`), not instruction-by-instruction stepping. Frames come from
  the `x29` chain (always valid, `mem.target.frame_pointers`) and the
  existing call table. Traps: a breakpoint on the runtime's trap entry
  (`std/rt` report functions, found by `.symtab`) stops before the report,
  with frames intact. Leaks: likewise on the leak reporter.
- **What it needs: `fork`/`execve`/`ptrace`/`waitpid` from W.**
  - The `System` cannot start processes (compiler/README.md, "w1 cannot
    run a C compiler").
  - `#foreign` is rejected on native (`mem.target.native_foreign`).
  - The syscall intrinsic is runtime-only (decision 61).

  Either a new capability (`sys.process.spawn_traced` → a `Tracee`
  capability with `peek`/`regs`/`cont`) or an unsafe `std/os/linux`
  module over the syscall intrinsic. **User decision 4.** The capability
  fits W's explicit-injection design (design.md §6) better. It is also
  testable with a fake.

### 5.3 Phase 3: C-target executables

- Under `-g`, `cgen` emits `#line L "path"` before the C statement of each
  marker. It already has one C local per register.
- It names variable registers after their W locals (`x__r12`, from
  `dvars`), so gdb's `print x__r12` works and `info locals` is readable.
- References print as their C struct `{addr, gen, hoff}`.
- About 150 lines. This is the cheapest way to get gdb on real
  executables today, before native `-g`.

## 6. Interaction with existing features

- **Trap reports.** `--debug` stops on every trap by default
  (`break trap` is preset; `delete trap` turns it off). The stop shows
  the report text (`it.report`), then the frames. After `continue`, the
  trap completes as without the debugger, with the same exit status 134,
  the same report and the same E0901.
- **Contracts.** A `requires` trap is raised in the callee's frame, with
  the "called from" line from the caller (interp/trap.w:152). The stop
  shows `#0` = the callee at its entry, so the arguments are visible, and
  `#1` = the caller at the call. `break requires` is a trap filter.
  `ensures` shows the results, which are in registers at the check.
- **Checked references and the allocation history.** In debug mode,
  `heap_alloc`/`heap_free` (interp/interp.w:396, :432) record the call
  stack (call-site ids of the frames, up to 8) into the segment entry. `Seg`
  already has `site` and `seq`; add `fsite` and stack slices in a debug side
  vector, so `Seg` is unchanged when off. Then:
  - a stale reference prints where it was allocated and freed (§3.4);
  - `info alloc PATH` shows the history of the referent;
  - the leak report (host.w:455-470) lists the full allocation stack, not
    only the innermost user site;
  - `break leak` stops after the test returns, with the leaked
    allocations listed.

  Generation numbers are shown in the debugger (they are
  implementation-defined in reports, `trap.msg.impl_defined`, but useful
  here).
- **Instrumentation.** It is independent; both can be on. `info zones`
  shows the recorder's open zones (`rec`, interp/instr.w). Time spent
  stopped is excluded from zone timings by pausing the recorder clock
  during a stop: the stop hook calls new `rec_pause`/`rec_resume` functions. `std/prof`
  (M7) changes nothing here, since zones become ordinary calls.
- **Lints.** A lint run is one compile-time call of `run_lint`
  (decision 77(1)), so `break ct` on the `#lint` operand and function
  breakpoints in lint code work unchanged.
- **`parallel for` (later).** In the interpreter, tasks run on one host
  thread or are scheduled cooperatively. A stop shows task identity as a
  pseudo-frame. Natively, `wdb` stops all threads with `PTRACE_INTERRUPT`
  (DAP threads). This is designed for, not built.
- **Determinism and reverse stepping (later, D9).** A compile-time
  evaluation is a pure function of its inputs, and jobs are idempotent
  (ir.md §8). `back` can re-run the same evaluation from the start and stop
  one marker earlier. `dbg` counts markers executed, so a position is
  `(evaluation, marker count)`. This gives time travel with no recording.
  For `w1 run`, host calls (clock, stdin, fs) would be recorded on the
  first run and replayed.

## 7. Spec impact and tests

- **Normative: nothing.** Debugging is a tool of the implementation. Spec
  §20 could gain one informative sentence: "An implementation may provide
  a debugger. Running a program under it without commands that modify
  state does not change observable behaviour (`build.mode.same_behaviour`)."
  `w expand` is already in the §24.7 note.
- **Documented:**
  - `docs/debugger.md`: commands, the event model, markers, `dvars`,
    `.w_debug`;
  - `docs/ir.md` §4.9: `line`, `SiteKind.stmt`;
  - `docs/native-aarch64.md`: `-g`, the sections;
  - `compiler/README.md`: flags;
  - the Tour of W: one page once D1/D3 land, per the "keep the Tour
    updated" memory.
- **Tests (`compiler/tests/debug/`, implementation tests, not conformance).**
  A test is `NAME.w` (or a directory), `NAME.cmds` (one command per line,
  `# cmd: check|run|test`), and `NAME.out`, the exact transcript. In the
  transcript, each command is echoed after `(wdb) `, followed by its
  output. Generations, segment numbers and addresses are printed in a
  stable form (`heap#N` numbered by allocation order, not raw segment
  ids), so transcripts are deterministic. A runner script in the style of
  `tests/conformance/run.sh` runs them as `make debug-test`, part of
  `check`. Further tests:
  - `w1 expand` gets `.stdout` goldens;
  - DAP gets `NAME.dap.in` (JSON requests) and `NAME.dap.out`;
  - native: one `wdb` script test and a `readelf --debug-dump=line` smoke
    test, optional, run only when readelf exists;
  - **off-cost guard:** `dump-ir` output with and without the flag is
    byte-identical when `--debug` is absent.

## 8. Milestones

Each milestone is sized for one agent and ordered by value. Line counts
are W lines including tests.

| # | Milestone | Contents | Lines | Needs |
|---|---|---|---|---|
| **D0** | Macro diagnosis without a debugger | syn quote-origin table (§2.3); ct event hook (§4.1); `w1 expand` and `--trace-ct`; expansion-chain notes in human diagnostics (§4.4); goldens | ~450 | decision 6 (flag names) |
| **D1** | Debugger core + CLI, interpreter | `line` op (IR, dump, clean, prep, exec); `Lowerer.lines` markers and `dvars`; `DbgHook`, `Target` (interp); file:line and function breakpoints; step/next/finish; `bt`; `locals`/`args`/`print` for scalars, enums, strings, structs; REPL with `--debug-commands`; `w1 run --debug` and `w1 check --debug`; harness + `make debug-test` | ~1100 | decisions 1, 6 |
| **D2** | Values and expressions | full `show.w` (unions, optionals, slices, refs, `any`, `code`, `type`); path expressions; conditional breakpoints, `ignore`, `watch`, `display`; `set` | ~650 | decision 8 |
| **D3** | Compile-time and macro front end | `break @m`, `#run`, `ct`, `fail`; expansion begin/end stops with args and result; step into macro bodies; `step-quote`; checker pseudo-frames; restart events; `--jobs=1` under `--debug` | ~500 | — |
| **D4** | Traps, contracts, memory | break on trap kinds, `requires`; debug allocation history; stale-reference provenance; `info alloc`; `break leak`; `w1 test --debug` | ~450 | — |
| **D5** | C target `-g` | `#line` from markers, named locals | ~150 | decision 2 (only `-g` name) |
| **D6** | DAP | minimal JSON (or `std/json`), the DAP requests needed by VS Code-style clients (initialize, launch, setBreakpoints, setFunctionBreakpoints, setExceptionBreakpoints = traps/expansions, threads, stackTrace, scopes, variables, evaluate, continue/next/stepIn/stepOut, disconnect); program output as `output` events | ~800 | decision 5 |
| **D7** | Native debug info | `-g` homing of variables; line table from markers; `.debug_line`, `.debug_frame`; `.w_debug` (lines, vars, type table); smoke tests with readelf/gdb when present | ~700 | decisions 2, 3 |
| **D8** | `wdb` for native | ptrace target (needs decision 4 first, likely a small std/capability milestone of its own, ~300); breakpoints, stepping, frames, values via `.w_debug`; trap and leak stops | ~1200 | decision 4 |
| D9 | Reverse stepping (ct, then run) | marker counting; re-execution to N−1; host-call recording for `run` | ~400 | later |
| D10 | UI front end | the immediate-mode UI (design.md §10) over the same session API as DAP | — | after the UI library |

**Recommended order:** D0 → D1 → D3 → D2 → D4 → D5, then D6/D7/D8 as
editors and native work demand. D0 alone answers "macros must be easy to
diagnose". D1 + D3 together answer "step through compile-time code and
macro expansion". The REPL comes before DAP: DAP needs the same session
API plus JSON, and the REPL is what the tests drive. The UI comes last and
reuses the DAP-shaped session API.

## 9. Decisions for the user

1. **Command language.** gdb's names and abbreviations (`break`/`b`,
   `next`/`n`, `step`/`s`, `finish`, `bt`, `print`/`p`, `up`/`down`,
   `info`, `watch`, `display`). Recommended: yes, a subset; users know
   them.
2. **Native debug format.** DWARF line+frame subset **and** `.w_debug`
   (recommended), DWARF only, or W only. Also the flag name: `-g` or
   `--debug-info`.
3. **`-g` changes native code generation** (variables homed in frame
   slots, as at -O0). The alternative is location lists from linear-scan
   intervals, which are more complex. Recommended: home them.
4. **How a W program can trace another process** (for `wdb`): a
   `Tracee`-style capability in `System` (recommended) or an unsafe
   `std/os/linux` over the syscall intrinsic. This touches spec §18.2 and
   decision 61's "intrinsics are runtime-only".
5. **DAP's JSON:** a small private reader and writer in `dbg` now, moved
   to `std/json` later (recommended), or wait for `std/json`.
6. **Flags.** `--debug` on `check`, `run` and `test` (compile-time stops
   apply to all three; `run` and `test` also stop at run time); `w1
   expand`; `--trace-ct`; `--debug-commands=FILE`; `--debug=dap`.
   Whether `w expand` should become a spec-listed command (§20.2) or stay
   w1-only (recommended: w1-only; the §24.7 note suffices).
7. **The quote-origin table always on** (it serves diagnostics as well),
   about 12 bytes per synthetic token, or only under `--debug` and in
   human diagnostics. Recommended: always.
8. **Watch and condition expressions.** USER DECISION (2026-12-31): full W
   expressions are the goal, in every mode, for uniformity; a cost is paid only
   when used. The path language ships first (in D2) as a strict syntactic and
   semantic subset of W, so no user-visible change when full expressions land.
   Full expressions come in their own milestone after D2: they are checked in an
   isolated checker context (read-only shared type tables, so a suspended
   compile-time evaluation is not re-entered), and they are evaluated by the IR
   interpreter over a MemView (the tracee's memory for wdb, so calls to program
   functions are interpreted from their IR).
9. **Spec text:** one informative sentence in §20 (recommended), or
   nothing.

## 10. Risks

- **Re-entrancy during a stop.** The REPL must not call into the checker
  or lower while an evaluation is suspended. The design avoids this:
  printing uses only memory, types and the code store, and expressions
  are paths. The pointer reload after a stop (§2.1) covers `prepare` for
  breakpoint resolution.
- **Marker placement in clean and fusions.** `line` sits only at
  statement starts, so the prep fusions (`brlt64`, compare+branch; native
  combinations, docs/native-aarch64.md §7) within a statement are
  unaffected. The native combination matcher must skip `line` when it
  looks at "the instruction right after". A test (`-g` vs not, same
  output) guards this.
- **Generic bodies.** Markers and `dvars` are per instantiation, since
  lowering runs per instantiation. Breakpoints by line arm every
  instantiation, and `bt` shows instantiation display names.
- **Interpreter slowdown under `--debug`** (about 5–15% estimated). It
  should be measured once on the machine, outside the heavy lock rules,
  with one small benchmark.
