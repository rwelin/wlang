# w1 — the self-hosted W compiler

w1 is the W compiler written in W. It is written from the normative spec
(`docs/spec.md`), the IR description (`docs/ir.md`), the design notes
(`docs/design.md`) and the conformance suite (`tests/conformance/`) only.
stage0's sources are deliberately not used, so that w1 shows the spec and
suite are enough to rewrite the compiler. Where they were not enough, the
gap and the assumption w1 makes are recorded in [SPEC-GAPS.md](SPEC-GAPS.md).
stage0 misbehaviour found on the way is in [stage0-bugs/](stage0-bugs/).

Until w1 can compile itself (milestone 6e), it is built by stage0:
`stage0/build/w build --target=c` translates `src/` to C, and gcc compiles
that (`-std=c89 -O2`).

```
make -C compiler              build/w1
make -C compiler test         unit tests + conformance subset + parse-all + check-valid + check-self
make -C compiler check-asan   stage0's ASan build over the sources (bug 001)
make -C compiler bench        lex+parse and check throughput, w1 vs stage0
```

## Commands (milestone 6c-1)

```
w1 check [--lib] [--partial] [--std DIR] [--release] [--audit=on|off] [--stats]
         [--diag-format=human|codes] <dir|file.w>      load, lex, parse and type-check; exit 0/1
w1 run [flags] <dir|file.w> [args…]                    check, then run main in the interpreter
w1 test [flags] <dir|file.w>                           check (--lib), then run the root module's tests
w1 dump-ir [--all] [--release] <dir|file.w>            the IR of the root module (--all: every module)
w1 parse [--stats] [--diag-format=…] <dir|file.w>      lex + parse the root module only
w1 lex <file.w>                                        token dump
w1 dump-ast <file.w>                                   syntax tree as s-expressions
w1 build …                                             "not implemented yet" (exit 2)
```

`run` and `test` take the flags of `check` plus `--instrument=zones`,
`--trace-out=PATH` and `--profile-summary=PATH|-` (spec §23); `run --stats`
also prints the interpreter's instruction count and throughput. `run` exits
with main's status, 1 after compile errors (diagnostics on stderr), 134
after a trap (the §17.2 report on stderr after the program's output). `test`
prints `test "NAME" ... ok|FAIL` per test of the root module, the trap or
leak report and the captured output of failures, then `P passed, F failed`;
exit 1 if any failed. `--release` turns audits off (`--audit=on|off`
overrides), for `run`, `test` and `dump-ir`.

`check` loads the root module and everything it imports (§11), then
reports per spec §0.4: if any file has a lexical or syntax error, only
those (first per file); else the [later] constructs (E0001) if any; else
the checker's diagnostics, first per unit. Diagnostics are sorted by
(display path, line, column, code) and deduplicated.

- `--std DIR` is the std root; default `$W_STD`, else `<dir of argv0>/../../std`.
- `--partial` suppresses the temporary X diagnostics (below), so that code
  using generics or compile-time execution can be checked for everything else.
- `--release` / `--audit` decide whether audits are lowered (run, test,
  dump-ir); they never take part in constant-argument checking
  (`fn.requires.ct_audit`).
- `--stats` prints sizes and phase times (load, lex, parse, check split
  into declarations / bodies / purity+contracts+main).

### Temporary diagnostics X0800 and X0900

The checker does not instantiate generics and does not yet call the
interpreter for compile-time values (milestone 6c-2). Where a program needs either to be decided, w1 reports
**X0800** (a generic call, generic type or type function) or **X0900**
(a constant needing compile-time execution: a call of a user function or
`#run`) at the first such construct of a unit, but only if that unit has no
real error, and never in std. `--partial` turns them off. Everything else is
still checked, with the unknown parts typed `unknown` (an absorbing type that
suppresses cascades). conformance-scope.txt is exactly the tests of the
implemented commands for which w1 gives no X diagnostic. X diagnostics are
errors, so `run` and `test` do not start such programs (the testing aid
`W1_RUN_PAST_X=1` lets them start anyway, see Testing).

## Architecture

The compiler follows design.md §12: data-oriented, flat arrays indexed by
32-bit ids, no per-node allocation, explicit capabilities.

- **Capabilities.** `main(sys)` owns every capability. Phases receive only
  an allocator, the bytes they read, and a writer for output; no phase does
  I/O or allocates behind the driver's back. Out of memory is fatal (the
  compiler panics) so that the phases need no error plumbing for it.
- **Arrays, not pointers.** Every table is a `vec.Vec(T)` (a growable slice
  plus a length); entities refer to each other by `u32` index, 0 meaning
  "none". Lists of children are runs in a side array (`extra`):
  `[n, x1 … xn]`.
- **Tokens** are 12-byte records `{kind u8, flags u8, pos u32, aux u32}`:
  `aux` is the interned name id, the index of the literal's value
  (integers in `ints`, float spans in `floats`, decoded strings in one
  `strdata` buffer), or the rune of a character literal.
- **Syntax tree** nodes are 20-byte records `{kind u8, op u8, flags u16, tok
  u32, a, b, c u32}`; the meaning of `a b c` per kind is documented at the
  top of `src/ast/ast.w`. A node's location is a token index; line/column
  are computed only for diagnostics (lazy line table per file).
- **Interning.** Every identifier is interned once while lexing (FNV-1a,
  open addressing, `u64` slots holding hash and id). Keywords and
  directives are pre-interned with ids 1…39, so the lexer turns a name into
  a keyword by comparing its id.
- **Arenas.** Short-lived strings (messages, paths) go to an arena that is
  released at the end of the command.
- **Diagnostics** are collected as `{file, offset, code, message}` and
  rendered at the end (human form with the source line and a caret, or
  `--diag-format=codes`).

### Module layout

Each module is a directory under `src/` (the project directory), imported
as `name :: import "name"`.

| module | milestone | contents |
|---|---|---|
| `vec` | 6a | `Vec($T)`: growable arrays for zeroable element types |
| `intern` | 6a | identifier interner; keyword and directive ids |
| `source` | 6a | a source file: bytes, display path, lazy line table |
| `diag` | 6a | diagnostic list, sorting, dedup, human and codes rendering |
| `lex` | 6a | §2: tokens, automatic semicolons, literals and escapes, directives |
| `ast` | 6a | §3: the flat syntax tree; `dump` for tests and `w1 dump-ast` |
| `parse` | 6a | §3: LL(1) recursive descent, type context, shape checks, [later] constructs |
| `load` | 6a / 6b | root module files (6a); imports, std and project modules, module graph, import cycles (6b) |
| `types` | 6b | type table: hash-consed structural types, nominal types, layout and its status (§5, §14) |
| `check` | 6b / 6c | declarations, name resolution, typing, constants, contracts and purity, statements (6b); generics, comptime (6c) |
| `flt` | 6b / 6c-1 | float literals correctly rounded (`parse.w`), shortest round-trip formatting (`format.w`, trap.format.float) |
| `ir` | 6c-1 | the IR of docs/ir.md: module tables, instructions, sites, blobs; `dump.w` (§6) |
| `lower` | 6c-1 | checked tree → IR (ir.md §5), on demand per function |
| `interp` | 6c-1 | IR interpreter (ir.md §7): `w1 run`, `w1 test`; comptime in 6c-2 |
| `driver` | 6c-1 | `dump-ir`, `run`, `test` on a checked program |
| `ct` | 6c-2 | comptime: evaluation of constants, `#run`, type functions (through `lower` + `interp`) |
| `cgen` | 6d | IR → C89 (the C target) |
| `main.w` | all | the driver (§20.2): flags, commands, reporting |

### Milestones

- **6a** (done): lexer, parser, diagnostics, driver (`check` = lex + parse).
- **6b** (done): module loading (imports, packages), type table and layout, the
  checker core (declarations, expressions, statements, E03xx–E06xx).
- **6c-1** (done): IR, lowering, interpreter, `w1 run` / `w1 test` / `w1 dump-ir`,
  instrumentation.
- **6c-2**: generics and comptime (the checker calls the interpreter).
- **6d**: lowering complete, C backend (`w1 build`), instrumentation.
- **6e**: bootstrap: w1 built by stage0 (stage1) builds itself (stage2),
  which builds itself again (stage3); stage2 == stage3; commit the
  bootstrap C so stage0 is no longer needed.

### The checker (milestone 6b)

`src/check/` is one module in six files (float literal rounding moved to
`flt` in 6c-1): `check.w` (driver, symbols,
declarations, units, resolution, cycles, scopes), `value.w` (constant
values and exact integer/float arithmetic with traps), `texpr.w` (type
expressions, signatures, struct/enum/union/distinct definitions and
layout checks), `expr.w` (operands, untyped constants, conversions,
operators, selectors, indexing), `call.w` (calls, builtins, composite
literals, casts, format strings, constant-argument requires), `stmt.w`
(function bodies, statements, contracts, switch).

- **Symbols** (`Sym`) are one array for module-scope declarations,
  imports, locals, parameters and universe names; `Func` holds per-function
  data (signature type, first parameter symbol, purity flags).
- **Annotations** per file: `ty`, `sym` and `val` arrays indexed by node id
  (the checked type, the resolved symbol, the constant value). 6c's lowering
  reads these. `set_file` caches the current file's node, token and
  annotation slices in the Checker (hot path).
- **Units**: every module-scope declaration, every function body, every
  test body (local functions belong to the enclosing unit). Only the first
  error of a unit is reported (`err` returns early when `u.err` is set);
  errors elsewhere still produce absorbing types so later uses don't cascade.
- **Order.** `run`: universe → declare modules (E0302/E0303/E0004) →
  `System`/`Allocator` aliases → test headers → resolve every module-scope
  declaration in module and file order (demand-driven: `resolve` with states
  0/1/2; a cycle gives E0309 at the first declaration of the cycle in
  (path, position) order, from the `resolving` stack) → function bodies
  (job queue, so bodies see complete types) → test bodies → purity
  fixpoint (E0602) → constant-argument requires (E0608) → `main` (E0002/E0003)
  → pending X diagnostics.
- **Types** are `u32` ids into `types.Table`; structural types are
  hash-consed, so type identity is id equality. `T_ERR` and `T_UNKNOWN` are
  absorbing. Layout is computed on demand with a status (ok, cycle,
  incomplete — not cached —, too big, bad).
- **Constants.** A value is an id into `Checker.vals`; `Val` (value.w)
  holds integers as 64-bit patterns normalised to their type, f64 floats,
  strings, types, functions, errors, optionals, aggregates and unions.
  Untyped expressions are folded in the target type with traps →
  E0441–E0444. `V_DEFER` (id 1) marks a value that needs compile-time
  execution.
- **Purity**: each function records call edges and whether it is locally
  impure; a fixpoint marks impure functions; `PureReq` records where a
  pure context (contract, assert, pure function) called something, checked
  after the fixpoint (E0602). Function values (E0603) and panic (E0604) are
  immediate.

### Notes for 6c (from 6b)

- **Generics.** A generic function's `Func.ty` is `generic_sig`: its
  signature with every type that mentions a generic name replaced by
  `T_UNKNOWN`; its body is not checked. Calls go through `generic_call1`
  (checks the `$` arguments are compile-time, E0486) and then report X0800.
  Type functions return `type_opnd(T_UNKNOWN)`. Instantiation belongs where
  `generic_call1` now reports X0800: bind the generic names, intern the
  instance by (function, argument types/values), and queue its body as a job
  with the bindings in scope.
- **Comptime.** `ct_value` returns `V_DEFER` (and X0900) when an expression
  needs execution (`needs_ct`: a non-builtin call or `#run`). `c.ct_ctx` > 0
  inside constant initialisers and `#run` (used for E0904/E0905). Array
  lengths and enum values already go through `ct_value`, so plugging the
  interpreter in there makes them work.
- **const_calls**: a requires clause that calls a function with
  comptime-known arguments gets X0900 (`fn.requires.const_calls`, e.g. every
  `fmt.print` with a literal format); with the interpreter it is evaluated.
- X diagnostics are pending per unit (`Unit.xcode/xoff`) and flushed at the
  end only for units without a real error; remove them as features land,
  then regenerate the scope with `tests/gen_scope.sh build/w1`.

### IR, lowering and interpreter (milestone 6c-1)

**IR** (`src/ir/`). One `ir.Module` per command holds flat tables indexed by
`u32` (0 = none): `funcs`, `blocks`, `ins` (32-byte `Ins {op, flags, aux,
ty, dst, a, b, c, site}`), `regs` (register types per function), `lists`
(operand lists `[n, x…]`), `consts` (u64 patterns), `sites` (trap sites:
kind, file, offset, function, condition span, panic/assert format), `data`
(static bytes, deduplicated; offset 0 = ""), `blobs`/`bbytes`/`relocs`
(aggregate constants with string/function/poison relocations), and the
error and type-id name tables. A function's blocks and instructions are
contiguous; it is appended once lowered as a whole, so functions can be
lowered on demand in any order. Classes, sizes and the optional/union
layouts are the target layout of spec §14.2 (`ir.class`, `opt_niche`,
`union_payload_off`).

**Lowering** (`src/lower/`: `lower.w` functions, numbering, cleanup;
`lexpr.w` expressions, places, calls, builtins; `lstmt.w` statements).
It reads the checker's per-file `ty`/`sym`/`val` annotations (plus three
small additions in 6c-1: `val` records type operands, `sym` records the
symbols of `for` and `case` bindings, and the std/raw generic intrinsics
are typed without X0800).
- Block 0 is a prologue of cached constants (`const`, `str`, `func`,
  `blob`, `zero`, `frameref`), written once and never reassigned; code
  starts in block 1. Locals live in registers unless boxed or containing an
  array: those get a frame box (`frame_enter`/`frameref`, no `chkgen`).
- Places are register / value / memory with up to four pending index steps,
  resolved at the access as `chkbounds` → `refoff` → `refidx`, then
  `chkgen` (not for frame places) and `load`/`store`; multiple assignment
  freezes the registers a place depends on before any store.
- Defers are re-lowered on every exit path (static defers); `#zone` is a
  `zone_begin` plus a `zone_end` registered as the first defer of its
  block; `#count` lowers only with `--instrument=zones`.
- The epilogue runs `ensures` (only when the last `Error` result is `ok`,
  or there is none), `frame_exit`, `ret`; `requires` are checked at entry
  (site kind `requires`, so the report gets `called from`); `old(e)` values
  are taken at entry.
- Error ids and type ids are numbered at `lower.init` (`err.id`,
  `generic.any.ids`, G26). Display names follow `fn.name.display`.
- A construct the lowering cannot handle yet (a non-raw generic call, a
  value that needs compile-time execution) turns the whole function into one
  `trap` with site kind `unsupported` (G29).
- Cleanup: jump threading, `br` with equal targets, unreachable blocks,
  merging a block into its only predecessor, renumbering.

**Interpreter** (`src/interp/`: `interp.w` state, segments, entry points;
`prep.w` prepared code; `exec.w` the main loop; `trap.w` reports;
`intrin.w` intrinsics and `#foreign`; `host.w` System, `run_main`,
`run_test`; `instr.w` recorder and outputs).
- Memory is ir.md §7.1: virtual addresses `segment << 32 | offset`, every
  access checked against the segment's host buffer (`invalid access`
  instead of corrupting w1). Segment 1 code (function values `1<<32 | id`,
  `HOSTBIT | k` for host functions), 2 static (poison header, static header
  at 80, `data` from 96), 3 frame region (2 MiB header pool + 64 MiB box
  stack, G28), 4 host objects, 5… one per heap allocation (header at 0,
  payload at max(16, align); free bumps the generation and keeps the header,
  freed segments are reused under the next generation).
- Prepared code: each function is prepared on its first call into 32-byte
  `XIns {op u16, v u16, a b c d e f t u32}` (registers → frame offsets,
  types → value kinds, constants decoded and relocated into a pool, blocks
  → instruction indices, specialised forms for 64-bit arithmetic,
  comparisons, loads/stores and moves). Integer registers are 8-byte slots
  kept sign/zero-extended; aggregates their size rounded to 8.
- The main loop is a `switch` with an explicit frame stack (≤ 100 000
  frames, 32 MiB value stack); only host functions that call back into W
  (fs.list_dir through a W allocator) nest `exec`. The hot paths use
  `std/raw` loads and stores on host pointers (unsafe code), so the
  generated C has no access checks there.
- Traps format the §17.2 report into `it.report` and return false up the
  loop (no unwinding): `w run` prints it, `w test` resets the stacks and
  goes on. All open zones are closed with `trap: true`.
- The host System forwards to the compiler's own capabilities; `w test`
  uses a second System with captured stdout/stderr and a leak-checking
  allocator (allocation site: the innermost non-std frame's current call).

### Notes for 6c-2

- **Entry point for comptime:** `interp.init(a, &m, prog, names, sys,
  to_any(&lowerer), lower.lower_cb)` then `interp.call_func(&it, f, args)`
  with the argument bytes (each parameter's register bytes, rounded to 8)
  returns `.ok` (result bytes in `interp.result(&it)`), `.trap` (report in
  `interp.trap_report(&it)`) or `.unsupported`. Set `it.steps` ≥ 0 for a
  budget (decremented per jump/branch/call; `.step_limit` when exhausted).
  To evaluate an expression, lower it as a thunk function (`IRF_THUNK` is
  reserved) and call it; results that are references point into interpreter
  segments and must be converted to checker values (`check.Val`) by reading
  segment memory (`interp.view`, `get_u64`).
- The interpreter never imports `check` or `lower` (lowering is a callback
  `fn(ctx: any, f: u32) -> bool`), so `check` can import `interp` without a
  module cycle once lowering of thunks is driven from `ct`.
- `--instrument` must be ignored at compile time (`instr.ct`): keep
  `it.instrument` false in the comptime interpreter.
- Lowering of generic instances: `lower.func_of` creates IR functions per
  checker function; an instance should get its own checker `Func` (or a
  key) and annotations for its body, then `call` instructions to it are
  ordinary.
- Type ids are numbered once at `lower.init` from the annotations; with
  instantiation, the types reaching `to_any` etc. inside instances must be
  added before numbering.

## Testing

- **Unit tests**: `test` blocks in the modules (`lex/tests.w`,
  `parse/tests.w`, and tests in `vec`, `intern`, `source`, `diag`, `load`,
  `check`),
  run interpreted by stage0: `make unit` (`cd src && w test --all .`).
- **Conformance subset**: `make conformance` runs `tests/conformance/run.sh`
  with build/w1 on the tests of [conformance-scope.txt](conformance-scope.txt)
  (known failures: [conformance-known-failures.txt](conformance-known-failures.txt),
  empty): 774 tests — every `check` test, every compile-error test of `w
  check`/`w run`/`w test`, and every run, trap, test and instr test — except
  those for which `w1 check` reports X0800/X0900.
  [conformance-out-of-scope.txt](conformance-out-of-scope.txt) lists the
  other 199 with the reason: 143 comptime (X0900, mostly `fmt.print` with a
  literal format, whose `requires` is a constant-argument call, G20), 50
  generics (X0800: std/mem, std/list, std/map … calls and generic tests),
  6 need `w1 build` (kind c-run). Regenerate both with
  `tests/gen_scope.sh build/w1` and review the diff.
- **past-x** (informational): `make past-x` runs the 193 out-of-scope
  run/trap/test/instr tests with `W1_RUN_PAST_X=1`, which lets w1 run a
  program whose only diagnostics are X0800/X0900; 125 pass (the others reach
  a generic call or a comptime value and trap `unsupported`).
- **check-valid**: `tests/check_valid.sh` runs `w1 check` on every valid
  program of the suite w1 cannot run yet (kinds run, trap, test, instr,
  c-run; 247 programs): no E diagnostics allowed (173 get only X ones).
- **check-self**: `w1 check --partial` on `src/` and on `tests/std_all`
  (a program importing every std module, checked with `--lib`).
- **parse-all**: `make parse-all` lexes and parses every `.w` file of the
  suite (1034 files) and checks the lexical/syntax diagnostics are exactly
  the expected ones (none for all files except those whose test expects an
  E01xx/E02xx code).
- Unit tests of `flt` (correct rounding at the edges; shortest round-trip
  formatting); conformance covers the checker, lowering and interpreter.

## Performance

### Interpreter (milestone 6c-1)

Raspberry Pi 5, `make bench` (`tests/interp_bench.sh`), `w1 run --stats`:

| program | IR instructions | w1 run | throughput | stage0 `w run` (process) |
|---|---|---|---|---|
| `tests/bench/fib.w` (fib(32), 7 M calls) | 56.4 M | 0.75 s | 75 M instr/s | 0.37 s |
| `tests/bench/loop.w` (boxed array loop) | 300 M | 2.51 s | 119 M instr/s | 1.92 s |

Prepared code is kept per function (ir.md §7.2) and nothing is allocated
per instruction. The main loop keeps the frame pointer, code, operand
lists, prepared-function table and segment tables in locals and uses raw
host loads/stores; calls copy parameters directly into the callee's slots.
Remaining costs are the generated C's (stack probes per call, the
`vec.push` of a frame record, block-0 constants re-materialised on every
call); w1's own C backend (6d) and immediate operands in prepared code are
the next steps.

### Checker (milestone 6b)

Raspberry Pi 5, `make bench`, best of 3 process times:

| | w1 | stage0 | ratio |
|---|---|---|---|
| lex+parse, 1M lines of `stage0/bench/gen.sh` (27.8 MB) | 0.88 s | 0.28 s | 3.2× |
| check, 0.98M lines of `stage0/bench/gen_check.sh` (27.1 MB, + std) | 2.55 s | 0.81 s | 3.1× |
| of which load (read+lex+parse) | 0.88 s | 0.32 s | 2.7× |
| of which check | 1.66 s (declarations 0.37, bodies 1.17, rest 0.05) | 0.49 s | 3.4× |
| `w1 check --partial src` (11.8k lines) | 0.036 s | 0.016 s | |

Check throughput is about 590 klines/s (lex+parse ≈ 1.1 Mlines/s). gprof
shows no single hot spot: the biggest items are the generated C's own
costs, which w1 cannot change from W source: the access-check helper
`w_rd32` (≈15 %, called once per checked read through a reference) and the
zeroing of every local `Opnd` record at function entry (removing those
`memset`s by hand gives ≈ 9 % on check). In W source, caching the current
file's node/token/annotation slices in the Checker saved ≈ 5 %; replacing the
interner's byte loop by a string `==` made lexing slower (the view needs a
UTF-8 validation), so that was reverted. As in 6a, closing the gap needs
better code generation (6d/6e) rather than source changes.

### Milestone 6a

Raspberry Pi 5, the 1M-line synthetic file of `stage0/bench/gen.sh`
(27.8 MB, 7.34 M tokens, 4.53 M nodes), `make bench`:

| | lex | parse | process total |
|---|---|---|---|
| w1 (stage0 C target, gcc -O2) | 0.47 s | 0.42 s | 0.90 s (≈ 1.1 M lines/s) |
| stage0 (`w parse`, hand-written C) | 0.16 s | 0.11 s | 0.28 s |

w1 is about 3.2× slower than stage0's C front end. The generated C
keeps every safety check of the spec (bounds, generation checks on each
access through a reference, overflow checks, stack probes per call) and
accesses struct fields by `memcpy`; gprof shows the time spread over the
token and node pushes and the scanning loop rather than one hot spot.
`--release` and `-O3` make no measurable difference. Better code generation
by w1 itself (6d/6e) and `#unchecked` hot loops ([later]) are the ways to
close the gap.
