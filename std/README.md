# W standard library

The library ships as W source with the compiler. Its reference, generated
from the doc comments, is [docs/std](../docs/std/README.md); the
conventions every module follows are in [STYLE.md](STYLE.md); the plan for
what comes next is [docs/std-plan.md](../docs/std-plan.md). Spec §18 is
normative for the modules it lists, and wins where anything here differs.

## Modules

Tier 0, the v0 modules of spec §18 (stage0 compiles and tests them too):

| module | |
|---|---|
| `core` | the capabilities of `System` (`Allocator`, `Reader`, `Writer`, `Fs`, `Clock`, `Process`) and the shared error codes |
| `mem` | typed allocation, `Arena`, the leak-counting `Tracking` allocator |
| `str` | UTF-8 validation, copies, comparison, search, decoding, `Builder` |
| `io`, `fs`, `time`, `proc` | wrappers of the capabilities, with `unsupported` ones for fakes (`std.cap.unsupported`) |
| `fmt` | `print` with `%` placeholders (spec §22.9) |
| `diag` | diagnostic sinks for tools that report many diagnostics |
| `list`, `map`, `pool` | growable arrays, hash maps, generational handles (generic) |
| `bits`, `math` | bit operations and exact IEEE float operations, in W, so every backend gives the same bits |
| `raw`, `c` | compiler intrinsics below the safe language, C interop helpers |
| `thread` | a stub: only the `Pool` type (spec §15 is [later]) |

`meta` (functions over `type_info`) is in spec §18 too, but needs w1.

Internal modules, not part of the API: `rt` is the runtime of the native
target, compiled with every native program; `rt/flt` (exact float
formatting and parsing) and `rt/report` (the text of trap reports, test
results, leak reports and the instrumentation outputs) are shared by the
compiler's interpreter, `rt` and, for `flt`, `fmt.write_float` and the
compiler itself.

## How it runs

Capabilities are provided by each runtime: the stage-0 host
(`stage0/src/host.c`) and C runtime (`stage0/rt/body.c`), the w1
interpreter host (`compiler/src/interp/host.w`), the w1 C runtime
(`compiler/rt/body.c`) and the native runtime (`std/rt`). The `std/raw`
functions are compiler intrinsics; `raw.syscall` exists only on the native
target, for OS layers that select it with
`if build_option("target") == "linux-aarch64"` (`ct.build.target`).
Generic code (`mem`, `list`, `map`, `pool`, `bits`) is instantiated by the
checker. std does not use the `bytes` type (spec §5.22) yet, because
stage0 compiles std and has no `bytes`.

## Working on std

- Unit tests are in `<m>/<m>_test.w`, examples in the module
  `<m>/examples` (STYLE.md §11, §12). `make std-test` runs both on w1's
  interpreter, the C target and the native target; `make check` runs them
  too, and stage0 runs them in its own tests. The tests of an imported
  module are not checked (`test.decl.selected`), so they cost nothing in
  other builds.
- After changing a doc comment or a `pub` declaration, run
  `make std-docs` and commit `docs/std`: `make check` fails while it is
  stale (`std-docs-fresh`), or while a `pub` declaration has no doc
  comment.
- After changing std, run `make bootstrap-update` and commit
  `bootstrap/w1.c` (the compiler imports std).
