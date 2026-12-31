# W

W is a small systems programming language: explicit memory with checked
references (every access through a reference is checked for bounds and
liveness), errors as values, explicit capabilities (`main(sys: *System)`
owns all I/O and allocation), contracts and tests in the language,
compile-time execution and generics by instantiation. Its first backend
emits portable strict C89; the second generates static Linux aarch64
executables directly (own code generator and ELF writer, no libc).

The compiler is self-hosted: **w1** (`compiler/`) is written in W. A
generated, strict-C89 copy of it, `bootstrap/w1.c`, is committed, so a
machine with nothing but a C89 compiler can build W.

## Documentation

- [docs/tutorial](docs/tutorial/README.md): the tutorial, which teaches
  W step by step by building programs; every example is checked by
  `make tutorial-check`.
- [docs/tour](docs/tour/README.md): a guided tour of the language with
  examples that run when the page is built (`make tour`).
- [docs/std](docs/std/README.md): the standard library reference, one page
  per module, generated from std's doc comments (`make std-docs`); its
  conventions are in [std/STYLE.md](std/STYLE.md).
- [docs/spec.md](docs/spec.md): the normative language specification.
- [docs/design.md](docs/design.md): the rationale and the decision log.

## Layout

| path | contents |
|---|---|
| `docs/spec.md` | the normative language specification (rule IDs `[area.rule]`) |
| `docs/ir.md` | the IR and interpreter (informative, shared by both compilers) |
| `docs/design.md` | rationale, implementation notes, decision log |
| `docs/roadmap.md` | the planned milestones and the planning documents (`docs/plans/`) they need |
| `docs/native-aarch64.md` | the linux-aarch64 target: executable layout, calling convention, frames, runtime |
| `std/` | the standard library (W sources; [README](std/README.md)) |
| `docs/std/` | the standard library reference, generated from `std/` |
| `compiler/` | w1, the self-hosted compiler: sources `src/`, C runtime `rt/`, tests ([README](compiler/README.md)) |
| `bootstrap/` | `w1.c` (w1 translated to C by itself) and the scripts that regenerate and check it |
| `stage0/` | the strict-C89 prototype compiler, frozen, kept as an optional differential tester ([README](stage0/README.md)) |
| `tests/conformance/` | the conformance suite: what a conforming implementation does ([README](tests/conformance/README.md)) |
| `tools/` | rule-ID, coverage and spec-example checks; the std test runner and reference generator (`stddoc`) |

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
as one C89 file; compile it with `cc -std=c89 -o prog prog.c -lm`. On
aarch64 Linux, `w1 build --target=linux-aarch64 -o prog prog/` writes an
executable directly (see `docs/native-aarch64.md`).

## Testing

```
make check             the quick check, after an everyday change
make check-all         everything, before committing a change to a compiler, std or the suite
make check-clean       forget which checks passed (the next run repeats all of them)
```

The header of the top-level [Makefile](Makefile) is the one description
of the checks: what each covers, which run in `check` and which only in
`check-all`, the time limits, the stamps (a check runs again only when a
file it depends on changed) and the C compiler cache. On a Raspberry Pi 5,
from a clean tree, `make check` takes about 20 minutes of CPU time and
`make check-all` about 3 hours (the wall time depends on the cores and on
what else the machine runs). After changing
`compiler/src` or `std`, run `make bootstrap-update` and commit
`bootstrap/w1.c` (`make check` fails while it is stale).

## The two compilers

w1 is the primary compiler and is developed from the committed bootstrap:
`build/bin/w1` (from `bootstrap/w1.c`) builds `compiler/build/w1` from
`compiler/src`, which builds itself. stage0, the hand-written C89
prototype that first compiled w1, is frozen (bug fixes only) and stays as
an optional differential tester, in `check-all` only: the conformance
suite runs on its interpreter, and w1 built by stage0 must generate the
same `bootstrap/w1.c` — a differential check of both compilers on w1's
own sources (`make bootstrap-check`). Its other
configurations (sanitizers, its C target, fuzzing, benchmarks) are no
longer checked. See `docs/design.md` §13
and decision 65.
