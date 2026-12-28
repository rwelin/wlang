# stage0 — the C89 prototype compiler

Strict C89 (`-std=c89 -pedantic-errors -Wall -Wextra -Werror`), C89 standard
library only. Its job is to compile the self-hosted W compiler once
(`docs/design.md` §13). Currently: lexer, parser, AST, diagnostics, module
loading, the type table and layouts, the v0 type checker (stage 2), and the
IR, lowering, IR interpreter and host `System` (stage 3a), and generic
instantiation and compile-time execution in the checker (stage 3b):
programs run with `w run` and test with `w test`. The C backend (stage 4)
comes next. The IR, the interpreter and compile-time execution are
specified in `../docs/ir.md`.

```
make              build/w (-O2)
make debug        build/w-debug (-O0 -g)
make asan         build/w-asan (address + undefined sanitizers)
make test         u64 tests + golden tests + ../tests/conformance suite
make test-asan    same, sanitized               make test-emul   same, emulated 64-bit integers
make bench        1M-line synthetic files: lex+parse, and lex+parse+check;
                  a heavy-generic program (17000 instantiations)
make bench-check  fail if lex+parse+check of the 1M-line benchmark exceeds
                  the threshold in bench/check.sh (see "Benchmarks" below)
make fuzz         mutation + grammar fuzzing of build/w-asan (tests/fuzz.c);
                  FUZZ_SEED, FUZZ_ITERS (default 2000), FUZZ_TIMEOUT
make update-golden   rewrite expected outputs from the current build (review the diff!)

build/w lex <file.w>              token dump ("; auto" = inserted semicolon)
build/w parse [--stats] <file.w>  exit 0/1, diagnostics on stderr
build/w dump-ast <file.w>         s-expression AST dump
build/w check [opts] <dir|file.w> load, parse and type-check a program; exit 0/1
build/w dump-types [opts] [--all] <dir|file.w>
                                  check, then print every declaration's type and
                                  value and every named type's layout
build/w dump-ir [opts] [--all] [--release] [--stats] <dir|file.w>
                                  lower to IR and print it (--stats: lowering time)
build/w run [opts] [--release] [--audit=on|off] <dir|file.w> [args...]
                                  run main in the interpreter; exit status = main's
                                  result, 134 after a trap (report on stderr)
build/w test [opts] [--release] [--audit=on|off] <dir|file.w>
                                  run the root module's tests (leak-checked)
build/w eval-consts [opts] <dir|file.w>
                                  self-test: interpreter vs constant folder
  --std DIR    standard library root (default $W_STD, else <dir of w>/../../std)
  --root DIR   project root for imports (default: the root module's directory)
  --lib        do not require `main :: fn(sys: *System) -> int` (dump-types never does)
  --all        dump-types: include the std modules
  --stats      check: print lines and timings (and the instantiation count)
  --ct-steps N step limit of each compile-time evaluation (default 10^9)
  --run-steps N  run/test: step limit of the execution (stage0 only, for the fuzzer;
               exceeding it traps with kind "step limit")
```

A directory is the root module (all its `.w` files); a single file is a
root module of its own. `x :: import "std/io"` resolves against the std
root, other paths against the project root. The std library in `../std`
implements spec §18 in W, including the generic functions and `std/list`,
`std/map`, `std/pool` (see `../std/README.md`).

[later] features (`parallel for`, task blocks, `#unchecked`, `#insert`,
`#export`, `type_info`, `offset_of`, string switches) are reported as "not
supported in v0". If any file fails to parse, checking stops after the
syntax errors.

## Generics and compile-time execution (stage 3b)

The design is described in `src/checkint.h` (overview), `src/check.h`
(annotation sets, `Inst`) and `../docs/ir.md` §8. In short:

- **Compile-time execution.** Constant positions are checked in constant
  context; an expression that did not fold is lowered into an IR thunk in a
  separate compile-time IR module and run by one interpreter instance. If
  it needs a function whose body is not checked yet, the checker job
  suspends on that function's job and is re-run later; traps and the step
  limit are compile errors with the compile-time call stack.
- **Instantiation.** At a call of a generic function the caller binds the
  `$` names (explicit arguments, pattern matching of argument types) by
  evaluating the generic's signature in *generic context* (its file and
  module, only the bound names visible, a per-generic scratch annotation
  set). The instantiation cache key is (the generic's N_FN, the argument
  values: types by identity, values by deep equality). A new instantiation
  gets a `Func` with only the runtime parameters, its own annotation set
  over the generic's subtree (annotations are per instantiation, so any
  instantiation can be lowered at any time), and a JOB_INST that checks
  its body (and, for a type function, computes the resulting type, named
  e.g. `main.Pair(i64, string)`; nominal types created in an instantiation
  are distinct per instantiation). Instantiations survive an abort of the
  job that created them. Compile-time `requires` on `$` parameters are
  checked at the call that creates the instantiation; errors in a body list
  the instantiation chain.
- **Constant-argument requires** (spec §9.5) are evaluated after checking
  for calls whose relevant arguments are constants (`fmt.print` with a
  wrong argument count is a compile error).

## Source layout

| File | Contents |
|---|---|
| `src/base.[ch]` | `U8/U16/U32/I32` (U32 = smallest type with ≥ 32 bits), `Str`, `Buf`, `xmalloc`, `grow_array`, `read_file` (adds a NUL sentinel) |
| `src/arena.[ch]` | chunked bump allocator (stable pointers) |
| `src/u64.[ch]` | portable 64-bit integers as two 32-bit halves: wrapping and overflow-checked add/sub/mul, signed/unsigned divmod, shifts, truncation, range checks, parse, format |
| `src/intern.[ch]` | identifier interner; ids 1..31 are the keywords |
| `src/token.[ch]` | token kinds, `Token {off, len, aux, kind, flags}` |
| `src/file.[ch]` | `Ctx` (shared: interner) and `File` (per file: source, tokens, literal tables, AST, lazy line table) |
| `src/diag.[ch]` | `path:line:col: error: msg` + source line and caret |
| `src/lexer.[ch]` | spec §2, including automatic semicolons |
| `src/ast.[ch]` | node kinds and **per-kind layouts (read the header comment)**, dump |
| `src/parser.[ch]` | spec §3, LL(1) recursive descent; `ast_first_tok` |
| `src/osdir.[ch]` | directory listing (POSIX `opendir`; `-DW_NO_POSIX`: `ls` via `system`) |
| `src/types.[ch]` | the type table: hash-consed structural types, nominal types, fields, layout (spec §5, §14), C compatibility, type names |
| `src/value.[ch]` | compile-time values and 64-bit integer arithmetic with overflow detection |
| `src/check.h` | **the program after checking: modules, symbols, functions, annotations (read the header comment)** |
| `src/checkint.h` | checker internals: jobs, scopes, loops, purity records |
| `src/load.c` | module discovery, imports, file loading, module-scope symbol collection |
| `src/check.c` | universe, job queue (suspend/restart), cycles, layout pass, main, error numbering |
| `src/check_type.c` | type expressions, struct/enum/union completion, function signatures |
| `src/check_expr.c` | expressions, literals, constant folding, places, selection, visibility |
| `src/check_call.c` | calls, variadics, variant constructors, builtins, casts, format strings |
| `src/check_stmt.c` | statements, switch exhaustiveness, return/`_`, terminating analysis, function bodies |
| `src/check_decl.c` | module and local constants, tests |
| `src/check_ct.c` | compile-time execution: thunks, suspension on unchecked functions, constant-argument requires (spec §9.5) |
| `src/check_generic.c` | generic calls: binding and inference, generic context, instantiation cache, JOB_INST, instantiation chains |
| `src/purity.c` | inferred purity (spec §9.8) and the contract/assert check |
| `src/dump.c` | `w dump-types` |
| `src/ir.[ch]` | the IR (`docs/ir.md`): instruction set, module tables, static data, blobs, sites, dump |
| `src/lower.c` | checked AST → IR (places, defers, contracts, cleanups); `ir_thunk` for compile-time expressions |
| `src/interp.h`, `src/interpint.h` | interpreter API (`interp_main`, `interp_tests`, `interp_eval`) and internals |
| `src/interp.c` | memory model (segments, headers, frame region, heap), prepared code, execution loop, traps, intrinsics, result conversion |
| `src/host.c` | the host `System` (stdio, fs, clock, env, allocator), the test System, the `#foreign` table |
| `src/main.c` | the `w` driver |
| `tests/runner.c` | golden test runner; case-file format documented at the top |
| `tests/cases/*.txt` | lexer, expression, function, statement, declaration and error cases; `check_*.txt`: checker cases (programs, possibly multi-module) |
| `tests/examples/*.w` | every example of spec §22, with expected `.ast` and `w check` output (`.check`) |
| `tests/programs/*/` | multi-module programs with expected `check.out` / `types.out` |
| `tests/cases/ir.txt` | IR golden tests (`w dump-ir`) |
| `../tests/conformance/` | the conformance suite (implementation-independent; `../tests/conformance/run.sh`, see its README) |
| `tests/evalconsts/` | `w eval-consts` self-tests (interpreter vs constant folder) |
| `tests/u64_test.c` | known answers + native cross-checks (when `long` has 64 bits) |
| `bench/gen.sh`, `bench/run.sh` | lex+parse benchmark generator and driver |
| `bench/gen_check.sh`, `bench/run_check.sh` | lex+parse+check benchmark (a well-typed program) |
| `bench/gen_generic.sh`, `bench/run_generic.sh` | heavy-generic checker benchmark |
| `bench/check.sh` | `make bench-check`: best of three lex+parse+check runs against a threshold |
| `tests/fuzz.c` | `make fuzz`: mutates the conformance sources and generates random programs; fails on crashes, sanitizer reports, hangs and exit statuses outside the spec's set |

## AST in brief

One flat `Node` array per file (`kind, flags, op, tok, a, b, c`; 20 bytes),
node 0 = null. Lists and >3-child records live in `Ast.extra`
(`extra[L]` = count, items follow; list 0 = empty). Names are stored as
token indices (position + interned id via `Token.aux`). Literal values: ints
in `File.ints` (U64), strings decoded in `File.strs`, chars as code points,
floats as source text.

## Checker in brief

- **Type table** (`types.h`): one global array of `Type` (kind, flags, a/b/c,
  length, size, align, ...). Structural types (`*T`, `[]T`, `[N]T`, `?T`,
  fn, tuples) are hash-consed, so type identity is id equality. Nominal types
  (struct/enum/union/distinct) are memoised per declaring AST node. Layout
  is computed on demand and cached; a layout cycle is "contains itself by
  value".
- **Symbols** (`check.h`): module scopes are one hash table keyed by
  (module, name); locals use a `bind[name]` array plus a shadow stack, so a
  lookup is O(1) and leaving a scope is a stack pop.
- **Jobs**: every module-scope constant, every function body and every test
  is a job. A job that needs a declaration that is not done yet *suspends*
  (longjmp out, effects truncated) and is restarted when that declaration
  finishes; when the queue drains with jobs still waiting, the waits form a
  cycle and are reported. Stage 3 adds "suspend until this compile-time call
  has been evaluated" to the same mechanism (`ct_hook_call` in `check.c`).
- **Annotations**: per file, arrays parallel to the AST nodes give each
  node's type, compile-time value, implicit conversion and resolution
  (symbol, field index, call kind, ...); see `check.h`.
- **Purity**: each function records why it is locally impure and its direct
  callees; after all bodies, impurity propagates backwards over the call
  graph (worklist), then every call in a contract or assert is checked.

## IR and interpreter in brief

See `../docs/ir.md` for the full specification.

- **IR**: typed virtual registers (not SSA), basic blocks, every check an
  explicit instruction with a source *site*, static defers, byte offsets
  from the type table, flat `irm` arrays. Functions are lowered on demand.
- **Interpreter**: W addresses are `segment << 32 | offset` into
  interpreter-owned buffers (static data, frame region, host objects, one
  segment per heap allocation), every access bounds-checked; IR is
  translated once per function into a compact register machine with an
  explicit call stack. Traps print the report of spec §17.2 and exit 134.
- **Benchmarks** (Raspberry Pi 5, `-O2`): `fib(32)` 0.37 s (≈ 60 M IR
  instructions, ≈ 160 M/s), sieve of 100 000 ×20 0.42 s; lowering the
  1M-line check benchmark: 0.42 s (40 843 functions, 2.8 M instructions)
  after 0.75 s of lex+parse+check (`build/w dump-ir --stats`).
- **`make bench-check`** runs the lex+parse+check benchmark three times and
  fails if the best total exceeds `DEFAULT_MAX` in `bench/check.sh`
  (1.02 s: 30% above the 0.78 s measured on an idle Raspberry Pi 5).
  Recalibrate after an intended performance change or on another machine:
  run `make bench-check` a few times on an idle machine, multiply the best
  total by 1.3 and update `DEFAULT_MAX` (or set `BENCH_CHECK_MAX=SECS`).
