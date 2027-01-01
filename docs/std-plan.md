<!-- Design record for the standard library (2026-12-29). The user approved the
recommendations of §6: an own TLS 1.3 client in Tier 3 (S10), with http://
plus a Transport hook until then; an immutable `bytes` type (gap L12); only
Tier 0 is normative in spec §18, Tier 1+ documented by generated references
and known-answer tests; a single-threaded HTTP server first (S7), with the
long-lived concurrency model decided as a language question before S8.
Instrumentation: superseded by design.md §16.1 M7 (std/prof with
`@prof.zone`/`@prof.count`; `#zone`/`#count` are removed), where this record
says `@prof.zoned` or keeps the directives. The spec and design.md win where
they differ. -->

# W standard library plan: decision

Status: design proposal, nothing implemented. Inputs: `README.md`, `docs/design.md` (§1, §6, §9, §10, §13, §15, decision log to 62), `docs/spec.md` (§10.5, §12, §14, §15, §18, §19, §21, §23, Appendix A), every module in `std/`, `docs/macros-decision.md`, and `docs/tour/content.py`, as of `d5414a2`. Probe programs are in `try/` next to this file. They were run with w1, and every probe passed except where noted.

Probe results that this plan relies on:
- A generic with a compile-time comparator `$less: fn(a: T, b: T) -> bool` works, including with a function literal argument (`try/sort.w`, `try/probe.w`).
- A compile-time *ops bundle* `$ops: KeyOps(K)` works: a struct of function values passed as one `$` parameter (`try/ops.w`).
- A `$B` parameter constrained by `requires B == []u8 || B == string` works (`try/bytes.w`).
- `#run`-built constant tables can be indexed at run time (`try/crc.w`).
- Union details, Readers written in W, and caller-buffered `bufio` all work (`try/probe.w`, `try/bufio.w`).
- An optional function-valued capability member `?fn(…)` can be left out of a struct literal (`try/optfn.w`).
- Test bodies of *imported* modules are type-checked on every `w run` (`try/tproj`): see gap L5.

---

## 0. Decisions in one page

1. **Four tiers.**
   - Tier 0 is today's v0 modules, completed. Their APIs stay in spec §18. (They stayed v0-only while stage0 ran them, until stage0 was deleted in CL9.)
   - Tier 1 is text, bytes, algorithms, the OS basics and data formats.
   - Tier 2 is threads, networking, images, fonts, the UI stack and more formats.
   - Tier 3 is TLS and asymmetric crypto, JPEG, shaping, audio output and the GPU renderer.

   Tier 1+ modules may use `[later]` features as soon as w1 implements them. Their tests run on w1 only.
2. **std is written in W, and once per OS.** New capabilities (`Random`, `Net`, process spawning, `UiPlatform`) are implemented in W. On native Linux that W runs on raw syscalls. On the `c` target the same W runs on `#foreign` POSIX calls, selected per target (gap L2). The interpreters get host intrinsics. Nothing in std links a C library on native targets.
3. **Results are deterministic across backends.**
   - Math (`sin`, `exp`, `pow`, …) is implemented in W, never through libm, so the interpreter, the C target and the native target give bit-identical results.
   - Float formatting and parsing are exact.
   - Hash functions are specified (no per-process seeds unless asked for).
4. **No hidden allocation and no hidden authority.**
   - A std function allocates only if it takes an `*Allocator`.
   - It performs I/O only through a capability parameter, and no std function takes `*System`.
   - Every allocation failure is a returned `OutOfMemory`, never a trap.
5. **No external input can make a std function trap.**
   - Decoders (UTF-8, JSON, PNG, inflate, TrueType, HTTP, CSV, …) return errors with details. A trap on input is a std bug, and fuzzing enforces this.
   - Resource limits (depth, size, pixels) are options with safe defaults.
6. **Generics only where they pay.**
   - Containers and algorithms over element types are generic, with at most one or two `$` parameters. Several functions are passed as one compile-time **ops bundle**.
   - Formats, I/O and callbacks are non-generic and use `any`.
   - Every generic std entry point states its instantiation cost, and the budget is about 5 bodies and about 300 lines.
7. **One error vocabulary.** Shared error codes live in `std/core` (`UnexpectedEof`, `InvalidData`, `LimitExceeded`, `ChecksumMismatch`, `Timeout`, …), and modules alias them. Module-specific codes exist only where callers branch on them. Positions, steps and causes go in the module's `Detail`, which is printed by `show`.
8. **Streaming is the existing `Reader`/`Writer`.** `bufio` buffers in caller-provided memory. Formats offer a whole-slice API first, plus a streaming API where data is commonly large or arrives over the network.
9. **Iteration uses iterator structs and `next`**: `while x := m.next(&it)` when iteration cannot fail, and a `(Token, Error(D))` result with an `.end` token when it can. Visitor callbacks are `fn(ctx: any, …)`. There are no closures and no new syntax.
10. **Macros are a convenience layer, never the only way.**
    - Every derive (`json`, `eq`/`hash`, `enum` names, `flags`, `cli`, SoA) expands to calls of public plain functions that users can write by hand.
    - Core APIs never require a macro.
    - Macro-using code lives in separate files, added once macro milestone M2/M3 is in w1.
11. **TLS is not in std until Tier 3.** Then it is an own TLS 1.3 *client* in W with explicit trust anchors. Until then the HTTP client supports `http://` and a pluggable `Transport` (question Q1).
12. **The UI stack is layered as five plain-data stages:**

    `font` (TrueType) → `sdf` (glyph distance fields and atlas) → `ui` (immediate mode → `[]ui.Cmd` command buffer in the frame arena) → `draw` (software SDF renderer into a `gfx.Canvas`) → `UiPlatform` (Wayland, spoken in W).

    Each stage is testable headless.

---

## 1. Scope

### 1.1 Kinds of module

| Kind | Meaning | Testing |
|---|---|---|
| **pure** | No capability. It may take an allocator, and query functions are inferred-pure (§9.8), so they can be used in contracts and parallel regions. | Plain `test` blocks, on every backend. |
| **cap** (capability wrapper) | Thin functions over a capability type defined in `std/core` (`fs`, `io`, `time`, `proc`, `random`, `net`). The behaviour lives in whichever implementation is passed. | Against `std/testing` fakes, plus the real runtime. |
| **rt** (runtime-backed) | The capability's runtime implementation in W: `std/rt` (native, raw syscalls), the C runtime (`compiler/rt/body.c` now, migrating to W over POSIX `#foreign`), and the interpreter hosts. | The conformance suite and `tests/std`, on all three. |
| **lib-over-cap** | A pure algorithm that drives a capability (`dns` over `Net`, `http` over `Net`, `wayland` over a socket). | Fakes (loopback `Net`, recorded wire bytes). |

Module size: one module is one directory, and importing it parses and checks all of its files. Modules should be cohesive and stay at or below about 3 000 lines. Big families are split into sibling modules (`std/compress/flate`, `std/compress/gzip`, `std/crypto/sha2`), and importing one never drags in the rest.

### 1.2 Tier 0: the existing v0 modules and what they lack

All additions are pure unless marked. Spec §18 is amended for the Tier 0 additions.

| module | missing (to add in S0–S2) |
|---|---|
| `core` | Capabilities `Random` (S2), `Net` (S7) and `UiPlatform` (S8), and `ThreadPool` (= `thread.Pool`; spec §18.2 and §15.1 disagree on the name, so reconcile them). Optional `Fs` members `stat`, `mkdir`, `remove_dir`, `rename`, `read_at`, `entries` (list with kinds). `Clock.sleep`. `Process` members `spawn`, `wait`, `kill`, `pid`, `cwd`, `env_list` (closes G35). Shared errors: `End` ("end of stream", a clean end in pull APIs), `UnexpectedEof`, `InvalidData`, `LimitExceeded`, `ChecksumMismatch`, `Timeout`, `WouldBlock`, `ConnectionRefused`, `ConnectionReset`, `Closed`. New capability members are `?fn` (gap L4). |
| `mem` | `equal`, `index_of` (byte search), `fill`, `zero`, `swap`, `reverse`. `mem.profiling` (spec §23.7; S5 with std/prof). Optional `Allocator.resize` (in-place growth, L9). A fixed-size-block allocator `mem.Slab`. |
| `str` | `ends_with`, `contains`, `find_last`, `find_byte`, `count`, `cut(s, sep) -> (before, after, bool)`, `trim`/`trim_left`/`trim_right` (ASCII space) and `trim_prefix`/`trim_suffix`, `split`/`fields`/`lines` iterators, `join(a, parts, sep)`, `replace(a, s, old, new)`, `repeat`, `to_lower_ascii`/`to_upper_ascii(a, s)`, `equal_fold_ascii`, `rune_count`, `valid_utf8(b: []u8) -> bool`, `encode_rune(dst, r) -> int`. Parsing: `parse_int(s, base) -> (i64, Error(NumDetail))`, `parse_uint`, and `parse_float` (exact, a port of `check/floatlit.w`). Builder: `append_uint`, `append_float`, `append_bytes` (validates), `builder_len`, `builder_reset`, and the rename `builder_free` → `builder_release` (keeping an alias). |
| `io` | `read_full(r, buf) -> Error` (UnexpectedEof), `read_all(r, a, limit) -> ([]u8, Error)`, `copy(dst, src, buf) -> (int, Error)`, `discard()` (a Writer), `bytes_reader(&BytesReader)`, `Buffer` (a growable byte sink: `buffer(a)`, `buffer_writer`, `buffer_bytes`, `buffer_release`), `limit_reader`. |
| `fs` | Wrappers for the new members. `exists`, `read_text` (read_all + UTF-8 → string), `write_text`, `mkdir_all`, a `walk` iterator, `copy_file`, a `stream(f, file)` adapter with `stream_reader`/`stream_writer`, and `temp_path(f, r: *Random, dir)`. |
| `fmt` | Formatting wrappers as values, recognised by `write_any`: `fmt.hex(x)`, `fmt.hex_width(x, n)`, `fmt.pad(v, width)`, `fmt.pad_left`, `fmt.fixed(f, digits)`, `fmt.bytes_hex(b)`, `fmt.quoted(s)` (escaped). `fmt.custom(to_any(&v), write_fn)` for user types. `fmt.sprint(a, format, args..) -> (string, Error)`. There is no format mini-language (see §2.12). |
| `time` | Duration constants `NS US MS S MIN H`, `since(c, t0)`, `sleep(c, ns)`. Civil time: `Date`, `DateTime`, `from_unix_ns`, `to_unix_ns`, `weekday`, `days_in_month`, `is_leap`, `format_rfc3339`, `parse_rfc3339` (UTC and fixed offsets). Time zones come in Tier 2 `tz`. |
| `proc` | `spawn(p, cmd: Command) -> (Child, Error(Detail))`, `wait(p, &child) -> (ExitStatus, Error)`, `run(p, a, cmd) -> (Output, Error(Detail))` (captures output, bounded), `env_list`, `cwd`, `pid`. `Command` is plain data: `path`, `args`, `env: ?[]string`, `dir: ?string`, and `stdin`/`stdout`/`stderr: Stdio` (`.inherit .null .pipe`). Pipes are `fs.File` handles used with the same `*Fs`. On the `c` target this uses POSIX `fork`/`execve`/`pipe`/`waitpid`, and is `Unsupported` under `-DW_NO_POSIX`. |
| `diag` | Rename `collector_free` → `collector_release` (keeping an alias). `trace()` arrives with §10.4. Nothing else. |
| `list` | `reserve`, `push_slice`, `truncate`, `swap_remove`, `last`, `take(l) -> []T` (moves ownership of the storage out), `init_with(T, a, cap)`. |
| `map` | **Key ops bundle and seed** (§2.7): `Map(K, V, $ops: KeyOps(K))`, where `KeyOps(K) = { hash: fn(seed: u64, k: K) -> u64, eq: fn(a: K, b: K) -> bool }`, with predefined `map.INT`, `map.STRING`, `map.U64`. The seed is stored in the map (`init_seeded(…, seed)` takes it from `random` for DoS resistance). Allocation-free iteration (`iter`/`next` → `?Entry(K, V)`), `get_ptr` (stale on growth), `clear`, `reserve`, and `Set(K, ops)`. The current `$hash` form stays as a thin alias until the spec §18.8 amendment. |
| `pool` | `iter`/`next` over live handles, `clear`. |
| `c` | `from_cstring(a, p: rawptr) -> (string, Error(str.Detail))` (unsafe), and `c.Buffer` helpers for out-parameters. |
| `raw` | `raw.syscall` (native only, `[later]` today) for std OS layers (L3). |
| `thread` | The §15 API: `Pool`, `Scratch`, `Worker`, `pool(sys.threads, n)`, `count`. It is a stub today. |

### 1.3 Tier 1: needed soon (S1–S5)

| module | purpose | deps | caps | kind | errors / detail |
|---|---|---|---|---|---|
| `bin` | byte-slice ops (not `bytes`, a universe type): `equal`, `index`, `has_prefix`; endian `le_u16/u32/u64`, `be_*`, `put_le_*`, `put_be_*`; LEB128 `uvarint`/`varint` | — | — | pure | `UnexpectedEof` |
| `bufio` | `Input` (buffered Reader: `read`, `read_byte`, `peek`, `read_line`, `read_until`), `Output` (buffered Writer, `flush`); caller-provided buffers | io | — | pure | `End`, `LineTooLong` |
| `unicode` | general category (L, N, P, Z), `is_letter`, `is_digit`, `is_space`, simple case mapping, East-Asian width; tables generated from the UCD by a tool in `tools/`, committed as W | — | — | pure | — |
| `encoding/hex`, `encoding/base64` (std, url, raw), `encoding/utf16` | encode/decode, `_into` and allocating forms | — | — | pure | `InvalidData` + `Detail{offset}` |
| `sort` | `sort` (pdqsort, unstable), `sort_stable(scratch, …)`, `is_sorted`, `search`, `lower_bound`, `upper_bound`, `reverse`, `sort_dyn` (index callbacks) | mem | — | pure | `OutOfMemory` (stable only) |
| `pqueue` | binary heap over `List(T)` with `$less` | list | — | pure | `OutOfMemory` |
| `hash` | non-cryptographic hashes: `fnv1a64`, `wyhash` (map default), `siphash13` (seeded), `crc32`, `crc32c`, `adler32`, `xxh64`; one-shot (generic over bytes-like `$B`) and streaming state (zero value = fresh) | — | — | pure | — |
| `math` | constants; `sqrt fma floor ceil trunc round copysign` (intrinsics, L1); `sin cos tan asin acos atan atan2 exp exp2 log log2 log10 pow cbrt hypot sinh cosh tanh` in W (ported from FreeBSD msun, deterministic); `is_nan`, `is_inf`, `next_after`; f32 variants; integer `gcd lcm ipow isqrt`, `clz ctz popcount rotl rotr bswap` (intrinsics), `sat_add` | — | — | pure | — |
| `random` | `Random` wrapper (`fill`, `bits64`), PRNG `Gen` (xoshiro256** seeded by splitmix64; the zero value is valid), `below`, `range`, `float01`, `shuffle`, `gen_random(&g)` (a PRNG as a `Random`, for tests) | — | Random | cap + pure | `Error` from the OS source |
| `path` | POSIX path syntax: `join(a, …)`, `dir`, `base`, `ext`, `clean(a, p)`, `is_abs`, `rel`, `split` iterator, glob `match` | str | — | pure | `InvalidData` (match pattern) |
| `cli` | flag/argument parsing from a table of `cli.Flag`, typed getters, generated usage and help; `@cli.derive` later | str, fmt | — (takes `[]string`) | pure | `UnknownFlag`, `MissingValue`, `InvalidValue` + `Detail{arg, flag}` |
| `log` | `Logger{w, level, prefix, clock: ?*Clock}` passed explicitly; `log.info(&lg, fmt, args..)`, and `debug`/`warn`/`error`; the first write error is kept (`log.err(&lg)`) | fmt, time | Writer, Clock | pure | — |
| `json` | DOM (`Value`), pull tokenizer (`Parser`), emitter (`Out`), and `@json.derive` (M3) | str, fmt, bufio, math | — | pure | `InvalidSyntax`, `TooDeep`, `UnexpectedEof`, `InvalidUtf8`, `LimitExceeded` + `Detail{offset, line, col, expected}` |
| `testing` | fakes: `mem_fs`, `fake_clock` (settable, `sleep` advances it), `fixed_random(seed)`, `capture` writer, `string_reader`, `faulty_reader` (short reads, an error at offset N), `failing(parent, n)` allocator (fail the n-th allocation), loopback `Net` (S7) | mem, str, io, random | builds capabilities | pure | — |
| `check` | `@check.eq`, `@check.ne`, `@check.table` (M2/M3), plus plain `check.bytes_equal(a, b) -> bool` helpers usable in `assert` | ast | — | macro + pure | — |
| `compress/flate` | inflate (streaming, and whole-slice) and deflate (levels 0, 1 = fast, 6 = lazy matching; fixed and dynamic Huffman) | bin, hash | — | pure | `InvalidData`, `UnexpectedEof`, `LimitExceeded` + `Detail{offset, what}` |
| `compress/zlib`, `compress/gzip` | containers (adler32, crc32, header fields) | flate, hash | — | pure | + `ChecksumMismatch` |
| `crypto/sha2` | SHA-224/256/384/512, streaming state (zero = fresh) | bin | — | pure | — |
| `crypto/hmac`, `crypto/hkdf` | generic over a hash ops bundle `$H: Hasher` | sha2 | — | pure | — |
| `crypto/legacy` | SHA-1 and MD5, only for protocols that require them (WebSocket handshake, git, legacy checksums); doc-flagged as broken | — | — | pure | — |
| `crypto/ct` | `equal(a, b) -> bool` in constant time, `select` | — | — | pure | — |
| `prof` | instrumentation API (zones, counters) once instrumentation moves out of directives, and `@prof.zoned` (M2); `mem.profiling` hooks | — | — | runtime intrinsics | — |

### 1.4 Tier 2 (S6–S9)

| module | purpose | deps | caps | kind | errors / detail |
|---|---|---|---|---|---|
| `thread`, `atomic` | §15 Pool, Scratch, Worker; `Atomic(T)` | rt | ThreadPool | rt | — |
| `net` | `Addr` (v4/v6, plain data, parse/format), TCP `dial`/`listen`/`accept`, UDP, Unix sockets (`SCM_RIGHTS` fd passing for Wayland), `poll`, `stream` adapters, deadlines | core | Net | cap | core net errors + `net.Detail{op, addr, os}` (in core, like `FsDetail`) |
| `dns` | stub resolver: A/AAAA/CNAME/TXT/SRV over UDP with TCP fallback, `/etc/hosts`, `/etc/resolv.conf`; used by the native `Net.resolve` | net, bin | Net, Fs | lib-over-cap | `NoSuchHost`, `Timeout`, `InvalidData` + `Detail{name, rcode}` |
| `url` | RFC 3986 parse/format, percent encoding, query parsing | str | — | pure | `InvalidData` + `Detail{offset}` |
| `http` | HTTP/1.1: client (`request`, `get`, a streaming body Reader, chunked encoding, keep-alive pool later) and server (`serve` with a poll loop, a per-request arena, a `Handler` capability struct); `Transport` hook for TLS | net, url, bufio, str | Net | lib-over-cap | `BadStatus`, `ProtocolError`, `LimitExceeded`, `Unsupported` (https without a transport) + `Detail` union {url, net, protocol{offset, what}} |
| `gfx` | plain data shared by images and UI: `Color` (RGBA8 and linear f32), `Vec2`, `Rect`, `Affine2`, `Canvas` (an RGBA8 pixel view with stride), blending | math | — | pure | — |
| `image/png` | decode (all colour types, 16-bit, Adam7, tRNS) to RGBA8 or native format; encode (via flate) | flate, hash, gfx | — | pure | `NotPng`, `InvalidData`, `ChecksumMismatch`, `LimitExceeded` + `Detail{offset, chunk, cause}` |
| `image/qoi`, `image/bmp` | decode/encode | gfx | — | pure | as png |
| `font` | TrueType/OpenType (`glyf` outlines; `cmap` 4/12, `hmtx`, `kern` and simple GPOS pair kerning, `OS/2` metrics); `Font` is a view over caller bytes (no allocation); `outline(a, gid)` gives quadratic contours; simple left-to-right layout (Latin, no shaping) | bin, gfx | — | pure | `InvalidData`, `Unsupported` (CFF), `LimitExceeded` + `Detail{table, offset}` |
| `sdf` | distance fields: glyph outline → SDF (and MSDF later) bitmap; shelf-packing `Atlas`; analytic primitive SDFs (rounded box, circle, segment) shared with `draw` | font, gfx, math | — | pure | `OutOfMemory`, `LimitExceeded` (atlas full) |
| `ui` | immediate-mode widgets → `[]ui.Cmd` (design.md §10) | gfx, sdf (metrics only), map | — | pure | — |
| `draw` | software SDF renderer: binning, per-pixel shading, `parallel for` over pixels | gfx, sdf, ui, thread | ThreadPool (optional) | pure | — |
| `wayland` | client wire protocol, hand-written for the ~12 interfaces needed (`wl_display`, registry, compositor, surface, `shm`, seat, pointer, keyboard, `xdg_wm_base`/surface/toplevel, data device later); keymap parsing for plain US/Latin keymaps (xkb subset) | net (unix + fd passing), bin | Net/Fs (via the runtime) | lib-over-cap; implements `UiPlatform` | `ProtocolError`, `Closed` + `Detail{interface, opcode}` |
| `csv` | RFC 4180 reader (streaming, quotes) and writer | bufio, str | — | pure | `InvalidData` + `Detail{line, col}` |
| `ini` | sections, keys and values (the `22-examples/run_22_12.w` conformance program, generalised) | str | — | pure | `InvalidSyntax` + `Detail{line}` |
| `regex` | RE2-style syntax without backreferences; Pike VM plus a lazy DFA cache; linear time; runtime compile | unicode | — | pure | `InvalidSyntax` + `Detail{offset}`, `LimitExceeded` |
| `tz` | TZif parser and zone lookup from `/usr/share/zoneinfo` through `Fs` | time | Fs | pure | `NotFound`, `InvalidData` |
| `wav` | RIFF WAVE PCM read/write (8/16/24/32-bit int, f32) | bin | — | pure | `InvalidData`, `Unsupported` |
| `crypto/sha3`, `crypto/blake3` | SHA3/SHAKE; BLAKE3 (tree hashing, parallel later) | — | — | pure | — |
| `tar`, `zip` (read only) | archive iteration | flate, hash | — | pure | `InvalidData`, `ChecksumMismatch` |

### 1.5 Tier 3 (S10, each needs its own design note)

- `tls` (a TLS 1.3 client), `x509`, and `crypto/{x25519, ed25519, chacha20poly1305, aes_gcm, p256, rsa_verify}`, with `big` (bignums) for RSA.
- `image/jpeg` (baseline and progressive decode) and `image/gif`.
- Text shaping (`shape`: GSUB/GPOS ligatures, Arabic and Indic later) and bidi.
- `websocket`, HTTP/2 (client).
- Audio output (an `Audio` capability; ALSA ioctl or the PipeWire protocol).
- A GPU renderer (`draw/gpu`, which consumes the same `[]ui.Cmd`; needs native dynamic imports).
- `toml`, if there is demand.

### 1.6 Not included, and why

| left out | why |
|---|---|
| A TLS stack before Tier 3 | It is large and security-critical, and needs constant-time code the spec does not yet promise (L10) plus certificate validation. A half-done TLS is worse than none. Interim: a `Transport` hook in `http` and C interop on the `c` target (Q1). |
| A libc or POSIX wrapper module | It would reintroduce ambient authority and break "native without libc". OS access goes only through capabilities, and `std/c` stays a type and helper module. |
| XML, YAML | They are complex and have known hazards (entity expansion, implicit typing), and W itself does not need them. Wayland bindings are hand-written instead of generated from XML. |
| Retained-mode GUI, layout engines, a CSS-like styling system | design.md §10 chose immediate mode. |
| Async runtimes, futures, green threads | There are no closures, and the concurrency model is fork-join (§15). Servers use poll loops with explicit state structs. |
| Global loggers, default allocators, a default RNG | There are no module variables, and authority is explicit. |
| Runtime reflection-driven serialisation | Derive macros generate plain code at compile time instead. |
| Locale and ICU-scale i18n (collation, plural rules, number formatting by locale) | It is out of scope for "most programs" and needs huge data. `unicode` covers classification and simple case mapping. |
| Database drivers, ORMs, template engines, HTTP frameworks | These are application-level. |
| A backtracking regex (backreferences, lookaround) | Linear time is a safety property for untrusted patterns and inputs. |
| `float` formatting with printf-style specifiers | `fmt` wrappers (`fmt.fixed`) cover it without a parsed mini-language (§2.12). |
| MD5/SHA-1 under a neutral name | They live only in `crypto/legacy`, so a reviewer can see when one is used. |

### 1.7 The `System` and its capabilities (final shape)

```
pub System :: struct {
    pub args:    []string
    pub alloc:   *Allocator
    pub stdin:   *Reader
    pub stdout:  *Writer
    pub stderr:  *Writer
    pub fs:      *Fs
    pub clock:   *Clock
    pub process: *Process
    pub random:  *Random        // S2
    pub threads: *ThreadPool    // S6 (§15); alias of thread.Pool
    pub net:     *Net           // S7
    pub ui:      *UiPlatform    // S8
}

pub Random :: struct {
    pub data: any
    pub fill: fn(data: any, buf: []u8) -> Error      // OS entropy (getrandom); never short
}

pub Clock :: struct {                                  // + sleep (optional member)
    pub data:      any
    pub monotonic: fn(data: any) -> i64
    pub wall:      fn(data: any) -> i64
    pub sleep:     ?fn(data: any, ns: i64)
}

pub Net :: struct {
    pub data:    any
    pub resolve: ?fn(data: any, a: *Allocator, host: string) -> ([]Addr, Error(NetDetail))
    pub dial:    ?fn(data: any, kind: SockKind, to: Addr, timeout_ns: i64) -> (Socket, Error(NetDetail))
    pub listen:  ?fn(data: any, kind: SockKind, at: Addr, backlog: int) -> (Socket, Error(NetDetail))
    pub accept:  ?fn(data: any, s: Socket) -> (Socket, Addr, Error(NetDetail))
    pub recv:    ?fn(data: any, s: Socket, buf: []u8, from: ?*Addr) -> (n: int, err: Error(NetDetail))
    pub send:    ?fn(data: any, s: Socket, b: []u8, to: ?Addr) -> (n: int, err: Error(NetDetail))
    pub send_fds: ?fn(data: any, s: Socket, b: []u8, fds: []u64) -> Error(NetDetail)   // unix only
    pub recv_fds: ?fn(data: any, s: Socket, buf: []u8, fds: []u64) -> (n: int, nfd: int, err: Error(NetDetail))
    pub poll:    ?fn(data: any, items: []PollItem, timeout_ns: i64) -> (n: int, err: Error)
    pub set:     ?fn(data: any, s: Socket, opt: SockOpt) -> Error(NetDetail)
    pub close:   ?fn(data: any, s: Socket) -> Error(NetDetail)
}

pub UiPlatform :: struct {
    pub data:      any
    pub open:      ?fn(data: any, opts: WindowOptions) -> (Window, Error(UiDetail))
    pub close:     ?fn(data: any, w: Window)
    pub events:    ?fn(data: any, w: Window, out: []Event, timeout_ns: i64) -> (n: int, err: Error)
    pub surface:   ?fn(data: any, w: Window) -> (gfx.Canvas, Error)        // next back buffer (runtime-owned shm, with a header)
    pub present:   ?fn(data: any, w: Window, damage: []gfx.Rect) -> Error
    pub clipboard: ?fn(data: any, w: Window, a: *Allocator) -> (string, Error)
    pub set_clipboard: ?fn(data: any, w: Window, s: string) -> Error
    pub set_title: ?fn(data: any, w: Window, s: string) -> Error
    pub set_cursor: ?fn(data: any, w: Window, c: Cursor) -> Error
}
```

`Socket`, `Window` and `File` are plain `{handle: u64}` structs. `Addr`, `Event`, `PollItem` and `WindowOptions` are plain data. Absent members are `Unsupported` in the wrappers (gap L4). Optional fields are fine here because, unlike the v0 members, they need no zeroability exception.

---

## 2. API conventions (to become `std/STYLE.md`)

### 2.1 Naming

- Modules: short lowercase nouns (`json`, `bufio`, `sort`). A family uses a directory prefix (`compress/flate`, `crypto/sha2`, `image/png`), and the import name is the leaf (`flate :: import "std/compress/flate"`).
- Functions: `snake_case` verbs or verb phrases. The module gives the context, so write `json.parse`, never `json.parse_json`.
  - No function may shadow a universe name (`u64`, `len`, `min`): it would hide the builtin in its own module. So `random.bits64`, not `random.u64`.
- Types: `PascalCase`. A module's main type may share the module's name only in PascalCase (`json.Value`, not `json.Json`).
- Constructors, destructors and adapters:
  - The constructor of a non-generic type `T` is the lowercase type name: `mem.arena`, `str.builder`, `bufio.input`, `random.gen`. Generic containers use `init(a)` (list, map, pool, pqueue), with the type from the expected type (spec `generic.infer.expected`).
  - **`release(p)`** tears down an object that stores its allocator or resources (`list.release`, `mem.arena_release`). **`free(a, v)`** returns memory for a value the caller received and that does not store its allocator (`str.free`, `json.free`, `image.free`). A module with several owning types uses the `<type>_release` form.
  - A capability adapter is `<impl>_<capability>`: `mem.arena_allocator`, `bufio.input_reader`, `bufio.output_writer`, `net.stream_reader`, `random.gen_random`.
- A function that writes into a caller buffer has the suffix `_into`, and returns the count. It comes with a pure sizing function: `base64.encode(a, src) -> (string, Error)`, `base64.encode_into(dst, src) -> int requires len(dst) >= encoded_len(len(src))`, `base64.encoded_len(n)`.
- `_str` is a string entry point of a byte-oriented core (`json.parse_str`). `_dyn` is the `any`/callback variant of a generic algorithm (`sort.sort_dyn`).
- Errors: `PascalCase` names for the *condition* (`UnexpectedEof`, `InvalidSyntax`, `TooDeep`, `NotPng`). Messages are lowercase with no trailing period and no module name (the canonical name already carries it).
- Constants: `UPPER_SNAKE` for numeric constants and ops bundles (`map.STRING`, `time.MS`, `math.PI`).
- Iterators: the constructor is named for what it yields (`str.split(s, sep) -> SplitIter`), and the step function is `<constructor>_next` when a module has several iterators (`str.split_next(&it)`), or `next` when it has one.

### 2.2 Module structure

- `std/<m>/<m>.w` holds the public API, and its first comment block is the module doc. Implementation files are split by topic (`std/json/parse.w`, `emit.w`, `dom.w`, `derive.w`). Tests go in `*_test.w` files of the same directory, with large vectors in `testdata/` (§2.15).
- A module re-exports the core types and errors it works with (`pub Reader :: core.Reader`, `pub UnexpectedEof :: core.UnexpectedEof`), so users import one module.
- Imports point downwards only. Tier 0 never imports Tier 1+, and pure modules never import capability modules. Cycles are allowed by the language, but are not used in std.
- Code that needs `[later]` features lives in a file of its own (`derive.w`), added once w1 supports the feature.

### 2.3 Allocators

1. **A function allocates only if it takes `a: *Allocator`.** The future `lints.no_alloc` (macros-decision §7(f)) checks this mechanically.
2. **Parameter order**: capabilities (most powerful first), then the allocator, then the inputs, then options. Examples: `fs.read_all(f, a, path)`, `http.get(net, a, url, opts)`, `png.decode(a, bytes, opts)`.
3. **Ownership.** Everything returned that was allocated with `a` belongs to the caller. A function's doc names the matching `free` or `release`. Nothing std returns is shared with another result unless the doc says "view".
4. **Views** (results that borrow from an argument or an object) say what invalidates them: "view into `src`", or "valid until the next call / until the list grows". Parsers return views by default when no copy is needed, and copies when the caller passes an allocator.
5. **Arena-friendly.**
   - Every allocating function is correct when `free` is a no-op.
   - Documents (JSON DOM, HTTP response, decoded image sets) are designed to be allocated in one arena the caller passes, so a single `arena_reset` frees them. `json.free(a, v)` still exists for non-arena allocators.
   - std never stores an `*Allocator` it did not receive, and never creates its own arena around a caller pointer that could move. A struct that contains an `Arena` must not be copied after `arena_allocator(&x.arena)` is taken, so std never returns such a struct by value.
6. **Temporaries.**
   - Bounded temporaries live on the stack (fixed arrays).
   - Unbounded temporaries come from `opts.scratch: ?*Allocator`, or from `a` if that is absent, and are freed before return on every path (`defer`).
   - Large decoders (png, flate, font atlas) document their peak temporary size.
7. **Out of memory** is always `core.OutOfMemory`, returned with the object left unchanged (`list.push` today). Constructors that do not allocate (`list.init`, `str.builder`) are infallible.
8. Capacity hints are `reserve`-style functions, never hidden heuristics that allocate in query functions.

### 2.4 Capabilities

1. std functions take the narrowest capability (`*Fs`, `*Writer`, `*Clock`) and **never `*System`**. `cli` takes `sys.args` (a `[]string`).
2. A wrapper function is the only place that calls a member. It handles absent optional members (`Unsupported`), checks contracts, and does instrumentation.
3. Every capability module provides **`unsupported(data: any) -> X`**: a value whose members all return `Unsupported` (or an empty result). Fakes start from it and override members, so adding a member later breaks no user code.
4. Capability types are defined in `std/core` (so `System` can name them) and wrapped in their own module.
5. Adapters that turn a handle into a `Reader`/`Writer` take a pointer to a caller-owned adapter struct (`net.Stream`, `fs.FileStream`) that must outlive the returned capability. The adapter records the last detail of its capability (`fs.stream_detail(&s)`), because `Reader.read` returns plain `Error` (gap L7).

### 2.5 Errors and details (spec §10.5)

1. **Codes.** Use a `core` error whenever its meaning fits, re-exported under the same name. A module declares its own code only for a condition its callers branch on (`png.NotPng`, `http.BadStatus`, `cli.UnknownFlag`). The shared set (added to core in S0) is `OutOfMemory NotFound AlreadyExists PermissionDenied IsDirectory NotDirectory InvalidArgument InvalidUtf8 IoFailure Unsupported End UnexpectedEof InvalidData LimitExceeded ChecksumMismatch Timeout WouldBlock ConnectionRefused ConnectionReset Closed`.
2. **When to define a `Detail`:**
   - parsers and decoders: always (offset, and line/column for text formats, plus an `expected`/`what` enum);
   - capability wrappers: the OS detail (`op`, path or address, `os`);
   - layers that call several fallible things: a `Cause` union wrapping the callees' details.

   Pure precondition failures are `requires`, never errors. `OutOfMemory` alone needs no detail.
3. **Shape.** A module has one detail type, `Detail`; secondary ones are `<Thing>Detail`. A detail is zeroable and small (≤ 64 bytes recommended). It holds scalars, enums, static strings, strings the caller owns (a path or URL argument), fixed arrays (`chunk: [4]u8`) and a `Cause` union. It never holds slices of memory the callee frees.
4. **`show`.** Every module with a `Detail` exports `show :: fn(w: *Writer, err: Error, d: Detail) -> Error`. It writes one line without a newline, in the form `<where>: <message>` (`json: line 3 col 7: invalid syntax, expected ':'`, `png: chunk IDAT at 1234: checksum mismatch`). Wrappers call the inner `show` for their cause. `show` never prints `os` numbers, so output is identical across backends.
5. **Forwarding.** Use `return f(…)` when the detail types agree. Otherwise wrap: `return _, err, Detail.{ …, cause = .flate(fd) }`. Keep the inner code unchanged unless the layer maps it to one of its own codes, in which case it keeps the original as `inner: Error`.
6. Each module's doc ends with an **Errors** section that lists its codes and when they occur.

### 2.6 Contracts and asserts

- `requires` covers every precondition a caller can check cheaply: indices, lengths, `n >= 0`, buffer sizes (`len(dst) >= encoded_len(n)`), enum ranges, and handle validity (`pool.valid`). Contracts are part of the API and appear in the generated reference.
- `ensures` states result shapes (`ensures len(result) == decoded_len(src)`), counts (`ensures list.count(l) == old(list.count(l)) + 1`) and identities (`ensures audit decode(encode(x)) == x`, only where it is cheap to state).
- Expensive invariants are `requires audit`/`ensures audit`. Every opaque type with invariants has a pure `valid(p: *T) -> bool`, used in `audit`s at the entry and exit of mutating functions.
- **Never assert on external input.** In decoders, every index derived from input is checked explicitly and turned into `InvalidData`/`UnexpectedEof`. Hot loops then use `assert(i + k <= len(b))` after that check, so the optimiser can drop the bounds checks (design.md §7.1).
- Query functions must stay inferred-pure so they can be used in contracts and parallel regions. This forbids write-on-read caches and counters; use `#count`/`prof` counters, which are pure.

### 2.7 Generic vs `any`, and instantiation cost

| use | form | why |
|---|---|---|
| containers over element types (`list`, `map`, `pool`, `pqueue`, `Set`) | type function plus `$` element types | layout and speed |
| algorithms whose inner loop calls user code (`sort`, `search`, `pqueue`) | `$less: fn(a: T, b: T) -> bool` as a compile-time parameter | direct calls that stay pure, with no indirect call per comparison |
| several user functions at once (map keys, hashers for `hmac`) | **one ops bundle** `$ops: KeyOps(K)`, a struct of function values | one parameter instead of three, and one instantiation key |
| small pure byte functions (`hash.crc32`, `bin.index`) | `b: $B requires bytes_like(B)` (`[]u8` or `string`) | at most 2 tiny instantiations, so callers need no copies |
| big byte decoders (`json.parse`, `png.decode`, `flate.inflate`) | **non-generic** `[]u8` core plus a `_str` wrapper (std-internal read-only view) | one compiled copy |
| heterogeneous values, formatting, visitors, rare paths | `any` and `fn(ctx: any, …)` | no instantiation at all |

Rules:
- A generic entry point instantiates at most about **5 function bodies and about 300 lines** per distinct set of compile-time arguments. Its doc states the cost ("instantiates 5 functions per (T, less)").
- Code that does not depend on `T` is outlined into non-generic helpers taking `int` sizes or bytes.
- Generic functions call no other generics beyond the `mem`/`list` primitives.
- The compiler's per-instantiation zones (§23.8) are tracked for std's own tests in CI (S5).

### 2.8 Slices vs owned buffers

- Inputs are `[]u8`, `string` or `[]T` slices borrowed for the duration of the call. std never retains an input slice past the call, except in documented views and in objects whose constructor says so (`font.parse(bytes)` keeps a view, so the caller keeps `bytes` alive).
- Outputs come in three forms:
  - (a) caller buffer `_into`, returning the count;
  - (b) a new allocation owned by the caller;
  - (c) a view into an object's storage, valid until the stated event.

  Bounded-size outputs prefer (a). Unbounded outputs offer (b), and (a) with a sizing function when one is computable.
- Text outputs are `string` (always valid UTF-8, built with `str.Builder`). Binary outputs are `[]u8`.
- Growable outputs use `io.Buffer` or `list.List(u8)`, and transfer with `take`/`finish`.

### 2.9 Iteration

- **Infallible**: an iterator struct (plain data where possible, with internal fields), a constructor, and `next(it: *It) -> ?T`:

  ```
  it := str.split(line, ",")
  while field := str.split_next(&it) { … }
  ```

- **Fallible**: `next(it) -> (Item, Error(D))`, where `Item` is a union with an `.end` variant or a struct with `kind == .end`. Every step returns its error, so it cannot be forgotten:

  ```
  while true {
      tok, err, d := json.next(&p)
      if err != ok { return err, d }
      if tok.kind == .end { break }
      …
  }
  ```

  The sticky "check `it.err` after the loop" pattern is not used.
- **Visitors**: `walk(…, ctx: any, visit: fn(ctx: any, item: *Item) -> bool)` (return `false` to stop), only for recursive structures where an explicit stack would be awkward (`fs.walk` is an iterator anyway). Hot paths use iterators or `$visit` compile-time functions.
- Containers expose `items(l) -> []T` (a view) where storage is contiguous, so `for x in list.items(&l)` works with plain `for`.

### 2.10 Streaming

- `core.Reader` (short reads allowed, 0 = end) and `core.Writer` (all or error) are the only streaming interfaces. There is no Seeker: random access takes the whole input as a slice, or `fs.read_at`.
- `bufio.Input`/`bufio.Output` buffer in a caller-provided `[]u8` (a stack array or an allocation). bufio itself never allocates.
- Pull APIs signal a clean end with `core.End` and a truncated input with `UnexpectedEof`.
- **Emitters with sticky errors** (`json.Out`, `csv.Writer`, `log.Logger`, `bufio.Output`) are allowed. Each write function returns nothing or its error; the object keeps the first error, and a final `finish`/`flush` returns it (marked must-use, since it returns `Error`). A later lint, `std.unfinished`, flags an emitter that is never finished. This is the one exception to "every call returns its error", taken because a JSON writer with three lines per value is unusable.
- Untrusted streams always come with limits (`max_bytes`, `max_line`, `max_depth`). Every option has a default, and the zero value of an `Options` struct means the defaults.

### 2.11 Zero values, init and release

- Plain-data state types (hashers, `random.Gen`, `bufio` positions, `Options`, `Addr`, `Date`) **have a valid zero value** (lazy initialisation on first update where needed), so `h : sha2.Sha256` just works.
- Types that hold an allocator or a capability are non-zeroable (they contain a pointer), so the compiler forces their constructor. Their release function leaves them empty and still valid to release again.
- Pairing: `x := m.init(…)` / `defer m.release(&x)`, or `v, err := m.parse(a, …)` / `defer m.free(a, v)`.
- `Options` structs are passed by value, with the zero value meaning the defaults (0 or `none` = default). An option is never a pointer to mutable state.

### 2.12 Formatting

`fmt` keeps `%` placeholders, with the count checked at compile time. Width, base and precision are **wrapper values**, not a format language: `fmt.print(w, "% %\n", fmt.hex_width(addr, 16), fmt.fixed(t, 3))`.

- `write_any` recognises `fmt.Hex`, `fmt.Pad`, `fmt.Fixed`, `fmt.Quoted` and `fmt.Custom` by type switch.
- User types print through `fmt.custom(to_any(&v), write_point)`, or through a derived writer.
- This adds no parser, keeps `placeholders` pure and trivial, and type-checks the wrapper arguments.
- String interpolation `@fmt.print(w, "x = {x}")` comes with M2 (macros-decision §7(c)).

### 2.13 Thread safety and frozen data (§15)

- All std **query** functions on shared data are inferred-pure: `map.get`, `json.get`, `font.glyph_index`, `sdf.lookup`, decoders over a shared input given a worker allocator. So they are callable on frozen captures in parallel regions. This is a review rule for std, checked by a test that calls each query function from a `parallel for` once §15 lands.
- Mutating functions take a pointer to state the caller owns exclusively, such as a per-worker state or an own slot (`out[i] = …`).
- Allocation inside regions goes through `w.alloc`, so std functions that allocate are usable with a worker arena unchanged (rule 2.3.5).
- No std type hides shared mutable state; caches are explicit objects passed by pointer. `atomic` is the only std module with shared writes.
- Capabilities are frozen in regions (§18.1 `entry.sys.valid`), so I/O happens outside parallel statements. std APIs that would want parallelism inside (`draw.render`, `sdf.add_glyphs`, `sort.sort_par`, `blake3`) take an explicit `pool: *thread.Pool` and `scratch: *thread.Scratch`, and keep a sequential twin.

### 2.14 Instrumentation (std/prof)

- std records **one zone per top-level operation**, named `<module>.<op>` (`json.parse`, `flate.inflate`, `png.decode`, `http.request`, `draw.render`, `ui.end`). It also records counters of work done (`json.bytes`, `flate.out_bytes`, `draw.pixels`).
- There are no zones or counts inside per-element loops: a `#count` records an event every time.
- Zones and counters go through `std/prof` once instrumentation moves out of the `#zone`/`#count` directives (the user's "remove `#zone`"). Until then std uses `#zone`/`#count`, which stay pure (`fn.pure.instr`) and cost nothing when off.
- `mem.profiling(parent)` (§23.7) wraps any allocator, so allocation profiling needs no std changes.
- Every std module's doc lists its zone and counter names. They are stable, because CI diffs `--profile-summary` output.

### 2.15 Macros in std

- **Use macros for:**
  - derives: `@json.derive`, `@eq.derive` / `@hash.derive` (producing a `KeyOps` bundle for map keys), `@enums.names(T)` (or M1 `#run` tables), `@flags.derive`, `@cli.derive`, `@soa.derive`;
  - test helpers: `@check.eq`, `@check.table`;
  - instrumentation wrappers: `@prof.zoned`;
  - interpolation: `@fmt.print`.
- **Do not use macros for:** anything a generic or a plain function can do, control flow, or making error handling implicit (no `@try`). The ban on `@try` keeps errors visible.
- **Every expansion calls only public plain functions** (`json.write_int`, `json.next`, `hash.wyhash`), so hand-written code can do the same and users of v0-level compilers lose nothing but convenience.
- Each derive names its generated declarations at the invocation (macros-decision §2.3).

### 2.16 Doc comments and examples

- The doc comment is the run of `//` lines directly above a declaration (`lex.comment.doc` from macros-decision §2.7; adopt it independently, gap L11). Its parts, in order:
  1. a one-sentence summary starting with a verb ("Parses …", "Returns …");
  2. details;
  3. **Ownership** (who frees what, and views);
  4. **Errors** (codes and their details);
  5. **Cost** (complexity, instantiation cost for generics, peak temporaries);
  6. **Pure.** when it is guaranteed pure (and so usable in contracts).
- Contracts are not repeated in prose: the generator prints the signature with its `requires`/`ensures`.
- The module doc is the first comment block in `<m>.w`. It contains a one-paragraph overview and a minimal example.
- **Examples are tests.** A `test "example: json.parse"` in `<m>/examples_test.w` is attached to the declaration it names by the reference generator (`tools/stddoc`, S0), so examples are compiled and run on every check and never rot.
- Tier 0 APIs are additionally normative in spec §18. Tier 1+ references are generated from the doc comments (`docs/std/<module>.md`; Q3).

### 2.17 Testing

- Unit tests are `test` blocks in `*_test.w` inside the module (they have private access). They run on the interpreter, the `c` target and native: `make std-test` runs `w test std/<m>` and `w1 build --test` for both targets.
- **Fakes** come from `std/testing`, not ad-hoc copies. Every capability fake is built from `<cap>.unsupported` plus overrides.
- **OOM paths** run under `testing.failing(parent, n)` for every n up to the number of allocations the operation makes. The test asserts `OutOfMemory`, no leak, and an object left unchanged.
- **Short reads**: every streaming consumer is tested with `testing.faulty_reader(…, max_chunk = 1)`.
- **Known-answer vectors** (NIST and RFC vectors for hashes, zlib/gzip corpora, PngSuite, JSONTestSuite, TrueType test fonts) live in `tests/std/<m>/` as files, driven by a script, so they are not part of the module's checked sources (gap L5).
- **Fuzzing**: decoders get `tools/fuzz/<m>.w` harnesses run by `check-all` with a time budget. A trap is a failure.
- **Determinism**: math functions are compared bit for bit across the interpreter, the `c` target and native on generated inputs (`tests/std/math`).

---

## 3. Worked API sketches

The sketches use real W syntax. Fragments of 3.1 and 3.2 were run (`try/sort.w`, `try/bufio.w`).

### 3.1 `std/sort`: generic with a comparator

```
// Sorts xs in place, unstable (pattern-defeating quicksort: insertion sort
// below 24 elements, median-of-3 pivots, heapsort after 2·log2(n) bad splits).
// Cost: O(n log n) worst case; instantiates 5 functions per (T, less).
pub sort :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool)
    ensures audit is_sorted(xs, less)

// Stable merge sort; scratch gets one buffer of len(xs) elements.
// Errors: OutOfMemory (xs unchanged).
pub sort_stable :: fn(scratch: *Allocator, xs: []$T, $less: fn(a: T, b: T) -> bool) -> Error
    ensures audit is_sorted(xs, less)

pub is_sorted   :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool) -> bool              // pure
// The first index i with !less(xs[i], x). Pure.
pub lower_bound :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> int
    requires audit is_sorted(xs, less)
    ensures result >= 0 && result <= len(xs)
pub search      :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> ?int        // pure
    requires audit is_sorted(xs, less)

// Index-based variant for data that is not one slice (parallel arrays, SoA).
pub sort_dyn :: fn(n: int, ctx: any,
                   less: fn(ctx: any, i: int, j: int) -> bool,
                   swap: fn(ctx: any, i: int, j: int))
    requires n >= 0

// Ready-made comparators (pure).
pub less_int    :: fn(a: int, b: int) -> bool
pub less_string :: fn(a: string, b: string) -> bool       // str.compare < 0
pub less_f64    :: fn(a: f64, b: f64) -> bool             // total order: -nan < -inf < … < inf < nan
```

Usage:

```
sort.sort(names, sort.less_string)
sort.sort(people, fn(a: Person, b: Person) -> bool { return a.age < b.age })
```

The comparator is a compile-time argument, so the comparison is a direct, inlinable call, and `is_sorted` stays pure for `ensures audit`. Later, `sort_par(pool, scratch, xs, less)` uses a task block over the two halves, with exclusive plain-data slices (§15.4).

### 3.2 `std/bufio` and the Reader

```
pub Input :: struct { src: *Reader; buf: []u8; lo: int; hi: int; err: Error }    // fields internal
// Buffers src in buf (a stack array or allocation the caller owns; bufio never allocates).
pub input :: fn(src: *Reader, buf: []u8) -> Input       requires len(buf) >= 16
pub read      :: fn(b: *Input, dst: []u8) -> (n: int, err: Error)       // 0 only at end
pub read_byte :: fn(b: *Input) -> (u8, Error)                           // End at end
// View of the next n bytes without consuming them; valid until the next call.
pub peek      :: fn(b: *Input, n: int) -> ([]u8, Error)  requires n >= 0 && n <= len(b.buf)
// The next line without its LF (and CR before it); view valid until the next call.
// Errors: End (no more lines), LineTooLong (no LF within len(buf)), the source's error.
pub read_line  :: fn(b: *Input) -> ([]u8, Error)
pub read_until :: fn(b: *Input, delim: u8) -> ([]u8, Error)
pub input_reader :: fn(b: *Input) -> Reader              // b must outlive the Reader

pub Output :: struct { dst: *Writer; buf: []u8; n: int; err: Error }
pub output :: fn(dst: *Writer, buf: []u8) -> Output     requires len(buf) >= 16
pub write      :: fn(b: *Output, bytes: []u8) -> Error   // sticky: after a failure every call returns it
pub write_str  :: fn(b: *Output, s: string) -> Error
pub write_byte :: fn(b: *Output, x: u8) -> Error
pub flush      :: fn(b: *Output) -> Error
pub output_writer :: fn(b: *Output) -> Writer
```

Usage:

```
storage: [4096]u8
inp := bufio.input(sys.stdin, storage[..])
while true {
    line, err := bufio.read_line(&inp)
    if err == bufio.End { break }
    if err != ok { return 1 }
    …
}
```

### 3.3 `std/random`: a capability plus deterministic generators

```
// std/core
pub Random :: struct { pub data: any; pub fill: fn(data: any, buf: []u8) -> Error }

// std/random
pub Random :: core.Random
pub fill   :: fn(r: *Random, buf: []u8) -> Error         // OS entropy; tests use testing.fixed_random
pub bits64 :: fn(r: *Random) -> (u64, Error)

// xoshiro256**; the zero value is valid (behaves as gen(0)). Plain data: copy it to fork a stream.
pub Gen  :: struct { s: [4]u64; seeded: bool }
pub gen  :: fn(seed: u64) -> Gen                          // splitmix64 expansion; pure
pub gen_from :: fn(r: *Random) -> (Gen, Error)
pub next     :: fn(g: *Gen) -> u64
pub below    :: fn(g: *Gen, n: u64) -> u64   requires n > 0          // unbiased (Lemire)
    ensures result < n
pub range    :: fn(g: *Gen, lo: i64, hi: i64) -> i64  requires lo < hi
    ensures result >= lo && result < hi
pub float01  :: fn(g: *Gen) -> f64           ensures result >= 0.0 && result < 1.0
pub shuffle  :: fn(g: *Gen, xs: []$T)        // Fisher–Yates; instantiates 1 function per T
pub gen_random :: fn(g: *Gen) -> Random      // a deterministic Random (tests, reproducible runs)
pub unsupported :: fn(data: any) -> Random
```

The runtimes implement `fill` with `getrandom` (native), with `/dev/urandom` through POSIX `open`/`read` (`c` target, `Unsupported` under `W_NO_POSIX`), and with the host in the interpreters. The test `System` uses a fixed seed by default (`test.system` amendment), so tests are reproducible.

### 3.4 `std/json`: DOM, streaming and derive

```
pub Value :: union {
    null_:  struct {}
    bool_:  bool
    int:    i64          // a number literal without fraction or exponent that fits i64
    float:  f64          // every other number (correctly rounded)
    string: string
    array:  []Value
    object: []Member     // source order; duplicate keys kept, get returns the last
}
pub Member :: struct { pub key: string; pub value: Value }

pub Expected :: enum { value; colon; comma_or_end; key; digit; hex; end_of_input }
pub Detail :: struct { pub offset: int; pub line: int; pub col: int; pub expected: Expected }
pub InvalidSyntax :: error "invalid syntax"
pub TooDeep       :: error "nesting too deep"
pub UnexpectedEof :: core.UnexpectedEof
pub InvalidUtf8   :: core.InvalidUtf8
pub LimitExceeded :: core.LimitExceeded

pub Options :: struct { pub max_depth: int; pub max_bytes: int }     // 0 = 128, 0 = no limit

// Parses src into a tree allocated with a (an arena is recommended: reset frees it all).
// Strings are copies, so the tree does not refer to src.
// Ownership: free with free(a, v), or reset the arena. Cost: O(len(src)).
pub parse     :: fn(a: *Allocator, src: []u8, opts: Options) -> (Value, Error(Detail))
pub parse_str :: fn(a: *Allocator, src: string, opts: Options) -> (Value, Error(Detail))
pub free      :: fn(a: *Allocator, v: Value)

// Queries (pure; usable in contracts and on shared data in parallel regions).
pub get      :: fn(v: Value, key: string) -> ?Value              // O(members)
pub at       :: fn(v: Value, i: int) -> ?Value
pub as_int   :: fn(v: Value) -> ?i64                             // int, or a float holding an exact integer
pub as_f64   :: fn(v: Value) -> ?f64
pub as_str   :: fn(v: Value) -> ?string
pub path     :: fn(v: Value, p: string) -> ?Value                // "a.b[2].c"

// Writing.
pub write    :: fn(w: *Writer, v: Value, style: Style) -> Error  // Style: compact | indent(n)
pub show     :: fn(w: *Writer, err: Error, d: Detail) -> Error   // "line 3 col 7: invalid syntax, expected ':'"
```

**Streaming parse** (pull, no tree, no allocation):

```
pub Kind  :: enum { begin_object; end_object; begin_array; end_array; key; string; int; float; bool_; null_; end }
pub Token :: struct { pub kind: Kind; pub text: string; pub int: i64; pub float: f64; pub bool_: bool }
// text (keys, strings): a view into src when there were no escapes, otherwise into
// the parser's scratch buffer; valid until the next call.
pub Parser :: struct { … }                                          // internal; plain data plus the scratch slice
pub parser :: fn(src: []u8, scratch: []u8, opts: Options) -> Parser // scratch bounds the longest escaped string
pub next   :: fn(p: *Parser) -> (Token, Error(Detail))              // kind == .end once at the end
pub skip   :: fn(p: *Parser) -> Error(Detail)                       // skips the value that starts next
// Helpers used by derived and hand-written decoders:
pub object_begin :: fn(p: *Parser) -> Error(Detail)
pub more         :: fn(p: *Parser) -> bool                          // another member or element follows
pub key          :: fn(p: *Parser) -> (string, Error(Detail))
pub read_int     :: fn(p: *Parser) -> (i64, Error(Detail))
pub read_f64, read_string(a, p), read_bool, …
```

**Streaming write** (the sticky-error emitter of §2.10):

```
pub Out :: struct { … }                                            // w, depth, "first" flags for 64 levels, err
pub out :: fn(w: *Writer, style: Style) -> Out
pub begin_object, end_object, begin_array, end_array :: fn(o: *Out)
pub key  :: fn(o: *Out, k: string)
pub int  :: fn(o: *Out, x: i64)
pub float :: fn(o: *Out, x: f64)            // shortest round-trip; nan and inf are errors (InvalidArgument)
pub string :: fn(o: *Out, s: string)
pub bool_, null_ :: fn(o: *Out, …)
pub finish :: fn(o: *Out) -> Error          // the first error; requires the depth back at 0
```

**Derive** (M3, macros-decision §7(a), `std/json/derive.w`):

```
Point :: struct { x: f64; y: f64; #tag json.name("label") title: string }
@json.derive(Point, write_point, read_point)
// declares write_point(o: *json.Out, v: Point) and read_point(p: *json.Parser, a: *Allocator, v: *Point) -> Error(json.Detail)
```

The expansion is a sequence of `json.key`/`json.float`/`json.next` calls: exactly what a user would write by hand.
- Unknown keys are skipped.
- Missing fields keep their zero value unless they are tagged `#tag json.required`, in which case decoding fails with `json.MissingField` and the detail names the key (a static string from the tag).
- Nested structs need their own derive.
- Instantiation cost: none; the derive generates plain functions.

### 3.5 `std/net`: a TCP client

```
net  :: import "std/net"
time :: import "std/time"

fetch :: fn(n: *net.Net, a: *Allocator, host: string) -> ([]u8, Error(net.Detail)) {
    addrs, err, d := net.resolve(n, a, host)                       // []Addr, caller frees
    if err != ok { return _, err, d }
    defer mem.free_slice(a, addrs)
    sock, err2, d2 := net.dial(n, .tcp, net.with_port(addrs[0], 80), 5 * time.S)
    if err2 != ok { return _, err2, d2 }
    defer _ = net.close(n, sock)
    st := net.stream(n, sock)                                       // adapter: must outlive r and w
    w := net.stream_writer(&st)
    e := io.write_str(&w, "GET / HTTP/1.0\r\nHost: example.org\r\n\r\n")
    if e != ok { return _, e, net.stream_detail(&st) }
    r := net.stream_reader(&st)
    body, e2 := io.read_all(&r, a, 1 << 20)
    if e2 != ok { return _, e2, net.stream_detail(&st) }
    return body, ok
}
```

```
pub Family :: enum { ip4; ip6; unix }
pub Addr   :: struct { pub family: Family; pub ip: [16]u8; pub port: u16; pub path: [108]u8; pub path_len: u8 }   // plain data
pub parse_addr  :: fn(s: string) -> (Addr, Error(AddrDetail))      // "1.2.3.4:80", "[::1]:443"; pure
pub format_addr :: fn(w: *Writer, x: Addr) -> Error
pub with_port   :: fn(x: Addr, port: u16) -> Addr
pub Detail :: core.NetDetail      // { op: NetOp, addr: Addr, os: int }
pub show   :: fn(w: *Writer, err: Error, d: Detail) -> Error      // "dial 1.2.3.4:80: connection refused"
```

Native: raw syscalls (`socket`, `connect` with a nonblocking connect plus `ppoll` for the timeout, …). `resolve` runs the `std/dns` stub resolver over the same sockets and `/etc/hosts`. The `c` target uses POSIX sockets plus `getaddrinfo`. The interpreter uses host intrinsics.

### 3.6 `std/http`: a client

```
pub Method  :: enum { get; head; post; put; delete; patch; options }
pub Header  :: struct { pub name: string; pub value: string }
pub Request :: struct {
    pub method: Method
    pub url: string
    pub headers: []Header
    pub body: []u8
}
pub Response :: struct { pub status: int; pub headers: []Header; pub body: []u8 }   // all allocated with a
pub Options :: struct {
    pub timeout_ns: i64          // 0 = 30 s
    pub max_body:   int          // 0 = 16 MiB; LimitExceeded beyond it
    pub max_header: int          // 0 = 64 KiB
    pub redirects:  int          // 0 = none; follow up to N
    pub transport:  ?*Transport  // TLS or other wrapping; none: https is Unsupported
}
pub Transport :: struct {        // a capability-shaped hook, e.g. TLS via C interop
    pub data: any
    pub wrap: fn(data: any, inner_r: *Reader, inner_w: *Writer, host: string, out_r: *Reader, out_w: *Writer) -> Error
}
pub Cause  :: union { none_: struct {}; url: url.Detail; net: net.Detail; protocol: ProtoDetail }
pub Detail :: struct { pub url: string; pub cause: Cause }          // url is the argument

// Sends req and reads the whole response (body bounded by opts.max_body).
// Ownership: free(a, resp), or use an arena. Errors: url and net errors (with
// their details), BadStatus is never returned (status is data), ProtocolError,
// LimitExceeded, Timeout, Unsupported (https without a transport).
pub request :: fn(n: *Net, a: *Allocator, req: Request, opts: Options) -> (Response, Error(Detail))
pub get     :: fn(n: *Net, a: *Allocator, url: string, opts: Options) -> (Response, Error(Detail))
pub header  :: fn(r: *Response, name: string) -> ?string           // case-insensitive; pure
pub free    :: fn(a: *Allocator, r: Response)

// Streaming body.
pub Exchange :: struct { … }
pub open      :: fn(n: *Net, a: *Allocator, req: Request, opts: Options, ex: *Exchange) -> Error(Detail)
pub body_reader :: fn(ex: *Exchange) -> Reader                      // de-chunks; End at the end
pub close     :: fn(ex: *Exchange) -> Error
```

Server (sketch only):
- `serve(n, a, at: Addr, h: *Handler, opts) -> Error(Detail)`.
- `Handler{ data: any, serve: fn(data: any, req: *ServerRequest, out: *ResponseWriter, a: *Allocator) -> Error }`.
- The loop is a single-threaded `poll` over connection state structs. Each request gets a fresh arena (`a` is its allocator), which is reset after the response.
- Later, a `threads` option runs batches of ready requests in a task block or a `parallel for` with worker arenas, once long-lived concurrency is decided (L8).

### 3.7 `std/image/png`: decode

```
// gfx.Image: { width, height, format: Format (.rgba8 .rgb8 .gray8 .rgba16 …), stride: int, pixels: []u8 }
pub Info :: struct { pub width: int; pub height: int; pub depth: u8; pub color: ColorType; pub interlaced: bool }
pub What :: enum { signature; chunk_length; chunk_order; header; palette; filter; data_size; trailing }
pub Cause :: union { none_: struct {}; inflate: flate.Detail }
pub Detail :: struct { pub offset: int; pub chunk: [4]u8; pub what: What; pub cause: Cause }
pub NotPng :: error "not a PNG file"
pub InvalidData, ChecksumMismatch, LimitExceeded, Unsupported :: core.…    // aliases

pub Options :: struct {
    pub max_pixels: int          // 0 = 2^26
    pub to: gfx.Format           // zero = .rgba8 (convert); .native keeps the file's format
    pub scratch: ?*Allocator     // temporaries (inflate window, previous row); none: use a
    pub ignore_crc: bool         // zero = CRCs are checked (zero value = the safe default, §2.11)
}
// Reads the header only. Pure; no allocation.
pub info   :: fn(b: []u8) -> (Info, Error(Detail))
// Decodes the whole image. Ownership: gfx.free(a, img). Peak temporaries:
// 32 KiB window + 2 rows (+ the deinterlace buffer for Adam7).
// Zone: png.decode; counter: png.pixels.
pub decode :: fn(a: *Allocator, b: []u8, opts: Options) -> (gfx.Image, Error(Detail))
pub encode :: fn(w: *Writer, scratch: *Allocator, img: gfx.Image, level: int) -> Error
    requires level >= 0 && level <= 9
pub show   :: fn(w: *Writer, err: Error, d: Detail) -> Error       // "png: IDAT at 1234: checksum mismatch"
```

Rule shown here: a boolean option is phrased so that `false` (the zero value) is the safe behaviour.

`flate.inflate` is used through its whole-slice API, `inflate_into(dst, src) -> (int, Error(flate.Detail))`, after the IDAT chunks are concatenated into a scratch buffer. A streaming chunk feed avoids that copy and is S4's second step.

### 3.8 From font to SDF atlas to the UI command buffer to the renderer

```
font :: import "std/font"
sdf  :: import "std/sdf"
ui   :: import "std/ui"
draw :: import "std/draw"
gfx  :: import "std/gfx"

main :: fn(sys: *System) -> int {
    ttf, err := fs.read_all(sys.fs, sys.alloc, "DejaVuSans.ttf")
    if err != ok { return 1 }
    defer mem.free_slice(sys.alloc, ttf)
    f, ferr, fd := font.parse(ttf)                         // Font: a view over ttf, tables located; no allocation
    if ferr != ok { _ = font.show(sys.stderr, ferr, fd); return 1 }

    // One SDF atlas: glyphs rendered once at em_px with px_range of distance; scaled at draw time.
    atlas, aerr := sdf.atlas(sys.alloc, sdf.AtlasOptions.{ width = 1024, height = 1024, em_px = 48, px_range = 6 })
    if aerr != ok { return 1 }
    defer sdf.atlas_release(&atlas)
    if sdf.add_range(&atlas, &f, 0x20, 0x7F) != ok { return 1 }    // outline → SDF → shelf-packed

    win, werr := ui.open_window(sys.ui, ui.WindowOptions.{ title = "demo", width = 640, height = 480 })
    if werr != ok { return 1 }
    ctx := ui.init(sys.alloc, &atlas)                      // persistent widget state (map id → state)
    defer ui.release(&ctx)
    frame := mem.arena(sys.alloc, 1 << 20)
    defer mem.arena_release(&frame)
    events: [64]ui.Event
    running := true
    while running {
        n, eerr := ui.wait_events(sys.ui, win, events[..], 16 * time.MS)
        if eerr != ok { return 1 }
        fa := mem.arena_allocator(&frame)
        ui.begin(&ctx, &fa, events[..n])                   // input: plain data
        ui.panel_begin(&ctx, "main", gfx.rect(20, 20, 300, 200))
        ui.label(&ctx, "Hello, W")
        if ui.button(&ctx, "Quit") { running = false }
        ui.panel_end(&ctx)
        cmds := ui.end(&ctx)                               // []ui.Cmd in the frame arena; zone ui.end

        canvas, serr := ui.surface(sys.ui, win)            // the runtime's shm back buffer as a checked slice
        if serr != ok { return 1 }
        draw.render(&canvas, cmds, &atlas, draw.Options.{})      // software SDF; render_par(pool, …) later
        if ui.present(sys.ui, win, ui.damage(cmds)) != ok { return 1 }
        mem.arena_reset(&frame)                            // every command and frame temporary gone (generation bump)
    }
    return 0
}
```

The command buffer is plain data, so golden tests compare it as text (`ui.dump(w, cmds)`) with no renderer:

```
pub Cmd :: union {
    rect:     RectCmd      // { r: gfx.Rect; radius: [4]f32; fill: gfx.Color; border: f32; border_color: gfx.Color; shadow: f32 }
    circle:   CircleCmd    // { c: gfx.Vec2; radius: f32; fill; border; border_color }
    line:     LineCmd      // { a, b: gfx.Vec2; width: f32; color; cap: Cap }
    glyphs:   GlyphRun     // { origin: gfx.Vec2; size_px: f32; color; items: []GlyphRef }   items in the frame arena
    image:    ImageCmd     // { r: gfx.Rect; image: ImageId; uv: gfx.Rect; tint }
    clip:     gfx.Rect     // push
    unclip:   struct {}    // pop
    layer:    int          // z-order bucket
}
pub GlyphRef :: struct { pub slot: u32; pub x: f32; pub y: f32 }          // atlas slot, pen position
```

- `sdf.Atlas` holds the distance bytes and a slot table: `{atlas rect, bearing, advance}` in em units, keyed by glyph id through a `map.Map(u32, u32, map.U32)`.
- `ui` asks it only for metrics (`sdf.advance`, `sdf.kern`) through pure functions, so laying out text needs no rasteriser.
- `draw.render` bins commands per 32×32 tile (a pure pass). Each pixel then evaluates the analytic SDF of each command in its tile (rounded box, circle and segment, from `std/sdf`). Coverage is `clamp(0.5 - d / aa, 0, 1)`.
- Glyphs sample the atlas bilinearly and turn distance into coverage with `px_range · size_px / em_px`. Blending is premultiplied in linear space, with sRGB output.
- The parallel version is `parallel(pool) for i in 0..len(px) { px[i] = draw.shade(&bins, i) }`, an own-slot write per pixel with a pure `shade` function, so it fits §15.2 today. Band-wise rendering wants the own-slot *subslice* rule (L6).
- The `UiPlatform` runtime implementation (native and C) is `std/wayland` in W:
  - Unix socket with `SCM_RIGHTS`;
  - `memfd_create` plus `mmap` for `wl_shm`;
  - the runtime places a 16-byte header in front of the mapped pixels, so `surface` returns an ordinary checked slice.

  The GPU backend (Tier 3) consumes the same `[]ui.Cmd`, mapping each SDF to a fragment shader.

---

## 4. Implementation order

Each milestone is usable on its own and ends with `make check` green on all three backends. Sizes are rough W line counts including tests.

| S | content | needs (language / runtime) | test plan | size |
|---|---|---|---|---|
| **S0** conventions | `std/STYLE.md` (§2 of this document); the core error additions; `unsupported()` for each capability; the renames `builder_release`/`collector_release` (with aliases; spec §18.4 amendment); `tools/stddoc` (a doc-comment extractor → `docs/std/*.md`, examples attached); `make std-test` on interpreter, C and native. **Done** (decision 74; the renames without aliases, examples in a module `<m>/examples`) | spec: doc comments (L11); impl: non-root test bodies not checked (L5) | stddoc golden output; every Tier 0 test on 3 backends | 1 500 |
| **S1** text and bytes | `str` completions, `bytes`, `bufio`, `io` helpers, `fmt` wrappers and `sprint`, `parse_int`/`parse_uint`/`parse_float`, `path`, `hash` (non-crypto), `sort`, `pqueue`, `list`/`map` extensions with ops bundles and seeds, `encoding/{hex,base64,utf16}`, `unicode` (tables committed, generator in `tools/`) **Done** (decision 78; `bytes` helpers are `std/bin`, `io.Buffer` is `list.List(u8)` with `io.list_writer`, no `Set`, `NumDetail` is `str.Detail`) | none (v0); bit intrinsics (L1) are nice to have | known-answer tests (CRC/xxh/siphash vectors, base64 RFC 4648, float parsing vs w1 `floatlit`); `faulty_reader` for bufio; OOM sweeps; the conformance tests the spec §18 amendment needs | 9 000 |
| **S2** OS basics | `Fs` optional members and `fs` helpers; `Clock.sleep`; the `Random` capability and `random`; `Process.spawn`/`wait` and `proc.run` (G35: w1 can then run `cc`, so `w1 build` without `--target` works); `time` civil dates and RFC 3339; `cli`; `log`; `testing` fakes **Done** (decision 80; not done: fs walk/streams/`read_at`/`entries`, `Process.kill`/`pid`/`cwd`/`env_list`, stderr merge in `proc.run`) | runtime work in the w1 interpreter host, C runtime and native `std/rt`; `raw.syscall` for std OS layers (L3); per-target selection (L2) | each capability is tested against its fake *and* the real runtime (`tests/std/os`, temporary dirs); `proc.run` of `/bin/echo`; date round trips over ±10 000 years against a brute-force day counter | 6 000 |
| **S3** math and data | `math` (intrinsics plus msun ports), `json` (DOM, pull, emitter), `csv`, `ini` | float intrinsics (L1) in IR, interpreter, C and native | math: bit-exact across 3 backends on 10⁶ generated inputs, ULP error vs a reference table generated offline with mpfr and committed; json: JSONTestSuite (y/n/i cases), round trips, fuzz | 7 000 |
| **S4** compression, images, hashes | `compress/flate` (inflate, then deflate), `zlib`, `gzip`; `crypto/sha2`, `hmac`, `hkdf`, `legacy`, `ct`; `gfx`; `image/png`, `qoi`, `bmp`; `wav` | — | zlib/gzip corpora (inflate of files made by real zlib, and our deflate output inflated by our inflate and by `gzip -d` in a check script); PngSuite; NIST SHA vectors; fuzz inflate, png and wav | 8 000 |
| **S5** macro layer | `check` (`@check.eq`, `@check.table`), `prof` (`@prof.zoned`, the API when instrumentation leaves the directives), `mem.profiling`; derives `@json.derive`, `@eq.derive`/`@hash.derive` (→ `KeyOps`), `@enums.names`, `@flags.derive`, `@cli.derive`, `@soa.derive`; lints `no_alloc`, `documented` (on std itself), `unfinished` | macro milestones: M1 (type_info: enum tables via `#run`), M2 (expression macros: check, prof, fmt interpolation), M3 (declaration macros and tags: derives), M4 (lints) | expansion goldens through `w expand`; each derive tested against a hand-written twin (same output bytes); std passes its own lints | 4 000 |
| **S6** concurrency | `thread` (Pool, Scratch, Worker), `atomic`; `sort_par`; parallel `draw`, `sdf` and `blake3`; the query-purity test of §2.13 | §15 (parallel loops, task blocks, workers, `clone`-based runtime threads; threads in the C backend later) | determinism: identical outputs at 1, 2 and 4 threads; the purity test; TSan-like stress on `atomic` (native) | 3 000 |
| **S7** network | `Net` capability (native syscalls, POSIX on C, interpreter host), `net`, `dns`, `url`, `http` client and then the server | runtime work as in S2; `poll`; optional `Net` members | loopback fake for unit tests; a real-socket test against a local server started by the test itself (`127.0.0.1`), not the internet; recorded DNS packets; HTTP parser fuzzing; the server hit by `http.get` in-process | 7 000 |
| **S8** UI | `font`, `sdf`, `ui`, `draw` (software), `wayland` + the `UiPlatform` runtime | `Net` unix sockets with fd passing (S7); memfd/mmap in rt; optionally L6 for band rendering | headless golden tests: `ui` command dumps, `draw` output PNG checksums (via S4) compared exactly across backends; font tests on a bundled subset font; a manual and visual check under a Wayland compositor (weston in headless mode in CI if available) | 10 000 |
| **S9** Tier 2 rest | `regex`, `tz`, `tar`/`zip` read, `sha3`/`blake3`, X11 platform (optional) | — | RE2 test corpus subset; tzdata spot checks; archive corpora | 6 000 |
| **S10** Tier 3 | TLS 1.3 client (+ x25519, chacha20poly1305, aes-gcm, p256/ed25519/rsa verify, x509), JPEG, shaping, audio, GPU renderer | constant-time guidance (L10); native dynamic imports (`#foreign` on native, §13) for the GPU | Wycheproof vectors, a TLS interop test against a local `openssl s_server` in `check-all` only; separate design notes first | — |

The order is driven by dependencies. png needs flate and hash; http needs net, url and bufio; ui needs font, sdf, gfx and the platform. Each step is also chosen to give the toolchain something it needs:
- S1 and S2 serve w1 itself: parsing, `proc.run` for `cc`, `cli` for the driver.
- S3 serves tests and tooling: JSON for `--trace-out` readers and conformance tooling.
- S4 serves PNG goldens for the renderer.

---

## 5. Language gaps std needs, with fixes

| # | gap | std impact | recommended fix | outcome |
|---|---|---|---|---|
| **L1** | No float or bit intrinsics: `sqrt`, `fma`, `floor`, `ceil`, `trunc`, `round` (ties to even), `copysign`, `clz`, `ctz`, `popcount`, `rotl`/`rotr`, `bswap`. Appendix A has only `abs`/`min`/`max`. | `math`, `hash`, `flate` (bit reading), `draw` and `sdf` hot loops; `sqrt` in W by Newton is slow and only correctly rounded with care. | Safe, pure intrinsic functions in `std/math` and a new `std/bits`, implemented by the compiler like the `std/raw` functions (one A64 instruction each; C target: portable C89 code with exact semantics, no libm). Spec: an exact-result rule (`sqrt` correctly rounded, `fma` single rounding). | **Done** (decision 68): `std/bits` and `std/math` in W, exact on every backend (`std.bits.api`, `std.math.api`, `std.math.exact`). Single-instruction lowering is a later optimisation that must give the same bits. |
| **L2** | No per-target code selection. std must implement capabilities in W per backend (syscalls on native, `#foreign` POSIX on C, intrinsics in interpreters). Today this is hard-wired: `std/rt` is loaded only natively, and the C runtime is C. | Every OS-backed module (S2, S7, S8). | A comptime builtin `target() -> Target` (`.interp`, `.c`, `.linux_aarch64`, …), plus a rule that a branch of an `if` whose condition is comptime-known false is not *reachable* for `mem.target.native_foreign`. Both branches are still type-checked. Rejected: Go-style file-name build tags (a loader rule, and invisible at the use site). | **Done** (decision 70): `build_option("target")` (`"c"`, `"linux-aarch64"`, `"interp"`; `ct.build.target`) instead of a new `target()` builtin and enum, and `stmt.if.static`: only the selected branch of a comptime-known `if` is lowered and reachable. |
| **L3** | `raw.syscall` is `[later]` and only an internal intrinsic of `std/rt`. | std OS layers outside `std/rt` (net, process, wayland, mmap). | Specify `raw.syscall` (native Linux only, unsafe) and make it reachable from std modules. Only std's OS layer uses it, and it is never part of a public API. | **Done** (decision 70): `raw.syscall` (`std.raw.syscall`), a native intrinsic usable by any std module; `std/rt` uses it too. |
| **L4** | Capability structs cannot grow: function-valued fields are non-zeroable, so a new member breaks every user-built capability. | Every capability extension (Fs, Clock, Process, Net, UiPlatform). | Convention: members added after v0 are `?fn(…)` (zeroable, omitted in literals, wrapper returns `Unsupported`; probe `try/optfn.w`), plus `unsupported(data)` builders. No language change. Spec: state that capability members beyond the v0 set are optional. | **Done** (decision 69): `core.cap.optional`. |
| **L5** | Test bodies of imported modules are type-checked on every build (probe `try/tproj`). A batteries-included std full of tests would tax every compile. | The compile-speed goal; std testing conventions. | Spec `test.decl.form` amendment: test declarations of modules other than the ones selected by `w test` are parsed (syntax errors still reported) but not checked. Their bodies are units only in test builds that select them. | **Done** (decision 67): `test.decl.selected`. |
| **L6** | §15.2 own-slot writes allow only `out[k] = …` per index. A `parallel for` cannot hand each chunk an exclusive *subslice* (`out[k*G..(k+1)*G]`) to impure code, and task blocks have a fixed number of tasks. | Band-wise rendering, parallel sort and blake3 chunks, parallel decode of independent image rows. | Extend own-slot rule 3: `out[k*G .. min((k+1)*G, n)]` with the loop index `k`, `G` invariant and plain-data elements may be passed to impure functions as an exclusive argument (disjoint by construction, so no run-time check is needed). | **Specified** `[later]` (decision 72): `par.shared.own_chunk`. |
| **L7** | `Reader.read`/`Writer.write` return plain `Error`, so a stream loses its source's detail (FsDetail, NetDetail). | bufio, http and json streaming error messages. | Accept. Adapters record the last detail (`net.stream_detail(&s)`), and consumers that need it ask. Making `Reader` carry a detail union would put every stream's details in one core type. | **Accepted** (decision 72): `core.stream.error`. |
| **L8** | No long-lived concurrency (design.md §15 open question). | The HTTP server, a UI with background work (atlas generation, file loading), audio. | v1: poll loops, fork-join batches and explicit state machines. Decide the long-lived model before S7's server goes multi-threaded (Q4). | **Decided** 2026-12-31: design.md decision 81 (tasks and shared-nothing threads in the runtime and std; roadmap T1–T3). |
| **L9** | `Allocator` has no in-place `resize`, so `str.Builder`, `list` and `io.Buffer` always copy when they grow, even in an arena where the last block could grow in place. | Throughput of builders and lists. | Add an optional member `resize: ?unsafe fn(data: any, block: raw.Block, new_size: int) -> bool` (in place only; `false` = not possible). The arena implements it for its last block, and `mem.grow` tries it first. L4-compatible. | **Done** (decision 69): `Allocator.resize`, `core.alloc.resize`; the arena implements it and `mem.grow` tries it first. |
| **L10** | No constant-time guarantee: the optimiser may introduce branches or table lookups on secret data, and `#unchecked` is about checks, not timing. | Crypto MACs/compare now (`crypto/ct`); TLS and keys in Tier 3. | Defer to the TLS design note. Candidate: `std/crypto/ct` intrinsics (`ct.select`, `ct.eq`) that the backends must lower without branches, and a rule that the optimiser never turns branch-free integer code into branches (true of the current simple backends). | **Specified** `[later]` (decision 72): `opt.ct.branchfree`. |
| **L11** | Doc comments are defined only in the macro proposal (`lex.comment.doc`). | The reference generator (S0) and lints. | Adopt the doc-comment rule in §2 now, independently of macros (it is lexical and costs nothing). | **Adopted** (decision 72): `lex.comment.doc` is a v0 lexical rule. |
| **L12** | No read-only bytes type, and no way to embed binary data. `string` is the only immutable view and must be UTF-8 (decision 19), constant arrays are not addressable (`mem.static.unaddressable`), and only strings cross from compile time. So a built-in font, test vectors or a default icon cannot be embedded, and decoders cannot take a string-backed buffer without copying. | `font` (embedded default font), `unicode` tables (now `[N]u32` constants indexed by value, which works), tests, `_str` wrappers. | Add `bytes`, an immutable byte view with string's layout and no UTF-8 invariant. It is indexable (`u8`) and sliceable, cannot be assigned through, can be materialised from compile time into static data, and is obtained free from a string (`str.bytes(s)`) or copied from `[]u8`. `#run fs.read_all(#system.fs, …)` can then produce an embedded `bytes` constant. Decoders take `$B` bytes-like (`[]u8`, `string` or `bytes`, at most three instantiations), or `bytes` alone. This revisits decision 19 deliberately (Q2). | **Done in w1** `[later]` (decision 71): `bytes`, §5.22 (`type.bytes.*`, `expr.conv.bytes`). Conversions are casts, not `str` functions: `cast(bytes, s)`, `cast(bytes, A)` of a comptime `[N]u8`, `bytes` ↔ `[]u8` unsafe. std may use `bytes` since stage0 was deleted (CL9); embedding a file through `#system.fs` waits for compile-time capabilities. The planned byte-slice module cannot be imported as `bytes` (`decl.unique.universe`): it will be `std/bin`. |
| **L13** | `switch` on strings is `[later]`. | Header and keyword dispatch in http, cli, json derive, wayland, ini; if/else chains work but are slow for many cases. | Implement it with the planned lowering: switch on length, then compare (or a perfect hash generated at compile time). Medium priority, S5. | **Stays** `[later]` (S5). |
| **L14** | Format argument types are not checked at compile time (only the count). | `fmt.print` misuse shows up only at run time as `<T>`. | Accept for `%`. `@fmt.print` interpolation (M2) checks types, because it expands to typed `write_*` calls. | **Accepted** (decision 72): a sentence in `std.fmt.write_any`. |
| **L15** | Spec naming mismatch: §18.2 `threads: *ThreadPool` vs §15.1 `*thread.Pool`. | `thread` API (S6). | `core.ThreadPool` is the type, and `thread.Pool :: core.ThreadPool` (alias). Fix both sections. | **Done** (decision 72): `std.thread.pool`. |

Not gaps (checked): iteration needs no `for … in iterator` sugar (`while x := next(&it)` is fine); generic function values are not needed (compile-time function parameters plus `any` callbacks cover std); structural `==` on structs is not needed (derived `eq` plus the ops bundle; padding and float semantics make built-in struct equality a trap of its own).

---

## 6. Questions for the user

1. **TLS.** Own a TLS 1.3 client in W in Tier 3 (S10, with x25519/AEAD/x509 and a separate design note), with `http` supporting only `http://` plus a `Transport` hook for C-interop TLS until then. Or never ship TLS in std and rely on C interop permanently, which means native executables can never speak HTTPS without libc. **Recommendation:** own it in Tier 3. Batteries included and no-libc native targets require it eventually. The interim hook keeps HTTPS possible on the `c` target now.
2. **A `bytes` immutable view type (L12).** Add it (a string without the UTF-8 invariant, embeddable from compile time), or keep decision 19 and live with copies and no binary embedding. **Recommendation:** add it. It is small (it reuses string's layout and checks), it enables embedded fonts, icons and test data, and it removes every `_str` twin from std.
3. **Where std APIs are normative.** Keep only Tier 0 (core capabilities and v0 modules) in spec §18, and document Tier 1+ by generated references from doc comments, plus `tests/std` known-answer tests. **Recommendation:** yes. std ships as source and is part of the conformance environment, so a reimplementation of the compiler reuses it, and putting 40 more modules into the spec would bloat it without making anything more rewritable.
4. **Server concurrency before the long-lived model exists (L8).** Ship the HTTP server single-threaded with a poll loop (fork-join batches later), or wait for a long-lived threads/channels design. **Recommendation:** ship it single-threaded in S7, and decide the long-lived model as a language question before S8's background work needs it. **Superseded (2026-12-31):** the server is built on tasks from the start (design.md decision 81).
