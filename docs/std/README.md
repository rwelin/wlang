# The W standard library

This is the reference of the standard library, generated from the doc
comments in `std/` by `tools/stddoc` (`make std-docs`; do not edit these
files). The modules of spec §18 are Tier 0: their APIs are normative
there, and these pages document the same declarations. The conventions
every module follows are in [std/STYLE.md](../../std/STYLE.md).

Each page shows a module's `pub` declarations in source order: a
function's signature with its contracts, a struct's `pub` fields (`…`
stands for internal ones), the doc comment, and the examples: the
module's tests named "example: …", run by `make std-test`, in which
`sys` is the test's `*System`.

| module | |
|---|---|
| [`std/ast`](ast.md) | code as data, the syntax trees that macros read and build (spec §18.10, §24.3) |
| [`std/bin`](bin.md) | binary data |
| [`std/bits`](bits.md) | bit operations on unsigned integers |
| [`std/bufio`](bufio.md) | buffered streams |
| [`std/c`](c.md) | C interop helpers: the C types of the LP64 targets as aliases, and conversions for calling `#foreign` functions |
| [`std/check`](check.md) | test assertions that show their operands |
| [`std/cli`](cli.md) | command-line flags |
| [`std/core`](core.md) | the capabilities of `System` and the core errors |
| [`std/derive`](derive.md) | equality and hashing of a type, declared at module scope by macros |
| [`std/diag`](diag.md) | diagnostic sinks, for tools that report several diagnostics per call, such as compilers and linters |
| [`std/encoding/base64`](encoding-base64.md) | base64 text of bytes (RFC 4648 §4, §5) |
| [`std/encoding/hex`](encoding-hex.md) | hexadecimal text of bytes (RFC 4648 §8, base16) |
| [`std/encoding/utf16`](encoding-utf16.md) | UTF-16 (RFC 2781) |
| [`std/enums`](enums.md) | functions over an enum type, declared at module scope by macros |
| [`std/flags`](flags.md) | bit sets over an enum type, declared at module scope by a macro |
| [`std/fmt`](fmt.md) | formatted output |
| [`std/fs`](fs.md) | files and directories, through the `Fs` capability (`sys.fs`) |
| [`std/hash`](hash.md) | non-cryptographic hashes and checksums |
| [`std/io`](io.md) | byte streams |
| [`std/lint`](lint.md) | lints, W functions that read the checked program and report diagnostics |
| [`std/list`](list.md) | growable arrays |
| [`std/log`](log.md) | leveled log lines to a `Writer` |
| [`std/map`](map.md) | hash maps |
| [`std/math`](math.md) | exact f64 operations |
| [`std/mem`](mem.md) | allocation |
| [`std/meta`](meta.md) | type reflection over type_info |
| [`std/path`](path.md) | slash-separated paths |
| [`std/pool`](pool.md) | values addressed by generational handles, the recommended way to build linked structures |
| [`std/pqueue`](pqueue.md) | priority queues |
| [`std/proc`](proc.md) | the process's environment, through the `Process` capability (`sys.process`) |
| [`std/prof`](prof.md) | instrumentation as library macros |
| [`std/proc`](proc.md) | the process, through the `Process` capability (`sys.process`): its environment, and child processes |
| [`std/random`](random.md) | random numbers |
| [`std/raw`](raw.md) | memory access below the safe language, for allocators, runtimes and C interop |
| [`std/soa`](soa.md) | the struct-of-arrays form of a struct type, declared at module scope by a macro |
| [`std/sort`](sort.md) | sorting and binary search of slices |
| [`std/str`](str.md) | strings |
| [`std/testing`](testing.md) | fakes for tests |
| [`std/thread`](thread.md) | [later] threads |
| [`std/time`](time.md) | clocks and civil time |
| [`std/unicode`](unicode.md) | properties of code points |
