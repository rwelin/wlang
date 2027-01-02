# std style guide

How the W standard library is written. It condenses `docs/std-plan.md`
§2; the spec (§18) and `docs/design.md` win where they differ. New std
code follows every rule here. The few places where today's modules do not
are listed at the end.

## 1. Naming

| what | form | examples |
|---|---|---|
| module | a short lowercase noun; a family is a directory, imported by its leaf | `json`, `sort`, `flate :: import "std/compress/flate"` |
| function | a `snake_case` verb phrase; the module gives the context | `json.parse`, not `json.parse_json` |
| type | `PascalCase`; a module's main type is not the module's name again | `json.Value`, not `json.Json` |
| constant, ops bundle | `UPPER_SNAKE` | `math.INF`, `time.MS`, `map.STRING` |
| error | `PascalCase`, naming the condition; message lowercase, no period, no module name | `UnexpectedEof :: error "unexpected end of input"` |

No declaration shadows a universe name (`len`, `min`, `u64`): write
`random.bits64`, not `random.u64`.

Constructors, destructors and adapters:

- The constructor of a non-generic type `T` is its lowercase name
  (`str.builder`, `mem.arena`). Generic containers use `init(a)` and
  take their type from the expected type (`l: list.List(int) =
  list.init(a)`, spec `generic.infer.expected`).
- `release(p)` tears down an object that stores its allocator or
  resources. A module with several such types names them
  `<type>_release` (`mem.arena_release`, `str.builder_release`).
- `free(a, v)` returns the memory of a value that does not store its
  allocator (`str.free`, `fs.free_list`).
- A capability adapter is `<impl>_<capability>`: `mem.arena_allocator`,
  `str.builder_writer`, `io.unsupported_writer`, `io.count_writer`. In
  `std/testing`, whose every type is a fake, a fake's state is made by the
  function named for its type (`testing.mem_files(a)`) and its adapter is
  named for the capability alone (`testing.fs(&m)`, `testing.clock(&c)`).
- A function that fills a caller's buffer ends in `_into`, returns the
  count, and has a sizing function: `encode_into(dst, src) -> int`
  with `requires len(dst) >= encoded_len(len(src))`.
- `_str` is the string entry point of a byte-oriented function, `_dyn` the
  `any`/callback variant of a generic one.
- An iterator's constructor is named for what it yields and its step
  function is `next` (`<constructor>_next` if the module has several):
  `it := str.split(s, ",")`, `while f := str.split_next(&it) { … }`.

## 2. Modules

- `std/<m>/<m>.w` holds the public API; its first comment block is the
  module doc. Larger modules split their implementation by topic
  (`parse.w`, `emit.w`). Tests go in `<m>_test.w`, examples in the
  module `std/<m>/examples` (§11).
- A module re-exports the core types and errors its API uses
  (`pub NotFound :: core.NotFound`), so a user imports one module.
  `OutOfMemory`, which every allocating function returns, is the
  exception: it is `mem.OutOfMemory` everywhere.
- Imports point downwards: the modules of spec §18 import only each
  other (and `rt/flt`, `rt/value`), pure modules never import capability modules,
  and std has no import cycles. A module's `_test.w` files are not
  counted: they may import any module, even one that imports the module
  under test (`io_test.w` imports `testing`, which imports `io`).
- One module stays below about 3 000 lines; split a family into sibling
  modules, so importing one never drags in the rest.

## 3. Allocation and ownership

- **A function allocates only if it takes `a: *Allocator`.** No std
  function takes `*System`, and none keeps an allocator it did not receive.
- Parameter order: capabilities (most powerful first), the allocator,
  the inputs, the options: `fs.read_all(f, a, path)`.
- Everything returned that was allocated from `a` belongs to the caller,
  and the doc names how to free it. A result that borrows from an
  argument or an object is a **view**, and its doc says what invalidates
  it ("stale once the list grows").
- Every allocating function is correct when `free` does nothing (an
  arena), and leaves its object unchanged when it returns
  `OutOfMemory`. Constructors that allocate nothing are infallible.
- Bounded temporaries live on the stack; unbounded ones are freed before
  return on every path (`defer`).

```
names, err := fs.list_dir(sys.fs, sys.alloc, ".")
if err != ok { return 1 }
defer fs.free_list(sys.alloc, names)
```

## 4. Capabilities

- A capability is a `std/core` struct of `data: any` and function values,
  wrapped by plain functions in its own module (`fs.open(f, …)` calls
  `f.open(f.data, …)`). A wrapper is the only code that calls a member.
- Members added after a capability's first version are `?fn(…)`
  (`core.cap.optional`); their wrapper returns `Unsupported` when the
  member is `none`.
- Every capability module has **`unsupported(data: any)`** (or
  `unsupported_<capability>` if it has several): a capability whose
  members all fail with `Unsupported` or return an empty result. Fakes
  start from it and replace what they need, so a member added later
  breaks no fake:

```
fake := fs.unsupported(to_any(&files))
fake.open = mem_open
fake.read = mem_read
```

- A stream over a capability with details keeps the last detail in the
  adapter (`core.stream.error`), since `Reader.read` returns plain `Error`.

## 5. Errors and details

- Use a `std/core` code whenever its meaning fits, re-exported under the
  same name: `OutOfMemory NotFound AlreadyExists PermissionDenied
  IsDirectory NotDirectory InvalidArgument InvalidUtf8 IoFailure
  Unsupported End UnexpectedEof InvalidData LimitExceeded
  ChecksumMismatch Timeout WouldBlock ConnectionRefused ConnectionReset
  Closed`. Declare a module code only for a condition callers branch on
  (`png.NotPng`).
- Say *how* something failed with an error detail (spec §10.5), not with
  a sink: parsers and decoders always have one (offset; line and column
  for text), capability wrappers carry the OS detail, layers wrap the
  details of their callees in a `cause` union.
- A module's detail type is `Detail` (prefer one; others are
  `<Thing>Detail`). It is zeroable and small, its fields are `pub`, and it
  never holds memory the callee frees.
- A module with a `Detail` has `show(w: *Writer, err: Error, d: Detail) ->
  Error`, which writes one line without a newline, `<where>: <message>`,
  and never an `os` number (so output is the same on every backend). Tag
  the type where it is declared with `#tag core.shown_by(Detail, show)`
  (outside std's lower modules, `errors.shown_by`), so that `errors.show`
  uses it. `show` writes its own level only: `errors.show` adds the causes.
- A layer that means a new error keeps the one it handled as a field
  `cause: errors.Cause(D)` of its detail (at most one per level); the
  first choice is still to pass the code up and wrap the detail in a
  union variant (`else return .step`). Several errors for one call go in
  an `errors.List(D)` of the caller's; `diag.Sink` is for compiler-style
  reports with source locations.
- User-facing text (messages, help, runtime output) never cites spec
  sections or rule ids; spec references go in comments, tests and docs.
- Pass an error up with `else return` (`else return .step` to wrap the
  detail in your union), or test it with `if err != ok` right after the
  call; write a block only where the error is handled. A union detail's
  first variant is payloadless and means "no further detail".
- **Log once, where the error is handled.** A function that passes an
  error up does not also log it: the error and its detail carry what
  each layer would have logged, and the boundary that handles it (a
  request handler, `main`, a task's top level) logs or prints it once.
  A std function never logs.

  ```
  load :: fn(…) -> (Config, Error(LoadDetail)) {
      data := fs.read_all(f, a, path) else return .read   // no logging here
      …
  }
  main: cfg := load(…) else err, d { log.failed(&lg, .err, err, d, "loading"); return 1 }
  ```

  Where the path matters, add `log.trace(&lg, .debug)` after
  `log.failed`: it writes the error-return trace (spec §10.4).
- **Keep the trace** (spec §10.4): test everything about an error in one
  place, right after the call (`switch err`, or tests inside
  `if err != ok`); a test whose block calls something, or an error that
  waits in a variable while other calls run, makes its later `return`
  start a new trace. Do not take the address of an `Error` local.
- A precondition the caller can check is a `requires`, never an error.
  No external input can make a std function trap: decoders check every
  index derived from input and return `InvalidData`/`UnexpectedEof`.

```
data, err, d := fs.read_all(sys.fs, sys.alloc, path)
if err != ok {
    _ = errors.show(sys.stderr, err, d)     // "open in.txt: not found"
    return 1
}
```

## 6. Contracts and purity

- `requires` states every cheap precondition (indices, lengths, buffer
  sizes, handle validity); `ensures` states result shapes. Contracts are
  part of the API: the reference prints them, so prose does not repeat them.
- Expensive checks are `requires audit`/`ensures audit`.
- Query functions stay pure (§9.8), so they can be used in contracts and,
  later, in parallel regions: no caches or counters that write on read.
- Mutating functions take a pointer to state the caller owns.

## 7. Generics or `any`

| use | form |
|---|---|
| containers over element types | a type function, `List(T)` |
| algorithms that call user code in the inner loop | a compile-time function, `$less: fn(a: T, b: T) -> bool` |
| several user functions | one compile-time ops bundle, `$ops: KeyOps(K)` |
| big byte decoders | non-generic, over `[]u8` |
| heterogeneous values, formatting, callbacks | `any` and `fn(ctx: any, …)` |

A generic entry point instantiates at most about 5 functions and 300
lines per set of compile-time arguments, and its doc says so; code that
does not depend on `T` moves into non-generic helpers.

## 8. Inputs, outputs, iteration and streams

- Inputs are slices borrowed for the call; std keeps no input slice past
  it unless the doc says "view".
- Outputs are a caller buffer (`_into`), a new allocation owned by the
  caller, or a view. Text results are `string`, binary ones `[]u8`.
- Iteration is an iterator struct and `next(it) -> ?T`; a fallible one
  returns `(Item, Error(D))` with an `.end` item on every step. Containers
  with contiguous storage expose `items(l) -> []T` for `for`.
- `core.Reader` and `core.Writer` are the only stream interfaces. Pull
  APIs end cleanly with `End` and report truncation as `UnexpectedEof`.
  Emitters may keep the first error and return it from `finish`/`flush`.
  Code that writes several pieces to a `Writer` and returns one error
  writes them through a `fmt.Out` (`fmt.put`, then `fmt.out_error`)
  rather than chaining `if e == ok { e = … }`.
- Every limit on untrusted input is an option with a safe default; the
  zero value of an `Options` struct means the defaults.

## 9. Zero values and lifetimes

- Plain-data state (hashers, positions, `Options`) has a valid zero value.
- Types holding an allocator or capability are not zeroable, so the
  compiler forces their constructor. Their release leaves them empty and
  safe to release again.
- Pair them: `x := m.init(…)` with `defer m.release(&x)`, or
  `v, err := m.parse(a, …)` with `defer m.free(a, v)`.

## 10. Formatting, instrumentation, macros

- `fmt` has `%` placeholders and no format language: width, base and
  precision are wrapper values (`fmt.hex(x)`, S1).
- An operation that does substantial work (a parse, a decode) records one
  `<module>.<op>` zone, and counts work done, not events in inner loops.
- Macros are a convenience layer: every expansion calls public plain
  functions a user could call by hand, and no core API needs a macro.

## 11. Doc comments and examples

The doc comment of a declaration is the run of `//` lines directly above
it (spec `lex.comment.doc`); `make std-docs` turns them into the
reference in `docs/std/`. Every `pub` declaration has one, in this order:

1. one summary sentence: a verb for functions ("Returns …", "Appends …"),
   a noun phrase for types and constants;
2. details;
3. ownership: who frees what, and what invalidates a view;
4. `Errors:` the codes and their details;
5. `Cost:` complexity, instantiations, temporaries, where it matters;
6. `Pure.` when the function is pure (usable in contracts).

The module doc is the first comment block of `<m>.w`, starting
`std/<m>: …`: one paragraph of overview and, if the module has errors, an
`Errors:` paragraph. Fields, enum members and variants that are `pub`
get a doc comment or a trailing comment.

```
// Returns a copy of s in a new allocation from a.
//
// Free the copy with `str.free`. Errors: `OutOfMemory`.
pub clone :: fn(a: *Allocator, s: string) -> (string, Error) {
```

**Examples are tests.** They live in a module of their own,
`std/<m>/examples`, which imports `std/<m>` like any user (a module cannot
import itself, so in-module tests could not write `str.`). `test
"example: str.builder"` there is shown under `str.builder` in the
reference, and `test "example: str"` under the module doc, after the
declarations between the test and the one before it (a helper type, a
fake member); `make std-test` runs them like any other test, so they
never rot. Write the body as a program would, and print only what shows
the result (a test's output is shown only when it fails).

```
test "example: str.builder" (sys: *System) {
    b := str.builder(sys.alloc)
    defer str.builder_release(&b)
    err := str.append_int(&b, 42)
    assert(err == ok)
    …
}
```

The generator also checks the rules of this section: every `pub`
declaration has a doc comment (a run of declarations with no blank line
and no doc of their own, such as re-exported errors, shares the doc of
the first), and the module doc starts `std/<m>: `.

## 12. Tests

- Unit tests are `test` blocks in `<m>_test.w` (they see the module's
  internals). `make std-test` runs them, and the examples, on w1's
  interpreter, the `c` target and the native target (`make check` runs
  them on all three).
- OOM paths, short reads and fakes: test with `std/testing`'s failing
  allocator (an OOM sweep: `testing.failing(parent, n)` for every n until
  the operation succeeds) and faulty reader, and with fakes built from
  `unsupported`.
- Known-answer vectors of a few lines (a hash's published test vectors)
  go in `<m>_test.w`; large vectors, corpora and long checks are
  conformance programs (`tests/conformance/18-library`, e.g.
  `time_civil_range.w`), not in the module, so ordinary builds do not
  parse them. So are the tests against the real runtime rather than fakes
  (`fs_temp_dir.w`, `proc_run.w`).

## 13. Tiers

Tier 0 is the modules of spec §18: `core mem str io fs fmt time proc diag
errors raw c pool list map bits math thread meta`, `ast lint prof`
(§18.10–18.12) and the macro modules `check derive enums flags soa`
(§18.13). Their APIs are normative in spec §18; the reference of the other modules (Tier 1) is the generated
one (`docs/std`). Every module may use every feature w1 implements
(`bytes`, macros, tags), and every module's tests run on every target.

`std/rt` and `std/rt/report` are w1's runtime (spec `std.src.runtime`):
`std/rt` of both compiled targets (C and native), `std/rt/report` of
those and of w1's interpreter. These rules do not apply to them, and
they have no reference page. `std/rt/flt` and `std/rt/value` are internal
library modules (`std.src.kept`).

## Exceptions in today's std

- `std/c` names its C type aliases in C's lowercase (`c.int`, `c.size_t`).
- `diag.Sink` is a capability-shaped struct defined in `std/diag`, not
  `std/core`: it is not part of `System`.
- `std/raw` and `std/meta` are compiler-facing: `raw` is intrinsics,
  `meta` is compile-time-only, and neither follows §3's allocation rules.
- A function whose body the compiler supplies (in `raw`, `ast`, `lint`,
  `prof`, `rt`, `rt/value`) carries `#tag raw.supplied` (in `std/raw`
  itself `#tag supplied`) and a placeholder body (spec
  `std.src.supplied`), and is listed in `compiler/src/check/supplied.w`.
- `fs.temp_dir` calls its `Random`'s `fill` member directly (§4): the
  wrapper `random.fill` is in a Tier 1 module, which `fs` may not import.
  `core`'s formatters (`show_fs`, `show_proc`) call the `Writer`'s
  members: `core` is below `io`, which has the wrappers.
- The modules of spec §18 record no instrumentation zones (none has an
  operation large enough to need one).
- Allocators have no `unsupported`: an allocator that always fails is
  `testing.failing(parent, 0)`.
