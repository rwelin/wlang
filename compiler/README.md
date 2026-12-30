# w1 — the self-hosted W compiler

w1 is the W compiler written in W. It is written from the normative spec
(`docs/spec.md`), the IR description (`docs/ir.md`), the design notes
(`docs/design.md`) and the conformance suite (`tests/conformance/`) only.
stage0's sources are deliberately not used, so that w1 shows the spec and
suite are enough to rewrite the compiler. Where they were not enough, the
gap and the assumption w1 makes are recorded in [SPEC-GAPS.md](SPEC-GAPS.md).
stage0 misbehaviour found on the way is in [stage0-bugs/](stage0-bugs/).

Since milestone 6e w1 compiles itself: `../bootstrap/w1.c` is w1 translated
to C by w1, and `make bootstrap` at the top level builds the compiler from
it with nothing but a C compiler (see "The bootstrap" below). For
development, `make` in this directory still builds `build/w1` with stage0
(`stage0/build/w build --target=c` translates `src/` to C, gcc compiles it
with `-std=c89 -O2`): that build is the second, independent route to the
same compiler, and its output must equal `bootstrap/w1.c`.

```
make -C compiler              build/w1
make -C compiler test         unit tests + conformance + parse-all + check-valid + check-self
                              + test-c + test-c-emul + test-native + self + self-native
                              + bootstrap-fresh
make -C compiler test-c       the C target: whole conformance suite, std and unit tests as C
make -C compiler test-c-emul  the same with -DW_EMULATE_I64 -DW_NO_POSIX (a C89-only host)
make -C compiler bootstrap-fresh  ../bootstrap/w1.c is what the current src and std give
make -C compiler test-c-asan  the same with ASan + UBSan (run by the top-level check-all)
make -C compiler self         stage2 (w1 built by w1) builds itself; stage3.c == stage2.c
make -C compiler check-asan   stage0's ASan build over the sources (bug 001)
make -C compiler bench        lex+parse and check throughput, w1 vs stage0; the C target
make -C compiler test-native  the native target: conformance suite, std and unit tests natively
make -C compiler self-native  build/w1n (w1 built natively) builds itself identically
make -C compiler bench-native native executables vs C -O2, w1n vs gcc -O2 builds of w1
```

## Commands (milestone 6d)

```
w1 check [--lib] [--std DIR] [--release] [--audit=on|off] [--ct-steps=N] [--stats]
         [--diag-format=human|codes] <dir|file.w>      load, lex, parse and type-check; exit 0/1
w1 run [flags] <dir|file.w> [args…]                    check, then run main in the interpreter
w1 test [flags] <dir|file.w>                           check (--lib), then run the root module's tests
w1 dump-ir [--all] [--release] <dir|file.w>            the IR of the root module (--all: every module)
w1 parse [--stats] [--diag-format=…] <dir|file.w>      lex + parse the root module only
w1 lex <file.w>                                        token dump
w1 dump-ast <file.w>                                   syntax tree as s-expressions
w1 build --target=c [-o OUT.c] [--test [--all] | --lib] [flags] <dir|file.w>
                                                       the program as one strict-C89 file
w1 build --target=linux-aarch64 [-o OUT] [--test [--all]] [flags] <dir|file.w>
                                                       a static aarch64 Linux executable
```

`build` (spec §20, stage0's CLI) needs `--target=c`: w1 cannot run a C
compiler (the `System` cannot start processes, G35), so it only writes the
C (default `NAME.c`); compile it with `cc -std=c89 [-pedantic-errors] -o
prog OUT.c -lm`. `--test` builds the test runner (tests of the root module,
`--all`: of every project module) instead of `main`; `--lib` emits the root
module's functions with external linkage and no `main`. It takes the flags
of `check` and the instrumentation flags (`--instrument=zones`,
`--trace-out`, `--profile-summary`: baked into the program).

`--target=linux-aarch64` (milestone 7a, [docs/native-aarch64.md](../docs/native-aarch64.md))
writes a static ELF executable (default name: the program's name) with
w1's own code generator, encoder and ELF writer, and the runtime in W
(`std/rt`) — no C compiler, assembler, linker or libc. `chmod +x` it
before running (the v0 `Fs` cannot set permissions). `#foreign` is
rejected on this target (`mem.target.native_foreign`); `--lib` is not
supported.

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
those (first per file); else the first [later] construct of each file
(E0001, `v0.later.report`) if any; else
the checker's diagnostics, first per unit. Diagnostics are sorted by
(display path, line, column, code) and deduplicated.

- `--std DIR` is the std root; default `$W_STD`, else `<dir of argv0>/../../std`.
- `--ct-steps=N` is the step budget of one compile-time evaluation
  (`limit.ct.steps`, default 10⁹; E0902 when exhausted).
- `--release` / `--audit` decide whether audits are lowered (run, test,
  dump-ir); they never take part in constant-argument checking
  (`fn.requires.ct_audit`).
- `--stats` prints sizes and phase times (load, lex, parse, check split
  into declarations / bodies / purity+contracts+main) and the numbers of
  instantiations and compile-time evaluations.

### Generics and compile-time execution

Since milestone 6c-2 w1 implements all of spec §12 and §13 except the
[later] parts (`#system`, `#insert`, caching across builds): generic
functions are instantiated per call (inference §12.2, one checked body per
instantiation, E0801–E0813, E0890), type functions are executed and
memoised, and constants, `#run`, array lengths, enum values, case values,
`$` arguments, compile-time `requires` clauses and constant-argument
`requires` clauses that call functions are evaluated by running the IR in
the interpreter (E0901–E0907). The temporary X0800/X0900 diagnostics of
milestones 6b/6c-1, `--partial` and `W1_RUN_PAST_X` are gone. E0903
(`limit.ct.heap`) is not reachable: without `#system` ([later]) v0
compile-time code has no heap (G33).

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
  directives are pre-interned with ids 1…42, so the lexer turns a name into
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
| `check` | 6b / 6c-2 | declarations, name resolution, typing, constants, contracts and purity, statements (6b); generics (`generic.w`), compile-time execution from the checker's side (`ctexec.w`) (6c-2) |
| `flt` | 6b / 6c-1 | float literals correctly rounded (`parse.w`), shortest round-trip formatting (`format.w`, trap.format.float) |
| `ir` | 6c-1 | the IR of docs/ir.md: module tables, instructions, sites, blobs; `dump.w` (§6) |
| `lower` | 6c-1 | checked tree → IR (ir.md §5), on demand per function |
| `interp` | 6c-1 | IR interpreter (ir.md §7): `w1 run`, `w1 test`, compile-time execution (6c-2) |
| `driver` | 6c-1 | `dump-ir`, `run`, `test` on a checked program |
| `ct` | 6c-2 | compile-time execution behind `check.CtHooks`: the compile-time IR module, thunks, results → checker values |
| `cgen` | 6d | IR → C89 (the C target) |
| `native` | 7a | IR → A64 machine code and a static ELF (the linux-aarch64 target): `a64.w` encoder, `func.w` code generation, `ra.w` register allocation, `elf.w`, `native.w` (tables, linking) |
| `main.w` | all | the driver (§20.2): flags, commands, reporting |

### Milestones

- **6a** (done): lexer, parser, diagnostics, driver (`check` = lex + parse).
- **6b** (done): module loading (imports, packages), type table and layout, the
  checker core (declarations, expressions, statements, E03xx–E06xx).
- **6c-1** (done): IR, lowering, interpreter, `w1 run` / `w1 test` / `w1 dump-ir`,
  instrumentation.
- **6c-2** (done): generics and compile-time execution (the checker calls the
  interpreter through module `ct`).
- **6d** (done): C backend (`w1 build --target=c`), the runtime in `rt/`,
  instrumentation on the C target; stage2 builds itself identically.
- **6e** (done): bootstrap: the C of w1 built by w1 is committed as
  `bootstrap/w1.c`, a fixpoint (w1 built from it regenerates it byte for
  byte); stage0 is no longer needed to build W.
- **7a** (done): the linux-aarch64 target (`w1 build --target=linux-aarch64`):
  own A64 encoder and ELF writer, runtime `std/rt` in W, linear-scan
  register allocation; the whole conformance suite passes natively (except
  `#foreign`), and w1 built natively builds itself identically.

#### Code as data (M0 done; M1–M7 planned)

Macros, tags and lints (spec §24, §6.6, §13.7–§13.11, §18.10–§18.13;
design `docs/design.md` §8a, rationale `docs/macros-decision.md`). The full
plan, with every conformance test to add, is design.md §16.1; in short:

| M | Scope | Conformance tests | Stays [later] |
|---|---|---|---|
| **M0** (done; w1 only, stage0 is frozen) | lexer: `@` (E0109), `$(`, `#quote`/`#tag`/`#lint`; parser: invocations (operand, statement with trailing block, top level), quotes, unquotes and list splices, tags, `#lint`, `#insert` as operand; shape checks E0222–E0225; E0001 at the first [later] construct of each file (D2); `w1 dump-ast` shows the new nodes | `21-v0/later_*` per construct and the LL(1) cases; E0109; `02-lexical/at_sign` → E0109; `03-syntax` E0222–E0225, E0201 for `f() {` | all semantics |
| **M1** | compile-time-only functions (§13.9; E0424 retired), `type_info` and accessors, `offset_of` | `13-comptime/type_info_*`, compile-time-only cases (E0485 at `main`, E0486, E0906, `?type`); updated `05-types/type_no_runtime`, `type_runtime_field`, `12-generics/fn_type_param_not_comptime` | `code` |
| **M2** | `code`, quotes, `std/ast`, `#insert`/`@` in expression and statement position, trailing blocks, hygiene, location rule, E0911/E0920–E0922/E0924/E0925/E0990/E0991, `std/check` | `24-code/` (conversions, round trip, mapping and `ast.format` goldens, `source`, `parse_*`), `24-macro/` (categories, callee, arguments, failures, hygiene, locations, limits), `18-library/check_*` | module scope, tags, lints |
| **M3** | module-scope invocations, waiting lookups, hidden declarations (E0923), generated tests, `#tag` (E0912), tag queries, `ast.doc`, `ast.decl_of`; `std/enums`, `std/derive`, `@json.derive`, `@flags.derive`, `@soa.derive` | `24-macro/` phasing (forward references, waiting `m.X`, E0907 cycles, E0302, E0004, per-instantiation), hidden names; `06-declarations/tag_*`; standard-macro tests | lints; `#system` arguments (with the compile-time `System`) |
| **M4** | `#lint`, `std/lint`, warnings, `lint.deny`, `--lint`, parallel lint jobs | `24-lint/` (codes lines, exit statuses, `--lint=off/deny`, trapping lint, no lints after errors, view queries, cross-module reads) | build-program lint policy |
| **M5** | cross-build cache for expansions and lints, `--profile-compiler` zones, `--profile-compiler-summary`, `w expand`, `--instrument-only` | summary lines in `23-instrumentation`, driver usage errors | JIT of compile-time code |
| **M6** | w1's own sources may use macros, once stage0 no longer builds w1 | — (regenerate `bootstrap/w1.c`) | — |
| **M7** (needs M2) | `build_option` (E0913), static registries (`StaticId`, `static_*`), `prof.now`/`prof.record` in the interpreter, C runtime and `std/rt`, `std/prof` (`@prof.zone`, `@prof.count`, `@prof.zoned`); then `#zone`/`#count`, E0530/E0531 removed | `23-instrumentation` rewritten with `@prof.*` (same summaries), name and purity errors, `13-comptime/build_option_*`, `13-comptime/registry_*` | `--instrument=functions`, sampling, allocation profiling |

stage0 implements only M0; tests of later milestones go into its
known-failure list (after M7 that includes the instrumentation tests).
w1's sources stay macro-free until M6.

### The checker (milestone 6b)

`src/check/` is one module in eight files (float literal rounding moved to
`flt` in 6c-1; `generic.w` and `ctexec.w` came with 6c-2): `check.w` (driver, symbols,
declarations, units, resolution, cycles, scopes), `value.w` (constant
values and exact integer/float arithmetic with traps), `texpr.w` (type
expressions, signatures, struct/enum/union/distinct definitions and
layout checks), `expr.w` (operands, untyped constants, conversions,
operators, selectors, indexing), `call.w` (calls, builtins, composite
literals, casts, format strings, constant-argument requires), `stmt.w`
(function bodies, statements, contracts, switch), `generic.w`
(inference, instantiation, type functions, instantiation names),
`ctexec.w` (what is executed, the evaluation loop, E09xx).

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
  (job queue, so bodies see complete types; instantiation bodies are
  queued as they are created) → test bodies → purity fixpoint (E0602) →
  constant-argument requires (E0608) → `main` (E0002/E0003); the job queue
  is drained again after each phase that can instantiate. At the end the
  annotations of the generics' own node ranges are cleared (only
  instantiations have annotations there).
- **Types** are `u32` ids into `types.Table`; structural types are
  hash-consed, so type identity is id equality. `T_ERR` and `T_UNKNOWN` are
  absorbing. Layout is computed on demand with a status (ok, cycle,
  incomplete — not cached —, too big, bad).
- **Constants.** A value is an id into `Checker.vals`; `Val` (value.w)
  holds integers as 64-bit patterns normalised to their type, f64 floats,
  strings, types, functions, errors, optionals, aggregates and unions.
  Untyped expressions are folded in the target type with traps →
  E0441–E0444. `V_DEFER` (id 1) marks a value that is unknown after an
  error elsewhere (absorbing).
- **Purity**: each function records call edges and whether it is locally
  impure; a fixpoint marks impure functions; `PureReq` records where a
  pure context (contract, assert, pure function) called something, checked
  after the fixpoint (E0602). Function values (E0603) and panic (E0604) are
  immediate.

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
- A construct the lowering cannot handle turns the whole function into one
  `trap` with site kind `unsupported` (G29). Since 6c-2 no valid program
  reaches it (no function of any run/trap/test/instr conformance program
  has one in `w1 dump-ir --all`); it remains as an internal-error guard,
  and in the compile-time module it makes an evaluation fail.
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

### Generics and compile-time execution (milestone 6c-2)

**Instantiation** (`check/generic.w`). A generic's `Func` keeps its
`fn_expr` node range `lo ..= node` (the parser records the first node of
the literal in the `fn_expr` record). A call infers the bindings (§12.2:
parameters left to right; `$` parameters from their arguments, other
parameters by matching the argument's type against the pattern — `$T`,
`*P ?P []P [N]P [$N]P`, `F(P…)` of a type function through the
type → instantiation map `type_inst`, anything without unbound names by
identity), looks the bindings up in the generic's instantiation list
(compile-time values compared by value, types by identity,
`generic.inst.cache`) and otherwise creates an `Inst` with its own `Func`
(`F_INST`): the signature and the compile-time `requires` clauses are
evaluated in the *generic context* (the generic's file and module, its
bound names as constants, nothing of the caller; `$T` in a parameter type
names the binding), then the body is queued as a job and checked with the
bindings in scope. `Func.ty` is the full signature, `Func.rty` the runtime
one (without `$` parameters, which become constants in the body). The call
node's callee gets the instance's function value, so lowering emits an
ordinary call.

Each `Inst` owns `ty`/`sym`/`val` annotation arrays for the generic's node
range; `inst_enter`/`inst_leave` swap them with the file's annotation
arrays (an involution, so nesting is LIFO-safe; `Inst.on` prevents a
second swap), and checking or lowering an instance — or a function nested
in one (`Func.ictx`) — works on the file's arrays as for any function.
Inference while an instance of the same generic is swapped in uses a
per-generic scratch set. Display names are the generic's name plus the
arguments (`main.id(string).helper`, `type.name.ct_value`); a nominal type made by a type
function instantiation is renamed to the instantiation's canonical name.
Errors in an instance body get the instantiation chain in human output
(`in main.b(i64), instantiated at a.w:1:30`). Local generics record the
enclosing block's names; any reference to one of them from inside the
generic is E0811.

**Compile-time execution** (`check/ctexec.w`, `src/ct/`). `check` cannot
import `lower`, so it calls `Options.ct: ?CtHooks` with a `CtQuery` (an
expression node of the current file and its type, or a function with
constant arguments). Module `ct` creates, on the first query, a
compile-time `ir.Module`, a lowerer in compile-time mode (`lower.init_ct`:
audits on, no instrumentation, a type's id is its type index, `type_id`
lowers to a trap of site kind `ct_type_id`, error ids numbered
syntactically up front with a reverse table) and an interpreter with
`it.ct` (reports with the compile-time call stack). A query lowers a thunk
(`lower.thunk` / `lower.call_thunk`), runs it with the step budget and
converts the result bytes into a checker value by the type's target layout
(strings copied out of interpreter memory, function values mapped back to
checker functions, references → E0906). A call of a function whose body
is not checked yet stops the run with status `need`: the checker checks
that body (if it is being checked — `F_BUSY` — that is E0907) and runs the
query again. A symbol cycle reached while an evaluation is active is E0907
too (`ct_cycle`). Either way the evaluations on the cycle are the frames
started since the busy function began (`Func.ebase`) or since the symbol
began resolving, and `report_cycle` reports the first of them in source
order and fails the others (`ct.cycle.report`). Constant
requires clauses with calls (`fn.requires.const_calls`) use a budget of
10⁵ steps and fail silently (`fn.requires.const_limit`); their results are
cached. The compile-time module lives only while checking; the program is
lowered afresh afterwards and sees only the checker's values.

### The C target (milestone 6d)

`cgen` translates the IR module (every function reachable from `main`, the
tests, or the `--lib` root module's functions, lowered on demand) into one
C file: a header comment and configuration macros (`W_TEST`, `W_INSTR`,
`W_LIB`, trace paths), the runtime's part 1 (`rt/head.h`), the types, the
static data, the site table, prototypes, blobs and globals,
`w_init_consts`, the functions, the glue tables (error names, type names,
tests), and the runtime's part 2 (`rt/body.c`). The runtime is written in
`rt/` as ordinary C and embedded as raw strings into `src/cgen/rt.w` by
`rt/embed.sh` (a Makefile rule; both are committed, so a checkout builds
without running the script). The generated C and the runtime compile
warning-free under `gcc -std=c89 -pedantic-errors -Wall -Wextra -Werror` at
-O0…-O3, natively and with `-DW_EMULATE_I64`, and are clean under ASan +
UBSan.

- **Files.** `cgen.w`: driver of the translation, names and mangling (`wf_`
  + display name sanitised and made unique), static data (the poison header
  at 0, the static header at 80, string bytes from 96), strings/blobs/zero
  templates as globals, the call graph (address-taken functions, SCCs for
  the stack probe, which functions need `w_cs`), `#foreign` declarations.
  `ctype.w`: C types (scalars, `w_ref`/`w_slice`/`w_any`, `w_Block`, structs
  with W field names, arrays as `struct { T a[N]; }`, flag optionals `{ v;
  s; }`, byte-array fallbacks), `typedef char w_check_…[cond ? 1 : -1]`
  layout checks, member paths for `extract`/`insert`. `cfunc.w`: one C
  function per IR function.
- **Functions.** Registers are locals `rN`; block-0 constants defined once
  are substituted (literals, `w_sK`, `w_gK`, function names) and their
  globals are emitted only when used; pure instructions with unread results
  are dropped (fixpoint over the function); a `chkgen` is dropped when the
  same header (the register's version, or the root it was derived from by
  `refoff`/`refidx`/`subslice`/`mov`) was checked earlier in the block with
  no call or raw store in between; labels only for jump targets that are
  not the next block; `switch` on ≤32-bit values is a C `switch`. Every
  check is a compare and a cold `W_NORET` call (`w_trap*`) before the
  operation it guards; narrow wrapping arithmetic goes through `w_u32`, 64-bit
  through the `W_*` macros. The stack probe (`W_DEEP()`: one compare of
  `__builtin_frame_address(0)` with `w_stack_lim`) is emitted only before
  calls that may recurse (the callee in the caller's SCC, or indirect calls
  in a recursive function). `w_cs` (the caller's site, for `requires`
  reports and frame-region exhaustion) is set only before calls to
  functions that need it and before indirect calls; `w_us` (leak sites)
  only in test builds, in non-std functions.
- **Runtime** (`rt/`). Floats are formatted exactly (trap.format.float.exact: bignums in base 10⁴, no `printf`/`strtod`, so `f32` is not double-rounded and every host gives the same text); float `min`/`max` are `w_fmin`/`w_fmax` (builtin.minmax.float). Traps with the §17 report (sites and texts are
  offsets into one static table), the heap (size classes on `malloc`,
  in-line 16-byte headers, generations bumped on free, retired headers
  never reused, double/foreign/static/frame free detection), the frame
  region (64 MiB of boxes, 65536 headers), the `System` on stdio/POSIX
  (`opendir` for `list_dir`, `getenv`, `clock_gettime`), the test runner
  (captured output, leak report), instrumentation (§23: Chrome trace JSON,
  profile summary). The stack budget is 64 MiB (the soft `RLIMIT_STACK` is
  raised when allowed).
- **#foreign** symbols (`"lib:sym"` → `sym`) are called directly with
  `extern` declarations unless a header the runtime includes declares them;
  then, unless the W type matches, through a `volatile` function pointer to
  the W view (`div`, `strlen` returning `u64`, …). 64-bit integers cross as
  `long`/`unsigned long` (`W_TOC_*`/`W_OFC_*`).

### Notes for 6d (from 6c-2)

- **Lowering completeness.** No function of a valid conformance program
  lowers to an `unsupported` trap any more; remaining gaps are outside the
  lowering: `#foreign` calls run only through the interpreter's host table
  (anything else traps `unsupported` at the call).
- **Which functions to emit.** Every checker function with `F_DONE`,
  except generics (`F_GENERIC`: they have no IR, only their instances do),
  `#foreign` declarations, and compile-time-only functions
  (`check.ct_only`: type functions and functions with a `type` parameter or
  result) — see `driver.w`'s dump loop. Instances are ordinary `Func`s
  (`F_INST`) with `Func.rty` as their runtime signature; the IR call
  instructions to them are ordinary `call`s. `lower.lower` swaps the
  instance annotations itself, so any driver can call it.
- **Names.** IR function names of instances contain `(`, `)`, `,`, spaces
  and quoted strings (`main.P(i64, 3, "q")`); the C backend must mangle
  them (and keep the display name for traps and profiles).
- **Compile-time code** never reaches the program module: thunks
  (`IRF_THUNK`) exist only in the compile-time module, and compile-time
  values are materialised from `check.Val` (`lower.val_reg`, blobs with
  string/function relocations) like any constant. Type ids are numbered at
  `lower.init` from the files' annotations plus every instantiation's
  annotation set (`number_types`).
- `type` values never reach runtime IR (E0485 in the checker); the
  compile-time lowerer materialises them as `u32` type indices.

## The bootstrap (milestone 6e)

```
make bootstrap          build/bin/w1 from bootstrap/w1.c: cc -std=c89 -O2 -o build/bin/w1 bootstrap/w1.c -lm
make bootstrap-check    the fixpoint in every configuration, and w1 built by stage0 agrees
make bootstrap-update   regenerate bootstrap/w1.c after changing compiler/src or std
make bootstrap-fresh    fail if bootstrap/w1.c is stale (also part of make -C compiler test)
```

(top-level targets; `bootstrap/gen.sh`, `update.sh` and `check_fresh.sh` do
the work.)

- **The file.** `bootstrap/w1.c` (6.3 MB, 174k lines) is a header comment
  — how it was made, a sha256 over the paths and contents of every `.w`
  file of `compiler/src` and `std`, how to build it — followed by the
  unmodified output of `w1 build --target=c compiler/src`: a fully checked
  build (every bounds, generation and overflow check is there), the runtime
  of `rt/` included. gcc -O2 compiles it in about 46 s on the Pi 5 (-O1:
  26 s, -O0: about 12 s).
- **From scratch.** On a machine with only a C89 compiler: `cc -std=c89 -O2
  -o w1 bootstrap/w1.c -lm`, plus `-DW_EMULATE_I64` without a 64-bit
  integer type and `-DW_NO_POSIX` without POSIX (then `fs.list_dir` runs
  `ls` through `system()`, clocks use `clock()`/`time()`). The binary finds
  `std` through `--std`, `$W_STD`, or `../../std` from its own directory
  (`build/bin/w1` in this tree).
- **Fixpoint.** `make bootstrap-check` compiles `bootstrap/w1.c` five ways
  (`-DW_NATIVE_I64` and `-DW_EMULATE_I64`, each at -O0 and -O2, and
  `-O1 -DW_EMULATE_I64 -DW_NO_POSIX`), always with `-std=c89
  -pedantic-errors -Wall -Wextra -Werror`, lets each binary regenerate the
  file from the sources and compares byte for byte; it does the same with
  `build/w1` (w1 built by stage0). Part of the top-level `check-all`.
- **Updating.** `make bootstrap-update` starts from `build/bin/w1`, compiles
  the sources, builds the result and repeats until the generated file stops
  changing (one round normally, two after a code-generator change), then
  writes `bootstrap/w1.c`. If the committed compiler cannot compile the new
  sources (they use something it does not implement yet), start from the
  stage0 build: `make bootstrap-update BOOT_W1=compiler/build/w1`.
- **Determinism.** The output depends only on the sources: functions,
  types, globals, sites and texts are numbered in lowering/worklist order
  (source order from the roots), no hash order, pointer value, time stamp
  or path outside the program reaches the C file, and trap reports use the
  spec's display paths (relative to the project directory). Checked: the
  same file results from `src`, `./src/`, an absolute path, `.` inside
  `src`, a copy of `src` elsewhere, another working directory, an empty
  environment (only `W_STD`), `--std` pointing at a copy of `std`, and any
  flag order.
- **stage0** stays the reference implementation (docs/design.md §13): the
  conformance suite runs on both compilers, and stage0 still builds w1.
- **Open points.** `#export` ([later]) has no lowering or C entry; `--lib`
  exports `w_lib_init`, `w_lib_system`, `w_lib_flush` for a C host. A
  native backend would add stage2/stage3 binaries to the chain.

## Testing

From the top level, `make check` (the quick check) runs `conformance`,
`test-c`, `test-native`, `parse-all`, `check-valid`, `check-self` and
`bootstrap-fresh` below, and `make check-all` runs every target of this
section, `check-asan` and `test-c-asan` too; both skip a check whose inputs
did not change since it last passed, and run the checks in parallel (see
the top-level README). `make test` here runs its suites one after the
other, every time. The C the tests generate is compiled through
`../tools/cc_cached.sh` (cache `../build/cc-cache`; `W_CCACHE=` turns it
off), so an unchanged test program, unit-test program or compiler is not
compiled again; `JOBS=N` (default 4) is the number of parallel builds of
the conformance runs on the C and native targets.

- **Unit tests**: `test` blocks in the modules (`lex/tests.w`,
  `parse/tests.w`, and tests in `vec`, `intern`, `source`, `diag`, `load`,
  `check`),
  run interpreted by stage0: `make unit` (`cd src && w test --all .`), and
  as a C program built by w1 in `make test-c*`.
- **C target**: `make test-c`, `test-c-emul`, `test-c-asan`
  (`tests/c_tests.sh`) run the whole conformance suite with
  `W_BACKEND=c` (every test; run/trap/test/instr/c-run tests are built with
  `w1 build --target=c` and compiled with `gcc -std=c89 -pedantic-errors
  -Wall -Wextra -Werror` plus `-O2`, `-O2 -DW_EMULATE_I64 -DW_NO_POSIX`, or `-O1 -g
  -fsanitize=address,undefined`), the tests of std `list`, `map`, `mem`,
  `pool`, and the compiler's unit tests as C programs. Known failures:
  [conformance-known-failures-c.txt](conformance-known-failures-c.txt)
  (none) and [conformance-known-failures-c-asan.txt](conformance-known-failures-c-asan.txt)
  (`17-traps/stack_overflow`, as for stage0: ASan warns about the deep C
  stack the probe allows; `ctarget.stack`).
- **Self-build**: `make self` (stage2 builds itself identically, and checks
  the sources). stage2 is compiled at `SELF_CFLAGS` (default -O1): the
  same C, `bootstrap/w1.c`, is compiled at -O0, -O1 and -O2 by
  `make bootstrap-check`; `make bench` uses a -O2 build of it
  (`build/stage2-O2`).
- **Native target**: `make test-native` (`tests/native_tests.sh`) runs the
  whole conformance suite with `W_BACKEND=native` (executables built with
  `w1 build --target=linux-aarch64`), the std tests of `list`, `map`,
  `mem`, `pool` and the compiler's unit tests as native executables, and
  checks the `#foreign` diagnostic. Known failures:
  [conformance-known-failures-native.txt](conformance-known-failures-native.txt)
  (the three `#foreign` programs). `make self-native`
  (`tests/self_native.sh`): build/w1n is w1 built natively; it builds itself
  into an identical executable, writes the same C for `src/` as build/w1,
  checks the sources and passes the conformance subset.
- **Conformance subset**: `make conformance` runs `tests/conformance/run.sh`
  with build/w1 on the tests of [conformance-scope.txt](conformance-scope.txt)
  (known failures: [conformance-known-failures.txt](conformance-known-failures.txt),
  empty): 967 tests — every `check` test, every compile-error test of `w
  check`/`w run`/`w test`, and every run, trap, test and instr test.
  [conformance-out-of-scope.txt](conformance-out-of-scope.txt) lists the
  other 6 with the reason: kind c-run, which only the C target runs (`make test-c`).
  Regenerate both with `tests/gen_scope.sh build/w1` and review the diff.
- **check-valid**: `tests/check_valid.sh` runs `w1 check` on every valid
  program of the suite that is run rather than checked (kinds run, trap,
  test, instr, c-run; 247 programs): no diagnostic at all is allowed.
- **check-self**: `w1 check` on `src/` and on `tests/std_all`
  (a program importing every std module, checked with `--lib`).
- **parse-all**: `make parse-all` lexes and parses every `.w` file of the
  suite (1034 files) and checks the lexical/syntax diagnostics are exactly
  the expected ones (none for all files except those whose test expects an
  E01xx/E02xx code).
- Unit tests of `flt` (correct rounding at the edges; shortest round-trip
  formatting); conformance covers the checker, lowering and interpreter.

## Performance

### The native target (milestone 7a)

`make bench-native` (`tests/native_bench.sh`), Raspberry Pi 5
(Cortex-A76), best of 3 wall times, ms. Programs, native vs the C target
compiled with gcc 14 -O2:

| program | native | C -O2 |
|---|---|---|
| tests/bench/fib.w | 25 | 18 |
| tests/bench/loop.w | 43 | 26 |
| stage0/bench/c/maps.w | 117 | 94 |
| stage0/bench/c/sieve.w | 97 | 72 |
| stage0/bench/c/strings.w | 189 | 71 |
| stage0/bench/c/tables.w | 78 | 26 |
| stage0/bench/ptrsize/binary_trees.w | 2920 | 1180 |
| stage0/bench/ptrsize/graph.w | 2009 | 1715 |
| stage0/bench/ptrsize/linked_list.w | 1157 | 599 |
| stage0/bench/ptrsize/tree_map.w | 1382 | 1067 |

w1 itself: w1n (built natively) vs w1boot (bootstrap/w1.c, gcc -O2):

| workload | w1n | w1boot | build/w1 (stage0's C, -O2) |
|---|---|---|---|
| `check --lib` of the 1M-line check benchmark | 3279 | 2026 | 2862 |
| `check src` | 161 | 104 | 149 |
| `build --target=linux-aarch64 src` | 612 | 368 | 563 |
| `run tests/bench/fib.w` (interpreter) | 1205 | 694 | 722 |
| `run tests/bench/loop.w` (interpreter) | 5056 | 2552 | 2532 |

Building w1 (35.8k lines of `src` and `std`) natively takes 0.63 s
(57k lines/s); `gcc -O2` on `bootstrap/w1.c` takes 54.7 s. Native code is
1.2–3× slower than gcc -O2 (1.6–2× on the compiler): the code generator
works instruction by instruction with a linear-scan allocator and no
inlining (the runtime's small helpers, the allocator path), no loop-invariant
hoisting of checks and no instruction scheduling. Before register
allocation and the local combinations of `docs/native-aarch64.md` §7 the
same programs were 2–10× slower (loop.w 244 ms, binary_trees 12.3 s, w1n
check 1M lines 6.3 s).

### The C target (milestone 6d)

`make bench` (`tests/c_bench.sh`), Raspberry Pi 5, gcc 14 -O2, wall times:

| workload | stage0-built w1 (build/w1) | w1-built w1 (build/stage2-O2) |
|---|---|---|
| `check` of the 1M-line check benchmark | 2900 ms | 2071 ms |
| `check src` (the compiler) | 127 ms | 88 ms |
| `build --target=c src` (mean of 10) | 453 ms | 343 ms |
| `run tests/bench/fib.w` (the interpreter) | 722 ms | 690 ms |

The programs of `tests/bench/` as C (w1's C vs stage0's C): fib.w 14 vs
15 ms, loop.w 26 vs 26 ms — gcc optimises both small kernels to the same
code. On the compiler's own code w1's C is about 30 % faster: checks are
inline compares with cold calls (no per-read check helpers), locals are not
zeroed, stack probes are emitted only before possibly recursive calls, and
block-0 constants are substituted (globals for strings and blobs) rather
than rematerialised on every call.

### Milestone 6c-2

`make bench` before and after generics and compile-time execution
(Raspberry Pi 5, best of 3 process times): `w1 check` of the 0.98M-line
check benchmark 2.81 s → 2.83 s (check phase 1.95 s → 1.96 s: declarations
0.43 s, bodies 1.39 s; within noise), lex+parse 0.88 s → 0.87 s, and the
interpreter 75 → 78 M instr/s (fib.w) and 118 → 119 M instr/s (loop.w).
Programs without compile-time evaluations never create the compile-time
module (it is created on the first query).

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
| `w1 check src` (11.8k lines, 6b) | 0.036 s | 0.016 s | |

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
