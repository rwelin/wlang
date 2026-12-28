# stage0 — the C89 prototype compiler

Strict C89 (`-std=c89 -pedantic-errors -Wall -Wextra -Werror`), C89 standard
library only. Its job is to compile the self-hosted W compiler once
(`docs/design.md` §13). Currently: lexer, parser, AST, diagnostics.

```
make              build/w (-O2)
make debug        build/w-debug (-O0 -g)
make asan         build/w-asan (address + undefined sanitizers)
make test         u64 tests + golden tests      make test-asan   same, sanitized
make bench        1M-line synthetic file, lex+parse throughput
make update-golden   rewrite expected outputs from the current build (review the diff!)

build/w lex <file.w>              token dump ("; auto" = inserted semicolon)
build/w parse [--stats] <file.w>  exit 0/1, diagnostics on stderr
build/w dump-ast <file.w>         s-expression AST dump
```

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
| `src/main.c` | the `w` driver |
| `tests/runner.c` | golden test runner; case-file format documented at the top |
| `tests/cases/*.txt` | lexer, expression, function, statement, declaration and error cases |
| `tests/examples/*.w` | every example of spec §22, with expected `.ast` |
| `tests/u64_test.c` | known answers + native cross-checks (when `long` has 64 bits) |
| `bench/gen.sh`, `bench/run.sh` | benchmark generator and driver |

## AST in brief

One flat `Node` array per file (`kind, flags, op, tok, a, b, c`; 20 bytes),
node 0 = null. Lists and >3-child records live in `Ast.extra`
(`extra[L]` = count, items follow; list 0 = empty). Names are stored as
token indices (position + interned id via `Token.aux`). Literal values: ints
in `File.ints` (U64), strings decoded in `File.strs`, chars as code points,
floats as source text.
