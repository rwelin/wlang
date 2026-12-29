# W

W is a small systems programming language: explicit memory with checked
references (every access through a reference is checked for bounds and
liveness), errors as values, explicit capabilities (`main(sys: *System)`
owns all I/O and allocation), contracts and tests in the language,
compile-time execution and generics by instantiation. Its first backend
emits portable strict C89.

The compiler is self-hosted: **w1** (`compiler/`) is written in W. A
generated, strict-C89 copy of it, `bootstrap/w1.c`, is committed, so a
machine with nothing but a C89 compiler can build W.

## Layout

| path | contents |
|---|---|
| `docs/spec.md` | the normative language specification (rule IDs `[area.rule]`) |
| `docs/ir.md` | the IR and interpreter (informative, shared by both compilers) |
| `docs/design.md` | rationale, implementation notes, decision log |
| `std/` | the standard library (W sources) |
| `compiler/` | w1, the self-hosted compiler: sources `src/`, C runtime `rt/`, tests ([README](compiler/README.md)) |
| `bootstrap/` | `w1.c` (w1 translated to C by itself) and the scripts that regenerate and check it |
| `stage0/` | the strict-C89 prototype compiler, kept as the reference implementation ([README](stage0/README.md)) |
| `tests/conformance/` | the conformance suite: what a conforming implementation does ([README](tests/conformance/README.md)) |
| `tools/` | rule-ID, coverage and spec-example checks |

## Building

With only a C compiler:

```
make bootstrap                 # cc -std=c89 -O2 -o build/bin/w1 bootstrap/w1.c -lm
build/bin/w1 run hello.w       # or: check, test, build --target=c, dump-ir
```

or by hand: `cc -std=c89 -O2 -o w1 bootstrap/w1.c -lm` (add
`-DW_EMULATE_I64` if the compiler has no 64-bit integer type, `-DW_NO_POSIX`
if only the C89 library is available). w1 finds `std/` through `--std DIR`,
`$W_STD`, or `../../std` relative to its executable (so `build/bin/w1` in
this tree finds it). `w1 build --target=c -o prog.c prog/` writes a program
as one C89 file; compile it with `cc -std=c89 -o prog prog.c -lm`.

## Testing

```
make bootstrap-check   bootstrap/w1.c rebuilds itself identically (several C configurations; and from stage0)
make -C compiler test  w1: unit tests, conformance subset, C target, self-build, bootstrap freshness
make -C stage0 test    stage0: golden tests and the conformance suite
make check-all         everything (both compilers, sanitizers, fuzzing, coverage, bootstrap)
```

After changing `compiler/src` or `std`, run `make bootstrap-update` and
commit `bootstrap/w1.c` (`make -C compiler test` fails while it is stale).

## The two compilers

w1 is the primary compiler. stage0, the hand-written C89 prototype that
first compiled w1, stays as the reference implementation: the conformance
suite runs on both, and stage0 still builds w1 (`make -C compiler`), which
must generate the same `bootstrap/w1.c` — a differential check of both
compilers on a 27k-line program. See `docs/design.md` §13.
