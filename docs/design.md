# wlang — Language Design (draft)

Status: draft, decisions recorded as they are made. Working name "W". The precise, implementable rules are in `spec.md`, which is purely normative (every rule carries a stable identifier and every compile error a diagnostic code); this document is informative: goals, rationale, implementation notes and advice moved out of the spec, and the decision log (§17). Where they disagree, `spec.md` wins.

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
- Compile-time and boundary constructs are marked: `$T` (compile-time parameter), `#run`, `#insert`, `#unchecked`, `#system`, `#foreign`, `#export`; and, with code as data (§8a, later), `@m(args)` for a macro invocation, `#quote` and `$( )` for quotes and unquotes, `#tag` and `#lint`. A macro invocation is always marked: no ordinary call ever passes syntax.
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

### 3.3 Implementation notes (moved from the spec)

**Check sequence.** Dereferencing `p: *T` on aarch64 (pointer in `x0` = addr, `x1` = gen | hoff<<32):

```
    lsr  x2, x1, #32        // hoff
    sub  x2, x0, x2         // header
    ldr  w3, [x2]           // header.gen
    cmp  w3, w1             // pointer gen (low 32 bits of x1)
    b.ne .Ltrap_stale
    ldr  …, [x0, #off]
```

Element access does `if (u64)i >= s.len: trap(bounds)` first, then the same generation check. Each trap site is compiled with a static descriptor (kind, location, condition text), so the success path carries no extra cost.

**Frame region (recommended layout).** One contiguous reservation per thread: a header pool followed by a box stack, within 4 GiB in total so that every box is reachable by a 32-bit `hoff` from any header in the pool. A table `slot[d]` maps the boxed-frame depth `d` to a header in the pool. On entry: `d += 1`, the frame's header is `slot[d]`, its current `gen` is the frame's generation, and the frame's boxes are pushed on the box stack. On exit: pop the boxes, `slot[d].gen += 1`; if it reaches `0xFFFF_FFFF` the header is retired and `slot[d]` is replaced by a fresh header from the pool; `d -= 1`. Defaults: 64 MiB box stack, 1 MiB header pool (65 536 headers) — the minimums of spec `limit.rt.frames`.

**Allocator patterns.** Heap and pool allocators place a header immediately before each object (`hoff = 16` for the base pointer), use fixed-size-class slots so header positions never move, and bump `gen` on free. Arenas share one header per chunk (spec `mem.alloc.arena`).

**Purity computation.** Record for each function its local verdict and its list of direct callees while checking its body; then propagate impurity backwards along call edges with a worklist — linear in the size of the call graph (spec §9.8).

**Constant-argument requires.** Evaluations are cached by (function, clause, argument values); `ir.md` §8 describes stage 0's thunks.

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
  - The error code has no payload, but a function may say how it failed: **error details** (spec §10.5, decision 62). `fn parse(s: string) -> (Config, Error(LineDetail))` has a typed *detail* the caller may bind as one more result (`cfg, err, d := parse(s)`), stored only on the error path and only when the caller asked for it; `Error` alone is `Error(NoDetail)`. Each module with a detail type writes a `show`; layers wrap their callee's detail in a union. `diag.Sink` remains for tools that report many diagnostics per call.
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
- A trapping test fails without stopping the run (spec `test.run.isolated`); native targets can do this with child processes, the stage-0 interpreter by resetting its call stack and frame region.

### 7.4 Tests

Built in: `test "name" { ... }` or `test "name" (sys: *System) { ... }` blocks, run by the compiler's test mode. The test `System` has a leak-checking allocator: unfreed allocations fail the test. `requires` clauses can later drive property-based testing (generated inputs filtered by preconditions; `ensures` as the oracle).

## 8. Compile-time execution

- Types are values; generics are functions over compile-time parameters.
- Constant initialisers, type positions and `$` arguments are evaluated at compile time; `#run expr` evaluates anything else at compile time; `#insert` (later) splices a compile-time `code` value (§8a) — it no longer takes a string (decision 63).
- Compile-time code runs in an IR interpreter inside the compiler, **always fully checked**.
- Compile-time code can reach the outside world only through `#system` (later), a `System` provided by the compiler that restricts it (read-only fs inside the package roots; everything else fails with `PermissionDenied`) and records every input as a cache key. No evaluation can observe another (spec `ct.isolated`), so results do not depend on evaluation order; an implementation may still reuse one heap, since addresses are unobservable at compile time. This gives hermetic, cacheable builds.
- Values crossing into the program are materialised in read-only static data: numbers, enums, errors, strings, function values and aggregates of these. Pointers and slices cannot cross (no hidden mutable static data).
- Target vs host: target properties (`size_of(*T)`, endianness) report the target, even though the code runs on the host.
- **Type introspection (spec §13.7, M1).** `type_info(T)` returns a `TypeInfo` union; aggregates are described by counts and read with `field_info(T, i)`, `member_info`, `variant_info`, `param_info`, `result_info`; `offset_of` and `is_c_compatible` are `std/meta` functions over them (decision 73). This is what derive-style macros and table-building `#run` code loop over. It needs **compile-time-only functions** (spec §13.9): a function whose signature mentions `type` or `code` outside `$` parameters, or that calls such a function, may hold them in locals and fields, and is an error only when `main`, a test or an `#export` function needs it at run time. Without this, `type_info` would be unusable (a type function cannot even have a `type` local today). It retires E0424.
- **Build options and static registries (spec §13.10–§13.11, milestone M7, done).** `build_option("instrument")` lets library macros generate per-build code; `static_id(R, key)` gives whole-program, deterministic ids for string keys (zone and counter names), assigned after checking like type ids, with the key table available to the runtime.
- The build itself is a program in the language, talking to a compiler API (later): it will configure packages, targets, build options and project-wide lints (enabling a lint there is the same as a `#lint` in each module it selects). Generated code needs no build-program support: macros and `#insert` cover it, and `#system` reads input files.
- Compile-time FFI (calling native host code) is supported by the native compiler only (§13). `#foreign` functions cannot be called at compile time otherwise.

## 8a. Code as data (spec §24, decisions 63, 75, 76 and 77; expression and statement macros since M2, module-scope macros and tags since M3, lints since M4, the rest later)

The full design, with worked examples and comparisons with Rust, Zig, Jai, Nim and Racket, is `docs/macros-decision.md`; the normative text is spec §24, §6.6, §13.7–§13.11 and §18.10–§18.13.

- **`code` values.** `code` is a compile-time-only universe type: an opaque, immutable handle to a syntax tree owned by the compiler. `std/ast` decodes one level into the plain union `ast.Node` (children are again `code`) and `ast.make` builds one: Zig's `@typeInfo`/`@Type` pair applied to syntax. The node set mirrors the grammar, is normative and versioned (`ast.VERSION`), and is independent of any compiler's internal AST, so w1's 20-byte nodes stay private and the language stays rewritable from the spec. Handles over program text are views of the compiler's flat AST, never copies.
- **Quotes**: `#quote(e)` and `#quote { … }`, with unquotes `$(e)` (a code value, a string as an identifier or literal, a type, or any materialisable value as a typed constant) and list splices `$(..xs)`.
- **Macros are ordinary module-scope functions returning `code`** (or `(code, Error(ast.Failure))` to fail with a location), invoked with **`@m(args)`** (user decision, 2026-12-29). Arguments for `code` parameters are passed as syntax; all others are evaluated at compile time. `@m(args)` is sugar for `#insert m(…)`. Invocations appear in expression, statement and module-scope position, and in statement position may take a **trailing block argument**, `@prof.zone("parse") { … }`. No transform modifies existing code; the only way to "change" code is an expression macro that wraps the syntax handed to it (`@prof.zoned("lex", fn … { … })`), which is local and visible.
- **Hygiene by marks.** Names written in a quote resolve at the macro's definition site (its module scope, plus bindings made by the same expansion) and can never capture or be captured by user names; argument syntax keeps its use-site meaning; the explicit escape is an identifier made from a string (`ast.ident`, `$(s)` in a name position), which means what it would at the invocation. Access rights follow the name's origin, so a macro module's private helpers are usable from its expansions and a derive sees internal fields exactly when invoked in the type's own module.
- **Phasing costs nothing when unused.** Body invocations expand when the checker reaches them, inside the body's job; module-scope invocations are declaration-phase units; only module-scope lookups that *miss* wait for pending expansions. Macros never see types of expressions (they are syntax functions that delegate per-type work to generics); lints see types.
- **Tags** (`#tag e` before a declaration, field, member or variant) are inert compile-time values that macros and lints read through typed queries. Nothing runs because of a tag: derives are explicit declaration macros (`@json.derive(Point, write_point, read_point)`), so generated names are written at the site.
- **Lints** (`#lint e`) are W functions over a read-only typed view of a checked module, run per (lint, module) after a program checked without errors, reporting warnings (errors with `lint.deny` or `--lint=deny`) through `diag.Sink`; their names are canonical error names, so E-codes stay the language's namespace.
- **Determinism and caching.** An expansion is one compile-time evaluation (isolated, deterministic, step-limited); positions and marks are not observable to macros, so an expansion's cache key (macro IR closure, argument syntax without positions, non-code argument values, recorded queries) survives unrelated edits.
- **Bootstrap (user decision).** The full implementation is in w1 only; stage0, frozen since decision 65, does not even parse the new syntax (its conformance runs list those tests as known failures). w1's own sources stay macro-free as long as stage0 must build w1 (the differential bootstrap check, §13).

**Resolutions made while writing the spec** (the decision document predates error details, spec §10.5, and some of its details did not fit the current spec):

1. `@` and `$(`, `#quote`, `#tag` and `#lint` were errors of the v0 rules (E0105, E0108, E0106) until milestone M0 implemented the syntax in w1; `02-lexical/at_sign` moved to E0109 then, and the transitional notes left the spec.
2. Trailing block arguments (needed for `@prof.zone`) are a `SimpleStmt` alternative `ExprList Block` decided by the `{` (no statement continues with `{` today), allowed only when the expression is a single suffix-free invocation (otherwise E0201 at the `{`) and only in statement position; the block is the last argument, for a `code` or `..code` parameter (new E0925). `ast.MacroCall` gained a `block` field.
3. `?type` (and `?code`) are needed by the decision's own examples (`if p := type_info(T).pointer`); `ct.only.opt` permits optionals of compile-time-only types wherever compile-time-only values are permitted.
4. A non-`$` `type` parameter makes a function compile-time-only, so E0424 can no longer arise: the decision said "E0424 stays"; the spec retires it with §13.9 (the identifier `generic.param.type_needs_dollar` keeps its text for v0). Likewise a struct with a `type` field becomes a compile-time-only type instead of E0485. The affected v0 tests change in M1.
5. `#insert` moved from statement starter to `Operand`, so it is accepted in expression position too; `v0.later.syntactic` now says "`#insert` in any position". The old string form keeps its retired identifier `ct.insert.splice`.
6. Errors of §3 found in spliced code (e.g. E0210) are errors of the invocation's unit, not file syntax errors (`diag.report.syntax_first` does not apply).
7. `TypeKind` gains `code_value` (the kind of `code`), and `StaticId` reports `record`. (Since M1 `TypeKind` is retired; `TypeInfo` has the `code_value` variant.)
8. The `Node` set keeps `zone_stmt`/`count_stmt` in `VERSION 1`; removing `#zone`/`#count` (M7) removes them and increments `VERSION` (`code.ast.normative` allows removal for removed constructs).
9. `#count`'s purity requirement survives the move to a macro: `@prof.count` places its amount in a dead `assert`, which enforces E0602–E0604 at the amount and has expected type `int`; names must be comptime-known (E0486 replaces E0530) and non-empty (E0921 replaces E0531).
10. The lint cache key became the observable rule `lint.inputs`; `w expand` and the human-readable expansion chain are informative.
11. The `Parallel` node, left as `{ … }` in the decision, is spelled out; categories for `valid` moved into the library section as `std.ast.categories`.

### 8a.1 Instrumentation moves to `std/prof` (milestone M7, done; decision 79)

Instrumentation is the first language feature to become library code (user decision, 2026-12-29). `#zone` and `#count` are replaced by `@prof.zone("name") { … }` and `@prof.count("name"[, v])`, and **removed from the language** once `std/prof` exists. They are built on small primitives, each of which is something no macro can express:

- a compile-time **build-option query**, `build_option("instrument")` (spec §13.10), so the macro expands to the bare block when instrumentation is off (`instr.off.nothing`, `instr.flag.build` hold by construction);
- a cross-module **static registry**, `static_id(prof.Zone, "parse")` (spec §13.11): whole-program, deterministic ids and a name table the runtime writes into the trace and summary;
- two **runtime intrinsics**, `prof.now()` (an opaque timestamp) and `prof.record(kind, id, at, amount)` (append to the runtime-owned per-thread buffer); not observable, not impure;
- **trap-time flush stays in the runtime**: it pairs begin/end events, closes open zones at a trap and writes the output after the report.

Consequences: the 23-instrumentation tests are rewritten with `@prof.*` (same summaries); stage0, which does not implement macros, then has no instrumentation (its conformance runs list those tests as known failures); E0530/E0531 retire; `fn.pure.instr` covers the intrinsics. `--instrument=functions` stays a driver feature (it needs no source change and must see every function, including inlined ones), as do the sampling profiler and `--profile-compiler`.

## 8b. Language feature or std macro

**The rule.** A feature belongs in the language only if a macro cannot express it, that is, if it

1. changes the type system or the safety rules;
2. defines trap and blame semantics (what traps, where it is reported, whom it blames);
3. needs runtime or whole-program cooperation (layouts, ids, tables built after checking, the panic path, buffers owned by the runtime, the driver);
4. or is needed before macros exist, by the bootstrap or by stage0 (v0).

Everything else is a library macro (or a plain library function, or a generic, when no syntax is involved). When a language feature is mostly expressible, the language keeps only the inexpressible primitive (as for instrumentation: a build-option query, a registry and two intrinsics) and the rest moves to `std`.

**Outcome for the current features.**

| Feature | Outcome | Reason |
|---|---|---|
| `#zone`, `#count` | **std macros** (`std/prof`, M7), removed | expressible on three primitives; the primitives stay (3) |
| `--instrument=functions`, sampling profiler, `--profile-compiler` | language / driver | whole program, no source change (3) |
| `assert`, `audit` | language | trap kind and report, condition text, optimiser facts, audit build mode (2, 3); `@check.eq`/`near`/`contains` build on them in `std/check` |
| `requires`, `ensures`, `old`, purity | language | blame, compile-time checking, inferred purity (1, 2) |
| `panic` | language (builtin) | the panic path (2, 3) |
| `test` blocks, `w test` | language / driver | test runner, isolation, leak checking (3, 4); table tests are a macro (`@tt.cases`, decision §7(e)) |
| `#run`, constants, type functions, generics | language | the compile-time substrate macros run on (1, 4) |
| `#insert`, `#quote`, `code`, `@` | language | the macro substrate itself |
| `#tag`, `#lint` | language | inert data attached to declarations, and a phase after checking (3) |
| `type_info` and accessors, `size_of`, `type_name`, `type_id` | language (builtins) | layouts and ids known only to the compiler (3) |
| `#system` | language | the compile-time capability sandbox (1, 3) |
| `unsafe`, `#unchecked` | language | safety rules (1) |
| `#foreign`, `#export` | language | ABI and linking (3) |
| `parallel`, `reduce`, `worker` | language | frozen-data safety rules, deterministic chunking (1, 3) |
| `defer`, `switch` (exhaustiveness, type switches), `for`, `if`, `while`, labels | language | control flow over every exit path and exhaustiveness are type/flow rules (1), and v0 needs them (4) |
| `switch` on strings (planned) | language | it is a form of `switch` with its duplicate and exhaustiveness rules (1) |
| error details, `Error(D)`, must-use errors | language | type system (1) |
| variadics, `..any`, `any`, type switch | language | type system and calling convention (1, 3) |
| `fmt.print` argument-count check | library (already) | constant-argument `requires`; string interpolation would be a user macro (`@fmtx.print`, decision §7(c)) |
| enum names (`to_string`/`from_string`) | **std macros** (`std/enums`); or a `#run` table from `type_info` | structure of a type |
| equality, hashing (`eq`, `hash`) | **std macros** (`std/derive`) | per-field code |
| JSON encode/decode | **std macro** (`@json.derive`, `#tag json.name`) | per-field code, tags |
| flag sets over an enum | **std macro** (`@flags.derive`) | per-member constants |
| struct-of-arrays | **std macro** (`@soa.derive`) | one slice per field |
| allocation profiling | library (already) | allocators are injected |
| build programs (`build.w`) | language / driver (later) | compiler API (3) |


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

**Why frozen shared data is sound (moved from spec §15.2).** Every write in a region goes to region-local storage (its own frame region and locals), to worker-allocated memory, to its own slot, or to a reduction partial; pure functions write only their own locals. So no 16- or 24-byte reference, string, `any` or union in shared memory is ever written while another thread reads it: **torn references cannot occur**. Freeing requires calling an allocator, which is a call through a function value and therefore impure; shared allocators can reach only pure code; and the worker allocator is an arena that frees nothing until the caller resets it after the statement. So no generation of a frozen header changes during the region: **generation checks never race with frees**. The main thread is blocked in the statement, and there are no global variables. Safe code therefore cannot cause a data race at all; only `unsafe` code may share mutable memory, at its own risk.

## 10. Immediate-mode UI

- **The UI library outputs a command buffer; rendering is separate** (user decision, 2026-12-29). `ui.end()` produces a flat, renderer-independent command list for the frame (plain data in the frame arena: shapes, text runs, clip/scissor and layer commands, image references). A renderer consumes it. The UI library never draws pixels and has no window-system or GPU dependency, so it is testable headless (golden tests compare command buffers) and portable to any renderer: the built-in software rasteriser, a GPU backend, a remote/recording renderer.
- **Rendering is based on signed distance fields** (user decision, 2026-12-29). Primitives (rounded rectangles, circles, lines, strokes, shadows, borders) are described analytically in the command buffer and rendered by evaluating their SDFs per pixel; text uses SDF (or multi-channel SDF) glyph atlases generated from the built-in TrueType rasteriser, so text and shapes scale, rotate and anti-alias uniformly from one coverage function. The same SDF evaluation runs in the software renderer and maps directly to fragment shaders in a later GPU backend.
- Version 1 is zero-dependency: the software SDF renderer draws into a shared-memory buffer, the Wayland (then X11) wire protocol is spoken directly over a Unix socket, and TrueType is parsed and rasterised by a built-in library. The software renderer is a natural `parallel for` workload (tiles of the frame buffer, each tile walking the commands that touch it).
- Frame model: `ui.begin(sys.ui, alloc)` … widgets … `ui.end()` → command buffer → `render(r, cmds)`, with a per-frame arena (reset = generation bump, §3).
- GPU rendering later, as an optional renderer (requires dynamic linking against libc and drivers); it consumes the same command buffer.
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
- **The C backend is a general-purpose backend (decided)**, not only a bootstrap device: its output is portable strict C89 source, usable for distribution to platforms without a native backend and for C interop. The self-hosted compiler's own C output is committed as `bootstrap/w1.c`.
- **The bootstrap chain (milestone 6e, done).** `bootstrap/w1.c` is w1's translation of its own sources (`w1 build --target=c compiler/src`) behind a header with a hash of `compiler/src` and `std`; it contains no date and no path, and w1's output depends on nothing but its input (not the working directory, the spelling of the program path, the location of `std` or the environment other than `W_STD`). `cc -std=c89 bootstrap/w1.c -lm` → w1 → `w1 build --target=c compiler/src` reproduces `bootstrap/w1.c` byte for byte: a fixpoint, checked by `make bootstrap-check` with native 64-bit integers, and with emulated ones and `-DW_NO_POSIX` (C89 library only), at -O2 under `-std=c89 -pedantic-errors -Wall -Wextra -Werror`, and for w1 built by stage0. `make bootstrap-update` regenerates the file (iterating to the fixpoint, so a change to the code generator is picked up), `make check` fails while it is stale. The native backend (milestone 7a) adds a native stage (`make -C compiler self-native`: w1 built natively builds itself identically and writes the same C); the C file stays the portable seed.
- **Role of stage0 after the bootstrap (decided, 6e).** w1, built from `bootstrap/w1.c`, is the primary compiler; nothing needs stage0 to build W. stage0 is kept, maintained and tested as the **reference implementation and second opinion**: the conformance suite runs on both compilers (each on its interpreter and its C target), spec gaps are resolved in both, and stage0 still builds w1 (`compiler/build/w1-stage0`; w1 itself is developed from `bootstrap/w1.c`, decision 65), whose output must equal `bootstrap/w1.c` — a differential test of the two compilers on the largest W program there is. stage0 implements only v0; language features beyond v0 go into w1 (and the spec) first, and stage0 may then reject them, which is acceptable once w1 no longer needs to be buildable by stage0 (it must stay buildable as long as the differential bootstrap check is kept).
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

### 13.1 The `c` target: implementation notes (moved from spec §14.13)

stage0 implements it in `stage0/src/cgen.c` (the translator, from the IR) and `stage0/rt/` (the runtime, embedded into the compiler as text): `w build --target=c [-o out.c] prog` writes one self-contained translation unit; `w build prog` also compiles it with `$CC -std=c89 -O2`. The interpreter is the reference: a built program's output, exit status and trap reports are byte for byte those of `w run` (the conformance suite runs on both, `run.sh` with `W_BACKEND=c`).

- **Layout of the output.** Configuration macros (`W_TEST`, `W_INSTR`, output paths), runtime part 1 (`rt/head.h`: exact-width types, the 64-bit macro layer, reference structs, checked-arithmetic macros, runtime prototypes), the program's types, static data, site/message/type-name tables, function prototypes, the functions, the entry point (`W_ENTRY` or the test table), the float formatter (`src/fltfmt.c`, shared with the compiler) and runtime part 2 (`rt/body.c`: traps, heap, frame region, System, instrumentation, `main`).
- **Types.** W integer types map to `w_i8 … w_u64`, `bool` to `w_bool` (`unsigned char`), floats to `float`/`double`, `rune`, `Error`, `type` to `w_u32`, enums to their backing type, `rawptr` to `void *`, function values to `w_fnptr` (cast to the exact C function type at the call). Checked references are `w_ref {unsigned char *addr; w_u32 gen; w_u32 hoff;}` holding a real C pointer, `w_slice` adds `w_u64 len` (also strings), `w_any` adds `w_u32 tid` and padding. Structs become C structs with the same field order (named `t<id>_<name>`), arrays a struct with one array member `a`, tagged unions `{tag; union {…} p;}`, flag-layout optionals `{v; some}`, niche optionals the type of their payload. Types whose C layout would differ (an over-aligned field, zero-size members, pathological nesting) fall back to a byte array with an alignment member and are accessed with `memcpy`. For every type the emitter writes C89 compile-time checks of its size and of every field offset (`typedef char w_chk_N[cond ? 1 : -1]`), so a layout disagreement fails the C build (`ctarget.layout`).
- **64-bit integers.** All 64-bit operations go through macros (`W_ADDW_S`, `W_LT_U`, `W_CK_ADD_I64(d, a, b)`, `W_KS(k)`, …): *native* (`long`, `__int64` or `__extension__ long long`; overflow checks with `__builtin_*_overflow` on GCC ≥ 5 / Clang, otherwise portable pre-checks) or *emulated* (`-DW_EMULATE_I64`: a union of two `w_u32` halves with `void *`, 8-byte size and alignment, out-of-line `w_e_*` helpers). `#foreign` calls convert at the boundary (`W_TOC64`, `W_OFC_S64`), so C sees `long`/`unsigned long` in both modes. Smaller exact-width types are chosen with `limits.h` tests (`#error` if none).
- **Functions.** One C function per reachable W function (`wf_` + the function's display name, §9.9, with every run of characters other than ASCII letters and digits replaced by one `_` and truncated to 48 characters, plus an `_N` suffix for uniqueness; instantiations included), `static` (external with `--lib`, stage0's codegen-benchmark mode). IR registers are C locals `rN`; blocks are labels (`bN`, emitted only if a `goto` uses them; fall-through where possible); `switch` on ≤32-bit values is a C `switch`. Parameters are passed by value; the first result is the C return value, further results are trailing out-pointers (`T *w_o2`). Traps call `w_trap(site, msg)` and friends, which do not return; sites and messages are indices into constant tables, so a check costs a compare and a cold call.
- **C names.** The output's identifiers are kept apart by prefix, so no W name can collide with the prelude or runtime (stage0 bug 002): W functions `wf_…` (above); W types `t<id>_…`; IR registers `rN` and labels `bN` (function scope); everything else the prelude, runtime and translator define begins with `w_` or `W_` (tables `w_bN`, temporaries `w_tN`, out-parameters `w_oN`, layout checks `w_check_…`), apart from the float formatter's internal `static` names (`big_…`, `flt_…`) and C library names. No prelude, runtime or float-formatter identifier begins with `wf_` (`make check-c-names`, run by `make test-c`). Struct members are W field names (C keywords and all-capital names get a trailing `_`; names that are not C identifiers become `f<index>`). `#foreign` symbols are the user's C names and are emitted as written.
- **Call sites.** A `requires` trap needs the caller's call site (`trap.report.called_from`) and a frame-region trap the call's site: the caller stores the site index in the global `w_cs` before calling such a function (and before every indirect call); the callee saves it at entry. In test builds, user (non-std) functions maintain `w_us`, the innermost user call site, for leak reports.
- **Stack overflow.** Every function that calls compares the address of a local with a stack budget once at entry (`W_PROBE`); a call made while over budget traps `stack overflow` at that call. The POSIX hook raises the soft stack limit to 65 MiB if allowed and uses 64 MiB (§17.3 `limit.rt.calls` is the interpreter's 10 000-frame limit; the spec leaves C stack exhaustion undetected, `ctarget.stack`, so this is best effort).
- **Checks.** Every implicit check precedes its operation: overflow (`W_CK_*`), division and shifts, float→int range (inline range test, `w_fcast` only on the slow path), bounds (unsigned compare), generations (`W_CHKGEN`: the header at `addr − hoff` must hold `gen`), `any` type ids. Header addresses stay inside one C object: heap blocks are one `malloc` each (`[meta 16][header 16][payload]`), the frame region one `malloc`, all static data (string bytes plus the static and poison headers) one C array `w_sd`. Untyped accesses (`std/raw`, the runtime, struct copies of fallback types) use `memcpy`. The C build is warning-free with `gcc -std=c89 -pedantic-errors -Wall -Wextra -Werror` at `-O0 … -O3` in both 64-bit modes, and the conformance suite runs clean under `-fsanitize=address,undefined`.
- **Heap.** Size classes of 16 bytes up to 2 KiB, then powers of two; freed blocks go on a per-class free list and are reused under a bumped generation (the header of a block lives as long as the process, I4); over-aligned blocks are never reused. Messages and leak reports equal the interpreter's.
- **Runtime and System.** Panic path: flush the runtime's stdout/stderr, write the report to stderr, write instrumentation output, close files, `abort()` (status 134); in test builds it `longjmp`s back to the test runner instead. `System` is built on `stdio.h` (`fopen`/`fread`/`fwrite`/`fclose`/`remove`, `getenv`, `time`), with one POSIX hook (`opendir`, `clock_gettime`, `stat`, `getrlimit`; `-DW_NO_POSIX` replaces it by C89 fallbacks). Instrumentation (`--instrument=zones` at build time, `instr.flag.build`) is a port of the interpreter's `instr.c` with the same trace and summary formats.
- **Foreign calls.** `#foreign "lib:sym"` is a direct C call of `sym`; a declaration `extern T sym(…)` is emitted unless the symbol is declared by a C89/POSIX header the output includes. C library functions with struct parameters or results (`div`) are called through a `volatile` function pointer to the W view of their type, whose layout is the C layout (`ffi.ctype.def`).
- **Startup checks.** Sizes, `limits.h` and `float.h` assumptions are checked at C compile time, byte order at program start.
- **Output size and speed** (stage0, Raspberry Pi 5, see `stage0/bench/run_c.sh`): about 8 C lines per W line; generated code at `-O2` is 20–40× faster than the interpreter on the `bench/c` programs.
- **Panic path on native targets.** Write the report with a raw `write` syscall to fd 2, then `SIGABRT` via `tgkill`, falling back to `exit_group(134)`. Native targets recover the `requires` call site from the return address via the line table.

## 15. Open questions

- **Pointer size and header placement — DECIDED 2026-12-29: keep 16-byte references with in-line headers** (decision log 57; the analysis below is kept for the record). Originally a decision point after C-backend benchmarks on pointer-heavy workloads (e.g. the self-hosted compiler, a tree/graph benchmark, a JSON DOM). Alternatives to today's 16-byte `{addr, gen, hoff}` with in-line headers:
  - *8-byte checked references*: `addr` plus a generation found via a slab/page-derived header (object size class from the page, header at a computable address), with the generation either in the pointer's spare bits (48-bit addresses leave 16) or compared against a per-slot table. Halves pointer size and makes 8-byte pointer stores atomic, at the cost of a more complex allocator contract, arenas with per-page headers, and fewer generation bits (more frequent slot retirement).
  - *Out-of-line header table*: headers live in a separate table indexed from the page, not next to the payload, so data pages of freed objects can be returned to the OS (today I4 keeps them mapped only for the header) and payloads keep their natural alignment.
  Measure: memory footprint, cache misses, check cost, allocator throughput. Until then `std/pool` handles are the recommended space-efficient link representation.

  *Measurements (2026-12-29, stage0 C target; Raspberry Pi 5, Cortex-A76 2.4 GHz, gcc 14 -O2; best of 5 runs; peak RSS).* Sources in `stage0/bench/ptrsize/`, run with `sh bench/ptrsize/run.sh build/w` from `stage0/`. Four pointer-heavy programs: `binary_trees` (depth 16, ~15 M nodes allocated and freed), `linked_list` (1 M nodes, 50 traversals), `tree_map` (unbalanced BST, 300 k random inserts, 600 k lookups, 10 traversals), `graph` (200 k nodes with 8 random out-edges each as a slice of references, 20 BFS). "W via C" is the W program through `w build --target=c`; the other columns are hand-written C of the same hot loops (`ptr.c`) with: **16-byte** references `{addr, gen, hoff}` (today's layout: header at `addr - hoff`); **8-byte pow2**: 48-bit address + 16-bit generation in one word, power-of-two size classes S-aligned in 64 KiB pages whose first word holds S, header = `addr & ~(S-1)`, blocks > 32 KiB in a separate region with a page map (one range compare picks the lookup); **8-byte div**: the same with 16-byte-granular size classes, header = `page + (offset / S) * S` via a reciprocal stored in the page; **raw**: unchecked C pointers with `malloc`/`free`, and with the same free-list allocator minus headers. The 16- and 8-byte variants share the allocator design (16-byte header in front of the payload, per-class free lists, generation bumped on free) and the checks (generation on every dereference, bounds on slices, overflow-checked arithmetic).

  | benchmark | W via C | 16-byte | 8-byte pow2 | 8-byte div | raw malloc | raw free list |
  |---|---|---|---|---|---|---|
  | binary_trees | 0.70 s, 21.1 MiB | 0.33 s, 13.0 MiB | 0.36 s, 9.0 MiB | 0.41 s, 9.0 MiB | 0.54 s, 9.0 MiB | 0.18 s, 5.0 MiB |
  | linked_list | 0.36 s, 77.6 MiB | 0.20 s, 46.5 MiB | 0.18 s, 31.5 MiB | 0.21 s, 31.5 MiB | 0.17 s, 31.5 MiB | 0.10 s, 16.5 MiB |
  | tree_map | 0.98 s, 25.1 MiB | 0.80 s, 17.0 MiB | 0.82 s, 17.0 MiB | 0.81 s, 13.0 MiB | 0.72 s, 13.0 MiB | 0.60 s, 9.0 MiB |
  | graph | 1.73 s, 56.1 MiB | 1.48 s, 43.5 MiB | 1.78 s, 41.0 MiB | 2.33 s, 28.5 MiB | 0.89 s, 25.0 MiB | 0.88 s, 22.0 MiB |

  Observations (made before the decision):
  - **Memory.** 8-byte references cut the peak footprint of these programs by 23–35 % (with 16-byte-granular classes; power-of-two classes give back most of it when the block is just over a power of two: `tree_map` 48 → 64 bytes, `graph` edges 80 → 128). The 16-byte header itself is the other big cost: raw C with the same allocator is 1.9–2.8× smaller than 16-byte references, and 1.3–1.9× smaller than 8-byte ones.
  - **Time.** On the latency-bound traversals (`linked_list`, `tree_map`) the size makes little difference (±10 %). The header lookup does: the 16-byte layout's `addr - hoff` usually hits the same cache line as the field being read, while the masked lookup adds a dependent load of the page word (and a multiply for the div variant); on `graph`, whose hot loop dereferences a random reference per edge, 8-byte references are 20 % (pow2) to 57 % (div) slower than 16-byte ones despite the smaller footprint. On allocation-heavy `binary_trees` 8-byte is 9–25 % slower (page carving, class lookup on free). Checked 16-byte references cost 1.3–2.0× raw C with the same allocator design on the traversals and ~1.8× on allocation (header writes, generation bumps).
  - **W via C vs hand-written 16-byte C** (1.2–2.1×) is today's stage0 overhead, not the representation's: allocation through the `Allocator` capability (indirect calls, `mem.new`'s generic path and error results), a 16-byte bookkeeping prefix per heap block in the stage0 runtime (`w_meta`: class, owner, site, sequence — for leak reports and the free lists; this is why "W via C" has the largest RSS), whole-struct loads for field reads in the IR (left to the C compiler to narrow), no hoisting of generation checks out of loops.
  - So: the 8-byte representation buys memory (about a third) and costs check latency on random access; the header placement (in-line vs page-derived) dominates the check cost more than the reference size. A combined option worth measuring next is 8-byte references with an in-line header found from a per-page *offset table* (no division), and generation-check hoisting in the optimiser, which would help both representations.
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
- **Local generics** may not see enclosing block-scope constants (spec `generic.local.scope`). Allowing it would need the enclosing constants as hidden compile-time arguments of the instantiation; revisit if local generics turn out to be useful.
- **Instrumentation details:** a per-thread buffer that fills up (drop, flush to a file, or stop recording?); `#count` of non-integer values (gauges); zone arguments (`#zone "parse", path`) without run-time formatting cost.
- **Sampling profile format:** Chrome JSON's `stackFrames`/`samples` versus pprof; decide when the sampling profiler is implemented.
- **Trap message stability.** Trap messages are now normative (spec §17.3) so that reports compare exactly across backends; changing one is a spec change.

## 16. Roadmap

> The current plan is `docs/roadmap.md`. This section is the earlier plan: items 1–9 record how the project was built, and §16.1 still holds the scope of M5–M7. CL12 retires this section.

1. Prototype compiler in C89: lexer, parser, type checker, IR (v0 subset, spec §21).
2. IR interpreter (compile-time execution works early; also runs tests).
3. C emitter (strict C89 output).
4. Rewrite the compiler in W; self-host via the C emitter; commit `bootstrap/w1.c` (done: milestone 6e).
5. aarch64 backend + ELF writer (milestone 7a: linux-aarch64, `docs/native-aarch64.md`).
6. Core standard library on raw Linux syscalls.
7. Parallel loops, task blocks, worker contexts, threads, atomics.
8. UI (software renderer, Wayland).
9. Code as data — compile-time-only functions, `type_info`, quotes, macros, tags, lints — and instrumentation as library macros (`std/prof`): milestones M0–M7 below (§8a, spec §24). Independent of 5–8; M0 first, then M1, M2; M7 needs only M2.

### 16.1 Code-as-data milestones (M0–M7)

Each milestone is useful on its own and ends with its conformance tests passing on w1. All are w1 work: M0 was planned for stage0 too, but stage0 is frozen (decision 65), so it lists the M0 tests as known failures. Tests follow the conventions of `tests/conformance/README.md` (rule IDs in headers, expected results written from the spec); the new spec sections get directories `24-code/`, `24-macro/` and `24-lint/` (the README's layout list is updated with M0). A test of a feature that one compiler does not implement goes into that compiler's known-failure list, and the 21-v0 E0001 tests of a feature go into w1's list once w1 implements it. Sizes are rough (decision §9).

**M0 — syntax in w1** (done; ~350 lines of W).
- Scope: lexer tokens `@` (E0109) and `$(`, directives `#quote`, `#tag`, `#lint`; parser for every new production of spec §3 (`MacroCall` in operand, statement and top-level position, `ExprList Block` trailing blocks, `Quote`/`QuoteList`/`QuoteItem`, `Unquote` as operand, `Name` and `Str`, list splices in parameter, field, member, variant and `switch` lists, `TagItem` in top-level, field, member and variant lists, `LintDecl`, `#insert` as an operand); shape checks E0222–E0225 and the trailing-block shape (E0201); E0001 at the first [later] construct of each file (`v0.later.report`, simplicity audit D2, which replaced "E0001 at every occurrence"). The spec's transitional notes on `lex.src.stray` and `lex.directive.known` are removed and `@` leaves `lex.src.stray`.
- Tests: `21-v0/later_*` — one per construct (`@m()` in each position, with a trailing block, `#quote` expression and list forms, unquotes inside quotes, `#tag` before a declaration and in field/member/variant lists, `#lint`, `#insert` in expression and statement position), each with E0001 at the first construct and nothing else, plus one file with all of them and the LL(1) cases, and a directory test with one E0001 per file (`$(` with and without `..` in parameter, field, member and variant lists, leading splices in a `switch`, quote lists with `pub`, `test`, `#tag`, `case` and `else` items); `02-lexical`: E0109 for `@ x`, `@1`, `@if`; `02-lexical/at_sign` changes from E0105 to E0109; `03-syntax`: E0222 (`$(` outside a quote), E0223 (nested quote), E0224 (`#tag` at the end of a file, before `test`, before a variable), E0225 (`$(..x)` as an operand), E0201 for `f() { }` and for `switch v { $(c) }`.
- Stays [later]: everything semantic (no expansion, no `code` type).

**M1 — compile-time-only functions and `type_info`** (done, with D3; ~1 000 lines; decision 73).
- Scope: spec §13.9 (`ct.only.*`: compile-time-only types, `?type` in compile-time-only code, the compile-time-only fixpoint on the purity pass's call edges, E0485 at the roots `main`/tests/`#export`, lowering only into the compile-time IR module), §13.7 (`TypeInfo` and its auxiliary types, `type_info`, `field_info`, `member_info`, `variant_info`, `param_info`, `result_info`, `offset_of`); E0424 retired.
- Tests: `13-comptime/type_info_*`: one per `TypeInfo` variant and accessor, `distinct`, `int`/`uint`, function types with details and variadics, `offset_of` and E0453, accessor `requires` traps (E0901), an incomplete type (E0907); compile-time-only functions: `type` locals and fields in a function with a compile-time-only signature, a non-`$` `type` parameter, a helper that loops over `field_info` called from a `#run`, E0486 for a non-comptime `type` in a type position, E0485 when `main` (and a test) calls a compile-time-only function, inference through a helper, E0906 for a materialised compile-time-only function value, `?type` from `type_info(T).pointer`. Changed v0 tests: `05-types/type_no_runtime`, `12-generics/fn_type_param_not_comptime` (now valid, plus an E0485 variant with a call from `main`), `05-types/type_runtime_field` (a struct with a `type` field is compile-time-only; E0485 only when used at run time); `21-v0/expr_type_info_later` into w1's known failures.
- Stays [later]: `code`, everything in §24.

**M2 — code values, expression and statement macros** (done; ~3 900 lines; decision 75).
- Scope: `code` (§24.1, `TypeInfo.code_value`), quotes and unquotes (§24.2), `std/ast` (§18.10, §24.3: `node`, `make`, `valid`, lists, names, values, `format`, `source`, `text`, `join`, `parse_*`, `with_pos`, `Failure`), `#insert` and `@` in expression and statement position including trailing blocks (§24.4), hygiene (§24.5: marks, use-site/quote/fresh contexts, access rights), synthetic files for spliced code, the location rule (§24.7, `trap.loc.generated`, the `condition:` line), E0911, E0920–E0922, E0924, E0925, E0990, E0991; `std/check` (`@check.eq`, `near`, `contains`).
- Tests: `24-code/`: quote evaluation order; every row of the unquote table (code, string in each position, type, integer, float, enum, `Error`, function values), E0924, a `requires` trap for a wrong category (E0901); list splices; `code` constants; `code` at run time (E0485); `$c: code` (E0813); `node(make(n)) == n` for every variant; the program-text mapping of every production through `ast.format` golden lines; the canonical-text rules (spacing, parentheses by precedence, escapes); `ast.source` exactness (comments and line breaks inside); `parse_*` errors and offsets; `ast.equal`; `push`/`concat`; `ast.VERSION`. `24-macro/`: categories in expression and statement position, absent results, E0922; callee rules E0920; arity E0460/E0461; spread E0481; non-comptime argument E0486; failure E0921 at an argument and at the invocation; hygiene (no capture in either direction, definition-site private access, E0314 for a literal field name vs `$(name)` in the same module, `ast.ident` capture, `ast.fresh`, two expansions in one block); trailing blocks (E0925; `break`/`return` inside the block); locations (trap at the invocation, at argument syntax, through `with_pos`; canonical `condition:`; `called from`); limits E0990, E0991, E0902 inside a macro; the same output under any `--jobs`. `18-library/check_*` for `std/check`.
- Stays [later]: module-scope invocations, tags, lints, caching across builds.
- Not yet done (open items of M2): the `--jobs` independence test (w1 has no parallel checking yet), `ast.Parallel` decoding (it decodes as absent until parallel statements exist). Generic macros were done with M3.

**M3 — declaration macros and tags** (done except `@json.derive`; ~1 300 lines, about 800 in the compiler and 500 in std; decision 76).
- Scope: module-scope invocations and `InsertDecl` as declaration-phase units, waiting lookups (`macro.phase.lookup`), hidden declarations (`NAME@K`, E0923), generated tests; `#tag` (§6.6, E0912), tag queries, `ast.doc` (`lex.comment.doc`), `ast.decl_of`; the standard macros of §18.13 other than `std/check` (`std/enums`, `std/derive`, `@json.derive`, `@flags.derive`, `@soa.derive`). `#system` in macro arguments arrives with the compile-time `System` (§13.4), which is a separate [later] item.
- Tests: `24-macro/`: a forward reference to a generated name, a waiting `m.X` from another module, a self-cycle and a mutual cycle (E0907 at the first invocation), duplicate generated names (E0302 at the invocation), generated test order and names (E0004), expansion per instantiation in a generic body, hidden declarations (invisible: E0301; not `pub`: E0923; `NAME@K` in a trap report), nested-expansion contexts. `06-declarations/tag_*`: forms, several tags on one item, E0912, values through `type_tag`/`field_tag`/`member_tag`/`variant_tag`, `ast.doc` (blank line breaks the run, tags in between, fields). `18-library/` tests of each standard macro (generated code behaviour, failures at the invocation).
- Stays [later]: lints, cross-build caching; `@json.derive` (with `std/json`, which does not exist yet).

**M4 — lints** (done; ~1 000 lines, about 650 in the compiler and 350 in std; decision 77).
- Scope: `#lint`, `std/lint` (§18.11) as a view over the checker's annotations, warnings and `lint.deny`, `diag.lint.format`, `diag.lint.status`, `diag.code.one`'s lint names, `--lint=on|off|deny`, memoisation within a build, parallel lint jobs; the standard lints `lint.discarded_errors` and `lint.documented`; `_` valid anywhere in code (`code.ast.valid`, closing M3's known gap).
- Tests: `24-lint/`: `--diag-format=codes` lines with lint names; a warning leaves exit status 0 and the program runs; `lint.deny` and `--lint=deny` give exit status 1 and no output; `--lint=off`; a lint that traps (E0901 at the `#lint` operand); no lint runs when the program has errors; sorting and deduplication together with E-codes; the same lint enabled twice; each view query (`expr_type`, `denoted`, `target`, `callee`, tags, `doc`, `is_pure`, `expansion`); reads of other modules; `20-driver`: `--lint` usage errors; `18-library/lint_*` for the standard lints; `24-macro/blank_operand`.
- Stays [later]: project-wide lint policy in the build program.
- Not done (open items of M4): parallel lint jobs (w1 checks and evaluates sequentially; lint runs are isolated, so they can run in parallel once compile-time evaluation can); the type of an unnamed result in a decoded `fn_expr` is a synthetic node, so `denoted` answers `false` for it.

**M5 — speed and tooling** (~900 lines).
- Scope: the cross-build cache for expansions and lint runs (shared with `#run`'s, §13.5), `--profile-compiler` zones and counters for expansions and lints (`instr.compiler.profile`), `--profile-compiler-summary` (`instr.compiler.summary`), `w expand` (informative), `--instrument-only`.
- Tests: `23-instrumentation`: `--profile-compiler-summary` lines (`expand`, `lint`) for a fixed program; `--instrument-only` summaries; `20-driver` usage errors for the new flags.
- Stays [later]: JIT compilation of compile-time code.

**M6 — bootstrap.** Once stage0 no longer has to build w1 (the differential bootstrap check is retired, design §13), w1's own sources may use macros: a derived AST dumper, generated keyword tables, `@prof.zone` for the compiler's self-profiling. No new conformance tests; `bootstrap/w1.c` is regenerated.

**M7 — instrumentation in `std/prof`** (done; decision 79).
- Scope: `build_option` (§13.10, E0913); static registries (§13.11: `StaticId`, `static_id`, `static_key`, `static_count`, `static_at`, ids assigned after checking, the key tables in the executable; E0905 and E0906 cases); the intrinsics `prof.now` and `prof.record` and the runtime's pairing of events, trap-time closing and output by key (§23.9); `std/prof` (`@prof.zone` with a trailing block, `@prof.count`, `@prof.zoned`). Then the removal (user decision): `#zone`, `#count`, `ZoneStmt`, `CountStmt`, E0530, E0531, `ast.Zone`/`ast.Count` (`ast.VERSION` 2) leave the spec and both compilers (`#zone` becomes E0106), and `fn.pure.instr` names only the intrinsics.
- Tests: `23-instrumentation` rewritten with `@prof.*` and the same summaries (`summary`, `off`, `trap_closes_zones`, `under_test`, `zone_paths`, `count_value_trap`, `ok_zone_names`, `summary_unwritable`); name errors (E0486 for a runtime name, E0921 for an empty name and for two amounts); E0602 for an impure amount; `@prof.zoned` (contracts outside the zone, E0921 for a non-literal); `13-comptime/build_option_*` (each value under the flags, E0913); `13-comptime/registry_*` (byte-wise order, `static_key`, `static_count`/`static_at` at run time, E0905 at compile time, E0906 for a materialised id); the old `23-instrumentation/count_name_empty` and `zone_name_runtime` and the `#zone` purity tests are retired or rewritten. stage0 lists the rewritten tests as known failures (it has no macros and therefore no instrumentation after M7).
- Stays [later]: `--instrument=functions`, the sampling profiler, allocation profiling (§23.4–23.7); zone arguments (§15).

## 17. Decision log

Decisions made while writing `spec.md` (author-directed decisions marked *author*):

1. *author* **Errors are explicit, cheap on success.** `Error` is a 32-bit builtin, `ok` = 0; declared with `Name :: error "message"`; ids by sorted canonical name; must not be ignored (call statements and never-read variables are errors); no payloads — context via an explicit `*diag.Sink` (superseded by decision 62: typed error details); error-return traces later. Zero is spelled `ok` (not `.none`, since `none` is the optional keyword). 32 bits rather than 64 so that the C89 output compares a native `unsigned long`.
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
34. *author* **Normative spec, rewritable from spec + regression data.** `spec.md` holds only what every implementation must do; rationale, advice and stage-0 notes live here and in `ir.md`. A short conformance definition (spec §0.2).
35. **Stable rule IDs** `[area.topic.rule]` (≥ 2 components, regex in spec §0.3) on every normative rule; `tools/rule_ids.sh` lists them.
36. **Diagnostic codes** `E` + 4 digits by area (Appendix C), each with a primary location; messages are not normative. `--diag-format=codes` prints sorted, deduplicated `path:line:col: CODE` lines. Reporting: first error per checking unit; nothing for units that fail only because of an erroneous dependency; only syntax errors (first per file) if any file fails to parse.
37. **Implementation limits** are stated as minimums with a code (spec §0.5): syntax and type nesting 256, instantiation nesting 100, compile-time steps ≥ 10⁹ by default, heap 1 GiB, constant-argument clauses 10⁵ steps, 10 000 nested calls, 64 MiB / 65 536 boxed frames; integer literals are at most 2⁶⁴ − 1.
38. **Exact trap reports and test output** are normative (spec §17.2–17.3, §19): messages per kind, locations per kind, the float format; generation numbers and resource-trap messages are implementation-defined. The `called from` line of a `requires` report is mandatory on every backend (the `c` target passes the call site). A backtrace may follow under `  backtrace:` and is not observable.
39. **Comptime-known is specified precisely** and every comptime-known expression is folded, so e.g. `cast(u8, 300)` or `A[5]` on a constant array is a compile error even in dead code; `assert`/`panic` are never folded.
40. **Local generics** see only universe, module scope and their own names; referring to an enclosing block-scope name (even its own name) is an error rather than silently resolving to a module-scope name.
41. **Compile-time heap**: the spec states only the observable property (`ct.isolated`), not "a fresh heap per evaluation".
42. *author* **Instrumentation** (spec §23): `#zone`/`#count` [v0] write to runtime-owned per-thread buffers, not an observable effect, no impurity; `--instrument=off|zones|functions`, Chrome-trace output and a deterministic summary; sampling profiler with mandatory frame pointers on native targets, function instrumentation, compiler self-profiling and a profiling allocator [later]. (`#zone`/`#count` were replaced by `std/prof` macros and removed: decision 63, milestone M7, decision 79.)
43. Canonical type names and function display names specified (spec §5.20, §9.9), including block-scope and anonymous types (`main.main.Node`, `main.<struct a.w:12:8>`) and literals (`main.f.fn@3:9`).
44. Single-file programs: a `.w` file given to the driver is a root module of its own; display paths are relative to the project directory.
45. `std/list` and `std/map` APIs are part of the spec (§18.7–18.8); `diag.collector_free` added to §18.4.
46. Small gap fixes found while tagging: empty error messages, `distinct type`, constants of `rawptr` type, types of 2⁶² bytes or more, repeated loop labels, more than one `else` in a switch and `$` value parameters of non-materialisable types are errors; untyped literal arithmetic is evaluated in the target type (intermediate overflow is an error); string `==` generation-checks both operands when their lengths are equal and non-zero.
47. **No exact float constants** (w1 gap G16): a FLOAT literal is correctly rounded once, directly to the float type it takes (an `f32` literal is not rounded via `f64`), and untyped float arithmetic is ordinary IEEE arithmetic in that type. Arbitrary-precision constants (Go's model) were rejected: they make constant folding differ from run-time evaluation and need a bignum rational evaluator in every implementation. A literal that rounds to an infinity is E0440; underflow is not an error. Both compilers convert with exact bignum arithmetic (stage0 `src/fltparse.c`, w1 `std/rt/flt`), not the host's `strtod`.
48. **Mixed untyped literal expressions** (G15, G17): the class is the largest literal class (CHAR < INT < FLOAT) and gives the default type, but an expected type is taken only if every literal may take it; FLOAT mixed with CHAR is an error. `~` joins `-` as an untyped operator; the operands of a shift never type each other.
49. **Checking order of a call** (G24) is specified because it decides which error a unit reports first: the call's own argument-independent conditions (E0459/E0464, E0603, E0904, E0701) precede the arguments. `requires audit` clauses are never evaluated at compile time (G19), and constant-argument clauses are evaluated by compile-time execution, calls included (G20).
50. **The import path `main` is reserved** for the root module (G22), whose canonical path it is; the alternative of renaming the root module would have changed every canonical name and trap report.
51. **C names on the `c` target** (stage0 bug 002): W functions are `wf_…`, a prefix reserved from the prelude and runtime (checked by `make check-c-names`), instead of `w_…`, which they shared with the runtime; see §13.1.
52. **Canonical form of compile-time arguments** (G30): every materialisable value has one canonical spelling in instantiation names (spec `type.name.ct_value`), close to W literal syntax: runes and strings as escaped literals (`'x'`, `"a\n"`, control bytes `\xHH`), `Type.member`, `Type.variant(payload)`, `[2]i64.{1, 2}`, `main.S.{a = 1, b = true}` (named fields, zero values written out), functions by display name. stage0's `U+0078` for runes and w1's positional struct fields were dropped; the type prefix on aggregates keeps names unambiguous when values nest.
53. **Only types a type function creates are named after it** (G32, `generic.typefn.created`): a structural or pre-existing result keeps its own name, and `F($T)` patterns match only types `F` created; a wrapper type function `D(T) = C(T)` is transparent.
54. **E0907 is reported at the first evaluation of the cycle in source order** (G34, `ct.cycle.report`), like E0309 at the first declaration, so the reported location does not depend on which unit the checker happens to start from; the location of the evaluated expression is that of E0901 (`#run` → its operand).
55. **Operands before operators** (`expr.op.order`): when an operand and the operator applied to it are both in error (`-(255 + 1)` in `u8`), the operand's error is the unit's first; both compilers already did this.
56. **Implementation latitude made explicit** (G28, G29, G31, G33): what a compile-time step is (`limit.ct.step_count`: at least one per call and loop iteration, at most one per executed operation), the frame header pool size (ir.md §7.1, bounded below by `limit.rt.frames`), `#foreign` calls under an interpreting `w run` (`build.driver.run_foreign`), and the compile-time heap (`limit.ct.heap_what`: E0903 is unreachable in v0); no other trap kinds (`trap.kinds.only`).
57. **Checked references stay 16 bytes** `{addr, gen: u32, hoff: u32}` with the header in line at `addr - hoff` (user decision, 2026-12-29, after the §15 measurements). 8-byte references save about a third of the memory of pointer-heavy programs but are 20–57 % slower on random access because of the page-derived header lookup, and they complicate the allocator contract. Memory-dense link structures use `std/pool` `Handle(T)` (8 bytes); backends hoist and drop dominated generation checks. Revisit only with a design that keeps the header lookup in the same cache line (e.g. a per-page offset table).
58. **`w build` without `--target`** (G35, `build.driver.target_default`): `--target=c` is the one v0 target every implementation has and it only writes C; building an executable is offered where the implementation can run a C compiler (stage0) and is a usage error where it cannot (w1, whose `System` cannot start processes). Making `--target` mandatory everywhere was rejected: it would remove stage0's convenience for nothing observable.
59. **`min`/`max` of floats return an operand** (G36, `builtin.minmax.float`): NaN wins (the first NaN if both), `-0.0 < 0.0`, otherwise the IEEE order. This is IEEE 754-2019 `minimum`/`maximum` except that the NaN is the operand itself rather than an unspecified quiet NaN, so the result is deterministic to the bit and the operation commutative up to NaN payloads (which matters for `reduce` clauses, `par.reduce.rules`, whose chunking may change the operand order). The former behaviour (`a < b ? a : b`) was neither commutative nor consistent between stage0's folding and its run time. **f32 float format** (G37, `trap.format.float.exact`): reading candidates back via `f64` changes the result for exactly one `f32` value (`0x15ae43fe`, found by an exhaustive search over the midpoints between adjacent `f32` values), so the rule requires direct rounding to `f32` and independence from the host C library (whose `%e` and `strtod` C89 does not require to be correctly rounded); both C runtimes format exactly with integer bignums, so every host gives the same text.
60. **Bootstrap from committed C** (milestone 6e): `bootstrap/w1.c` (6.3 MB, 174k lines) is the fully checked translation of w1 by itself — no reduced variant, since every check is part of W's semantics and the file is also the regression baseline of the C backend. Its freshness is enforced by `make check` and its fixpoint property by `make bootstrap-check`; stage0 remains the reference implementation (§13).
61. **The first native target is linux-aarch64 with its own encoder and ELF writer** (milestone 7a, `docs/native-aarch64.md`): `w1 build --target=linux-aarch64` goes IR → A64 machine code → one static ELF executable with no libc, assembler or linker. The runtime is W (`std/rt`, loaded only for this target, its unsafe helpers reached through a few intrinsics: syscalls, thread pointer, frame pointer, `ctx_save`/`ctx_restore`), not C or hand-written assembly, so the whole toolchain stays W. The internal calling convention is AAPCS64-like but ours (aggregates up to 24 bytes in registers, so references and slices travel in two or three X registers; integers always normalised to 64 bits); x29 is always a frame pointer, which gives a failed `requires` its `called from` line, the stack-overflow check its site and the frame region and leak reports their owners via a call table indexed by return address. `#foreign` is rejected on this target in v0 (`mem.target.native_foreign`): dynamic imports need an ELF interpreter and the C ABI at the boundary, which is later work. Code generation is deliberately simple (each instruction through scratch registers, linear-scan allocation of scalars, a few local combinations: compare+branch, immediates, reference+access, repeated bounds checks); a real optimiser (SSA, check hoisting across loops) is later work.
62. **Error details** (spec §10.5, user decisions 2026-12-29): the last result of a function may be `Error(D)`; `D` is a zeroable *detail type*, part of the function type, and plain `Error` means `NoDetail` (an empty `std/core` struct, aliased in the universe like `System`). A caller binds N results, or N+1 to receive the detail too; `return e, d` evaluates `d` only when `e != ok` (after `e`, before defers); `return f()` forwards an identical detail (either side `NoDetail`: zero; otherwise E0512, so a detail cannot be lost silently). The detail is not part of the results: the ABI passes a hidden trailing pointer to the caller's slot (0 when the caller did not ask), only for detail types with a size, so plain `Error` functions are unchanged and success costs nothing (`docs/ir.md` §4.7: call flags `detail`/`fwd`, `dstore`; `docs/native-aarch64.md` §3). This replaces `*diag.Sink` as the idiom for "how did it fail": a sink is untyped, allocates or formats eagerly, and must be threaded through every signature; a detail is typed, inspectable (`switch d.cause`), and composes by wrapping (§22.12). `diag.Sink` stays for many reports per call; a generic `diag.Trail` of formatted context strings was considered and not shipped (user decision): typed details plus a `show` per module are the idiom. Refinements made while implementing, against the design note: (a) `fs.show` does not print `(os error N)`: `FsDetail.os` is implementation-defined (the interpreters have none, the C runtimes report `errno`, the native runtime the Linux error number), and `show` output appears in §22 and conformance outputs, which must not depend on the backend; `os` stays in the detail for programs that want it. (b) The error-return trace rule (`err.detail.trace`) is in §10.4 (`[later]`), not §10.5, so §10.5 holds only testable v0 rules. (c) `fs.read_all` reports a failed allocation and a short read as `.read`, and `fs.write_all` a failed `close` as `.close` after a successful write (spec `std.fs.detail`). (d) The w1 loader binds the details: `w1: cannot read std/x/x.w: open: not found`, and a module directory that cannot be listed for a reason other than not existing is now an error instead of "no module" (E0319).
63. **Code as data** (spec §24, §6.6, §13.7–§13.11, §18.10–§18.13; design record `docs/macros-decision.md`; user decisions 2026-12-29): syntactic, hygienic, explicitly invoked macros over a normative syntax tree, plus inert tags and user lints over a read-only typed view (§8a). `code` is a compile-time-only universe type of opaque, immutable tree handles, decoded one level at a time into the plain W union `ast.Node`; quasi-quotes `#quote(e)` / `#quote { … }` with unquotes `$(e)` and list splices `$(..e)`; a macro is an ordinary module-scope function returning `code` (or `(code, Error(ast.Failure))`), invoked with **`@m(args)`** (user decision; `#insert m(…)` everywhere was rejected as too verbose and as making quoting depend on an ordinary-looking call), with `code` parameters receiving syntax and the rest evaluated at compile time, and with a trailing block argument in statement position; `#insert` of a string is replaced by `#insert` of `code`; hygiene by marks with identifiers-from-strings as the explicit escape; demand-driven phasing in which only module-scope lookups that miss wait; compile-time-only functions so that compile-time code can hold `type` and `code` values (retiring E0424); `type_info` specified. **Implementation (user decision):** w1 only; stage0 parses the syntax and reports E0001 (M0), and w1's sources stay macro-free while stage0 must build w1. **Instrumentation moves to `std/prof`** (user decision): `@prof.zone("n") { … }` and `@prof.count` on a build-option query, static registries and two runtime intrinsics, with trap-time flushing kept in the runtime; **`#zone` and `#count` are removed** once `std/prof` exists (M7). The rule for what stays in the language is §8b. Rejected alternatives (token-stream macros, string splicing, unmarked calls, `#name(args)`, typed quotes, rewriting attribute macros and Jai's message loop, `inline for`, exposing the compiler's AST, full Racket scope sets, external lint plugins, Go-style facts, new E-codes for lints) are argued in the design record §8. Milestones M0–M7: §16.1. Spec resolutions of the design record's gaps: §8a.
64. **Standard library plan** (design record `docs/std-plan.md`; user decisions 2026-12-29): std grows in tiers (Tier 0 = the v0 modules, kept usable by stage0; Tier 1 general-purpose modules; Tier 2 net, threads, images, fonts, UI, audio; Tier 3 TLS) and milestones S0–S10, written in W throughout (each OS backend once: raw syscalls on native, `#foreign` POSIX on the C target; math in W so results are bit-identical on every backend), under the conventions to be codified in `std/STYLE.md`: a function allocates only if it takes an `*Allocator`, no std function takes `*System`, no external input can make a decoder trap (enforced by fuzzing), one `Detail` and `show` per module with shared error codes in `core`, iterator structs with a `next` function, and derives that expand to calls of public plain functions. User decisions: an own TLS 1.3 client in Tier 3 (until then `http://` plus a `Transport` hook for C-interop TLS); an immutable `bytes` type (L12); only Tier 0 is normative in spec §18, Tier 1+ is documented by generated references and known-answer tests; the HTTP server ships single-threaded first, and the long-lived concurrency model is decided as a language question before it is needed. The record's language gaps L1–L15 are open items for the spec.
65. **Simplicity audit and cleanup plan** (the first simplicity audit, user decisions 2026-12-29; its milestones CL0–CL5 are done and the audit is in git history). Standing goal: the language and its implementation are as simple as is reasonable, and unnecessary complexity is removed when there is an opportunity. The audit found the spec in good shape and the complexity mostly in the implementation: runtime behaviour (traps, float text, heap, `Fs`, test runner, instrumentation output) written five times, the backends duplicating program-wide passes, and leftovers of the staged milestones. Internal cleanups and refactors (milestones CL0–CL5: one runtime written in W with thin platform shims, shared backend passes, development builds of w1 from `bootstrap/w1.c`) proceed without further approval. User-approved semantic and spec changes: D1 specify the `Fs` error mapping for failed opens (stage0 and w1 disagree today); D2 simplify the E0001 rules for unimplemented features; D3 after M1, fold `TypeKind`, `offset_of` and `is_c_compatible` into `type_info`/std; D8 a way for `Fs.open` to create executable files. Not adopted: D4 (`min`/`max`/`abs`/`*_checked` stay builtins: they take the expected type and fold at compile time), D6 (merging diagnostic codes: low value). D7 (one ordering principle for a unit's first error) is to be investigated and proposed. **D5, stage0:** frozen now (bug fixes only; new features are implemented in w1 only, as for macros); it stops being a build dependency (w1 is developed from `bootstrap/w1.c`), stays an optional differential tester while it is close to the spec, and is deleted once it lags too far behind.
66. **`Fs` errors and executable outputs** (simplicity audit D1, D8). D1: one mapping for every runtime (spec `core.fs.errors`): a failed member reports the first matching condition of a table (`InvalidArgument`, `NotFound`, `NotDirectory`, `IsDirectory`, `PermissionDenied`, `OutOfMemory`, otherwise `IoFailure`), and on POSIX the errno mapping is part of the table, so stage0, the w1 hosts, both C runtimes and `std/rt` agree. D8: `OpenMode.write_executable` (`core.fs.executable`) creates or truncates like `write_create` and then adds an execute bit for each read bit of the file's mode; the driver writes native executables with it, so the `chmod` steps are gone from the tests, docs and tour. Rejected: a separate `Fs.chmod` member (a general permission API is more than v0 needs, and a capability member added later would be optional anyway, `core.cap.optional`).
67. **Only selected tests are checked** (std-plan L5, `test.decl.selected`): the test declarations of modules a build does not select are parsed (syntax errors are still reported) but not checked, so std's tests cost nothing in ordinary builds. w1 decides this once, when declaring a module, instead of filtering in each backend (the filters in `driver`, `cgen` and `native` are gone). stage0 is frozen and still checks every test (a known failure).
68. **`std/bits` and `std/math` are W code** (std-plan L1, `std.bits.api`, `std.math.api`, `std.math.exact`): generic `clz`/`ctz`/`popcount`/`rotl`/`rotr`/`bswap` over unsigned types, and `floor`/`ceil`/`trunc`/`round`/`round_even`/`copysign`/`sqrt`/`fma` with exact IEEE results (no libm; `fma` by a 128-bit integer algorithm). This deliberately departs from the plan's "compiler intrinsics" for now: W code gives bit-identical results on every backend (including both interpreters and stage0) with no compiler work, and was checked against glibc on 10⁶ inputs per function. Lowering them to single A64 instructions is a later optimisation that must not change a bit.
69. **Capabilities grow through optional members** (std-plan L4, L9, `core.cap.optional`, `core.alloc.resize`): a member added after a capability's first version has type `?fn(…)`, so capability literals that omit it stay valid and callers test it. The first is `Allocator.resize` (in place only; `false` means "not possible"); the arena implements it for the last block of its current chunk and `mem.grow` tries it before copying. The hand-built allocator capabilities of the five runtimes grew from 40 to 48 bytes; the niche layout of `?fn` makes their zero `none`.
70. **Per-target code is selected by a comptime-known `if`** (std-plan L2, L3; `ct.build.target`, `stmt.if.static`, `std.raw.syscall`). The target is one more build option, `build_option("target")` (`"c"`, `"linux-aarch64"`, `"interp"`), instead of a new `target()` builtin with its own enum: build options already exist (`ct.build.option`), and strings compare at compile time. A comptime-known `if` lowers only its selected branch, and only that branch is reachable, so a `raw.syscall` or `#foreign` in the other branch does not trip `mem.target.native_foreign`; both branches are still checked. `raw.syscall` is now a declared `std/raw` function (a native intrinsic, a trap elsewhere), and `std/rt` uses it instead of its own stub. Rejected: build tags in file names (a loader rule, invisible at the use site).
71. **`bytes`** (std-plan L12, Q2; spec §5.22 `[later]`, implemented in w1): an immutable byte view with string's representation and checks but no UTF-8 invariant, revisiting decision 19 deliberately. In w1 it is a predeclared type of kind `string`, so layout, materialisation, equality and the zero value are shared, and only three places look at the difference: slicing has no boundary check, `for` yields `u8`, and conversions. Conversions are `cast` rows, not library functions (`expr.conv.bytes`): `string → bytes` is free, a comptime-known `[N]u8` becomes static data (the embedding mechanism: `cast(bytes, #run f())`), `bytes ↔ []u8` is unsafe because of aliasing, and `bytes → string` does not exist (it needs validation, which belongs in `std/str`). `TypeKind` gains `bytes_value`. std cannot use `bytes` while stage0 must compile std; the planned byte-slice module becomes `std/bin`, since a module-scope `bytes` import would collide with the universe type (`decl.unique.universe`). Embedding a file directly (`#run` with `#system.fs`) waits for compile-time capabilities.
72. **The remaining std-plan gaps are specified** (L6–L8, L10, L11, L13–L15): own chunks of a captured slice in a parallel loop (`par.shared.own_chunk`, `[later]`); streams keep plain `Error` and their sources keep the last detail (`core.stream.error`); long-lived concurrency is a later language question (`par.longlived`); optimisations never add branches on data (`opt.ct.branchfree`, `[later]`, with `std/crypto/ct`); doc comments are a v0 lexical rule (`lex.comment.doc`); `switch` on strings stays `[later]` (S5); format argument types stay unchecked for `%` (`std.fmt.write_any`); the thread pool is `core.ThreadPool`, re-exported as `thread.Pool` (`std.thread.pool`).
73. **M1: compile-time-only functions and `type_info`, with D3** (spec §13.7, §13.9, §18.4 `std.meta.api`). A function is compile-time-only when it is a type function, its signature has a compile-time-only type outside `$` parameters, or (least fixed point on the purity pass's call edges) it calls one outside compile-time positions; E0485 only where run-time code needs one (`main`, tests). Choices made while implementing: (1) a function literal is a type function only if its single result is `type` *and* all its parameters are `$`; with a non-`$` parameter it is an ordinary compile-time-only function (not memoized, and its parameters cannot be used in type expressions, E0486), which retires E0423 along with E0424 and E0404 (`?type` is just a compile-time-only type); before, a type function with a non-`$` parameter crashed w1. (2) D3 adopted in full: `TypeKind`/`type_kind` are retired (`type_info(T).integer != none`, or a `switch` on `type_info(T)`), and `offset_of`, `is_c_compatible` and `field_index` are W code in the new module `std/meta`, so `offset_of` on a missing field is a `requires` violation (E0901 at compile time) rather than E0453. (3) The `distinct` variant is named `distinct_type` (`distinct` is a keyword). (4) With comptime-known arguments the checker validates an accessor's kind and index (E0444) and the type's completeness (E0907) and then evaluates the call by compile-time execution; with arguments that are not comptime-known (inside compile-time-only functions) the call lowers to an intrinsic of the compile-time IR module, which traps (`requires`) on a violation and reports an incomplete type as E0907. (5) Values of compile-time-only types have a 4-byte `type` and target layouts otherwise (implementation-defined, `ct.only.types`). Known gap: E0906 is checked for function values materialised directly, not for compile-time-only function values nested in materialised aggregates.
74. **S0: std conventions, shared errors, the generated reference** (std-plan §4 S0; spec §18.3 `core.errors.shared`, §18.4 `std.cap.unsupported`). `std/STYLE.md` condenses std-plan §2 and lists the places where today's modules depart from it. `std/core` gains the shared codes `End UnexpectedEof InvalidData LimitExceeded ChecksumMismatch Timeout WouldBlock ConnectionRefused ConnectionReset Closed`; `fs`, `io` and `time`/`proc` get `unsupported(data)` capabilities (`io.unsupported_reader`/`unsupported_writer`) for fakes to start from, and `fs` the missing `size` and `remove` wrappers and the re-exports of the `core.fs.errors` codes. `str.builder_free` and `diag.collector_free` are renamed `builder_release` and `collector_release` **without aliases**: nothing outside the repository depends on std yet, and an alias would be one more name to document and later remove. The reference `docs/std` is generated by `tools/stddoc`, a W program run by w1 that implements `lex.comment.doc` on a line scanner (bracket depth, literals, comments) rather than importing the compiler's lexer, so it stays a small, independent tool; `make std-docs-fresh` (in `check`) keeps the committed pages exact and fails on an undocumented `pub` declaration, and `make std-test` runs the std tests on the interpreter and both targets. Choices made while implementing: (1) examples are not `<m>/examples_test.w` as the plan said but a module `<m>/examples` of tests, because a module cannot import itself (`mod.import.self`), so in-module examples could not be written as users write them (`str.builder(…)`); the generator shows the declarations between an example and the one before it, so a helper type or fake member is shown too. (2) A run of `pub` declarations with no blank line and no doc of their own (re-exported errors, `c`'s type aliases, `raw`'s flags) is one reference entry under the first one's doc. (3) Unit tests moved out of the module files into `<m>_test.w`. (4) Allocators get no `unsupported`: a failing allocator is `testing.failing` (S2), and an allocator's only error is `OutOfMemory`.
75. **M2: code values and macros in expressions and statements** (spec §24, §18.10, §18.13). Choices made while implementing: (1) **One code store per build** (`compiler/src/syn`): handles index entries that are either views of a file's AST (macro arguments, no copy) or nodes of the store's own tree (quotes, `ast.make`, parsed text); lists hold nodes, so a list given as an item stands for its items (`ast.list`, `push`, `concat`, `children`), which is now the spec's rule. (2) **Splicing appends** the result's nodes to the invoking file's AST; tokens of program text keep their position, synthetic tokens get the position of the invocation or of `with_pos` (`macro.loc.rule` therefore needs no per-node chain at check time), and the checker's annotation arrays grow with the AST. An expansion is recorded by (file, node, instantiation), so a generic body expands once per instantiation (`macro.splice.once`), and checking and lowering find the root through that registry. (3) **Hygiene by interned aliases**: a quote-context or fresh identifier is spliced as an alias of its name tagged with its context and mark (`intern.alias`), so scopes, `decl.shadow.local` and `macro.hyg.unique` need no change: different contexts are different names. A lookup that misses an alias falls back to the module scope of the quote's module (`macro.hyg.resolve`); field, member and variant names are not aliased. (4) The std/ast functions the compiler implements have W stubs whose bodies are lowered as one `ir.Intrin.code` operation on their parameters; only the generic `ast.value` is an intrinsic at its call site. So clauses, function values and constant-argument `requires` all call the same functions, and their contracts are ordinary W. (5) A failing macro is detected in the thunk that calls it (the `fail` operation records the error and the `Failure`'s `at`). (6) Small spec changes: `ast.len` is `ast.count` (`len` is predeclared); `Parallel.worker` is `worker_clause` (`worker` is a keyword); `Value` has an internal field; the canonical text has no spaces around the `..` of slices and ranges and before the `(` of `fn`/`assert`, and parenthesises a unary or binary base of a suffix; a string unquoted on the left of `:=` is a name; `@check.ne` and `@check.table` join `std/check`.
76. **M3: module-scope macros and tags** (spec §24.4–§24.6, §6.6, §18.10, §18.13). Choices made while implementing: (1) **An invocation is a declaration-phase unit**: each module-scope `@m(…)` or `#insert` is a symbol of its own, resolved like a constant, so ordering and cycles reuse the checker's resolution stack; its items are inserted into the file's item list right after it and declared on the spot (constants, tests sorted by location, further invocations). (2) **Waiting lookups**: a module-scope (or `m.X`) lookup that misses while the module has unexpanded invocations expands them, in order, before giving up; only a miss that only an expansion already in progress could satisfy is a cycle, reported as E0907 at the first invocation of the cycle (once), and misses in a module whose expansion failed are silent (no E0301 cascade). (3) **Hidden declarations are aliases**: a name from a quote's context keeps M2's alias, which program text cannot spell, so no new scope kind is needed; `K` in `NAME@K` counts, per module, the expansions that declare at least one hidden name, in expansion order (deterministic because expansion order is). (4) Generated declarations are never `pub` unless the macro writes `pub` with a use-site name; the standard macros do not, so their names are private to the invoking module. (5) **Tags** are evaluated when their item's declaration is resolved and stored in one list of (key, which, index, value) keyed by the declaring symbol for a declaration and by the nominal type for fields, members and variants; a query returns the first tag whose type is exactly the requested one. `ast.decl_of` of an instance of a type function is the type function's declaration. (6) `@m($T, …)`: a macro may have `$` parameters, instantiated per distinct compile-time argument tuple like any generic function (open item of M2). (7) The standard macros return `(code, Error(ast.Failure))` and have named errors (`enums.NotAnEnum`, `derive.Unsupported`, `flags.NotAnEnum`, `flags.TooManyMembers`, `soa.NotAStruct`); `@derive.hash` combines with an FNV-style `derive.combine`, which is `pub` so users can extend it. (8) `@json.derive` stays [later] until `std/json` exists. Known gap (closed by decision 77): `ast.valid` rejected `_` outside binding positions, so a quote could not write `return _, err`.
77. **M4: lints** (spec §24.8, §18.11, §0.4). Choices made while implementing: (1) **A lint run is one compile-time call** of `std/lint`'s private `run_lint(l, m)`, which builds the `View` (the module's items as a `[]code` of views) and a `diag.Sink` whose `report` calls a compiler intrinsic; the view's queries are `std/lint` stubs replaced by code-store intrinsics, like `std/ast`'s, answered from the checker's per-file annotations, which survive checking. So the lint, its allocations and its traps are ordinary compile-time evaluation (`ct.isolated`, E0901 at the `#lint` operand), and the allocator is the evaluation's heap. (2) **`decls` is a `[]code`**, not a code list: a list built by the view would have to be a copy, and copies lose their annotations. For the same reason a code list whose items include views keeps them as handles (a list of handles in the store), so `ast.children` of program text stays program text. (3) Renamed from the design draft: `type_of` is `expr_type` (`type_of` is a builtin, E0303) and `Target.none` is `Target.absent` (`none` is a keyword). (4) **Generic bodies are syntax only**: their annotations are discarded after instantiation, so `expr_type`, `denoted`, `target` and `callee` answer `false`/absent there; the spec says so rather than requiring per-instantiation views. (5) **Memoisation is per distinct `(module, Lint)`**: `#lint` operands with equal values (compared by their canonical text) run once, and a report that is both a warning and an error at the same place is one line, the error (`diag.format.order` dedups by place and name). (6) Code without a position (synthetic) is located at the `#lint` operand, so every report has a location. (7) The human format is `PATH:LINE:COL: warning[NAME]: msg` (or `error[NAME]`), with the source line. (8) The standard lints live in `std/lint` itself (`discarded_errors`, `documented`), not in a separate module: they are short, need no other import, and show users how to write one. (9) **`_` is an ordinary name in code** (`code.ast.valid`): whether `_` may stand somewhere is decided when the spliced code is checked, as for program text; `std/soa` now writes `return _, err`. (10) `ast.Parallel` decoding stays absent: parallel statements are still E0001, so nothing can produce one.
78. **S1: text and bytes** (std-plan §4 S1; spec §18.4 `std.str.detail`, `std.str.parse`, `std.str.parse_float`, `std.str.iter`, `std.fmt.wrappers`, `std.io.read_full`, `std.io.read_all`; §18.8 `std.map.keys`, `std.map.order`, `std.map.hashes`). Choices made while implementing, most of them unifications: (1) **One detail per module**: `str.Utf8Detail` becomes `str.Detail { offset }`, shared by UTF-8 validation and number parsing (the plan's separate `NumDetail` is not needed), with one `show(w, err, d)`; every new module with a detail follows the same shape. (2) **`parse_float` is exact by reuse**: it validates the syntax and hands the literal to `std/rt/flt`'s conversion, the same code that converts FLOAT literals in w1, so a parsed number and the same literal have the same bits by construction (the rule says so). (3) **The format string stays option-free**: `fmt` gains wrapper values (`hex`, `hex_width`, `hex_bytes`, `pad`, `fixed`, `quoted`, `custom`) that `write_any` recognises, instead of width and precision syntax in `%`; one `pad` with a signed width replaces left and right variants; `fixed` is exact (big-integer arithmetic, ties to even), not a rounding of the shortest form. `sprint` allocates; `str.builder_writer` replaces fmt's private builder writer and gives every `Writer` user a string sink. (4) **Fewer buffer types**: the plan's `io.Buffer` is `list.List(u8)` with `io.list_writer` and `list.take`, and `io.BytesReader` reads a slice; `limit_reader` is dropped since `read_all` takes a limit. (5) **Map ops bundles**: `Map(K, V, $ops: KeyOps(K))` with `INT`, `U64`, `STRING` and a per-map seed passed to every hash; the map binds `hash :: ops.hash` locally, which makes the calls direct, so `get`/`has` stay pure. `@derive.hash` declares a seeded `fn(seed, v)`, so a derived pair is a `KeyOps` as it stands. `Set` is not added: `Map(K, bool)` serves. (6) **Generic orders are compile-time parameters**: `sort.sort(xs, $less)` and `pqueue.Queue(T, $less)` call `less` directly; `sort_stable` is in place (SymMerge), so it needs no allocator. (7) **Tier 1 and stage0**: modules that need `bytes` (`bin`, `hash`, `encoding/hex`, `encoding/base64`) are w1-only; `bufio`, `path`, `sort`, `pqueue`, `encoding/utf16`, `unicode` and `testing` stay v0 so Tier 0's tests can use `testing` (an early part of S2: `failing` allocator, `faulty_reader`). (8) **Unicode tables are committed and small**: `tools/unicode_tables.py` derives them from Python's `unicodedata` (Unicode 15.1.0, recorded as `unicode.VERSION`): one table of property ranges (letter, digit, space, XID_Start, XID_Continue) and two of case-mapping runs, about 3 400 words, searched by binary search; only what std needs. (9) **Small known-answer vectors live in the tests** (`std/STYLE.md` §12). Not done: `sort_dyn`, streaming xxHash64 and SipHash, `path.rel`, more Unicode categories and widths.
79. **M7: instrumentation in `std/prof`** (spec §13.10, §13.11, §18.12, §23.9). `#zone`, `#count`, their grammar, E0530/E0531 and `ast.Zone`/`ast.Count` are gone (`ast.VERSION` 2; `#zone` is E0106); stage0, frozen, keeps its own implementation for its own suite and lists the rewritten tests as known failures. Choices made while implementing: (1) **`StaticId` is a `std/core` struct** with an internal `u32`, aliased in the universe like `NoDetail`, rather than a new kind of predeclared type: zeroable, 4 bytes and a `record` for `type_info` for free; `==`/`!=` are allowed on it alone among structs. (2) **Ids are numbered after checking** in (registry type, key bytes) order, so a registry's ids are consecutive: `static_id` and `static_count` lower to constants and `static_at` to a bounds check and an addition; the key table is one span table in the executable (`INFO_KEYS`), which the runtime uses to name events. At compile time an id is its registry entry + 1 (never materialised, E0906), and `static_count`/`static_at` trap with E0905 like `type_id`. (3) **`static_at` traps `bounds`** instead of a `requires` violation: a builtin has no callee to blame, and the call is an index into the key table. (4) **`prof.now`/`prof.record` are W stubs whose bodies call themselves**; direct calls lower to the intrinsics `prof_now`/`prof_record` (nothing without `--instrument=zones` or at compile time), so function values work and no call is added when instrumentation is on. The old IR ops `zone_begin`/`zone_end`/`count` are gone; the runtimes pair `.begin`/`.end` events and total by id, and the outputs are byte-identical to before for equivalent programs (the rewritten `23-instrumentation` tests keep their summaries). (5) **`@prof.zone` nests the user's block** (`{ record(.begin…); defer record(.end…); { B } }`) instead of splicing its statements: the same scoping, defers and termination, with no decomposition of `B`. `@prof.count` with an amount always splices a dead `if false { assert(is_amount(v)) }`, which checks the type and purity in every build, and evaluates `v` only in the record call. `TooManyAmounts` joins `EmptyName` and `NotLiteral`. (6) **A constant whose value is an invocation that expands to a function literal declares that function** (`half :: @prof.zoned("half", fn …)` is `main.half`, as `fn.name.display` says), so the checker expands such an invocation before deciding what the constant is. (7) `build_option("instrument")` reports `"functions"` for `--instrument=functions` and `"off"` for `w check`. (8) For one bootstrap round `std/rt` keeps no-op `zone_begin`/`zone_end`/`count`, which the committed `bootstrap/w1.c` of before M7 requires of the runtime it compiles; they go once the bootstrap is regenerated.
