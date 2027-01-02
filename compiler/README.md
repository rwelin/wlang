# w1 — the self-hosted W compiler

w1 is the W compiler, written in W. It was written from the normative spec
(`docs/spec.md`), the IR description (`docs/ir.md`), the design notes
(`docs/design.md`) and the conformance suite (`tests/conformance/`) only,
without reading the sources of stage0 (the first compiler, since deleted:
README.md "The compiler"), to show that these are enough to rewrite the
compiler. The questions they left open were settled in the spec; the
index is [SPEC-GAPS.md](SPEC-GAPS.md).

It has three backends: the interpreter (`w1 run`, `w1 test`, compile-time
execution), the C target (one strict-C89 file) and the linux-aarch64
target (a static executable, no C toolchain).

## Building

```
make -C compiler              build/w1
make check                    (top level) the checks, w1's among them (see "Testing")
make bootstrap                (top level) build/bin/w1 from bootstrap/w1.c with only a C compiler
```

`build/w1` is built by `../build/bin/w1`, the w1 compiled from the committed
`../bootstrap/w1.c`: `w1 build --target=c src` writes `build/w1.c`, gcc
compiles it with `-std=c89 -O2`. The chain is:

- bootstrap → w1: `cc bootstrap/w1.c` gives `build/bin/w1`, which builds
  `compiler/build/w1` from the current sources;
- w1 builds itself: `make bootstrap-check` (`bootstrap/w1.c` regenerates
  itself byte for byte);
- the native code generator agrees: `make self-native` (w1 built natively
  writes the same C as `build/w1`; part of `check-all`).

Test with `compiler/build/w1`, never with `build/bin/w1`: the latter is
remade only from `bootstrap/w1.c`, so after a change to `src/` or `std/`
it is the compiler of the last regeneration, and it can report false
errors for a std that needs a newer compiler (e.g. a false E0803 in
`std/mem`). Every check uses `compiler/build/w1`.

After changing `src/` or `std/`, run `make bootstrap-update` at the top
level and commit `bootstrap/w1.c`. To use a new language feature in `src/`,
first implement it, regenerate `bootstrap/w1.c`, then use it.

## Commands

```
w1 --help                                              the commands, on stdout; exit 0
w1 check [--lib] [--std DIR] [--release] [--audit=on|off] [--ct-steps=N] [--stats]
         [--diag-format=human|codes] <dir|file.w>      load, lex, parse and type-check; exit 0/1
w1 run [flags] <dir|file.w> [args…]                    check, then run main in the interpreter
w1 test [flags] <dir|file.w>                           check (--lib), then run the root module's tests
w1 dump-ir [--all] [--release] <dir|file.w>            the IR of the root module (--all: every module)
w1 parse [--stats] [--diag-format=…] <dir|file.w>      lex + parse the root module only
w1 lex <file.w>                                        token dump
w1 dump-ast <file.w>                                   syntax tree as s-expressions
w1 build [--cc=CC] -o OUT [--release] [flags] <dir|file.w>
                                                       an executable: OUT.c, then CC (else $CC, else cc)
w1 expand [--at [PATH:]L:C] [--depth N] [flags] <dir|file.w>
                                                       check (--lib), then each macro expansion
w1 build --target=c [-o OUT.c] [--test [--all]] [flags] <dir|file.w>
                                                       the program as one strict-C89 file
w1 build --target=linux-aarch64 [-o OUT] [--test [--all]] [flags] <dir|file.w>
                                                       a static aarch64 Linux executable
```

`check` loads the root module and everything it imports (§11), then
reports per spec §0.4: if any file has a lexical or syntax error, only
those (first per file); else the first [later] construct of each file
(E0001, `conf.later.report`) if any; else
the checker's diagnostics, first per unit. Diagnostics are sorted by
(display path, line, column, code) and deduplicated.

- `--std DIR` is the std root; default `$W_STD`, else `../../std` from the
  executable's directory (argv[0]'s, or the first `$PATH` directory that
  holds it when argv[0] has no `/`; a symbolic link to w1 is not followed,
  so use `--std` or `W_STD` then). Without `std/core` there, w1 says so
  once and exits 2.
- `--ct-steps=N` is the step budget of one compile-time evaluation
  (`limit.ct.steps`, default 10⁹; E0902 when exhausted).
- `--release` turns audits off (`--audit=on|off` overrides) for `run`,
  `test` and `dump-ir`; audits never take part in
  constant-argument checking (`fn.requires.ct_audit`).
- `dump-ir` is a debugging aid: its format is w1's own (docs/ir.md §6),
  may change with any IR change, and only one line of it is tested
  (`tests/golden/dump_cond`).
- `--stats` prints sizes and phase times (load, lex, parse, check split
  into declarations / bodies / purity+contracts+main) and the numbers of
  instantiations and compile-time evaluations; `run --stats` also the
  interpreter's instruction count and throughput.

Macro diagnosis (spec §24.7; `tests/golden` has an example of each):

- A human diagnostic in spliced code has notes after its source line:
  `written by the quote at Q:L:C` and the invocations whose expansions
  contain it, innermost first (`in the expansion of @m at F:L:C`). A trap
  report ends with the same lines (`trap.report.expansion`, on every
  backend: the site table carries them).
- `--explain-expansion` adds the code of the innermost expansion to those
  notes, in canonical text, with carets under the construct.
- `w1 expand` prints each expansion in canonical text (an item per line),
  nested ones indented under the one whose code contains them; a module-scope
  one shows its `K` and hidden names print as `NAME@K` (`macro.hyg.hidden`).
  Without `--at`, the expansions written in std modules are left out; `--at`
  selects the invocation at that position, `--depth N` shows N levels.
- `--trace-ct` writes a line per run of a compile-time evaluation to stderr
  when it ends: what (`@m`, `#insert`, `call f`, `expr`), where, its status
  and its steps; `(run N)` marks a run again after checking a body it
  needed; a line is indented by the evaluations still running.
- `--lint-trace=NAME` writes the queries of the `#lint` whose operand is
  NAME (or ends in `.NAME`; `*`: every lint) and their answers, and each
  report it emits.
- `--lint-add=EXPR` enables the lint EXPR for every project module for
  this run (spec `lint.add`): `load` adds a root-module file `--lint-add`
  whose one item is `#lint EXPR` (`parse.parse_lint_add`), and loads
  `std/lint` and the `std/N` that EXPR selects from last, outside the
  program (`load.in_runtime`); `check.lookup` resolves a name EXPR does not
  find as `std/N`, and `check_lint` enables the lint for every non-std
  module instead of its own.

`run` and `test` take the flags of `check` plus `--instrument=zones`,
`--trace-out=PATH` and `--profile-summary=PATH|-` (spec §23), and
`--error-trace=off` (no error-return trace at run time, spec §10.4; also
for `build`). `run` exits
with main's status, 1 after compile errors (diagnostics on stderr), 134
after a trap (the §17.2 report on stderr after the program's output). `test`
prints `test "NAME" ... ok|FAIL` per test of the root module, the trap or
leak report and the captured output of failures, then `P passed, F failed`;
exit 1 if any failed.

`build` needs a `--target` (`build.driver.target_default`): w1 cannot run a
C compiler (the `System` cannot start processes), so `--target=c` only
writes the C (default `NAME.c`); compile it with `cc -std=c89
[-pedantic-errors] -o prog OUT.c -lm`. `--test` builds the test runner
(tests of the root module, `--all`: of every project module) instead of
`main`. `build` takes the flags of `check` and the instrumentation flags, which are
baked into the program. `--target=linux-aarch64`
([docs/native-aarch64.md](../docs/native-aarch64.md)) writes a static ELF
executable (default name: the program's name) with w1's own code
generator, encoder and ELF writer and the runtime in W (`std/rt`); the
file is executable (`OpenMode.write_executable`, `core.fs.executable`). `#foreign` is
rejected on this target (`mem.target.native_foreign`).

`w1 --help` (or `--help` among a command's flags) prints the command list
to stdout and exits 0; a command line w1 does not accept prints a message
and the same list to stderr and exits 2 (`build.driver.usage`).

## Conventions

User-facing text (diagnostic messages, `--help`, trap reports and other
runtime output) never cites spec sections or rule ids. Spec references
go in comments, tests and docs (`std/STYLE.md` §5 says the same for std).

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

### Modules

Each module is a directory under `src/` (the project directory), imported
as `name :: import "name"`. The compiler also uses std, including the
internal `std/rt/flt` (exact float parsing and formatting, shared with the
native runtime and `std/fmt`) and `std/rt/report` (the text of trap
reports, test output, leak reports and the instrumentation outputs,
shared with the native runtime).

| module | contents |
|---|---|
| `vec` | `Vec($T)`: growable arrays for zeroable element types |
| `intern` | identifier interner; keyword and directive ids |
| `source` | a source file: bytes, display path, lazy line table |
| `diag` | diagnostic list, sorting, dedup, human and codes rendering |
| `lex` | §2: tokens, automatic semicolons, literals and escapes, directives |
| `ast` | §3: the flat syntax tree; `dump` for tests and `w1 dump-ast` |
| `parse` | §3: LL(1) recursive descent, type context, shape checks, [later] constructs |
| `load` | root module files, imports, std and project modules, the module graph, import cycles |
| `types` | type table: hash-consed structural types, nominal types, layout and its status (§5, §14) |
| `check` | declarations, name resolution, typing, constants, contracts and purity, statements; generics (`generic.w`); compile-time execution from the checker's side (`ctexec.w`); macro expansion and tags (`macro.w`); lints (`lint.w`) |
| `syn` | the code store of `code` values (spec §24): views of program text, synthetic nodes, lists, decoding, canonical text, splicing, the origin of each synthetic token (where a quote wrote it) |
| `ir` | the IR of docs/ir.md: module tables, instructions, sites, blobs; `dump.w` (§6); `opt.w`: operand tables, integer helpers, the cleanup `ir.clean` (§9.1) |
| `lower` | checked tree → IR (ir.md §5), on demand per function; `ltrace.w` plans the error trace's ops (ir.md §4.10) |
| `interp` | IR interpreter (ir.md §7): `w1 run`, `w1 test`, compile-time execution |
| `ct` | compile-time execution behind `check.CtHooks`: the compile-time IR module, thunks, results → checker values, the event hook `ct.Events` (`--trace-ct`) |
| `driver` | the commands (§20.2): `driver.w` options, front end (load, parse, check) and dispatch; `run.w` `run`, `test`, `dump-ir`; `build.w` `build`; `debug.w` `lex`, `dump-ast`, `--stats`; `expand.w` `expand`, `--trace-ct` |
| `backend` | what both targets need of the whole program (ir.md §9): the reachable functions (lowered on demand, cleaned), address-taken functions, recursive components of the call graph, the site table and its texts |
| `cgen` | IR → C89 (the C target), around the C shim `std/rt/c` |
| `native` | IR → A64 machine code and a static ELF (the linux-aarch64 target): `a64.w` encoder, `func.w` code generation, `ra.w` register allocation, `elf.w`, `native.w` (tables, linking) |
| `main.w` | argument parsing (`build.driver.flags`) into `driver.Options` |

### The checker

`src/check/` is one module in eleven files: `check.w` (driver, symbols,
declarations, units, resolution, cycles, scopes), `value.w` (constant
values and exact integer/float arithmetic with traps), `texpr.w` (type
expressions, signatures, struct/enum/union/distinct definitions and
layout checks), `expr.w` (operands, untyped constants, conversions,
operators, selectors, indexing), `call.w` (calls, builtins, composite
literals, casts, format strings, constant-argument requires), `stmt.w`
(function bodies, statements, contracts, switch), `generic.w`
(inference, instantiation, type functions, instantiation names),
`trap.w` (dependent traps of instantiations, trap statements, the doomed
fixed point and its reports), `ctexec.w` (what is executed, the
evaluation loop, E09xx), `macro.w`
(invocations, expansion, hygiene, tags), `lint.w` (`#lint`, lint runs and
the view's queries), `supplied.w` (the std functions whose bodies the
compiler supplies).

**Supplied functions** (`check/supplied.w`, spec `std.src.supplied`).
One table, `SUPPLIED`, maps (module, name) to an IR intrinsic
(`ir.Intrin`: `std/raw`, the platform primitives of `std/rt`,
`prof.now`/`record`) or an operation on code values (`syn.Op`: `std/ast`,
`std/lint`). `new_func` resolves each module-scope function of std once
into `Func.intrin` / `Func.code`; in std each of them is tagged
`#tag raw.supplied` (`tests/supplied.sh` checks that the tags and the table
agree). A call of a supplied generic (`raw.load`, `ast.value`,
`lint.tag`, …) is typed by ordinary inference and the signature in the
generic context, and nothing is instantiated. Lowering turns a call of an
intrinsic into an `intrin` instruction (`lower/lexpr.w call_m`); the body
of a code function is one `Intrin.code` operation on its parameters
(`lower/lcode.w code_body`), which the interpreter performs on the code
store (`interp/code.w`) or, for the operations that need the checker
(`decl_of`, the tag queries, the lint view), passes to its one host hook
`interp.Host`, which `ct.host_op` implements:

```
std/lint.callee ─lower─> intrin code .callee ─interp─> Host.op(.callee, q) ─ct─> check.lint_callee
                                                       (operands and results: interp.arg_u64, set, …)
```

- **Symbols** (`Sym`) are one array for module-scope declarations,
  imports, locals, parameters and universe names; `Func` holds per-function
  data (signature type, first parameter symbol, purity flags).
- **Annotations** per file: `ty`, `sym` and `val` arrays indexed by node id
  (the checked type, the resolved symbol, the constant value), which
  lowering reads. `set_file` caches the current file's node, token and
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
  E0441–E0444. `V_DEFER` (id 1) marks a value that is not known (absorbing).
- **Purity**: each function records call edges and whether it is locally
  impure; a fixpoint marks impure functions; `PureReq` records where a
  pure context (contract, assert, pure function) called something, checked
  after the fixpoint (E0602). Function values (E0603) and panic (E0604) are
  immediate.

### Generics and compile-time execution

w1 implements all of spec §12 and §13 except the [later] parts (`#system`,
caching across builds). E0903 (`limit.ct.heap`) is not reachable:
without `#system` compile-time code has no heap.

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

**The definition check** (`check/defchk.w`, spec §12.4.2). Every generic
is checked once as a *pseudo-instance*, an `Inst` with `def` set whose
compile-time names are bound to V_DEFER: they are pending, and types
that mention them are T_UNKNOWN. It runs at the top of the first
`check_inst_body` of its generic, or at the end (`def_checks`) for the
generics nothing instantiates:

    generic g ──def_check──▶ pseudo-instance: names pending, all code checked
                 │  an error ──▶ DEF_BAD: instances' bodies not checked,
                 │               later calls make none (instantiate)
                 └ no error ──▶ DEF_OK: each instance checks its reachable code

Each local of the check has a pending set over the names (`dc_set`,
`pend_mask`); a pending evaluation is not run (V_DEFER), and a pending
value with run-time dependence where a comptime-known one is required is
E0486 (`dc_rtdep`). Under a pending selection, termination assumes the
most favourable branch (`dc_pend_sel`), and traps and violated clauses
are silent as in dead code. The check's code (`F_DEFCODE`), its function
literals included, is checked but never lowered or run: a value that
holds one of its functions is pending (`dc_code_val`); it records no
purity edges, compile-time-only uses or constant calls, and its local
types and pending case tags are pending. What it reaches with known arguments is the program's: the
instantiations it makes, its registry keys and its types' ids
(`Inst.prog`). Its errors have no instantiation chain.

**Reachability and dependent traps** (`check/stmt.w`, `check/trap.w`).
An instance body is checked with `c.md.ibody`: a static `if`/`switch` checks
only the selected branch, and the rest of a block after a branch that
cannot complete is skipped (`skip_reads` counts its E0502 reads by a
name scan of the node range). Skips, trap statements and the clause a
static switch selects are *marks*, in one map keyed by (file, node,
instance) (`add_mark`, `mark_at`); the lowerer reads them in `stmt`, at
the excluded operands, at contract clauses and in `switch_stmt`. Each
statement, excluded operand and contract clause has its own evaluation
context (`own_begin`, `stmt_end`). A failing fold, query, evaluation
or call whose expression depends on the instance's compile-time
parameters (`dep`, in `generic.w`: a flag set on each local at its
declaration, and `call_dep` for the arguments of calls) becomes a
`TrapRec` instead of an error; after checking, `doomed` computes the failing
instances and reports each root witness once at its first boundary call
(`BCall`). Dead code of non-generic bodies is checked with `c.md.dead > 0`,
where `err` drops trap codes (`dead_silent`). The checking mode these use
(`CkMode c.md`: `ibody`, `ct_ctx`, `capture`, `gen_sig`, `tpos`, `dead`) is one struct that `save`/`enter`/`restore` handle whole, and
`cap_begin`/`cap_end` save with the enclosing capture's trap; the
statement state is in `FnCtx`. `check/trap.w` has a table of what each
nesting boundary saves, resets or propagates:

    state      enter/restore  instantiate  fn_body       nested stmt     block  capture
    c.md.*     s r            s r          s r (but      -               -      s
                                           ibody, dead)
    c.cap      -              -            -             -               -      s r
    exited     (FnCtx: s r)   (s r)        (s r)         s, own outcome  s      -
    jumped     (s r)          (s r)        (s r)         s r p           -      -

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
cached. The compile-time module lives only while checking: thunks
(`IRF_THUNK`) never reach the program module, which is lowered afresh
afterwards and sees only the checker's values (materialised from
`check.Val` like any constant: `lower.val_reg`, blobs with string/function
relocations). Programs without compile-time evaluations never create the
compile-time module.

**Lints** (`check/lint.w`, decision 77). After the whole program has
checked without errors (and with `--lint` not `off`), `run_lints` calls
`std/lint`'s private `run_lint(l, m)` once per distinct `(module, Lint)`
through the ordinary compile-time call path. The view's queries are
operations on code values (`syn.Op`, passed by `interp/code.w` to
`interp.Host`, answered by `ct.host_op` from the checker's annotations,
which outlive checking); reports become `diag` entries with a name instead of a
code, warnings unless denied. Programs without `#lint` pay nothing.
The tags of case clauses (`#tag lint.intended_else`) are evaluated by
`clause_tags` (macro.w), called once at the top of `switch_stmt`, and read
by `lint.tag` under the key (file, 4, clause node).

### IR, lowering and interpreter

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
layouts are the target layout of spec §14.2 (`ir.class`, `types.niche`,
`union_payload_off`).

**Lowering** (`src/lower/`: `lower.w` functions, numbering, cleanup;
`lexpr.w` expressions, places, calls, builtins; `lstmt.w` statements).
It reads the checker's per-file `ty`/`sym`/`val` annotations of checked,
error-free code; a construct it cannot lower is a w1 bug and panics
(`lower: internal error`). For compile-time execution, `lower.lower`
refuses a function whose unit has an error, and one that uses an erroneous
declaration of another unit (`F_ERRUSE`, set by `sym_opnd`): such a use is
silent in the checker but leaves the body unannotated.
- Which functions exist: every checker function with `F_DONE`, except
  generics (`F_GENERIC`: only their instances have IR), `#foreign`
  declarations and compile-time-only functions (`check.ct_only`: type
  functions, functions with a compile-time-only type in their signature
  outside `$` parameters, and their callers; `ct_only_fixpoint`). Instances
  are ordinary `Func`s (`F_INST`) with `Func.rty` as their runtime
  signature; `lower.lower` swaps the instance annotations itself, so any
  backend can call it. Their IR names contain `(`, `)`, `,`, spaces and
  quoted strings (`main.P(i64, 3, "q")`), which the backends mangle.
- Block 0 is a prologue of cached constants (`const`, `str`, `func`,
  `blob`, `zero`, `frameref`), written once and never reassigned; code
  starts in block 1. Locals live in registers unless boxed or containing an
  array: those get a frame box (`frame_enter`/`frameref`, no `chkgen`).
- Places are register / value / memory with up to four pending index steps,
  resolved at the access as `chkbounds` → `refoff` → `refidx`, then
  `chkgen` (not for frame places) and `load`/`store`; multiple assignment
  freezes the registers a place depends on before any store.
- Calls of `std/raw` functions are intrinsics (`intrin`).
- Defers are re-lowered on every exit path (static defers).
- Calls of `prof.now` and `prof.record` (`std/prof`, spec §23.9) are the
  intrinsics `prof_now` and `prof_record`, emitted only with
  `--instrument=zones`; static ids are numbered after checking
  (`check.assign_static_ids`, ir.md §4.8).
- The epilogue runs `ensures` (only when the last `Error` result is `ok`,
  or there is none), `frame_exit`, `ret`; `requires` are checked at entry
  (site kind `requires`, so the report gets `called from`); `old(e)` values
  are taken at entry.
- Error ids and type ids are numbered at `lower.init` (`err.id`,
  `generic.any.ids`) from the files' annotations plus every
  instantiation's annotation set (the definition checks' included). Display names follow `fn.name.display`.
  `type` values never reach runtime IR (E0485 in the checker); the
  compile-time lowerer materialises them as `u32` type indices.
- Cleanup: jump threading, `br` with equal targets, unreachable blocks,
  merging a block into its only predecessor, renumbering.

**Interpreter** (`src/interp/`: `interp.w` state, segments, entry points;
`prep.w` prepared code; `exec.w` the main loop; `trap.w` reports (their
text is `std/rt/report`);
`intrin.w` intrinsics and `#foreign`; `host.w` System, `run_main`,
`run_test`; `instr.w` recorder and outputs).
- Memory is ir.md §7.1: virtual addresses `segment << 32 | offset`, every
  access checked against the segment's host buffer (`invalid access`
  instead of corrupting w1). Segment 1 code (function values `1<<32 | id`,
  `HOSTBIT | k` for host functions), 2 static (poison header, static header
  at 80, `data` from 96), 3 frame region (2 MiB header pool + 64 MiB box
  stack), 4 host objects, 5… one per heap allocation (header at 0,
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
  goes on. All open zones are closed with `trap: true`. A `#foreign`
  function outside the interpreter's fixed table traps `unsupported`
  (`build.driver.run_foreign`).
- The host System forwards to the compiler's own capabilities (their
  errors become the program's errors of the same name); `w test`
  uses a second System with captured stdout/stderr and a leak-checking
  allocator (allocation site: the innermost non-std frame's current call).

### The C target

`cgen` translates the IR module (every function reachable from `main` or
the tests, and from the runtime entry
points the program uses, lowered on demand, as on the native target:
docs/native-aarch64.md §4) into one C file: the prelude (`std/rt/c/head.h`), the types, the
static data, the site table, prototypes, blobs and globals,
`w_init_consts` (which also fills the program info table `w_info`, the
`INFO_*` fields of `backend.w` that the runtime reads), the functions, the
test dispatcher, and the platform shim (`std/rt/c/body.c`). The shim is
the C half of the runtime `std/rt`: ordinary C, which `w1 build` reads
from the std directory (`--std`, `$W_STD`, as for std's W sources) and
copies around the program. The generated C compiles warning-free under `gcc -std=c89
-pedantic-errors -Wall -Wextra -Werror` (and clang with the same flags) at -O0…-O3, natively and with
`-DW_EMULATE_I64` and `-DW_NO_POSIX`, and is clean under ASan + UBSan.
That guarantee is for GNU C and clang: other compilers get C89 fallbacks
for the GNU extensions (`noreturn`, `cold`, `__builtin_expect`, the
overflow builtins, the stack probe's frame address; the prelude's
`#pragma GCC diagnostic` lines keep gcc and clang quiet about
maybe-uninitialised locals and the like), which compile and run
correctly but may warn. `-DW_NO_GNU` selects the fallbacks under gcc and
clang too, to test them (no check runs it; with gcc's warning flags above
the programs tried were warning-free).

- **Files.** `cgen.w`: driver of the translation, names and mangling (`wf_`
  + display name sanitised and made unique), static data (the poison header
  at 0, the static header at 80, string bytes from 96), strings/blobs/zero
  templates as globals, which functions need `w_cs` (over `backend`'s call
  graph), `#foreign` declarations.
  `ctype.w`: C types (scalars, `w_ref`/`w_slice`/`w_any`, structs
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
  check is a compare and a cold `W_NORET` call of a runtime trap (`wr_trap*`,
  the `RT_NAMES` entry points of `std/rt`, named `wr_` + name) before the
  operation it guards; narrow wrapping arithmetic goes through `w_u32`, 64-bit
  through the `W_*` macros. The stack probe (`W_DEEP()`: one compare of
  `__builtin_frame_address(0)` with `w_stack_lim`) is emitted only before
  calls that may recurse (the callee in the caller's SCC, or indirect calls
  in a recursive function). `w_cs` (the caller's site, for `requires`
  reports and frame-region exhaustion) is set only before calls to
  functions that need it and before indirect calls; `w_us` (leak sites)
  only in test builds, in non-std functions.
- **Runtime.** The runtime is `std/rt`, the W code of the native target:
  its platform layer `std/rt/os.w` selects, with `build_option("target")`,
  `#foreign` calls of the shim's `w_os_*` functions instead of system
  calls. The shim (`std/rt/c/body.c`, part 2) is what W cannot be: the 64-bit
  emulation, float helpers of the generated code (`w_fmin`/`w_fmax`, f32
  rounding), blob relocations, 16-aligned zeroed memory on `calloc`, the
  standard streams and files on stdio (`fstat`, `fchmod`, `opendir`,
  `clock_gettime` unless `W_NO_POSIX`), `getenv`, `exit`/`abort`, the
  call-site globals (`w_cs`, `w_us`: no frame-pointer walk on this
  target), the stack budget (64 MiB; the soft `RLIMIT_STACK` is raised
  when allowed), `setjmp`/`longjmp` around each test, and `main`. The
  intrinsics of `std/rt` are C: `tp` a global `w_tp`, `info` the address
  of `w_info`, `fp` zero.
- **#foreign** symbols (`"lib:sym"` → `sym`) are called directly with
  `extern` declarations unless a header the runtime includes declares them;
  then, unless the W type matches, through a `volatile` function pointer to
  the W view (`div`, `strlen` returning `u64`, …). 64-bit integers cross as
  `long`/`unsigned long` (`W_TOC_*`/`W_OFC_*`).

### The native target

`native` writes a static linux-aarch64 ELF executable: its own A64
encoder, code generation per IR instruction with linear-scan register
allocation, and an ELF writer. The runtime is W code, `std/rt`, compiled
with every program; generated code calls the functions of
`backend.RT_NAMES` directly, and the platform intrinsics of `std/rt`
(`ir.Intrin` `syscall` … `info`) are compiled inline.
The executable layout, calling convention, frames, runtime and code
generation are described in [docs/native-aarch64.md](../docs/native-aarch64.md).

## The bootstrap

```
make bootstrap          build/bin/w1 from bootstrap/w1.c: cc -std=c89 -O2 -o build/bin/w1 bootstrap/w1.c -lm
make bootstrap-check    the fixpoint in every configuration (native, emulated 64-bit, ASan + UBSan)
make bootstrap-update   regenerate bootstrap/w1.c after changing compiler/src or std
```

(top-level targets; `bootstrap/gen.sh` and `update.sh` do the work.)

- **The file.** `bootstrap/w1.c` is a fixed header comment — how it was
  made, how to build it — followed by the unmodified output of `w1
  build --target=c compiler/src`: a fully checked build (every bounds,
  generation and overflow check is there), the runtime `std/rt` and its C
  shim `std/rt/c` included.
  gcc -O2 compiles it in about a minute on a Raspberry Pi 5.
- **From scratch.** On a machine with only a C89 compiler: `cc -std=c89 -O2
  -o w1 bootstrap/w1.c -lm`, plus `-DW_EMULATE_I64` without a 64-bit
  integer type and `-DW_NO_POSIX` without POSIX (then `fs.list_dir` runs
  `ls` through `system()`, clocks use `clock()`/`time()`). The binary finds
  `std` through `--std`, `$W_STD`, or `../../std` from its own directory
  (`build/bin/w1` in this tree).
- **Fixpoint.** `bootstrap/w1.c` is compiled three ways, always with
  `-std=c89 -pedantic-errors -Wall -Wextra -Werror`, and each binary
  regenerates the file from the sources byte for byte: `build/bin/w1` at
  `-O2` (the check `boot-fixpoint`: the C it writes for `src`,
  `build/w1.c`, is `bootstrap/w1.c` without its header comment; part of
  `make check`, and the check that the file is not stale: `build/w1`,
  built from that C, is the same program), and in `make bootstrap-check` (part of the top-level
  `check-all`) `-O2 -DW_EMULATE_I64 -DW_NO_POSIX` as on a C89-only host
  and ASan + UBSan at `-O1` (with clang if it is installed).
- **Updating.** `make bootstrap-update` starts from `build/bin/w1`
  (`BOOT_W1=` another w1), compiles the sources, builds the result and
  repeats until the generated file stops changing (one round normally, two
  after a code-generator change), then writes `bootstrap/w1.c`.
- **Determinism.** The output depends only on the sources: functions,
  types, globals, sites and texts are numbered in lowering/worklist order
  (source order from the roots), no hash order, pointer value, time stamp
  or path outside the program reaches the C file, and trap reports use the
  spec's display paths (relative to the project directory). Checked: the
  same file results from `src`, `./src/`, an absolute path, `.` inside
  `src`, a copy of `src` elsewhere, another working directory, an empty
  environment (only `W_STD`), `--std` pointing at a copy of `std`, and any
  flag order.

## Testing

The checks are the targets of [Makefile](Makefile) (its header says what
each does); the top-level `make check` and `make check-all` run them, each
only when its inputs changed, and the header of the top-level
[Makefile](../Makefile) lists which run where. The C the tests generate is
compiled through `../tools/cc_cached.sh` (cache `../build/cc-cache`;
`W_CCACHE=` turns it off); `JOBS=N` (default 4) is the number of parallel
builds of each suite on the C and native targets, conformance tests and
std modules. Under `make -jN` they wait for make's job slots
(`../tools/slot.sh`), so the checks run at most N jobs in all.

The known conformance failures of every configuration are in
[known-failures.txt](known-failures.txt) (`tests/conformance/run.sh`
`XFAIL`): the three `#foreign` programs on the native target and the
programs that need POSIX on `c-emul`.

- **Conformance**: `make conformance` runs the whole suite
  (`tests/conformance/run.sh build/w1`) on w1's interpreter; `c-run` tests
  go through the C target, as `run.sh` does for every implementation.
- **C target**: `make test-c`, `test-c-emul`, `test-c-asan`
  (`tests/backend_tests.sh`) run the conformance tests that run a program
  with `W_BACKEND=c` (run/trap/test/instr/c-run tests are built with
  `w1 build --target=c` and compiled with `gcc -std=c89 -pedantic-errors
  -Wall -Wextra -Werror` plus `-O2`, `-O2 -DW_EMULATE_I64
  -DW_NO_POSIX`, or `-O1 -g -fsanitize=address,undefined`), the std tests
  and the compiler's unit tests as C programs. `test-c-emul` and
  `test-c-asan` build only the programs that exercise what they check
  ([tests/c_select.sh](tests/c_select.sh): 64-bit arithmetic and the C89
  system fallbacks; memory and the arithmetic UBSan checks), judged by
  their rule ids and by the macros of the generated C in the program's own
  functions; `test-c-emul` compiles the others with `-fsyntax-only` (no
  raw C operator on an emulated integer) and leaves the unit tests to
  `boot-c89only`; `test-c-asan` skips `17-traps/stack_overflow` (ASan's
  own stack bookkeeping warns on the deep C stack the probe allows,
  `ctarget.stack`) and uses clang when it is installed (faster under the
  sanitizers; `ASAN_CC`). `make test-c-smoke`, the
  quick check's, runs only the few tests and std modules of
  [tests/c_smoke.txt](tests/c_smoke.txt), at `-O0`. The check and
  compile-error tests do not depend on the backend and run only in
  `conformance`.
- **Native target**: `make test-native` (`tests/backend_tests.sh`) runs the
  conformance tests that run a program with `W_BACKEND=native`, the std tests and the
  compiler's unit tests as native executables. `make self-native` (`tests/self_native.sh`): build/w1n is w1
  built natively; it builds itself into an identical executable, writes the
  same C for `src/` as build/w1, checks the sources and passes the
  conformance suite.
- **Unit tests**: `test` blocks in the modules (`lex/tests.w`,
  `parse/tests.w`, and tests in `vec`, `intern`, `source`, `diag`, `load`,
  `types`), run on w1's interpreter (`make unit`: `cd src && w1 test
  --all .`) and as C and native programs built by w1 (`make test-c*`,
  `test-native`).
- **std tests**: the std modules with test blocks
  (`../tools/std_test_modules.sh`; among them `std/rt/flt`: correct
  rounding at the edges, shortest round-trip formatting), on every
  implementation and target.
- **check-self**: `w1 check` on `src/` and on `build/std_all`
  (a library importing every std module, written by `tests/std_all.sh`,
  checked with `--lib`).
- **golden**: `make golden` runs the transcripts of
  [tests/golden](tests/golden) with
  [../tools/transcripts.sh](../tools/transcripts.sh) (the runner of the
  tutorial's transcripts too, which describes the format): w1's own
  outputs that the spec leaves to the implementation, which the
  conformance suite cannot test (human diagnostics and their notes,
  `w1 expand`, `--trace-ct`, `--lint-trace`, `--help`, finding std, the
  native target's rejection of `#foreign`);
  `make golden UPDATE=1` rewrites them.
- **parse-all**: `make parse-all` lexes and parses every `.w` file of the
  suite and checks the lexical/syntax diagnostics are exactly the expected
  ones (none for all files except those whose test expects an E01xx/E02xx
  code).

## Performance

Raspberry Pi 5 (Cortex-A76), gcc 14, best of 3 wall times in ms.

The native target against the C target (`make bench-native`,
`tests/native_bench.sh`), programs:

| program | native | C -O2 |
|---|---|---|
| tests/bench/fib.w | 25 | 18 |
| tests/bench/loop.w | 43 | 26 |
| tests/bench/maps.w | 117 | 94 |
| tests/bench/sieve.w | 97 | 72 |
| tests/bench/strings.w | 189 | 71 |
| tests/bench/tables.w | 78 | 26 |
| tests/bench/binary_trees.w | 2920 | 1180 |
| tests/bench/graph.w | 2009 | 1715 |
| tests/bench/linked_list.w | 1157 | 599 |
| tests/bench/tree_map.w | 1382 | 1067 |

w1 itself: w1n (built natively) and w1boot (`bootstrap/w1.c`, gcc -O2):

| workload | w1n | w1boot |
|---|---|---|
| `check --lib` of the 1M-line check benchmark | 3279 | 2026 |
| `check src` | 161 | 104 |
| `build --target=linux-aarch64 src` | 612 | 368 |
| `run tests/bench/fib.w` (interpreter) | 1205 | 694 |
| `run tests/bench/loop.w` (interpreter) | 5056 | 2552 |

Building w1 natively takes about 0.6 s; `gcc -O2` on `bootstrap/w1.c`
about a minute. Native code is 1.2–3× slower than gcc -O2 (1.6–2× on the
compiler): the code generator works instruction by instruction with a
linear-scan allocator and no inlining, no loop-invariant hoisting of
checks and no instruction scheduling. w1's C is fast because checks are
inline compares with cold calls, locals are not zeroed, stack probes are
emitted only before possibly recursive calls, and block-0 constants are
substituted rather than rematerialised on every call.

## History

w1 was written in stages (milestones 6a–6e, then 7a): the
front end (lexer, parser, diagnostics), the module loader and checker,
the IR with lowering and the interpreter, generics and compile-time
execution, the C target, then the bootstrap (`bootstrap/w1.c`, after which
stage0, the first compiler, was no longer needed to build W) and the
native target. Until the bootstrap stage0 built w1; it was kept as a
differential tester and deleted in CL9 (tag `stage0-final`). The
code-as-data milestones M0–M4 and M7 are recorded in design.md's decision log
(decisions 63, 73, 75–77 and 79). The per-milestone notes and benchmark logs are
in the git history of this file.
