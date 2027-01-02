# The W conformance suite

These tests define, together with `docs/spec.md`, what a conforming W
implementation does (spec §0.2). They are **implementation-independent**:
every expected result depends only on normative behaviour — the observable
behaviour of §7.12, trap reports (§17.2), diagnostic codes and primary
locations (§0.4, Appendix C; never message text), `w test` output (§19),
driver exit statuses (§20.2) and profile summaries (§23.6). An
implementation passes the suite when

```
tests/conformance/run.sh path/to/w
```

exits with status 0. Each test names the spec rules it covers
(`tools/coverage.sh` reports coverage).

## Layout

One directory per spec section, named by section number: `00-conformance`
(§0), `02-lexical`, `03-syntax` (§3–4), `05-types`, `06-declarations`,
`07-expressions` (§7.1–7.13), `08-statements`, `09-functions`,
`10-errors`, `11-modules`, `12-generics`, `13-comptime`, `14-memory`
(§14, including C interop and the `c` target), `16-asserts`, `17-traps`, `18-library` (§18, entry point and `std`),
`19-tests`, `20-driver`, `21-later` ([later] features rejected with E0001),
`22-examples` (whole programs that combine many sections; they began as
the examples of spec §22, which now points to the tutorial),
`23-instrumentation`, `24-code`, `24-macro` and `24-lint` (§24, from milestone M2 on; the syntax of §24 is tested in
`02-lexical`, `03-syntax` and `21-later`), `A-builtins` (Appendix A).

A test is one of:

- a **file test** `S/NAME.w`: the program is that single file (spec
  `mod.root.file`);
- a **directory test** `S/NAME/` together with a metadata file
  `S/NAME.meta`: the program is that directory (the root module and project
  directory, `mod.root.dir`); subdirectories are its importable modules and
  other files in it are data.

Next to the test, with the same base name `S/NAME`:

| File | Meaning | If absent |
|---|---|---|
| `NAME.stdout` | expected standard output | must be empty |
| `NAME.stderr` | expected standard error (not for `compile-error`) | must be empty |
| `NAME.c.stderr` | expected standard error of an executable of the `c` target built without `--test` (`c-run`, and `W_BACKEND=c` for every kind but `test`), where the spec lets it differ: a trap located in std has no `called from` line there (`trap.report.called_from`) | `NAME.stderr` |
| `NAME.diag` | expected standard error of a `compile-error` test: the `--diag-format=codes` lines (§0.4) | (required) |
| `NAME.code` | expected exit status, one decimal number | the kind's default |
| `NAME.summary` | expected `--profile-summary` file of an `instr` test | (required for `instr`) |
| `NAME.stdin` | standard input of the program | `/dev/null` |
| `NAME.files/` | data files: its contents are copied into the working directory before the run | — |
| `NAME.meta` | metadata (required for a directory test; optional for a file test, replacing its header) | — |

## Metadata

The metadata of a file test is its **header**: the comment lines at the very
start of the file, up to the first line that does not begin with `//`.
Header lines of the form `// KEY: VALUE` are metadata; other comment lines
are ordinary comments. A `.meta` file contains the same `KEY: VALUE` lines
without the `//` (used for directory tests, and for file tests whose first
bytes matter, e.g. a byte-order mark). A key may be repeated; its values
are joined with spaces. Keys:

| Key | Meaning |
|---|---|
| `rules:` | required; the rule identifiers (spec §0.3) the test covers, separated by spaces. Every one must exist in `docs/spec.md` (checked by `tools/coverage.sh`). Name a rule only if the test actually checks it. |
| `kind:` | required; one of the kinds below |
| `flags:` | driver flags placed before the program path |
| `args:` | arguments placed after the program path: program arguments (`run`, `trap`, `instr`, `c-run`), or what the driver must reject after it (`compile-error`) |
| `cmd:` | the driver command for `compile-error` (default `check`) and `instr` (default `run`) tests |
| `stderr: ignore` | do not compare standard error (only for driver errors, whose text the spec leaves open) |
| `stdout: full` | the program's standard output is `/dev/full`, where every write fails (`entry.main.exit_flush`); the test is not run, and counted as such, where `/dev/full` is missing or not writable |

## Running a test

For each test the runner creates an empty working directory, copies the
program into it (`NAME.w`, or the directory `NAME/`) together with the
contents of `NAME.files/`, and runs the compiler there, with the program
path given as the relative path `NAME.w` or `NAME` (so display paths, §0.4
`diag.loc.path`, are `NAME.w` for file tests and relative to the directory
for directory tests, and `sys.args[0]` is `NAME.w` or `NAME`). Standard
input is `NAME.stdin` or `/dev/null`. The command, per kind:

| Kind | Command (in the working directory) | Default status |
|---|---|---|
| `run` | `w run FLAGS PROG ARGS` | 0 |
| `trap` | `w run FLAGS PROG ARGS` (the program traps: report on stderr, §17.2) | 134 |
| `check` | `w check FLAGS PROG` (a valid program is accepted, `conf.impl.accept`) | 0 |
| `compile-error` | `w CMD --diag-format=codes FLAGS PROG ARGS` (CMD from `cmd:`, default `check`) | 1 |
| `test` | `w test FLAGS PROG` (output per §19) | 0 |
| `instr` | `w CMD --instrument=zones --profile-summary=FILE FLAGS PROG ARGS` (CMD from `cmd:`, default `run`), where FILE is a fresh path outside the working directory | 0 |
| `c-run` | `w build --target=c -o FILE.c FLAGS PROG`, then `$W_CC -std=c89 -pedantic-errors $W_CFLAGS -o FILE FILE.c -lm` (`W_CC` defaults to `cc`), then `FILE ARGS`; stdout/stderr/status are those of the first step that fails, else of the executable (§14.13) | 0 |

The test passes iff the exit status equals `NAME.code` (or the default),
the normalised standard output equals `NAME.stdout` (or is empty), the
normalised standard error equals `NAME.stderr` — for `compile-error`,
`NAME.diag` — (or is empty) unless `stderr: ignore`, and, for `instr`, the
summary file was written and equals `NAME.summary` byte for byte.

Tests that check the program does not compile without `main` use the flag
`--lib` (§20.2) or `kind: test`; tests of the entry-point rules omit it.

### Backends

`W_BACKEND=c tests/conformance/run.sh path/to/w` runs every `run`, `trap`,
`test` and `instr` test through the implementation's C target instead of
its own runner: `w build --target=c FLAGS PROG` (with `--test` for `test`
tests, and the instrumentation flags for `instr` tests, which are fixed at
build time, `instr.flag.build`), then `$W_CC -std=c89 -pedantic-errors
$W_CFLAGS`, then the executable, run in the working directory under the
name `PROG` (so `sys.args[0]` is the same as with `w run`). The expected
results are the same files, except that an executable built without
`--test` is compared with `NAME.c.stderr` when it exists. A failing build step counts like a failing
run. `JOBS=N` (default 4) builds N programs in parallel. `W_CC` may be a
command with arguments (it is split at spaces): this repository's
Makefiles pass `sh tools/cc_cached.sh gcc`, which reuses the executable of
an identical earlier compilation (`tools/cc_cached.sh`).
`W_BACKEND=native` does the same through the native target (`w build
--target=linux-aarch64`). `W_JOB` is a command prefix for each of those
parallel builds (this repository's `tools/slot.sh`, which waits for one of
make's job slots).

An implementation may run a C configuration on part of the suite:
`W_CSELECT=CMD` runs `CMD FILE.c TEST RULE...` after `w build`, with the
generated C, the test's path and its rule ids; a nonzero status leaves the
test out, or with `W_CSYNTAX=1` compiles its C with `-fsyntax-only` only
(a compile error fails the test). The summary line counts both. w1's
configurations with emulated 64-bit integers and with sanitizers run this
way, on the programs whose rule ids or generated C show what the
configuration checks (compiler/tests/c_select.sh has the rule); every
program still runs on the interpreter, the native target and the plain C
configuration.

With `W_BACKEND` set, the runner runs only the tests that run a program:
the kinds `run`, `trap`, `test`, `instr` and `c-run`. The other kinds,
`check` and `compile-error`, run the same command in every configuration
(`w check`, or the `cmd:` of a `compile-error` test, never depends on
`W_BACKEND`), so they are run once, in the interpreter configuration (no
`W_BACKEND`); the summary line counts them as not run. The kind in the
header is the whole classification: a test that should run on every
backend is given a kind that runs a program.

### Time limits

Every process a test runs (the compiler, the C compiler, the program) gets
a CPU-time limit, `ulimit -t` of `W_CPU_LIMIT` seconds (default 120): a
runaway loop fails the test, and machine load cannot make a test fail,
since load does not add CPU time. Each command also has a generous
wall-clock limit, `W_TIMEOUT` seconds (default 1200, through `timeout(1)`
if it exists), against a command that blocks.

### Normalisation

Before comparison, standard output and standard error (actual and expected)
are normalised to remove what the spec leaves implementation-defined:

1. A backtrace section — the line `  backtrace:` and the following lines that
   begin with four spaces — is removed (`trap.report.backtrace`), as is an
   error-trace section (a line that begins with
   `  trace of the error being handled` and the lines after it that begin
   with four spaces, the same rule), and so is
   every line that begins with `  in the expansion of `, `  written by the
   quote at ` or `  written at ` (`trap.report.expansion`).
2. Every `generation N` (N decimal) becomes `generation G`: the generation
   numbers in `stale` and `bad free` messages are implementation-defined
   (`trap.msg.impl_defined`).
3. The message of a `frame region` or `stack overflow` trap is replaced:
   `trap: frame region: ...` / `trap: stack overflow: ...`
   (`trap.msg.impl_defined`).
4. The line and column of a location in the library, `std/PATH.w:L:C`,
   become `std/PATH.w:LINE:COL`: the sources of `std/` ship with the
   spec (`conf.impl.std`) but change more often than the tests, and a
   test should not depend on where a library function's code sits; the
   file, the function and everything else in the report are still
   compared. (A report locates a trap in `std`
   when the check is there: a failed `requires` of a library function, or
   `bad free` raised through a library function such as `mem.free`.)
5. The program name before `: write error: ` (`entry.main.exit_flush`)
   becomes `PROG`: it is the name the process was started under, the
   executable for a compiled program and `w` itself for `w run`.

Nothing else is masked. Tests avoid every other implementation-defined
output: the dynamic type names and ids of runtime-provided capability data
(`generic.any.host`), the order of `map.keys` across implementations
(`std.map.order`), timings, addresses, and whether a resource trap
(`frame region`, `stack overflow`) happens beyond the minimum limits.

### Conventions for writing tests

- A `compile-error` test has exactly one error in each erroneous unit and no
  correct unit that depends on an erroneous one (spec §0.4, *Note*), so its
  expected diagnostics do not depend on how far an implementation continues
  after the first error of a unit. Many tests have a single error.
- Expected outputs are written from the specification, not copied from an
  implementation. `UPDATE=1` regenerates them from the implementation under
  test; use it only to create files whose content you then check against the
  spec by hand.
- Prefer small tests that each check a few rules; name only rules the test
  actually exercises.
- Tests that need features an implementation lacks are still written to the
  spec and listed in that implementation's known failures.

## Runner

```
tests/conformance/run.sh <w> [FILTER...]     run the tests whose path contains a FILTER
UPDATE=1 tests/conformance/run.sh <w> ...    rewrite expected files (review the diff!)
XFAIL=FILE [W_CONFIG=NAME]                   the implementation's known failures (default none)
VERBOSE=1                                    list every test
W_CPU_LIMIT=SECS                             CPU time per process (default 120; see Time limits)
W_TIMEOUT=SECS                               wall clock per command (default 1200; needs timeout(1))
W_BACKEND=c|native [W_CC=cc] [W_CFLAGS=...] [JOBS=4] [W_JOB=CMD]
                                             run programs through a target, and only the
                                             tests that run one (see Backends)
W_CSELECT=CMD [W_CSYNTAX=1]                  W_BACKEND=c: only the programs CMD selects
                                             (see Backends)
```

The runner needs only a POSIX shell and standard tools (`awk`, `sed`,
`cmp`, `diff`, `cp`, `mktemp`). It is `run.sh` and `lib.sh`, the shell
functions that read a test's metadata, list the tests and set up a
working directory; an implementation's own scripts that walk the suite
can source `lib.sh` too (w1's `compiler/tests/check_valid.sh` does). It prints `FAIL` lines with diffs and a
summary; the exit status is 0 iff no test failed.

The suite is independent of any implementation: each implementation keeps
its own list of known failures (w1's is `compiler/known-failures.txt`)
and passes it as `XFAIL`. A line is
`CONFIG TEST REASON`: the configuration it applies to (`W_CONFIG`, by
default the backend: `interp`, `c` or `native`; the implementations also
use names such as `c-asan`; `*` matches every configuration), the test path (`S/NAME.w` or `S/NAME/`), and
the reason; lines starting with `#` are comments. A listed test that fails
is counted as an expected failure; a listed test that passes is an error
(remove it from the list). Without `XFAIL` the suite runs strictly.

## Coverage

`tools/coverage.sh` lists, per spec section, the required rules (those not tagged
[later]) covered by some
test, the rules listed in `untestable.txt` (rules that cannot be checked
black-box, each with a reason), and the uncovered rules; and which
Appendix C codes some `compile-error` test expects. It fails if a test
names a rule identifier that the spec does not define (retired
identifiers, spec Appendix E, included), and if a test that passes on w1
(is not in `compiler/known-failures.txt` for `interp` or `*`) names a
[later] rule or expects a [later] code: the tag is then stale.

`untestable.txt` has one entry per line, `ID REASON`; `#` starts a comment
line. An entry whose first word is a diagnostic code (`E0290`) marks a
required code that no conforming test can expect (for example, exceeding an
implementation limit that an implementation may set higher); such codes
are reported separately from the codes no test expects.
