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
make -C compiler test         unit tests + conformance subset + parse-all
make -C compiler check-asan   stage0's ASan build over the sources (bug 001)
make -C compiler bench        lex+parse throughput, w1 vs stage0
```

## Commands (milestone 6a)

```
w1 check [--diag-format=human|codes] [--lib] <dir|file.w>   lex + parse the root module; exit 0/1
w1 parse [--stats] [--diag-format=…] <dir|file.w>            the same without the post-parse checks
w1 lex <file.w>                                              token dump
w1 dump-ast <file.w>                                         syntax tree as s-expressions
w1 run | test | build …                                      "not implemented yet" (exit 2)
```

`check` reports, per spec §0.4 / `diag.report.syntax_first`: the first
lexical error of each file, or else its first syntax error; if any file has
one, nothing else. Otherwise the [later] constructs found by the parser
(E0001) and a missing `main` (E0002, unless `--lib`). Diagnostics are sorted
by (display path, line, column, code) and deduplicated.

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
| `load` | 6a / 6b | root module files (6a); imports, packages, module graph (6b) |
| `types` | 6b | type table (interned type ids), layout (§7, §14) |
| `check` | 6b / 6c | name resolution, typing, contracts and purity, definite init, generics instantiation |
| `ct` | 6c | comptime: evaluation of constants, `#run`, type functions (through `ir` + `interp`) |
| `ir` | 6c | the IR of docs/ir.md: functions as flat instruction arrays |
| `lower` | 6c / 6d | checked tree → IR (checks made explicit) |
| `interp` | 6c | IR interpreter (comptime, `w1 run`, `w1 test`) |
| `cgen` | 6d | IR → C89 (the C target) |
| `main.w` | all | the driver (§20.2): flags, commands, reporting |

### Milestones

- **6a** (this): lexer, parser, diagnostics, driver (`check` = lex + parse).
- **6b**: module loading (imports, packages), type table and layout, the
  checker core (declarations, expressions, statements, E03xx–E06xx).
- **6c**: generics, comptime (IR + interpreter), `w1 run` / `w1 test`.
- **6d**: lowering complete, C backend (`w1 build`), instrumentation.
- **6e**: bootstrap: w1 built by stage0 (stage1) builds itself (stage2),
  which builds itself again (stage3); stage2 == stage3; commit the
  bootstrap C so stage0 is no longer needed.

## Testing

- **Unit tests**: `test` blocks in the modules (`lex/tests.w`,
  `parse/tests.w`, and tests in `vec`, `intern`, `source`, `diag`, `load`),
  run interpreted by stage0: `make unit` (`cd src && w test --all .`).
- **Conformance subset**: `make conformance` runs `tests/conformance/run.sh`
  with build/w1 on the tests of [conformance-scope.txt](conformance-scope.txt)
  (strict: no known-failure list). The scope is every compile-error test
  whose expected diagnostics are all lexical or syntax codes, plus the E0001
  tests whose construct is syntactic and the E0002 tests.
  [conformance-out-of-scope.txt](conformance-out-of-scope.txt) lists the other
  02-lexical and 03-syntax tests with the reason.
- **parse-all**: `make parse-all` lexes and parses every `.w` file of the
  suite (967 files) and checks the lexical/syntax diagnostics are exactly
  the expected ones (none for all files except those whose test expects an
  E01xx/E02xx code). This covers the run/check/trap tests that cannot be run
  yet: their programs must all parse.

## Performance (milestone 6a)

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
