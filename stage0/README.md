# stage0 — the C89 prototype compiler

Strict C89 (`-std=c89 -pedantic-errors -Wall -Wextra -Werror`), C89 standard
library only. Its job is to compile the self-hosted W compiler once
(`docs/design.md` §13). Currently: lexer, parser, AST, diagnostics, module
loading, the type table and layouts, and the v0 type checker (stage 2).
Compile-time execution (stage 3) and code generation come next.

```
make              build/w (-O2)
make debug        build/w-debug (-O0 -g)
make asan         build/w-asan (address + undefined sanitizers)
make test         u64 tests + golden tests      make test-asan   same, sanitized
make bench        1M-line synthetic files: lex+parse, and lex+parse+check
make update-golden   rewrite expected outputs from the current build (review the diff!)

build/w lex <file.w>              token dump ("; auto" = inserted semicolon)
build/w parse [--stats] <file.w>  exit 0/1, diagnostics on stderr
build/w dump-ast <file.w>         s-expression AST dump
build/w check [opts] <dir|file.w> load, parse and type-check a program; exit 0/1
build/w dump-types [opts] [--all] <dir|file.w>
                                  check, then print every declaration's type and
                                  value and every named type's layout
  --std DIR    standard library root (default $W_STD, else <dir of w>/../../std)
  --root DIR   project root for imports (default: the root module's directory)
  --lib        do not require `main :: fn(sys: *System) -> int` (dump-types never does)
  --all        dump-types: include the std modules
  --stats      check: print lines and timings
```

A directory is the root module (all its `.w` files); a single file is a
root module of its own. `x :: import "std/io"` resolves against the std
root, other paths against the project root. The std library in `../std` is a
set of **stubs** with the normative signatures of spec §18 (see
`../std/README.md`).

Constructs that need compile-time execution — calls of generic functions
(`$` parameters) and type functions, `#run`, calls of functions in constant
initialisers — are reported as "... requires compile-time execution (not yet
implemented)"; [later] features (`parallel for`, `#unchecked`, `#insert`,
`#export`, `type_info`, `offset_of`, string switches) as "not supported in
v0". If any file fails to parse, checking stops after the syntax errors.

## Source layout

| File | Contents |
|---|---|
| `src/base.[ch]` | `U8/U16/U32/I32` (U32 = smallest type with ≥ 32 bits), `Str`, `Buf`, `xmalloc`, `grow_array`, `read_file` (adds a NUL sentinel) |
| `src/arena.[ch]` | chunked bump allocator (stable pointers) |
| `src/u64.[ch]` | portable 64-bit integers as two 32-bit halves: wrapping and overflow-checked add/sub/mul, signed/unsigned divmod, shifts, truncation, range checks, parse, format |
| `src/intern.[ch]` | identifier interner; ids 1..30 are the keywords |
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
| `src/purity.c` | inferred purity (spec §9.8) and the contract/assert check |
| `src/dump.c` | `w dump-types` |
| `src/main.c` | the `w` driver |
| `tests/runner.c` | golden test runner; case-file format documented at the top |
| `tests/cases/*.txt` | lexer, expression, function, statement, declaration and error cases; `check_*.txt`: checker cases (programs, possibly multi-module) |
| `tests/examples/*.w` | every example of spec §22, with expected `.ast` and `w check` output (`.check`) |
| `tests/programs/*/` | multi-module programs with expected `check.out` / `types.out` |
| `tests/u64_test.c` | known answers + native cross-checks (when `long` has 64 bits) |
| `bench/gen.sh`, `bench/run.sh` | lex+parse benchmark generator and driver |
| `bench/gen_check.sh`, `bench/run_check.sh` | lex+parse+check benchmark (a well-typed program) |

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
