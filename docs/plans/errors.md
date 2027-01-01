> **Plan (approved 2027-01-01).** The user approved the recommendation of
> §8 and these answers to the decisions of §9:
> 1. `else return` and `else return .v`;
> 2. the error trace in every build, with `--error-trace=off`;
> 3. the last 32 records, with origin markers, **dropped when their error
>    is handled** (amended 2027-01-01; replaces "never cleared" and the
>    trace reset; the mechanism is `docs/plans/error-trace.md`);
> 4. trace contents (sites, codes, order) normative and tested, the printed
>    form not;
> 5. a type's tags may mention the type (typed formatters);
> 6. everything in one new module, `std/errors`, the trace included (not
>    `std/diag`);
> 7. `errors.Cause(D)` replaces the `inner: Error` convention;
> 8. `errors.List(D)` now;
> 9. no `here()` builtin for now.
>
> Logging (§10, added after approval) is part of the plan. API names in
> the sketches are provisional. Milestones: `docs/roadmap.md` (ER1–ER3).
> **The trace (Q1, ER3) is planned in `docs/plans/error-trace.md`**, the
> final design with the user's decisions of 2027-01-01 (§3 here points to
> it). That design also refines ER1's API: see §10 and the note in §8.2.
> **Retire:** each milestone moves what it implements into the spec, the
> design.md decision log, `std/STYLE.md`, the std reference and the
> tutorial, and deletes the matching sections here; the file is deleted
> when ER3 is done.

# W errors, round two: origin, many errors, showing, causes, terse propagation

Status: approved (see the note above). Two prototypes, not kept in the
repo, checked §4.2 and §4.3 against w1: a detail formatter found through a
tag (runs today) and its typed version (rejected today with E0309).

The five questions:

1. If I keep propagating an error, how do I know where it came from?
2. What if there are several errors to return?
3. How do I "show" an error when a module declares several detail types?
4. How do I return a new error without losing the original one?
5. A terse propagation syntax that at least records where the error came from.

They share one answer, summarised in §8:

```
   Q1 where         Q4 why / cause          Q2 how many       Q3 show       Q5 terse
   ----------       --------------          -----------       -------       --------
   error-return     typed detail with a     errors.List(D):   errors.show:  `else return`
   trace: a per-    cause field             caller-owned      one generic   `else return .v`
   task ring of     errors.Cause(D)         storage           name, picks
   (site, code)     (no allocation)                           the formatter
                                                              at compile time
        \_______________ all four are fixed-size plain data ______________/
                      (no hidden allocation, sendable across threads)
```

## 1. Current state

### 1.1 What W has today (rule ids)

- `Error` is a 32-bit code, `ok` = 0 (`type.error.repr`, `err.model.value`).
  No payload, no implicit propagation, no `try` (`err.model.value`, design
  decision 1).
- Errors cannot be dropped silently (`stmt.error.ignored_call`,
  `stmt.error.unread_var`).
- **Details** (§10.5, decision 62): the last result may be `Error(D)`
  (`err.detail.form`), D zeroable (`err.detail.type`), received only when
  the caller binds N+1 results (`err.detail.bind`), evaluated only on
  failure (`err.detail.eval`), forwarded by `return f()` only when detail
  types agree or one is `NoDetail` (`err.detail.forward`, E0512). The ABI
  passes a hidden pointer to the caller's slot, so success costs nothing.
- **The `else` clause** (§8.12, E1): `x := f() else err, d { … }`
  (`stmt.else.error`, `stmt.else.leaves`, `stmt.else.scope`).
- **Placeholder results**: `return _, err` gives the poison/zero value for
  the other results (`fn.placeholder.where`, `fn.placeholder.trap`); the
  other results of a failed call are "unspecified but valid"
  (`err.use.other_results`).
- **Error-return traces** are specified but `[later]` and unimplemented
  (`err.trace.buffer`, `err.detail.trace`): per thread, 32 entries, a
  return of a declared constant *clears* the buffer.
- **Idioms** (the note after `err.detail.unobservable`, tutorial
  ch. 7 "Layers"): pass the code up unchanged and wrap the detail in a union
  variant per step; a layer that maps to its own code keeps the original as
  `inner: Error`; each module exports `show(w, err, d)`; a detail is a fixed
  value ("a variable-depth chain keeps the innermost location plus a depth,
  or a fixed-size array").
- **Many reports**: `diag.Sink` (`report(err, loc, msg)`), untyped strings
  (§10.3 note, §18.4).
- **Formatting**: `fmt.write_any` prints an `Error` as `error_name(e)`; a
  detail is not formattable (`<main.LineDetail>`); aggregate formatting of
  structs/unions is approved for CL11 but not yet done.
- **Traps**: `called from` only for `requires` (`trap.report.called_from`);
  CL11 adds it for traps located in std (`docs/tech-debt.md` TD-S17).

How much code propagated when this plan was written (just after E1): in
`compiler/src`, `std`, `tests` and the tutorial there were about 233
`if err != ok {` sites (94 of them the one-line
`if err != ok { return _, err }`), and 25 `else` clauses, 6 of which were
pure forwards (`else err { return _, err }`,
`else err, d { return _, err, .x(d) }`).

### 1.2 Q1, origin: today

```
read_conf :: fn(f: *Fs, a: *Allocator, p: string) -> ([]u8, Error(fs.Detail)) {
    return fs.read_all(f, a, p)              // forwards NotFound and its detail
}
load :: fn(sys: *System) -> (Config, Error(fs.Detail)) {
    data := read_conf(sys.fs, sys.alloc, "app.ini") else err, d { return _, err, d }
    …
}
```

`main` sees `NotFound` and, if it asked, `fs.Detail.{ op = .open, path =
"app.ini" }`. That says *what* failed, and a well-designed detail says *which
operation*, but nothing records the source location of the origin or the
path `fs.read_all → read_conf → load`. The trace rule that would is
`[later]`. **Falls short**: no location at all; the planned trace clears on
every constant return, which loses the cause as soon as a layer maps the
error to its own code (Q4). **Cost today**: zero.

### 1.3 Q2, several errors: today

Three ways, none typed and variable-length together:

- `diag.Sink` (untyped: a message string and a `Loc`; allocation is the
  collector's),
- a fixed array inside the detail, `Detail :: struct { n: int; first: [8]Item }`
  (typed, no allocation, but the caller's detail slot holds all 8 and the
  rest are lost),
- return the first and stop (what every std function does).

### 1.4 Q3, showing: today

Every module with a detail has `pub show :: fn(w: *Writer, err: Error, d:
Detail) -> Error` (decision 78: "one detail per module"). W has no
overloading, so a second detail type in the same module needs a second name.
std already has the case and handles it inconsistently: `std/ast` has
`ParseDetail` and `Failure` and no `show` for either; `std/core` has
`FsDetail` and `ProcDetail`, shown by `fs.show` and `proc.show` in two other
modules; `std/time` re-exports `str.Detail` and wraps `str.show`. Generic
code (a test helper, a task group, a logger) cannot show an arbitrary
`(err, d)` at all: it has to be handed a `show` function value of the right
type. **Falls short**: no single name, no generic formatting.

### 1.5 Q4, a new error keeping the original: today

```
pub ConfigUnreadable :: error "cannot read the configuration"
pub Detail :: struct { pub path: string; pub inner: Error; pub fs: fs.Detail }

load :: fn(sys: *System, p: string) -> (Config, Error(Detail)) {
    data := fs.read_all(sys.fs, sys.alloc, p) else err, d {
        return _, ConfigUnreadable, .{ path = p, inner = err, fs = d }
    }
    …
}
```

This already keeps everything, typed, with no allocation: the cause is a
value nested inside the detail, and the nesting depth is fixed by the types.
**Falls short**: (a) there is no convention for "the cause", so no generic
code can ask "is `NotFound` anywhere in this?" (Go's `errors.Is`) or "give me
the `fs.Detail` inside" (`errors.As`); (b) each module's `show` must print
the inner levels itself; (c) the planned trace clears at
`return …, ConfigUnreadable`, so the trace of the `NotFound` is gone.

### 1.6 Q5, terse propagation: landed (ER2)

`x := f() else return` and `else return .v` are in the language (spec
§8.12 `stmt.else.return`, `stmt.else.return_variant`; design.md
decision 84). §7 records what is left of the question.

## 2. Prior art, briefly

| Language | Origin (Q1) | Many (Q2) | Show (Q3) | Cause (Q4) | Terse (Q5) | Cost |
|---|---|---|---|---|---|---|
| **Zig** | error return trace: every `return error.X` and `try` records its address in a fixed array (default 32) in Debug/ReleaseSafe; traces of handled errors are popped at `catch` (0.12) | no; "diagnostics" out-parameter pattern | `@errorName` only | none: error sets carry no payload, a new error loses the old one | `try f()` (prefix, expression level) | success: 0 on `try` (a branch already needed); error: a few stores; the trace pointer is a hidden parameter; ~0 binary cost in ReleaseFast (off) |
| **Rust** | none by default; `anyhow`/`eyre` capture a `Backtrace` on creation (costly: stack walk + symbolisation, gated by `RUST_BACKTRACE`) | collect `Vec<E>` by hand | `Display` trait per type | `source()` chain; `anyhow::Context` wraps (allocates a box per layer) | postfix `?` with `From` conversion | typed `Result`: 0 on success; `Box<dyn Error>`/anyhow: an allocation per error and per context layer |
| **Go** | none (stack only in panics; `pkg/errors` captured stacks) | `errors.Join` (allocates a slice) | `Error() string` method | `%w` wrapping, `Unwrap`, `errors.Is`/`As` walk the chain at run time | none (`if err != nil`) | every `fmt.Errorf` allocates; interfaces |
| **Swift** | none | by hand | `CustomStringConvertible` | `underlyingError` by convention | `try` marks the call; `throws(E)` typed throws (5.10/6) | typed throws: no allocation; untyped `any Error` boxes |
| **C++** | `std::stacktrace` by hand | by hand | by hand | nested exceptions; `std::expected` has none | none for `expected` (monadic `and_then`) | `expected`: value, no allocation |
| **Odin** | `#caller_location` default arguments | by hand | `fmt` with type info | by hand (union of errors) | **`or_return`**: `x := f() or_return`; `or_else`, `or_break` | 0; named results keep their values |
| **Hare** | none | by hand | `strerror` per module | tagged unions of error types | postfix `?` (propagate), `!` (assert) | 0 |
| **Roc** | none | by hand | `Inspect` | open tag unions accumulate the callees' errors in the inferred type | `try` / `?` | 0 |

Lessons for W: (1) Zig's trace is the cheapest answer to Q1 and needs no
payload; its flaw is noise from handled errors, which Zig fixed by popping
at `catch`. (2) Everyone who answers Q4 generically (Rust, Go) pays with
allocation and dynamic dispatch, because their chains have variable depth;
W's typed nested details have fixed depth and need neither. (3) Odin's
`or_return` is the closest precedent for a statement-level terse form that
keeps every exit visible.

## 3. Question 1: where did the error come from?

### 3.1 Option 1A: the error-return trace (chosen; planned in `error-trace.md`)

Chosen with decisions 2–4 and the amendment that records are dropped when
their error is handled. The design went through seven rounds, each with a
semantics and a cost review; `docs/plans/error-trace.md` is the result
and the plan ER3 implements: its spec text (§10.4, one sentence in
§8.12), cost table, lowering per backend, steps, tests and gate. This
section's earlier sketch (a per-task ring, "origin if the operand is a
constant", records dropped by comparing stack pointers at successful
returns, `diag.trace`, about 6 instructions per error return, per-site
`@prof` error counts) is superseded there in every point:

- a per-thread **stack** of 32 records (272 bytes); a handler **holds**
  its error's record, and a new error first cuts the stack down to the
  held record, so handled errors are dropped with no work on any success
  path (a stack-pointer compare would have been neither free nor
  deterministic);
- which record belongs to which error is decided statically from the
  source (kinds `origin`, `during`, `propagate`, `spawn`); nothing is
  compared at run time;
- `errors.trace(buf)` and `errors.write_trace(w)` in `std/errors` read the
  held error's trace; `log.trace(lg, lv)` logs it;
- the success path pays one test per forwarding return on native and in
  the interpreter (two at one that runs defers), nothing else; C costs
  are informational;
- `std/rt` failures collapse to one origin at the capability member
  (`std/core.Fs.open`), and the per-site `@prof` counts are dropped
  (`[later]` if wanted).

Decisions taken on 2027-01-01 (`error-trace.md` header): A′ (an earlier
test whose block calls nothing and returns no error keeps the trace), the
limit B (an error that reaches a `return` other than straight from its
call starts a new trace there), C-1 (`log.failed` plus `log.trace`), D-b
(every forwarding return tests once), E-b (a second test at forwarding
returns with defers).

### 3.2 Option 1B: an origin location in the detail, by hand

A builtin `here() -> diag.Loc` (the location of its own call, comptime
known, static) that the originating function puts in its detail:
`return _, BadLine, .{ at = here(), line = n }`. It is explicit and works
in every build, and the location travels with the value across tasks and
lists. But it is one location, not the path, it costs 24+ bytes in every
detail that has one, and it is manual at every origin. Worth adding later
as a small builtin (`Loc` is useful for loggers too), not as the answer.

### 3.3 Option 1C: the origin site inside the `Error` value

Make `Error` 64 bits: the code plus the origin's site id, with `==` and
`switch` comparing only the code. Every error value then carries its
origin wherever it goes: into a detail's cause, a list, another thread. It
costs a wider `Error` in every struct and register pair, it changes
`type.error.repr` and decision 1 (32 bits "so that the C89 output compares a
native `unsigned long`"), and C89 needs a struct or the 64-bit macros.
Rejected for now: the trace gives the same information for the propagation
path, and 1B gives it for stored values where needed.

### 3.4 Option 1D: a backtrace at the origin

On native the frame-pointer walk through the call table (`std/rt/trap.w`)
could capture the stack at each origin. But its cost is O(depth) for every
`End` and `WouldBlock`, the C target has no call table (only `w_us`), and it
shows the stack at creation, not the path the error took. Rejected as the
default. It could be a debugger feature (`break error` already shows the
stack).

## 4. Question 3: showing a detail, any detail

(Before Q2 and Q4, because both reuse it.)

### 4.1 Option 3A: a naming convention only

`show` for `Detail`, `show_x` for `XDetail` (`ast.show_parse`,
`ast.show_failure`). No language or std machinery. It does nothing for
generic code.

### 4.2 Option 3B: `errors.show`, a generic formatter found at compile time (recommended)

One generic function for every detail type in every module:

```
errors :: import "std/errors"

_ = errors.show(sys.stderr, err, d)        // d: any detail type
```

```
pub show :: fn(w: *Writer, err: Error, d: $D) -> Error
```

It picks, **at compile time**, per instantiation:

1. the formatter the detail type declares with a tag
   (`#tag errors.shown_by(show_line)`), called directly;
2. otherwise, `NoDetail`: `error_message(err)`;
3. otherwise, `error_message(err)` followed by the detail in aggregate form
   (CL11's struct/union formatting): `malformed line (line = 3, col = 1)`;

and then, for Q4, it prints each cause (§6) on its own line.

The modules keep their `show` functions, and the tag just names them:

```
#tag errors.shown_by(show)
pub Detail :: core.FsDetail
```

The cost is zero at run time: a direct call chosen by `ast.type_tag` when
the function is instantiated. Verified on today's w1: the prototype
runs and prints `line 3: malformed line`.

### 4.3 The one snag: tags cannot mention their own type

A typed tag, `#tag errors.shown_by(LineDetail, show_line)` with
`show_line: fn(w, err, d: LineDetail) -> Error`, is rejected today: E0309
"the definition of 'LineDetail' depends on itself" (the typed prototype),
because a tag is evaluated as part of its declaration's unit
(`decl.tag.value`). Two ways out:

- **(i) untyped formatter**, works today: the tag holds
  `fn(w: *Writer, err: Error, d: any) -> Error`, and the formatter starts with
  `x := from_any(LineDetail, d)`. It is safe (a mismatch traps `any type`)
  but untidy, and every module's `show` needs an `any` twin.
- **(ii) a spec change (recommended)**: evaluate a type declaration's tags
  after the type is complete, so that a tag may mention the type it
  describes. That is one sentence in `decl.tag.value`, plus a check of the
  cycle rules (`macro.phase.cycle`). Then `#tag errors.shown_by(Detail, show)`
  is typed and the existing `show` functions are used as they are.

Also worth knowing: in a generic function, `if ast.type_tag(D, T) == none
{ … } else { unwrap(…) }` does not compile for an untagged type, because
the comptime-known `unwrap(none)` traps even in the dead branch (E0444,
decision 39). `errors.show` must use `if s := ast.type_tag(D, T) { … }`,
and that is worth a line in the tutorial's comptime chapter.

### 4.4 Option 3C: a run-time registry keyed by type id

`errors.register(type_id(D), f)` would be global mutable state, which W
does not have (no module-level variables). Rejected.

### 4.5 Option 3D: one detail type per module, enforced

Force a module to merge its details into one union. That bloats every
function's detail to the union of all of them, and the caller loses the
precise type. Rejected. Keep it as STYLE advice only ("prefer one").

## 5. Question 2: several errors

### 5.1 Option 2A: `errors.List(D)`, caller-owned storage (recommended)

```
pub Cause :: fn($D: type) -> type { return struct { pub err: Error; pub d: D } }   // §6, shared
pub List  :: fn($D: type) -> type {
    return struct {
        pub items:   []Cause(D)   // the caller's storage: an array, or a slice from an allocator
        pub n:       int          // the number recorded
        pub dropped: int          // the number that did not fit
    }
}
pub list  :: fn(buf: []Cause($D)) -> List(D)
pub add   :: fn(l: *List($D), err: Error, d: D)          // never fails: counts overflow
pub first :: fn(l: *List($D)) -> Error                   // ok if empty
pub show_list :: fn(w: *Writer, l: *List($D)) -> Error   // one errors.show per line, "and N more"
```

```
validate :: fn(c: Config, errs: *errors.List(FieldDetail)) -> Error {
    if c.port == 0 { errors.add(errs, BadPort, .{ field = "port" }) }
    if c.host == "" { errors.add(errs, Missing, .{ field = "host" }) }
    return errors.first(errs)
}

buf: [16]errors.Cause(FieldDetail)
errs := errors.list(buf[..])
validate(cfg, &errs) else {
    _ = errors.show_list(sys.stderr, &errs)
    return 1
}
```

- The function still returns **one** `Error` (the first), so `switch err`
  and `else` work unchanged. The list is an ordinary pointer parameter,
  visible in the signature like `diag.Sink`.
- Storage is the caller's: a stack array (no allocation) or `mem.make` (the
  caller's allocator). A fixed capacity with a `dropped` count is what
  compilers do anyway ("and 12 more errors").
- Success path: nothing (no entries are written). Error path: a store of
  `Cause(D)`.
- Tasks: `task.wait_all(&g, &list)` (T2) collects every child's error
  instead of the first. Threads: `Cause(D)` is sendable when `D` is.
- Debugger: nothing special; a list is data the debugger displays.
- Size: ~80 lines of std, no spec language change (a §18.4 entry).
- `diag.Sink` stays for the compiler and lints (string messages with source
  locations). The std plan should say which to use when.

### 5.2 Option 2B: a fixed array in the detail

`Error(Many)` with `Many :: struct { n: int; items: [8]Item }`. This works
today and is typed, but every caller that asks for the detail reserves the
whole array in its frame, and the capacity is the callee's choice. It is
fine for small fixed N (for example "up to 3 suggestions"). It is not a
general answer.

### 5.3 Option 2C: a `Multiple` code plus a list in the detail

`return Multiple, .{ list = … }`: a detail cannot own variable storage
(a detail must not refer to memory the callee frees), so the list would
still be the caller's, as in 2A. It also hides the real codes from
`switch err`. Rejected.

### 5.4 Is a cause chain the same structure as an error list?

Both are sequences of `(Error, D)`, and they share the element type
`Cause(D)`. But they differ where it matters:

```
  chain (Q4): depth fixed by the TYPES       list (Q2): length set by the DATA
  ConfigUnreadable{path}                     [ BadPort{port}, Missing{host}, … ]
    └─ cause: NotFound{open app.ini}           storage: caller's buffer
  storage: inside the detail value
```

Unifying them would force every wrapped error into caller-supplied
variable storage, threaded through every layer, which costs more for the
common case (one error with a cause) to serve the rare one. So they share
the element type and the formatter (`errors.show` prints a list item's
causes indented under it), and nothing else.

## 6. Question 4: a new error that keeps the original

### 6.1 Option 4A: a typed cause in the detail, `errors.Cause(D)` (recommended)

This is today's idiom, with one standard shape so that generic code can
walk it:

```
pub ConfigUnreadable :: error "cannot read the configuration"

pub LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)       // { err: Error; d: fs.Detail }
}

load :: fn(sys: *System, p: string) -> (Config, Error(LoadDetail)) {
    data := fs.read_all(sys.fs, sys.alloc, p) else err, d {
        return _, ConfigUnreadable, .{ path = p, cause = .{ err = err, d = d } }
    }
    …
}
```

**Testing the chain** (Go's `Is`/`As`), generic, pure, with no allocation:

```
pub is   :: fn(err: Error, d: $D, code: Error) -> bool   // err == code, or some cause in d has it
pub find :: fn(d: $D, $T: type) -> ?T                    // the first detail of type T in d's causes

if errors.is(err, d, fs.NotFound) { … create a default config … }
if fd := errors.find(d, fs.Detail) { … fd.path … }
```

Both walk `d` **by its type**, at compile time: the struct fields, the
active variant of a union, optional payloads and fixed arrays, descending
into every `Cause(X)` they meet. The walk is generated per instantiation by
a macro in the body, the way `@derive.eq` generates field comparisons. Its
depth is bounded by the type (a detail is a value: no pointers, so no
cycles), so each call compiles to a handful of compares and tag tests.

**Formatting the chain**, one line per level, by `errors.show` (§4.2):

```
cannot read the configuration: app.ini          <- the level's own formatter, or aggregate form
  caused by: open app.ini: not found            <- fs.show, found by the tag on fs.Detail
```

A level's formatter prints only its own level. `errors.show` adds the
`caused by:` lines for each `Cause` it finds, so no module's `show` has to
know about its causes any more. (`errors.show_one` prints just the top
level, for one-line messages.)

**Where the storage lives**: in the detail, that is, in the caller's
detail slot: fixed size, no allocation, nothing hidden. A chain is as deep
as the nesting of the detail types, which is what decision 62's note
already says ("a detail is a fixed value").

**Relation to Q1**: the trace (`error-trace.md`) shows the *path* of both
errors (`NotFound` from `std/core.Fs.open` up to `load`, then
`ConfigUnreadable` from `load` upwards), the old one under "while
handling". The cause gives *what*; the trace gives *where*.

**Relation to Q2**: list items are `Cause(D)`, so each item's own causes
print under it.

**Tasks and threads**: `Cause(D)` is plain data, sendable when `D` is (a
`string` path in a detail is copied by the sendable rule).

**Size**: `Cause` is 1 line; `is`/`find`/`show` and their walking macro are
about 200–250 lines of std; no language change. Spec: a §18.4 entry for
`std/errors` (these are library functions, so the rules are their contracts
plus conformance tests).

**Convention change**: the note after `err.detail.unobservable` says "keeps
the original in its detail (`inner: Error`)". That becomes "keeps the
original code and detail as an `errors.Cause(D)` field". The "propagate the
code unchanged, wrap the detail in a union variant" idiom stays the first
choice. `Cause` is for when a layer really means a new error.

### 6.2 Option 4B: keep the original *code*, wrap only the detail (today's first idiom)

`return _, err, .read(d)`: `main` can still `switch err` on `NotFound`.
This remains right for most layers, and `else return .read` (§7) makes it
one word. It cannot express "ConfigUnreadable because NotFound" as two
codes, which is why 4A is needed as well.

### 6.3 Option 4C: an untyped context trail (`diag.Trail`, anyhow-like)

This was rejected in decision 62, and the reasons still hold: it loses
typed inspection and needs either allocation or a fixed capacity. Its one
advantage, printing the whole chain, is covered by `errors.show` over typed
causes.

### 6.4 Option 4D: language-level cause (`Error` carries a cause pointer)

This needs storage per error. With no GC and injected allocators, that is
either a hidden allocation (ruled out) or a per-task pool that is reused
under the program's feet. Rejected.

## 7. Question 5: terse propagation (landed in ER2)

Option 5A, `else return` with `.v` to wrap the detail, landed in ER2:
the rules are spec §8.12 (`stmt.else.return`, `stmt.else.return_variant`,
E0532, E0533), the rationale and the rejected options (prefix `try`,
postfix `?`, implicit wrapping) are design.md decision 84, and the
tutorial teaches it in chapters 7 and 8. What remains for ER3: the
implied `return` of `else return` is an error `return` like any other,
so the trace records it at the `return` keyword (`error-trace.md` §3.2).

## 8. Recommendation: one design

```
                      call fails
                          |
          +---------------+-----------------------------+
          | pure forward  | wrap in a step variant       | new error, keep cause
          v               v                             v
   x := f() else return   x := f() else return .read    x := f() else err, d {
                                                          return _, New, .{ p = p,
                                                            cause = .{ err = err, d = d } } }
          \_______________|_____________________________/
                          |  every error `return` records (site, code)
                          v
           per-task trace [32]      -->  errors.trace / write_trace, log.trace, test
                          |               reports, debugger `break error`, task.wait copies
                          v
   main:  errors.show(w, err, d)   one name for every detail type:
            tag -> module's show | NoDetail -> message | else aggregate form
            then "caused by:" per errors.Cause; errors.is / errors.find walk the same way
   many:  errors.List(D) over the caller's buffer of errors.Cause(D)
```

1. **Q1**: the error-return trace (`error-trace.md`: dropped when handled,
   per task, record kinds, `errors.trace`, copied across `task.wait`), in
   every build by default.
2. **Q3**: `std/errors.show(w, err, d)` with `#tag errors.shown_by(f)` on
   detail types, plus the tag-evaluation spec change of §4.3 (ii). Module
   `show` functions stay, and get tagged.
3. **Q4**: `errors.Cause(D)` as the standard cause field; `errors.is`,
   `errors.find`; `errors.show` prints one line per level.
4. **Q2**: `errors.List(D)` over caller storage, returning the first code.
5. **Q5**: `else return` and `else return .v`.

What it does not add: no new `Error` representation, no allocation
anywhere, no expression-level exits, no runtime dispatch, no global state.
Language changes: `else return` (2 rules) and the tag-evaluation order (1
sentence). The rest is runtime (the trace) and about 330 lines of std
(`std/errors`).

Success path: unchanged, except one test at each forwarding `return`
(`return f()`, `return x, err`) whose error is not known statically, two
at one that runs defers (`error-trace.md` §4). Error path: about 25–100
instructions per trace operation, plus whatever the caller's formatting
does.

### 8.1 Against the fixed constraints

| Constraint | How the design meets it |
|---|---|
| explicit errors | unchanged; `else return` writes `return` at each exit |
| no exceptions, unwinding or hidden control flow | statement-level only; the trace is a store, not control flow |
| injected allocators | none allocate; lists use caller storage |
| no methods, nil or const | formatters are found by tags, not methods |
| simplicity | 2 small language rules; one std module replaces per-module cause printing |
| fast compiler | compile-time walks per detail instantiation, small |
| traps end the program | unchanged; trace lines may be appended to trap reports |
| C89 and native backends | trace ops are cold stubs (native) and cold functions (C); no ABI change |
| comptime | compile-time evaluations always trace; `errors.*` work at compile time |
| macros in std | the walker is a std macro, like `@derive.eq` |
| rewritable from spec | trace records are specified and tested through `errors.trace` |
| low-overhead profiling | no success-path cost beyond the forwarding tests; per-site error counts dropped (`[later]`) |
| debugger | `break error [CODE]`, `trace` |
| decision 81 | per-task trace blocks; copied at `wait`; `Cause`/`List` sendable |

**Tension**: decision 1's "no `try`" (Q5), and decision 78's "one detail per
module" (softened to a preference, since `errors.show` removes the reason).

### 8.2 Order of work and migration

1. **ER1, std/errors + the tag rule** (no syntax): the `decl.tag.value`
   change, `std/errors` (`Cause`, `is`, `find`, `show`, `show_one`, `List`),
   tags on `fs.Detail`, `proc.Detail`, `str.Detail`, `cli`, `path`, `bin`,
   `hex`, `base64`, `utf16`, and `show` functions for `ast.ParseDetail` and
   `ast.Failure`. Best after CL11's aggregate formatting (fallback 3), or
   with a minimal fallback until then. **Refined by the trace design**
   (`~/.local/share/wlang-designs/errors/design-final.md` §8 and §11.1
   items 10–13; read them before ER1): a tag on an alias is an error
   (`decl.tag.alias`), so the formatters move into `std/core`
   (`core.show_fs`, `core.show_proc`, tags on `core.FsDetail` and
   `core.ProcDetail`; `ShownBy`/`shown_by` in core, re-exported);
   `errors.depth` and `errors.show_level` replace `errors.levels`;
   `log.failed(lg, lv, err, d, format, args)` with `%` placeholders writes
   no trace; `errors.show` writes `no error` for `ok`; the walk allows one
   `Cause` per level and does not follow pointers, slices or `any`;
   `errors.is` requires `code != ok`.
2. **ER2, `else return`**: landed (§7).
3. **ER3, the trace**: `docs/plans/error-trace.md` §6 (steps and tests)
   and §7 (the gate). Debugger D4 ("traps, contracts and memory") picks up
   `break error` and `trace`.
4. Docs: design.md §5 bullets and a new decision entry; `std/STYLE.md`
   (tag every detail; `Cause` for new-code-with-cause; `List` vs
   `diag.Sink`); roadmap items ER1–ER3; `docs/std` regenerated.

Existing tests: nothing breaks. §10.4 was `[later]` with no tests, and
`show` signatures are unchanged.

## 9. Decisions for the user

1. **Terse form** (Q5): decided and landed (ER2, §7).
2. **Trace builds** (Q1): decided: every build, `--error-trace=off` to opt
   out.
3. **Trace reset rule**: decided: records are dropped when their error is
   handled (no reset function). The mechanism, and the five points it
   raised (A′, B, C-1, D-b, E-b, decided 2027-01-01), are in
   `error-trace.md`.
4. **Trace observability**: decided: normative and tested, through
   `errors.trace` (`error-trace.md`).
5. **Tag evaluation order** (Q3): allow a type's tags to mention the type
   (recommended), or live with `any`-typed formatters?
6. **`std/errors` as a new module** holding `Cause`, `List`, `is`, `find`,
   `show`: or put them in `std/diag`, which already has `Loc` and `Sink`?
   (A new name is clearer; `diag` is about compiler-style reports.)
7. **`Cause` as the convention for new-code-with-cause** (Q4), replacing the
   `inner: Error` note?
8. **`errors.List`** (Q2) in std now, or wait until `task.wait_all` needs it?
9. **`here()`** (option 1B): add the builtin for explicit origin locations
   in details, or not now?

## 10. Errors and logging (added with the approval)

`std/log` (S2) has a `Logger` passed explicitly, levels, format and
arguments, and a kept first write error. The error design adds:

1. **Log once, where the error is handled.** Errors are forwarded with
   `else return` and logged at the boundary (request handler, `main`, a
   task's top level). The trace and the `Cause` chain carry what each layer
   would otherwise log. The convention is in `std/STYLE.md` §5 (landed
   with ER2); a later lint may
   flag a function that both logs an error and returns it.
2. **Logging an error: two calls** (decided 2027-01-01, C-1):
   `log.failed` (ER1) writes the message and causes; `log.trace` (ER3,
   `error-trace.md` §3.3) writes the trace of the error being handled, in
   a line that names that error. `log.failed` cannot attach the trace
   itself, because it cannot know whether its `err` is the error being
   handled.

   ```
   log.failed(&lg, .err, err, d, "loading %", path)
   log.trace(&lg, .debug)

   2027-01-01T09:12:03Z error loading app.ini: cannot read the configuration: app.ini
     caused by: open app.ini: not found
     trace of the error being handled (ConfigUnreadable): main.load cfg.w:30:9, while handling std/core.NotFound: std/fs.read_all std/fs/fs.w:201:9 <- std/fs.open <- std/core.Fs.open (origin)
   ```

   The message and causes come from `errors.show`, so logs and printed
   errors agree. Continuation lines are indented (one entry stays
   recognisable); a one-line form joins the levels with `: `.
3. **Structured loggers** (JSON, key=value) use `errors.depth(d)` and
   `errors.show_level(w, err, d, i)`, one level at a time from the same
   compile-time walk as `errors.is`, with no allocation (W has no
   generators, so this index-based shape replaces `errors.levels`).
4. **Tasks and threads.** Each task has its own trace, so concurrent
   requests do not mix; within a task, a request's error is dropped from
   the trace once it is handled (logged and consumed), so the next request
   starts clean with no reset call (`error-trace.md`).
   The logger is an injected writer: per task, or shared on one OS thread;
   across shared-nothing threads lines go as sendable messages to a logging
   task. No new concurrency rule.
5. **Nothing implicit.** No logging on return, no global logger, no hook on
   every error (hidden effects). The trace is the only built-in
   observation (per-site error counts under `@prof` are dropped, `[later]`
   if wanted).
6. An error while logging is the logger's kept write error (`log.status`);
   logging never recurses.
