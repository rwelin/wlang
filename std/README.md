# W standard library (stage 0)

Declarations follow spec §18.2–§18.5 exactly. The **non-generic** functions
have real implementations in W, run by the stage-0 interpreter (`w run`,
`w test`): `str` (UTF-8 validation, copies, comparison, search, decoding,
`Builder`), `fmt` (§22.9, extended to every integer and float width),
`mem` (`Arena`), `fs` (`read_all`, `write_all`, `free_list`), `io`, `diag`
(`Collector`, `writer_sink`), `c`, `proc`, `time`. Capabilities
(`System`, allocators, files, clock, process) are provided by the host
(`stage0/src/host.c`, see `docs/ir.md` §7.4); `std/raw` functions are
interpreter intrinsics; `raw.syscall` is a native intrinsic only (spec
`std.raw.syscall`), for OS layers that select it with
`if build_option("target") == "linux-aarch64"` (`ct.build.target`).

`bits` (`clz`, `ctz`, `popcount`, `rotl`, `rotr`, `bswap`, generic over
the unsigned types) and `math` (`floor`, `ceil`, `trunc`, `round`,
`round_even`, `copysign`, `sqrt`, `fma`, `is_nan`, `is_inf`, `INF`) are
plain W with exact IEEE results (spec §18.4 `std.math.exact`), so every
backend gives the same bits.

Capabilities grow through optional members (`core.cap.optional`): the
first is `Allocator.resize`, which the arena implements for its last
block and `mem.grow` tries before copying. `Fs.open` with
`.write_executable` creates an executable file (`core.fs.executable`), and
every runtime maps failures the same way (`core.fs.errors`).

std does not use the `bytes` type (spec §5.22) yet: stage0 compiles std
and has no `bytes`.

`diag.collector_free` is part of spec §18.4.

Error details (spec §10.5): `core.NoDetail` (aliased in the universe) is
the detail type of a plain `Error`. The `Fs` capability's members return
`Error(core.FsDetail)` (`op`, `path`, an implementation-defined `os`),
filled by every runtime: the stage-0 host (`stage0/src/host.c`) and C
runtime (`stage0/rt/body.c`), the w1 interpreter host
(`compiler/src/interp/host.w`), the w1 C runtime (`compiler/rt/body.c`)
and the native runtime (`std/rt/sys.w`). `fs` re-exports it as
`fs.Detail`/`fs.Op`, fills it for `read_all`/`write_all`
(`std.fs.detail`) and prints it with `fs.show`; `str.from_bytes` and
`str.view_bytes` return `Error(str.Utf8Detail)` (the offset of the first
invalid sequence). `diag.Sink` is for tools that report many diagnostics.

Generic code is real W, instantiated by the checker (stage 3b): `mem`
(`new`, `make`, `make_fill`, `grow`, `free`, `free_slice`, `copy`, and the
leak-counting `Tracking` allocator), `pool` (spec §18.6), `list` (§18.7)
and `map` (§18.8). The spec is authoritative for these APIs; summary:

```
// std/list
pub List      :: fn($T: type) -> type            // growable array
pub init      :: fn($T: type, a: *Allocator) -> List(T)
pub release   :: fn(l: *List($T))
pub count     :: fn(l: *List($T)) -> int
pub items     :: fn(l: *List($T)) -> []T         // stale once the list grows
pub push      :: fn(l: *List($T), v: T) -> Error
pub pop       :: fn(l: *List($T)) -> T                 requires count(l) > 0
pub get       :: fn(l: *List($T), i: int) -> T         requires 0 <= i && i < count(l)
pub set       :: fn(l: *List($T), i: int, v: T)        requires 0 <= i && i < count(l)
pub insert    :: fn(l: *List($T), i: int, v: T) -> Error  requires 0 <= i && i <= count(l)
pub remove_at :: fn(l: *List($T), i: int) -> T         requires 0 <= i && i < count(l)
pub clear     :: fn(l: *List($T))

// std/map (open addressing; keys compared with ==)
pub Map         :: fn($K: type, $V: type, $hash: fn(k: K) -> u64) -> type
pub init        :: fn($K: type, $V: type, $hash: fn(k: K) -> u64, a: *Allocator) -> Map(K, V, hash)
pub release     :: fn(m: *Map($K, $V, $hash))
pub count       :: fn(m: *Map($K, $V, $hash)) -> int
pub put         :: fn(m: *Map($K, $V, $hash), k: K, v: V) -> Error
pub get         :: fn(m: *Map($K, $V, $hash), k: K) -> ?V      // pure
pub has         :: fn(m: *Map($K, $V, $hash), k: K) -> bool    // pure
pub remove      :: fn(m: *Map($K, $V, $hash), k: K) -> bool
pub keys        :: fn(m: *Map($K, $V, $hash), a: *Allocator) -> ([]K, Error)
pub hash_int    :: fn(k: int) -> u64
pub hash_string :: fn(s: string) -> u64
```

The hash function is a compile-time parameter so that lookups are direct
calls and stay pure (usable in contracts).  `mem`, `list`, `map`, `pool`, `bits`
and `math` have `test` blocks; `make test` runs them with
`w test std/<module>`. The tests of an imported module are not checked
(`test.decl.selected`), so they cost nothing in other builds.

**Placeholders.** `proc` (`env` only), `time` (the two clock readings)
and `thread` (only the `Pool` type, so that `parallel for` reaches its
v0 diagnostic) are stubs that forward to the capabilities of
`std/core`; their APIs grow with the std plan (`docs/std-plan.md`).

**Internal modules** (not part of the std API, spec §18): `std/rt` is
the runtime of the native target, compiled with every native program;
`std/rt/flt` (exact float formatting and parsing) and `std/rt/report`
(the text of trap reports, test results, leak reports and the
instrumentation outputs) are shared by the compiler's interpreter,
`std/rt` and, for `flt`, `fmt.write_float` and the compiler itself.
