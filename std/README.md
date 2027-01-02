# W standard library

The library ships as W source with the compiler. Its reference, generated
from the doc comments, is [docs/std](../docs/std/README.md); the
conventions every module follows are in [STYLE.md](STYLE.md); the plan for
what comes next is [docs/std-plan.md](../docs/std-plan.md). Spec §18 is
normative for the modules it lists, and wins where anything here differs.

## Modules

Tier 0, the modules of spec §18 (normative there):

| module | |
|---|---|
| `core` | the capabilities of `System` (`Allocator`, `Reader`, `Writer`, `Fs`, `Clock`, `Process`, `Random`) and the shared error codes |
| `mem` | typed allocation, `Arena`, the leak-counting `Tracking` allocator |
| `str` | UTF-8 validation, copies, comparison, search, cutting, splitting, trimming, `Builder`, and number parsing with error details |
| `io`, `fs`, `time`, `proc` | wrappers of the capabilities, with `unsupported` ones for fakes (`std.cap.unsupported`); `fs` helpers (`read_text`, `copy_file`, `mkdir_all`, `remove_all`, `temp_dir`), `time` civil dates and RFC 3339, `proc.run` |
| `fmt` | `print`, `append` and `sprint` with `%` placeholders, and wrappers for hexadecimal, padding, fixed-point and quoting |
| `errors` | `show` for any error and detail (the formatter its tag names, with one `caused by:` line per cause), causes (`Cause`, `is`, `find`, `depth`, `show_level`) and lists of errors over the caller's storage (`List`) |
| `diag` | diagnostic sinks for tools that report many diagnostics |
| `list`, `map`, `pool` | growable arrays, hash maps, generational handles (generic) |
| `bits`, `math` | bit operations and exact IEEE float operations, in W, so every backend gives the same bits |
| `raw`, `c` | compiler intrinsics below the safe language, C interop helpers |
| `thread` | a stub: only the `Pool` type (spec §15 is [later]) |

`meta` (functions over `type_info`) is in spec §18 too, and so are:

| module | |
|---|---|
| `ast`, `lint` | code as data for macros (syntax trees, quoting, failures); lints over the checked program (spec §18.10, §18.11) |
| `prof` | instrumentation zones and counters as library macros (spec §18.12) |
| `check`, `derive`, `enums`, `flags`, `soa` | the standard macros: test assertions that show their operands, derived equality and hashing, enum names, bit sets over an enum, struct-of-arrays types (spec §18.13) |

Tier 1 (the reference is the generated one):

| module | |
|---|---|
| `bufio` | buffered input (lines, delimiters, peeking) and output with a sticky error |
| `bin` | bytes-like helpers, little/big-endian fields, varints |
| `encoding/hex`, `encoding/base64`, `encoding/utf16` | RFC 4648 text of bytes; UTF-16 code units |
| `hash` | FNV-1a, xxHash64, SipHash-2-4, CRC-32, CRC-32C, Adler-32 |
| `path` | slash-separated paths: `base`, `dir`, `ext`, `clean`, `join`, glob `match` |
| `sort`, `pqueue` | introsort, in-place stable sort, binary search; a binary-heap priority queue |
| `unicode` | letters, digits, white space, identifier characters, simple case mapping, from tables made by `tools/unicode_tables.py` |
| `testing` | a failing allocator for OOM sweeps, a faulty reader, and fakes: an in-memory `Fs`, a clock, a process |
| `random` | `fill`, and a seeded xoshiro256** generator: `next`, `below`, `range`, `float01`, `shuffle` |
| `cli` | POSIX-style command-line flags and a usage text |
| `log` | levelled log lines to a `Writer`, with an optional clock; `failed` logs an error with its causes |

Internal modules, not part of the API: `rt` is w1's runtime of the
compiled targets (C and native), compiled with every compiled program;
`rt/report` (the text of trap reports, test results, leak reports and the
instrumentation outputs) is shared by w1's interpreter and `rt`. Both are
w1's own, not the library (spec §18.0, `std.src.runtime`). `rt/flt` (exact
float formatting and parsing), used by `fmt`, `str`, `rt/report` and the
compiler itself, is an internal library module: every implementation
compiles it as shipped (`std.src.kept`). So is `rt/value` (writing a
value of any type, used by `fmt` and `rt`), whose internals an
implementation may replace (`std.src.internal`).

## How it runs

The conformance suite (`tests/conformance/18-library`) runs std on the real runtime of each target (`make check`).

Capabilities are provided by two runtimes: w1's interpreter host
(`compiler/src/interp/host.w`, over w1's own `System`) and `std/rt`, the
runtime of both compiled targets, which reaches the OS through raw system
calls natively and through the small C shim `std/rt/c/body.c` on the
C target (`std/rt/os.w` selects). The `std/raw`
functions are compiler intrinsics; `raw.syscall` exists only on the native
target, for OS layers that select it with
`if build_option("target") == "linux-aarch64"` (`ct.build.target`).
Generic code (`mem`, `list`, `map`, `pool`, `bits`) is instantiated by the
checker.

## Working on std

- Unit tests are in `<m>/<m>_test.w`, examples in the module
  `<m>/examples` (STYLE.md §11, §12). `make std-test` runs both on w1's
  interpreter, the C target and the native target; `make check` runs them
  too. The tests of an imported
  module are not checked (`test.decl.selected`), so they cost nothing in
  other builds.
- After changing a doc comment or a `pub` declaration, run
  `make std-docs` and commit `docs/std`: `make check` fails while it is
  stale (`std-docs-fresh`), or while a `pub` declaration has no doc
  comment.
- After changing std, run `make bootstrap-update` and commit
  `bootstrap/w1.c` (the compiler imports std).
