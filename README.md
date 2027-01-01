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
- [docs/std](docs/std/README.md): the standard library reference, one page
  per module, generated from std's doc comments (`make std-docs`); its
  conventions are in [std/STYLE.md](std/STYLE.md).
- [docs/spec.md](docs/spec.md): the normative language specification.
- [docs/design.md](docs/design.md): the rationale and the decision log.

## Layout

| path | contents |
|---|---|
| `docs/spec.md` | the normative language specification (rule IDs `[area.rule]`) |
| `docs/ir.md` | the IR and interpreter (informative) |
| `docs/design.md` | rationale, implementation notes, decision log |
| `docs/roadmap.md` | the planned milestones and the planning documents (`docs/plans/`) they need |
| `docs/tech-debt.md` | the one list of tech debt, simplicity findings and minor bugs, with stable ids (`TD-C11` …) that the roadmap's cleanup milestones name |
| `docs/native-aarch64.md` | the linux-aarch64 target: executable layout, calling convention, frames, runtime |
| `docs/std-plan.md`, `docs/macros-decision.md` | design records of the standard library and of macros |
| `std/` | the standard library (W sources; [README](std/README.md)) |
| `docs/std/` | the standard library reference, generated from `std/` |
| `compiler/` | w1, the self-hosted compiler: sources `src/`, tests ([README](compiler/README.md)); its runtime is `std/rt`, with the C shim `std/rt/c` |
| `bootstrap/` | `w1.c` (w1 translated to C by itself) and the scripts that regenerate and check it |
| `tests/conformance/` | the conformance suite: what a conforming implementation does ([README](tests/conformance/README.md)) |
| `tests/std/` | std on the real runtime, against the capabilities instead of fakes ([README](tests/std/README.md)) |
| `tools/` | rule-ID and coverage checks; the std test runner and reference generator (`stddoc`); the C compiler cache |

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
make check-times       the checks that passed, longest first, with their times
```

The header of the top-level [Makefile](Makefile) is the one description
of the checks: what each covers, which run in `check` and which only in
`check-all`, the time limits, the stamps (a check runs again only when a
file it depends on changed) and the C compiler cache. On a Raspberry Pi 5,
from a clean tree, `make check` takes about 6 minutes of CPU time and
`make check-all` about 2 hours (about 40 minutes on its 4 cores; the wall time depends on
the cores and on what else the machine runs). After changing
`compiler/src` or `std`, run `make bootstrap-update` and commit
`bootstrap/w1.c` (`make check` fails while it is stale).

## The compiler

w1 is developed from the committed bootstrap:

```
  bootstrap/w1.c ──── cc -std=c89 ────▶ build/bin/w1
                                             │ builds compiler/src + std
                                             ▼ (w1 build --target=c, gcc -O2)
                                        compiler/build/w1    the w1 every check uses
                                             │ writes its own C
                                             ▼ (make bootstrap-update)
                                        bootstrap/w1.c       a fixpoint: w1 built from it
                                                             writes it again, byte for byte
```

`make bootstrap-check` checks that `build/bin/w1` translates
`compiler/src` back into `bootstrap/w1.c`, and so must `bootstrap/w1.c`
built with emulated 64-bit integers and with ASan + UBSan; `self-native` (in `check-all`)
builds w1 with the native code generator, which must write the same C.
A new language feature is implemented in w1 first, `bootstrap/w1.c` is
regenerated, and only then may `compiler/src` or std use it.

The first compiler, stage0 (a hand-written C89 prototype that compiled w1
until w1 could build itself), was deleted; it is in the git history at
the tag `stage0-final` (`docs/design.md` §13 and decision 65).
