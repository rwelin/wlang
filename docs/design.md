# wlang — Language Design (draft)

Status: draft, decisions recorded as they are made. Working name "W". The precise, implementable rules are in `spec.md`; this document holds goals, rationale and the decision log (§17). Where they disagree, `spec.md` wins.

## 1. Goals

- **Batteries included.** Standard library ships as source with the compiler; covers what most programs need, including UI.
- **Compile-time execution of anything.** Types are values; arbitrary code (including I/O through an injected, sandboxed `System`) can run at compile time.
- **Own backend.** No LLVM, no system linker. The compiler writes executables directly.
- **Data-parallel threading.** Structured fork-join `parallel` loops and task blocks as the concurrency constructs.
- **Built-in immediate-mode UI.**
- **Self-hosted**, bootstrappable from **strict C89**.
- **Safe by default.** Memory errors, overflow and contract violations trap deterministically. No undefined behaviour in safe code.
- **Asserts and contracts are idiomatic** and used liberally.
- **The compiler is very fast.** Compile speed is a design constraint on the language itself, not only on the implementation (§12).
- **No methods.** All behaviour is free functions in modules: `list.push(&l, x)`, never `l.push(x)`.
- **Small.** When in doubt, leave it out.

## 2. Syntax

Requirements: simple, consistent, fast to parse.

- LL(1), single pass, no symbol table needed to parse. The parser never needs to know whether an identifier is a type. A few constructs use a *cover grammar* (parse an expression list, then decide from the next token); see spec Appendix B.
- Every construct starts with a keyword or `ident :`.
- One declaration form, built from `:`:
  - `name :: expr` — constant (functions, types, modules, errors, values); `name : T : expr` — typed constant
  - `name : T = expr` — variable; `name := expr` infers `T`; `name : T` — zero-initialised
- No module-level variables.
- Types read left to right: `*T`, `[]T`, `[N]T`, `?T`, `fn(a: int) -> (int, Error)`.
- Composite literals use `.{`: `Vec2.{ x = 1, y = 2 }`, `[3]int.{1, 2, 3}`, `.{}` when the type is known. This keeps `if x == y {` unambiguous without a symbol table.
- Dereference is postfix `p.*`; field access auto-dereferences one level.
- Loops: `for x in xs`, `for i in 0..n`, `while cond`. Infinite loop: `while true`.
- Automatic semicolon insertion in the lexer (Go rule: a newline after an identifier, literal, `)`, `]`, `}`, `.*` or `return`/`break`/`continue`/`true`/`false`/`none` ends the statement). After a function signature the parser skips one automatic `;` before `requires`, `ensures` or `{`, so contracts and the body brace may go on their own lines.
- Line comments `//` only.
- Small fixed precedence table (Go-like; comparisons do not chain).
- Compile-time and boundary constructs are marked: `$T` (compile-time parameter), `#run`, `#insert`, `#unchecked`, `#system`, `#foreign`, `#export`.
- Variadic parameters `xs: ..T` (received as `[]T`); spread an existing slice with `f(..s)`.

```
Vec2 :: struct { pub x: f32; pub y: f32 }

length :: fn(v: Vec2) -> f32 {
    return math.sqrt(v.x*v.x + v.y*v.y)
}
```

## 3. Memory and safety

Inspired by Fil-C (every reference carries a capability; no int→pointer forging; traps, not UB), adapted to manual allocation with generational references.

- **Manual memory management** with explicitly passed allocators. No GC.
- **Slices** `[]T` (pointer + length) are the primary way to refer to memory. Indexing is bounds-checked. Slices have no capacity.
- **Safe code has only checked references.** A reference records the location of its allocation header and the generation it expects. Every access compares against the header's generation; mismatch traps (use-after-free).
- **Representation (decided):**
  - `*T` = 16 bytes `{addr: u64, gen: u32, hoff: u32}`; header = `addr − hoff`.
  - `[]T` and `string` = 24 bytes `{addr, gen, hoff, len: u64}`; `any` = 24 bytes (reference + `u32` type id).
  - Header = 16 bytes `{gen: u32, flags: u32, size: u64}`. Max allocation 4 GiB − 17 bytes (32-bit `hoff`).
  - Dereference: compute header, load `u32`, compare, branch — five instructions on aarch64. Element access does the bounds check first.
  - Interior pointers (`&p.f`, `&s[i]`, subslices) share the base's header and generation, so freeing invalidates them all at once. Deriving a reference does no check; access does.
  - `?*T` uses `addr = 0`; `?[]T` / `?string` use `len = all ones`. No size cost.
- **Generations:** `0` static, `1…0xFFFF_FFFE` heap/frame, `0xFFFF_FFFF` retired. Freeing increments; a header reaching the retired value is never reused.
- **Allocator contract** (invariants I1–I5 in spec §14.8): headers never move or become payload, generations only increase, memory is never handed out again under the same generation, header memory stays mapped.
- **Arenas** hand out interior blocks under one chunk header; reset bumps the chunk generation, invalidating every pointer into the arena at once. Objects in arenas need no headers.
- **Static data** (string literals) sits under one static header (generation 0, never freed).
- **Locals whose address is taken are "boxed"**: they live in a per-thread frame region, and the invocation's frame header generation is bumped on exit, so `&local` may escape safely — a later use traps. No escape analysis, no borrow checker.
- **No interior references into union or optional payloads** (bindings are copies), so a variant change can never reinterpret memory under a live pointer.
- No pointer arithmetic on `*T` in safe code; use slices.
- **`unsafe` blocks / `unsafe fn`** permit `rawptr` operations, int↔pointer conversion and the `std/raw` intrinsics used to implement allocators; calls to `#foreign` C functions; untagged unions later.
- **`#unchecked` blocks** keep safe semantics but drop *implicit* runtime checks (bounds, generation, overflow) for profiled hot paths. Violations there are bugs, not defined traps. Explicit checks (assert, contracts, unwrap, cast) remain.
- **Tagged unions only** in safe code.
- **Checks are on in every build mode.**
- **All targets are 64-bit little-endian LP64**, and W layout is the C layout of the same fields, so `size_of` at compile time matches the C ABI. The `c` target uses real C memory: checked references are C structs holding a real C pointer plus generation and offset, and every check is emitted as C code before the operation it guards, so no C undefined behaviour is reachable from safe code. The compile-time interpreter may use any internal memory model.

### 3.1 No nil

- References are never null. "Maybe absent" is spelled `?T`, valid for any `T` (except `??T`).
- Unwrapping: `if p := maybe_p { ... } else { ... }` binds `p: *T` in the then-branch; `while x := next(&it) { ... }`. `unwrap(x)` traps if empty.
- Consequence: **types containing a non-optional pointer, `any` or function value have no zero value** ("non-zeroable"). Plain data (integers, floats, optionals, slices, strings, structs of these) is zero-initialised.
- **Definite initialisation (v0, decided): declaration-site rules only, no flow analysis.** A variable of non-zeroable type must be initialised in its declaration; struct literals must give every non-zeroable field; array literals give all elements or none. Relax with flow analysis later only if needed.
- Allocation takes an initial value: `p, err := mem.new(alloc, Node.{ value = 1, next = none })`. Slices of non-zeroable types are created with a fill value (`mem.make_fill`); `mem.make` requires a zeroable element type (a compile-time `requires`).
- On an error path a function returns the placeholder `_` for results it cannot produce: `return _, err`. `_` is the zero value, or for non-zeroable types a *poison* value that traps on use. Returning `_` together with `ok` traps.

### 3.2 defer

- `defer stmt` runs `stmt` when the enclosing **block** exits (Zig/Odin semantics, not Go's function scope). LIFO order. No runtime allocation: lowered statically to every exit path.
- On `return`: return values are evaluated, then defers run, then `ensures` clauses are checked. Postconditions describe the state the caller observes.
- Traps do not unwind; defers do not run on a trap.

## 4. Integers

- `int` = `i64`, `uint` = `u64` on every target (aliases). All targets are 64-bit; the C output uses native 64-bit types where the C compiler has them and emulates them otherwise.
- Overflow **traps** in all build modes. Division by zero, `MIN / -1`, and shifts by ≥ width trap.
- Explicit wrapping operators: `+%`, `-%`, `*%`.
- Checked variants returning a flag: `v, ok := add_checked(a, b)`.
- Conversions are explicit builtins: `cast(T, x)` traps if the value does not fit; `truncate(T, x)` keeps low bits; `bitcast` reinterprets same-size numbers.
- Literals are untyped and take the expected type (`s[i] == 'a'` compares bytes). Named constants are typed.

## 4a. Strings

- `string` is a distinct built-in type: an immutable view (same layout as `[]u8`) of **valid UTF-8**.
- Validity is an invariant of the type, established at construction:
  - string literals are validated by the compiler;
  - `str.from_bytes(alloc, b) -> (string, Error)` validates and copies;
  - `str.view_bytes(b)` (no copy) is `unsafe`: the caller promises not to mutate `b` while the view lives;
  - `str.Builder` has internal fields; `str.finish` transfers its buffer, so no mutable alias of a built string exists.
- `len(s)` is the byte length. `s[i]` yields a byte (`u8`). Slicing `s[a..b]` traps if `a` or `b` is not on a code point boundary.
- `for c in s` iterates code points (`rune`); `for c, i in s` also gives byte offsets. Byte loops use `for i in 0..len(s) { b := s[i] }`.
- `==` compares contents. No `+`; build strings with `str.Builder`, which takes an allocator.
- No implicit conversion between `string` and `[]u8`. Writers take strings through a separate `write_str` entry, so writing a string never exposes its bytes as mutable.

## 5. Functions, multiple returns, errors

- Functions return any number of values: `fn(...) -> (int, Error)`.
- Return values may be named (required for referring to them in `ensures`). Result names are not variables.
- Parameters are immutable, passed by value, and cannot be addressed.
- **Optimisation semantics (decided, spec §7.12–§7.13).** Observable behaviour is the sequence of observable effects (calls through function values — every capability call — `#foreign` calls, parallel-region boundaries) with their arguments, plus the exit status or trap report. Within that:
  - an argument may be passed by hidden reference if it is a temporary, a parameter or a non-boxed local, or if the callee is pure; results may be written straight into a temporary or non-boxed destination not also passed by reference;
  - inlining is always allowed (no attributes; hints later) and preserves trap reports and effect order; the debug tier does not inline;
  - checks may move, but a trap never crosses an observable effect, and the reported trap is always the one source order would hit first;
  - before a trap terminates the program, the runtime flushes its own buffered output.
- Internal calling convention is ours: up to 8 return values in registers on aarch64. C ABI (AAPCS64) only at FFI boundaries.
- **Variadic functions (decided):** the last parameter may be `xs: ..T`, received as `[]T`. Callers list arguments (stored in a caller-owned temporary, valid for the caller's invocation) or spread a slice (`f(a, ..s)`). Heterogeneous arguments use `..any`: each argument is copied into a caller temporary and passed as an `any`; the callee uses a type switch (`switch a { case i64(v): … }`). This is how `fmt.print(w, "x = %, y = %", x, y)` is written in plain W.
- No closures: function literals cannot capture runtime locals.
- **Errors are explicit values (decided).**
  - `Error` is a built-in 32-bit type; `ok` (= 0) means success. Success costs one compare against zero.
  - Errors are declared at module scope: `pub NotFound :: error "file not found"`. Each declaration is one error; aliases share it. Ids are assigned after checking by sorting canonical names (deterministic builds). `error_name(e)`, `error_message(e)` read static tables.
  - Convention: the error is the last result. No implicit propagation, no `try`, no exceptions.
  - **An `Error` may not be silently ignored**: a call statement that returns an `Error` is a compile error, and an `Error` variable that is never read is a compile error. Discard explicitly with `_ = f()`.
  - Errors have no payload. **Rich context travels through an explicitly passed `*diag.Sink`** (file, line, column, message) — no hidden allocation.
  - `ensures` clauses of a function returning `Error` are checked only on success.
  - Later: error-return traces in debug/test builds (per-thread ring buffer, recorded only at returns of non-`ok` errors).
- **Asserts are for programmer bugs; errors are for expected failures** (I/O, malformed input, resource exhaustion). Never assert on external input.

## 6. Capabilities: explicit injection

No ambient authority. The standard library has no global function that performs I/O, allocates, reads the clock or spawns threads. There are no module-level variables.

- `main :: fn(sys: *System) -> int` receives `sys: *System`, containing `args`, `alloc`, `stdin`, `stdout`, `stderr`, `fs`, `clock`, `process`, and later `random`, `threads`, `net`, `ui`. Capability fields are pointers (`*Allocator`, `*Fs`, ...).
- Everything is passed **explicitly** as parameters. Functions take only the capabilities they need.
- Capabilities are plain structs: a `data: any` plus function values. `any` is a checked reference plus a type id; `from_any(T, a)` gives a `*T` and traps on mismatch. Together with variadic `..any` and the type switch, this is the only runtime-polymorphism mechanism.
- Capability values contain pointers, so they cannot be compile-time constants; devirtualisation is the optimiser's job (or write code generic over the implementation type).

```
main :: fn(sys: *System) -> int {
    text, err := fs.read_all(sys.fs, sys.alloc, "config.json")
    if err != ok { return 1 }
    defer mem.free_slice(sys.alloc, text)
    ...
}
```

Benefits: testability (fake fs/clock), sandboxing of dependencies, hermetic compile-time execution (§8), and a single compiler codebase that runs on both C89 stdio and raw Linux syscalls (§13). Purity of contracts is checkable without annotations: every capability operation is a call through a function value, which pure functions may not make.

## 7. Asserts and contracts

### 7.1 Assert

```
assert(i < len(xs))
assert(n > 0, "need at least one item, got %", n)
```

- A builtin statement (`assert` and `audit` are keywords so the compiler can capture the condition's source text). Always on, in every build mode.
- On failure: trap with source location, the condition's source text, and the optional formatted message (`%` placeholders, checked at compile time).
- `audit(cond, ...)` — same, but only compiled in debug/test builds. For expensive checks (e.g. "list is sorted"), so liberal checking does not cost release performance.
- **Asserts feed the optimiser**: after `assert(i < len(xs))` the compiler may drop the later bounds check on `xs[i]`. Asserting makes code faster, not slower.
- Disabled `audit`s are **never** turned into assumptions (no C++-`[[assume]]`-style UB).

### 7.2 Input and output checks

```
divmod :: fn(a: int, b: int) -> (q: int, r: int)
    requires b != 0
    ensures  q*b + r == a
    ensures  abs(r) < abs(b)
{
    return a / b, a % b
}

push :: fn(s: *Stack, x: int)
    requires s.count < len(s.items)
    ensures  s.count == old(s.count) + 1
{ ... }
```

- `requires` — precondition, evaluated on entry. Violation blames the **caller** (report shows the call site).
- `ensures` — postcondition, evaluated on every return path. May name return values and use `old(expr)` (evaluated and saved on entry, shallow copy). Violation blames the **callee**. For functions returning `Error`, only checked on success.
- `requires audit ...` / `ensures audit ...` — expensive variants, same rules as `audit`.
- **Contract expressions must be pure (decided: inferred purity).** A contract or assert may call only *pure* functions and may not call through function values. A function is pure unless it, or something it calls (transitively), writes through a reference (any place reached by a dereference, slice index or auto-deref), calls a function value, calls `panic`, contains `unsafe`/`parallel for`, or is `unsafe fn`. Recursion is resolved optimistically (greatest fixed point): computed once per program by propagating impurity backwards over the call graph — linear time, no annotations. Since I/O and allocation always go through capability function values, contracts can do neither.
- Lowering: `requires` becomes a callee prologue (simple, one copy of the code); after inlining the optimiser can fold it at call sites. `ensures` becomes a check before each return.
- **At compile time**: a call evaluated at compile time checks its contracts, so a violation is a compile error. `requires` clauses on compile-time parameters are checked per instantiation and act as **generic constraints**. When the arguments a `requires` clause refers to are compile-time constants at a call site, the compiler evaluates it statically (v0); this checks `fmt.print` format strings against the argument count.

There are no struct invariants: without methods there is no boundary at which to check them. Express invariants as `requires`/`ensures` on the functions that operate on the type, typically via a pure `valid(x)` helper, and protect them with internal fields (§11).

### 7.3 Traps and panics

- Every trap (assert, contract, bounds, generation, overflow, cast, unwrap, ...) goes through one runtime panic path. Full list: spec §17.
- The panic path belongs to the runtime, not to `System`: it writes to fd 2 via raw syscall (C target: `fputs` to `stderr`) and aborts. Panicking must not depend on capabilities that may be broken.
- `panic(fmt, args...)` traps explicitly.
- The test runner runs tests in child processes so that a trapping test fails without killing the run.

### 7.4 Tests

Built in: `test "name" { ... }` or `test "name" (sys: *System) { ... }` blocks, run by the compiler's test mode. The test `System` has a leak-checking allocator: unfreed allocations fail the test. `requires` clauses can later drive property-based testing (generated inputs filtered by preconditions; `ensures` as the oracle).

## 8. Compile-time execution

- Types are values; generics are functions over compile-time parameters.
- Constant initialisers, type positions and `$` arguments are evaluated at compile time; `#run expr` evaluates anything else at compile time; `#insert` (later) splices generated code.
- Compile-time code runs in an IR interpreter inside the compiler, **always fully checked**.
- Compile-time code can reach the outside world only through `#system` (later), a `System` provided by the compiler that restricts it (read-only fs inside the package roots; everything else fails with `PermissionDenied`) and records every input as a cache key. Each evaluation gets a fresh heap, so results do not depend on evaluation order. This gives hermetic, cacheable builds.
- Values crossing into the program are materialised in read-only static data: numbers, enums, errors, strings, function values and aggregates of these. Pointers and slices cannot cross (no hidden mutable static data).
- Target vs host: target properties (`size_of(*T)`, endianness) report the target, even though the code runs on the host.
- The build itself is a program in the language, talking to a compiler API (later).
- Compile-time FFI (calling native host code) is supported by the native compiler only (§13). `#foreign` functions cannot be called at compile time otherwise.

## 9. Concurrency: structured, fork-join

```
parallel(sys.threads) for i in 0..len(out) {
    out[i] = f(input[i])                 // f must be pure if input holds references
}

total : f32 = 0
parallel(sys.threads) for x in xs reduce(+) total {
    total += x
}

parallel(pool) for i in 0..len(texts) worker(w, scratch) {
    out[i] = parse(w.alloc, texts[i])    // allocate in the worker's arena
}

parallel(pool) {                         // task block
    sort(lo)
    sort(hi)
}
```

- The thread pool is a capability, passed explicitly. Fork-join with work stealing.
- Loops are split into at most 256 chunks determined by `n` alone, and reductions combine chunk results in chunk order, so results (including float sums) are deterministic regardless of thread count.
- **Frozen shared data (decided, spec §15.2):** everything reachable from the variables a region captures is read-only for the whole statement. Shared values may be read and passed to *inferred-pure* functions (which write only their own locals); they may not reach impure code. The only writes to shared memory are own-slot writes `out[i]` (any element type, when no other capture can reach that element type; otherwise tear-free types only), reductions and atomics. Since no writer and no free exists during the region, torn 16/24-byte references and races between generation checks and frees are impossible — without a borrow checker or `const`.
- **Worker contexts:** `worker(w, scratch)` gives each worker `w.alloc`, an arena in a caller-owned `thread.Scratch`. Memory allocated there outlives the statement and is freed when the caller resets or releases the scratch (a generation bump, so stale use traps).
- **Task blocks:** `parallel(pool) { a(...); b(...) }` runs each statement as a task under the same rules. A task may also get an *exclusive* slice or pointer of plain-data element type, checked disjoint at run time, so it can be mutated by impure code (`sort(lo); sort(hi)`).
- `unsafe` permits arbitrary sharing; atomics are provided in the standard library.
- On Linux the runtime creates threads with `clone` and manages TLS itself (no libc); each worker has its own frame region.
- Long-lived concurrency (threads outliving a statement, channels, messages) is an open question.

## 10. Immediate-mode UI

- Version 1 is zero-dependency: software rasteriser into a shared-memory buffer, Wayland (then X11) wire protocol spoken directly over a Unix socket, built-in TrueType parser/rasteriser.
- Frame model: `ui.begin(sys.ui, alloc)` … widgets … `ui.end()`, with a per-frame arena (reset = generation bump, §3).
- GPU rendering later, as an optional backend (requires dynamic linking against libc and drivers).
- Text: ASCII/Latin first; full shaping later.

## 11. Modules (decided)

- **One directory = one module.** All `.w` files directly in the directory share one namespace.
- **Imports are constants:** `fs :: import "std/fs"`, visible in every file of the module. Paths are `/`-separated `[a-z0-9_]+` segments; the first segment `std` (or a configured package root) selects that package, otherwise the path is relative to the project root. Import cycles are allowed.
- **Default internal; `pub` exports** a module-scope declaration.
- **Struct fields are internal unless `pub`**, independently of the struct. Outside the module, internal fields cannot be read or written, and a struct with internal fields cannot be built with a literal (except the zero value `T.{}`). This gives opaque types and lets modules enforce invariants without methods (e.g. `str.Builder`, containers). Zero values and copies are always allowed, so modules must keep the zero value valid or make the type non-zeroable.
- Enum members and union variants are as visible as their type.

## 11a. Compiler architecture

```
source → lexer → parser → AST → typecheck ⇄ comptime interpreter
                                   ↓
                                   IR ──→ interpreter (comptime)
                                    ├───→ aarch64 codegen → ELF writer
                                    └───→ C emitter (strict C89 output)
```

- One IR, three consumers.
- Whole-program compilation: no object files, no link step. The compiler writes the executable directly.
- First native target: **Linux aarch64**, static, no libc, raw syscalls. Then x86-64; Windows and macOS later.
- C interop: `name :: #foreign "symbol" unsafe fn(...) -> T` declares an external C function (C-compatible types only; called in `unsafe`). On the C target the C toolchain resolves it; native targets use dynamic imports (`.so`). `#export "symbol"` gives a W function a C-ABI entry point (later). C-compatible structs need no annotation: W layout already is C layout. Static `.a`/`.o` linking on native targets is not planned.
- Debug info: DWARF line tables early, full DWARF later.

## 12. Compiler speed

Speed is a design constraint. Targets (to be benchmarked and tracked from the first prototype):

- Debug build of the self-hosted compiler: **under 1 second** on a Raspberry Pi 5.
- Front end (lex + parse + typecheck): on the order of 1M lines/second/core.

### 12.1 Language rules that exist for speed

- LL(1) grammar, no symbol table during parsing (§2).
- No textual includes or headers; modules are parsed once.
- No overloading, no implicit conversions (beyond literal typing and `T → ?T`), no methods: name resolution is a single lookup.
- Function signatures are fully explicit; inference is local to a function body only. Each body typechecks independently once signatures are known.
- Generic instantiations and `#run` results are cached by (function, compile-time arguments).
- Definite initialisation and the must-use rule for errors need no flow analysis.
- No traits/interfaces: constraint checking is just evaluating `requires` once per instantiation.

### 12.2 Implementation rules

- **Data-oriented compiler**: tokens, AST and IR stored in flat arrays referenced by 32-bit indices; interned identifiers; arena allocation per phase; no per-node heap allocation.
- **Parallel by construction**, using the language's own `parallel for`: files lexed/parsed in parallel; bodies typechecked in parallel; codegen per function in parallel; final layout and relocation is a short serial pass.
- **Job-queue type checker** (order-independent declarations + compile-time execution): a declaration whose dependency is not yet resolved suspends and is resumed later, rather than recursing.
- **Two code generation tiers**: a fast single-pass debug codegen straight from IR (no SSA optimisation), and a separate optimising tier for release.
- **Register-based bytecode** for the compile-time interpreter; later, JIT compile-time code with the native backend.
- The ELF writer emits directly into a memory-mapped output file.
- Later: per-function caching of machine code keyed on a hash of its IR and dependencies, for incremental builds.

The stage0 prototype and C output built with a strict C89 compiler (emulated 64-bit integers) are exempt.

## 13. Bootstrap and the C backend

- The prototype compiler (`stage0/`) is written by hand in strict C89 and implements the **v0 subset** (spec §21): lexer, parser, typechecker, IR, IR interpreter, C emitter.
- **The C backend is a general-purpose backend (decided)**, not only a bootstrap device: its output is portable strict C89 source, usable for distribution to platforms without a native backend and for C interop. The self-hosted compiler's own C output is committed as `bootstrap/w.c`.
- `cc bootstrap/w.c -o stage1` → `stage1` builds `stage2` (native) → `stage2` builds `stage3`. `stage2` and `stage3` must be byte-identical (hence deterministic error and type ids).
- Generated C (spec §14.13):
  - W memory is real C memory. W structs, arrays, unions and optionals become C types with the same layout (checked by emitted compile-time size assertions). Checked references are C structs `{unsigned char *addr; gen; hoff}`; headers live in the same `malloc`ed blocks as the memory they cover, so header arithmetic stays inside one C object.
  - 64-bit integers go through a macro layer in a generated prelude: `long long`/`__int64` when the compiler has them (`__STDC_VERSION__`, `__GNUC__` with `__extension__`, `_MSC_VER`, or `-DW_NATIVE_I64`), a two-halves struct emulation otherwise (`-DW_EMULATE_I64` forces it). Strict C89 compilers still build it; normal compilers get fast code.
  - Every implicit check is emitted before the operation it guards (signed overflow, division, shifts, float→int range, bounds, generations), so no C undefined behaviour is reachable from safe W code. Raw memory access goes through `memcpy` (strict-aliasing clean).
  - No `assert.h` (`NDEBUG` would silently drop checks); asserts lower to `if` + runtime panic call.
  - The prelude checks its assumptions (8-bit bytes, two's complement, 64-bit pointers, IEEE floats) at C compile time and byte order at startup.
  - A small strict-C89 runtime in the prelude implements the panic path, frame regions, the heap on `malloc`, and `System` on `stdio.h` (plus a directory-listing hook, POSIX by default). The W standard library reaches it through `#foreign` declarations.
  - parallel loops and task blocks run sequentially (threads in the C backend later).
  - Known limitation: C stack exhaustion is not detected.
- **Constraint on the compiler's own source**: no compile-time FFI. Compile-time code there is pure or uses only `#system.fs`.

## 14. Standard library tiers

- **Core**: allocators (heap, arena, pool, temp, leak-tracking), strings, containers (list, map), generational handles (`std/pool`: `Handle(T)` = 8-byte index + generation, the recommended way to build linked structures), formatting, fs, process, threads, atomics, time, diagnostics (`diag.Sink`).
- **Standard**: JSON, TCP/UDP, HTTP/1.1, deflate, hashing, PNG, fonts, UI, testing.
- **Deferred**: TLS and cryptography (security liability if done badly; conflicts with zero-dependency goal).

## 15. Open questions

- **Pointer size and header placement — decision point: after C-backend benchmarks on pointer-heavy workloads** (e.g. the self-hosted compiler, a tree/graph benchmark, a JSON DOM). Alternatives to today's 16-byte `{addr, gen, hoff}` with in-line headers:
  - *8-byte checked references*: `addr` plus a generation found via a slab/page-derived header (object size class from the page, header at a computable address), with the generation either in the pointer's spare bits (48-bit addresses leave 16) or compared against a per-slot table. Halves pointer size and makes 8-byte pointer stores atomic, at the cost of a more complex allocator contract, arenas with per-page headers, and fewer generation bits (more frequent slot retirement).
  - *Out-of-line header table*: headers live in a separate table indexed from the page, not next to the payload, so data pages of freed objects can be returned to the OS (today I4 keeps them mapped only for the header) and payloads keep their natural alignment.
  Measure: memory footprint, cache misses, check cost, allocator throughput. Until then `std/pool` handles are the recommended space-efficient link representation.
- **Long-lived concurrency.** Only fork-join statements exist. Channels, message passing, or threads that outlive a statement need a model for transferring ownership of data between threads.
- **Thread-safe allocators in regions.** Bodies allocate through worker arenas only; whether a capability can be marked thread-safe (usable from impure code in a region) is open.
- **4 GiB allocation limit** from the 32-bit `hoff`. Could be lifted by counting `hoff` in 8-byte units at the cost of one extra instruction per check.
- **Frame-region cost.** Every invocation with a boxed local pays a header push/pop and the boxed locals live outside the machine stack. Measure; consider escape analysis to keep provably non-escaping `&local` on the stack.
- **Error id stability** across programs (e.g. for persisted data or IPC): currently not stable by design.
- Compiler API surface for build programs.
- **32-bit C hosts.** The `c` target assumes a 64-bit LP64/LLP64 C implementation. A 32-bit ABI variant would need its own layouts (`size_of(*T)` = 12).
- **Foreign memory.** C memory has no allocation headers, so it is reachable only through `rawptr` in unsafe code. A way to wrap a foreign buffer as a checked slice (e.g. a header-carrying "foreign block" allocator) may be wanted for interop-heavy code.
- **Threads entering from C** (`#export` callbacks on foreign threads) need a runtime attach call.
- Format-string type checking: only the argument count is checked at compile time; argument types are formatted dynamically.
- Switch on strings and case ranges (`case 'a'..'z'`), useful for lexers.

## 16. Roadmap

1. Prototype compiler in C89: lexer, parser, type checker, IR (v0 subset, spec §21).
2. IR interpreter (compile-time execution works early; also runs tests).
3. C emitter (strict C89 output).
4. Rewrite the compiler in W; self-host via the C emitter; commit `bootstrap/w.c`.
5. aarch64 backend + ELF writer.
6. Core standard library on raw Linux syscalls.
7. Parallel loops, task blocks, worker contexts, threads, atomics.
8. UI (software renderer, Wayland).

## 17. Decision log

Decisions made while writing `spec.md` (author-directed decisions marked *author*):

1. *author* **Errors are explicit, cheap on success.** `Error` is a 32-bit builtin, `ok` = 0; declared with `Name :: error "message"`; ids by sorted canonical name; must not be ignored (call statements and never-read variables are errors); no payloads — context via an explicit `*diag.Sink`; error-return traces later. Zero is spelled `ok` (not `.none`, since `none` is the optional keyword). 32 bits rather than 64 so that the C89 output compares a native `unsigned long`.
2. *author* **Modules = directories**, imports are `::` constants, `pub` exports, internal-by-default struct fields giving opaque types.
3. **No traits/interfaces.** Generics are `$` parameters, inferred by structural pattern matching (`*List($T)`), typechecked per instantiation; constraints are compile-time `requires` clauses. Runtime polymorphism is structs of function values plus `any` (reference + type id, checked on downcast; see 25). Rationale: no new concepts, no constraint solver, errors at the call site.
4. **Definite initialisation by declaration-site rules**, no flow analysis (v0). Plus the `_` return placeholder with poison values, because `(T, Error)` returns otherwise could not be written for non-zeroable `T` on the error path.
5. **Checked pointer = 16 bytes `{addr, gen, hoff}`**, slice/string = 24, header = 16 `{gen, flags, size}` located at `addr − hoff`; generations 0 static / 1… live / all-ones retired; allocator invariants I1–I5; arenas share one chunk header; one static header for static data; boxed locals in a per-thread frame region with per-invocation frame headers (so `&local` may escape safely); no interior references into union/optional payloads; niches for `?*T` (addr 0) and `?[]T`/`?string` (len all ones).
6. `int` = `i64`, `uint` = `u64` (aliases). All targets 64-bit little-endian.
7. Composite literals use `.{` (`T.{…}`, `.{…}`); deref is `p.*`; loops are `for … in` and `while`; typed constants `X : T : v`; line comments only; `else` must follow `}` on the same line.
8. No module-level variables (they would be ambient state and a data-race hazard). Constants may not contain pointers or slices (except strings).
9. Parameters are immutable and not addressable; arguments are passed by value.
10. Locals may not shadow other locals of the same function; they may shadow module and universe names.
11. `:=` with several names may reuse names declared in the same block (Go rule), so `x, err := …` repeats naturally.
12. Only implicit conversions: literal typing, `T → ?T`, `none`, `_`, and wrapping arguments of a `..any` parameter.
13. Union payloads are inspected with `switch` (copies) or `u.variant` (yields `?P`).
14. `assert` and `audit` are keywords; `panic(…)` is a terminating builtin.
15. `ensures` of `Error`-returning functions apply only on success.
16. ~~The C89 target uses a flat memory model.~~ Superseded by 23.
17. (Revised by 29.) `parallel for` capture rules tightened beyond the original sketch (shared references cannot flow into calls; own-slot writes require tear-free element types) so that no torn reference can be formed; deterministic chunking for reductions.
18. ~~Contract purity via capability-bearing types.~~ Superseded by 22.
19. Writers have `write` (bytes) and `write_str` (string) entries; `str.bytes` was dropped (it would need a read-only slice type).
20. Test blocks may take `(sys: *System)`; the test allocator checks for leaks.
21. *author* **No `const` / read-only reference type**, final.
22. *author-directed* **Inferred purity** for contracts and asserts: purity is computed, never declared; impurity = writing through a reference, calling a function value or `panic`, `unsafe`, `parallel for`, or calling an impure function; cycles resolved optimistically (greatest fixed point); one linear pass over the call graph after typechecking. Contracts call only pure functions.
23. *author* **General C backend** (`--target=c`) emitting strict C89 with real C memory, C-ABI layout (LP64), native 64-bit integers when available and emulation otherwise, all checks emitted as C. Replaces the flat memory model.
24. *author* **Variadic functions [v0]:** `xs: ..T` → `[]T`, caller temporaries for listed arguments, `..s` spread; `..any` for heterogeneous arguments.
25. **`*any` became the value type `any`** (reference + type id). One concept serves capabilities (`data: any`), heterogeneous variadics and the type switch `switch a { case i64(v): … }`. `from_any(T, a)` now takes the pointee type and returns `*T`.
26. Constant-argument `requires` clauses are evaluated at compile time in v0 (cached, with a step cap after which the check stays at runtime), which gives compile-time checking of `fmt.print` argument counts for free.
27. C interop: `#foreign "symbol" unsafe fn(...)` [v0] for external C functions; `#export "symbol" fn …` [later]; C-compatible structs need no layout annotation; `std/c` provides C type aliases.
28. *author* **Optimisation semantics** (spec §7.12–§7.13): observable behaviour = observable effects (calls through function values, `#foreign` calls, parallel-region boundaries) with argument values, plus exit status or trap report. Hidden pass-by-reference and direct result locations are allowed only for temporaries, parameters and non-boxed locals (or pure callees); inlining is always allowed and preserves trap reports. **Traps may move but never across an observable effect, and the first trap in source order is the one reported.** Free reordering of traps across effects was explicitly **rejected**: it would make the backends disagree (breaking cross-backend differential testing) and let overflowed or out-of-bounds values reach output before the trap. The panic path flushes runtime-buffered output first.
29. *author* **Frozen shared data** replaces "shared references cannot be passed to calls" (17): everything a parallel region captures is read-only for the statement, and may be read and passed to inferred-pure functions. Own-slot writes `out[i]` are allowed for any element type when a type-reachability check shows no other capture can reach that element type (otherwise tear-free only).
30. *author* **Worker contexts** `worker(w, scratch)`: each worker allocates in its arena in a caller-owned `thread.Scratch`, which outlives the statement and is reset or released by the caller.
31. *author* **Task blocks** `parallel(pool) { … }`, with exclusive plain-data slice/pointer arguments checked disjoint at run time.
32. New keyword `worker`.
33. *author* **`std/pool`**: `Handle(T)` (u32 index + u32 generation) as the recommended link representation; `mem.tracking` leak-counting allocator; the test System's leak checker as built in stage 0 (sizes and user-code allocation sites).
