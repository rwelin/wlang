> **Plan (final, 2027-01-01).** The error-return trace that ER3 implements.
> The user decided every open point on 2027-01-01: **A′** (an earlier test
> of an error whose block calls nothing and returns no error keeps the
> trace), **B** (the limit below is confirmed), **C-1** (`log.failed` plus
> `log.trace`), **D-b** (every forwarding return tests once; no
> delegation), **E-b** (a forwarding return with defers tests again after
> them). Zero success-path cost is required on w1's native backend and the
> interpreter; C costs are informational. Milestone: `docs/roadmap.md`
> (ER3). Evidence (seven design rounds, fifteen reviews, the model checker,
> C and native measurements) and the full design with its rationale and
> rejected alternatives: `~/.local/share/wlang-designs/errors/design-final.md`.
> **Retire:** ER3 moves the rules into spec §10.4 and §8.12, the lowering
> into `docs/ir.md` and `docs/native-aarch64.md`, the API into the std
> reference, the habits into `std/STYLE.md` and the tutorial, and deletes
> this file.

# The error-return trace (ER3)

An `Error` is a 32-bit code with no location. The trace answers "where did
this error come from?" without changing the value, the ABI or the success
path: a failing `return` pushes a record, a handler holds the record of the
error it handles, and `errors.trace` reads the held record's trace.
`docs/plans/errors.md` is the plan for the rest of round two; its ER1
(`std/errors`: causes, lists, showing, `log.failed`) has landed (spec
§18.4 `std.errors.*`, design.md decision 87).

## 1. Summary

**What a trace shows.** Every function an error passed through on its way
up, newest first, down to where it was created:

```
  error trace (newest first):
    main.load          cfg.w:31:9     std/core.NotFound
    main.read_conf     cfg.w:12:5
    std/fs.read_all    std/fs/fs.w:201:9
    std/fs.open        std/fs/fs.w:88:5
    std/core.Fs.open   std/core/core.w:109:9   (origin)
```

If a handler fails too, the new error is shown first and the handled one
under it, "while handling". A trace never names a wrong cause; an error
that was handled and dropped never shows up in a later trace; traces are
the same on the interpreter, C and native, and they change no value the
program computes. Traces are on in every build (`--error-trace=off` turns
them off) and their contents are normative and tested; the printed form is
not.

**How it works.** Each thread of execution has a 272-byte block: a ring of
32 records and four counters. Which record belongs to which error is
decided by the compiler from the source; nothing is compared at run time.

```
  f fails, g passes it on:                     [o f][p g]                 g's record on top
  h tests g's error and handles it:            [o f][p g]=held            h pushes nothing; it holds
  h's fallback also fails (a new error):       [o f][p g]=held [d fallback]
  h is left; the next new error cuts:          [o next]

  o origin   p propagate   d during ("while handling")   =held: what errors.trace reads
```

```
  error return                 push one record (after one test, if the error is not known statically)
  handler entered              hold the failed call's record: readable, protected
  handler left                 stop holding it (error path only)
  new error (no source)        first cut the stack down to the held record  ("origin-cut")
  a return's invocation ends   remove everything above its record (the "exit rule")
```

**The one rule a programmer has to know.** The trace follows an error from
its call to where it is tested as long as nothing happens in between: no
other call, no error `return`, and no earlier test of *this* error whose
block does work (calls something or returns an error). So: *test
everything about an error right after the call, in one place* (a `switch`,
or tests inside `if err != ok { … }`).

```
  cfg, err := read_config(sys)
  if err == core.NotFound { cfg = default_cfg }             // earlier test, no call: harmless (A')
  if err != ok && err != core.NotFound { return _, err }    // keeps read_config's trace

  a, e := f()
  log.debug(&lg, "f gave %", a)                             // a call in between
  if e != ok { return _, e }                                // starts a new trace here; a lint says so
```

**The limit (B).** An error that reaches a `return` other than straight
from its call starts a new trace there: stored in a field or list, passed
as a parameter, tested after another call or after a block of it that does
work, through `&`, or from `#run`. Its code and detail survive; its earlier
path does not. Failures inside `std/rt`, and failures of user code that
`std/rt` calls, collapse to one origin at the capability member. A single
chain longer than 32 records is incomplete. The lint `errors.trace_lost`
flags the local cases.

**What it costs** on native and in the interpreter (§4 has the table):
nothing on calls, loops, entries, `return ok` and handlers; **one test**
at each `return` that passes on an error value not known statically
(`return f()`, `return x, err` outside an error branch): a `cbnz` on
native, a `br` in the interpreter; **two** at such a return that also runs
defers (E-b); none at one with a detail operand. w1 and std have no
forwarding return with defers on a success path today.

## 2. How the design works

### 2.1 State

```
  one block per thread of execution (main, a test, a task, a thread, a parallel iteration,
  a compile-time evaluation), reached through one pointer at a fixed offset of rt.State,
  so a task switch is 1 store

  +-------------------------------------------------------------------------+
  | ring[32] { sk: u32, code: u32 }           8 bytes each, 256             |
  |          sk = site << 9 | back << 3 | ends << 2 | kind                  |
  | n:     u32   height: records pushed minus records removed               |
  | held:  u32   height+1 of the held record, 0 = none                      |
  | lo:    u32   records below lo are lost (the low watermark)              |
  | depth: u32   number of holds in effect                                  |
  +-------------------------------------------------------------------------+   272 bytes
  record at height k lives in ring[k % 32]; it is present iff lo <= k < n
  after a push at height k:  lo = max(lo, k + 1 - 32)
  after a cut to n':         lo = min(lo, n')                invariant: lo <= n
```

- `kind` (2 bits): `origin`, `during`, `propagate`, `spawn`. `ends`: the
  bottom of a copied child trace that was already incomplete.
- `site` (23 bits) is a row of the site table: one row per `return` per
  generic instantiation, and one per capability member.
- `back` (6 bits): for a held record, how far below it the previously held
  record is (0: none; 32: "32 or more", then that record is lost). So
  holds need **no frame slot**: they nest in time, each newly held record
  is above the previous one, and the record remembers it.

```
  hold  (record r on top):   r.back = r - (held-1), capped at 32 (0 if nothing held);  held = r+1;  depth += 1
  release:                   depth -= 1
                             if depth == 0:                    held = 0
                             elif r is lost or r.back == 32:   held = lo        (names a lost record)
                             else:                             held = r - r.back + 1

   height:   3        9        12
   stack:  [h1] … … [h2] … … [h3]=held        back(h3)=3  back(h2)=6  back(h1)=0   depth=3
```

A `return` that leaves `k` holds walks `k` back links. It decides
**before** its cut whether the restored value is lost, and if so names it
`lo` **after** the cut (deciding after the cut is wrong: the cut can lower
`lo` so that the stand-in names a live height).

### 2.2 Sources, handlers, pushes

The compiler classifies, per generic instantiation and after macro
expansion, with a forward must-analysis (one bit per `Error` local and one
per handler, iterated to a fixed point over the control-flow graph after
`stmt.if.static`, each `defer` body copied onto each exit edge):

- **sources** (§3, `err.trace.source`): a call; a *direct read* of a local
  whose last assignment was such a call with nothing trace-relevant in
  between; a handler's own error inside the handler. All are measured
  against the thread of the read or test that uses them (parallel bodies
  and compile-time evaluations are other threads).
- **handlers** (`err.trace.handler`): an `else` block on an error call,
  and an `if`/`switch` block guarded by an error test of a call or direct
  read. Entering a handler (in fact, any guarded block of that local that
  does work) ends the local's directness, so no record is ever held twice.
- **each failing `return`** (`err.trace.push`): if its operand is a
  source, cut above the source's record and push `propagate`; otherwise
  cut to the held record and push `during` (something held) or `origin`.
  It then holds its record while its detail operand and defers run, and
  when its invocation returns everything above it is removed. So every
  failing call leaves exactly one record on top, which source 1 relies on.

Origin-cut removes only garbage: holds nest, so every readable record is
at or below the held record, and a record is in flight only while nothing
trace-relevant happens, while pushes and cuts happen only in calls and
error returns. Above the held record there is at most one chain, so a
handled `End` or retry leaves garbage that the next new error removes, and
only one chain longer than 32 can evict a held record.

```
  F: x := f() else err { return _, err }        stack (bottom left)
     f fails:                               … [o f-origin][p f]            f's record on top
     handler holds it:                      … [o][p f]=held
     return _, err  (source 3: handled):    … [o][p f][p F]=held           propagate; the handler's hold ends
     a defer calls close(), which fails:    … [o][p f][p F][d close]       during: cut to held, pushed above
     exit:                                  … [o][p f][p F]                caller sees F's record on top
```

### 2.3 `std/rt`, tasks, contract conditions, compile time

- **`std/rt`** differs per platform (system calls, the C shim, the host),
  so the runtime's modules (`std/rt`, `std/rt/report`; not `std/rt/flt`,
  which is library code) are a black box with one record per failure. A
  `pub` or value-taken `std/rt` function with an `Error` result carries
  `#tag rt.implements("Fs.open")` (E-new otherwise): today the `System`
  members of `sys.w` (`rt_alloc`, `rt_read`, `rt_write`, `rt_write_str`,
  `rt_open` … `rt_rename`, `rt_random`, `rt_spawn`, `rt_wait`), `buf.w`'s
  `buf_write`/`buf_write_str` and `report/out.w`'s
  `fixed_write`/`fixed_write_str`. Its failing returns push a new-error
  record whose site is the member's declaration (`std/core.Fs.open`), and
  hold and exit like any failing return, so user code it calls after the
  push (a user `free` that calls a failing function) cannot cut the
  boundary record. Untagged helpers (`out`, `errno_err`) push nothing. The
  interpreter's `host.w` does the same per host capability.
- **Tasks and threads** (T1, T3): each has its own block, carved from its
  stack allocation (2 stores at spawn, 1 per switch). `task.wait`,
  `task.run` and `thread.wait` copy the first failing child's trace when
  it ends and push it, then a `spawn` record, then their own `propagate`.
  Parallel iterations and statements ([later]) start with nothing held;
  where chunks run on the calling thread, each parallel statement swaps in
  a fresh block (~6 instructions per statement).
- **Contract conditions** (`requires`, `ensures`, `old`, `assert` and
  `audit` arguments) never change the trace: calls in them target
  **trace-free variants** (the same IR without trace ops) of the pure
  functions they call, keyed `(fn, mode)`.
- **Compile time** always traces, whatever `--error-trace` says, on a
  fresh block per evaluation (so step counts never depend on the flag). A
  function value built at compile time and called at run time runs the
  run-time lowering (the interpreter maps the function index when it
  carries constants into the run-time program).
- **Reports and debugger.** A trap report may append the held record's
  trace after `panic`; `testing` checks may too. `break error [CODE]` is a
  breakpoint on the push stubs (native) or an op (interpreter); `trace`
  prints `errors.trace`. The test runner resets the block after a trap.

## 3. Spec text

### 3.1 Spec §10.4 Error-return traces (replaces the `[later]` `err.trace.buffer`)

- [err.trace.stack] Each **thread of execution** has a **trace stack** of
  **records**, empty when it starts, with no held record. The threads of
  execution are `main`, each test, each task (§15.7), each thread
  (`std/thread`), each iteration of a parallel loop, each statement of a
  parallel block (§15), and each compile-time evaluation (§13.1). A record
  has a site, a code other than `ok` and a kind: `origin`, `during`,
  `propagate` or `spawn`. The stack and the held record change only as this
  section says.
- [err.trace.off] With `--error-trace=off` nothing is pushed or held in the
  threads of execution of the program's run time, and every trace read
  there is empty. Compile-time evaluations follow this section in both
  modes. A function value computed by a compile-time evaluation and called
  at run time behaves as that function does at run time.
  `build_option("error_trace")` is `"on"` or `"off"`, the run-time mode,
  also within a compile-time evaluation.
- [err.trace.of] The **trace** of a record is the record followed, unless
  its kind is `origin`, by the trace of the record directly below it. A
  trace that reaches a lost record or the bottom of the stack ends there
  and is **incomplete**; `err.trace.task` has one more case.
- [err.trace.capacity] After a push, only the 32 records nearest the top
  are present. The records below them are **lost**, and removing records
  later does not bring them back.
- [err.trace.source] Two evaluations are **in the same thread** if one
  thread of execution (`err.trace.stack`) performs both. An evaluation
  within a compile-time evaluation nested in a function (§13.1: `#run`, a
  local constant's initialiser, an array length in a local type, a `$`
  argument, and the others that section lists), within a statement of a
  parallel block, or within an iteration of a parallel loop is not in the
  same thread as an evaluation of the function outside it.

  A **trace-relevant event** of a thread is:
  - the evaluation by that thread of a call expression, after macro
    expansion, other than a call of a builtin (Appendix A) other than
    `panic`, a union variant constructor or a type function, a call of
    `prof.now` or `prof.record`, and any call evaluated within a contract
    condition (`err.trace.cond`); the calls in a `defer` body count where
    the body runs;
  - the execution by that thread of a `return` whose error operand is not
    a comptime-known `ok` (decided by value); the defers it runs come
    after it.

  What a block or an expression **contains** is what the thread that runs
  it evaluates when it runs: the statements of a block and the bodies of
  the `defer` statements in it, or the operands of an expression; never
  the bodies of nested function literals, of compile-time evaluations
  (`#run`) or of parallel statements. A block is **event-free** if it
  contains no call or `return` that is a trace-relevant event of the
  thread that runs it.

  Paths are those of the function's control-flow graph after
  `stmt.if.static` has removed the unselected branches; every other
  condition may take either value. Each exit edge of a block has its own
  copy of each `defer` body that runs on that edge, at the point where it
  runs, and each copy is considered on the paths that reach it. This rule,
  and `err.trace.handler` and `err.trace.push`, apply per generic
  instantiation. "Anywhere in the function" below means in the function
  after `stmt.if.static`. An **error source**, and its record, is one of:
  1. the error result of a call of an error function, other than a
     builtin, evaluated in the same thread as the `return` or error test
     that uses it; its record is the record on top when the call returns;
  2. a **direct read**: a read of a block-scope variable `v` of type
     `Error` that is not the operand of `&` anywhere in the function, such
     that on every path that reaches the read, the last assignment to `v`
     (by a define, a variable declaration or an assignment) stores the
     error result of a call as in 1 in the same thread as the read, and
     between that call's return and the read that thread performs no
     trace-relevant event and enters no guarded block
     (`err.trace.handler`) whose error test is a test of `v`, other than
     an event-free one; its record is that of the call.
  3. within the block of a handler H of the same function, not inside a
     nested function literal, a read of H's **handled error** (the first
     name bound by H's `else`, or the variable that is H's source), if no
     path from the entry of H's block to the read assigns it, and it is not
     the operand of `&` anywhere in the function. Its record is the record
     H holds.
- [err.trace.handler] After removing parentheses, an **error test** of an
  expression `s` of type `Error` is one of: `s != K` or `K != s`, with `K`
  a comptime-known `Error` equal to `ok`; `s == K` or `K == s`, with `K` a
  comptime-known `Error` not equal to `ok`; `A && B` where A or B is an
  error test of `s`; `A || B` where both are. (`!` is not recognised.) A
  **guarded block** is the block after a condition of an `if` or `else if`
  that is an error test; the final `else` block of an `if` chain whose
  first condition is `s == K` or `K == s` with `K` equal to `ok`; and a
  clause body of a `switch` on an operand `s` of type `Error` if no value
  the clause lists equals `ok`, or, for an `else` clause, if some clause
  lists a value equal to `ok`. A **handler** is:
  1. the block of an `else` clause on a call of an error function
     (`stmt.else.error`, `stmt.else.return`); its source is the call;
  2. a guarded block of an `if` chain whose `s` is an error source of the
     first or second form, if no condition of the chain up to the block
     contains a trace-relevant call other than `s`; its source is `s` (at
     most one expression satisfies this for a block);
  3. a guarded clause body of a `switch` whose operand is such a source
     `s`.

  When a handler's block is entered, the handler **holds** the record of
  its source until control has left the block, after the defers of the
  block have run, unless a `return` ends the hold earlier
  (`err.trace.push`). The **held record** is the record of the most
  recently begun hold (by a handler, or by a `return` under
  `err.trace.push`) that is still in effect.
- [err.trace.push] Executing a `return` whose error operand is not `ok`
  pushes one record, as soon as that operand's value is known, except
  where `err.trace.task` says otherwise. Its site is the location of the
  `return` keyword (for `S else return`, of that `return`; in spliced code,
  as `macro.loc.rule` says) and its code is that value.
  - If the error operand is an error source, the records above the source's
    record are first removed, and the kind is `propagate`.
  - Otherwise the records above the held record are first removed (all
    records, if none is held), and the kind is `during` if a record is held
    and `origin` if not.

  The holds of the handlers that the `return` leaves end, and the `return`
  holds the pushed record until its invocation returns. Then the records
  above it are removed and its hold ends. So every call that returns a
  non-`ok` error returns with exactly one record for that error on top.
- [err.trace.read] `errors.trace(buf)` returns the trace of the held
  record, newest first, truncated to `len(buf)` entries, and whether it is
  incomplete or was truncated. With no held record it returns no entries
  and `false`; with a held record that is lost, no entries and `true`. Each
  entry gives the kind, the code, the site's location (`diag.Loc`; empty
  for `spawn`) and the display name (§9.9) of the function instance that
  contains the site (for `spawn`, the child's entry function; for
  `err.trace.runtime`, the capability member).
- [err.trace.runtime] In the modules of the runtime (`std.src.runtime`:
  `std/rt` and `std/rt/report`), no read is an error source, no block is a
  handler, and a `return` pushes only as this rule says; code outside them
  that they call follows this section as usual. A function of these
  modules with an `Error` result that is `pub` or whose value is taken
  must carry `#tag rt.implements(M)`, where `M` names a capability member
  (§18.2) of the same type (E-new at the declaration). A `return` of a
  non-`ok` error in such a function pushes, holds and removes records as
  `err.trace.push` says for a `return` whose error operand is not an error
  source; the site of its record is the declaration of the member `M`.
  Other `return`s in these modules push nothing.
  (`#foreign` functions cannot return `Error`, `ffi.ctype.def`.)
- [err.trace.task] When `task.wait`, `task.run` or `thread.wait` returns
  the error of a child (the first child, in the order children end, whose
  error is not `Canceled`, or else the first whose error is `Canceled`),
  the records above the held record are removed. Then a trace and two
  records are pushed in order, instead of the record `err.trace.push` would
  push for that `return`, and the function pushes nothing else:
  - the trace that the child's entry function's record had when the child
    ended, oldest first, with its kinds; if that trace was incomplete, the
    new trace ends at its oldest record and is incomplete;
  - a `spawn` record naming the child's entry function;
  - a `propagate` record whose site is the `return` that returns the
    child's error.
- [err.trace.cond] A **contract condition** is a `requires`, `ensures` or
  `old` expression, or an argument of `assert` or `audit`. Evaluating one
  changes neither the trace stack nor the held record, including in the
  functions it calls.
- [err.trace.effect] The trace stack and the held record are read only by
  `errors.trace`, `errors.write_trace` and `log.trace`, which are impure.
  Pushing, holding and removing are not writes for `fn.pure.local`, and
  not observable effects (§7.12); they change no value the program
  computes. What these functions return is observable behaviour.
- [opt.trace] (§7.13) An optimisation must not change what `errors.trace`
  returns. Inlining keeps the
  records of the inlined function, with their sites
  (`opt.inline.reports`). A call that may reach a trace operation is not
  removed, duplicated, merged or reordered with any other such call unless
  it is proven to push nothing. Sources and handlers are determined on the
  program as written, after macro expansion.
- [err.detail.trace] (unchanged) For traces, the operand considered in a
  `return` with a detail operand is the error operand.

Added to `trap.report.backtrace` (§17): "It may also append, before the
backtrace, the line `  trace of the error being handled (CODE):` followed
by lines that each begin with four spaces: the trace of the held record
(§10.4), if a record is held."

*Note:* what this gives you:
- An error passed up with `else return`, `return f()`, or
  `if err != ok { return _, err }` right after its call keeps its whole
  path.
- A handler that returns its own error continues the trace. A handler that
  returns anything else records a `during` entry, printed "while
  handling", with the handled error's trace under it. Wrap the detail with
  `errors.Cause` to keep the old detail too.
- A handled error never appears in a later trace.
- An error that reaches a `return` through a variable after another call,
  after an earlier test of it whose block does work (calls, or returns an
  error), from storage, through `&`, or from `#run`, starts a new trace
  there. Its code and detail survive, its earlier path does not.
  Test everything about an error in one place (`switch`, or tests inside
  `if err != ok`).

### 3.2 Spec §8.12: one sentence for `else return`

Appended to `stmt.else.return` (landed in ER2):

> For traces (§10.4), the implied `return` reads the handled error
> (`err.trace.source` 3), and its site is the `return` keyword.

### 3.3 The API (`std/errors`, `std/log`)

```
errors :: import "std/errors"
pub Kind  :: enum { origin; during; propagate; spawn }
pub Entry :: struct { pub kind: Kind; pub code: Error; pub loc: diag.Loc; pub function: string }
pub trace       :: fn(buf: []Entry) -> (entries: []Entry, incomplete: bool)   // the held record's trace
pub write_trace :: fn(w: *Writer) -> Error    // nothing held: writes nothing, returns ok

// std/log (C-1): log.failed (ER1) writes the message and causes, no trace; then
// Writes, at level lv, `  trace of the error being handled (CODE): …`; nothing when no error is held.
pub trace :: fn(lg: *Logger, lv: Level)
```

`incomplete` is true when the trace reached a lost record or was truncated
to `len(buf)`; a held record that is itself lost gives no entries and
`true`, and `write_trace` then writes `    … earlier entries lost`.
`log.failed` cannot attach the trace itself: it cannot know whether its
`err` is the error being handled.

```
else err, d {
    log.failed(&lg, .err, err, d, "loading %", path)
    log.trace(&lg, .debug)
    continue
}
```

## 4. Cost

Success path. Native and interpreter are required; C is informational.

| construct | native (w1) | interpreter | C, gcc / clang -O2 (informational) |
|---|---|---|---|
| call of an error function returning `ok` | 0 | 0 | 0 |
| `x := f() else …`, `else return`, `if`/`switch` on an error | 0 (−1 today from the `cbz` fusion) | 0 | 0 |
| an event-free handler (`else { continue }`, `if err == End { break }`) | 0: emits nothing | 0 | 0 |
| a handler that does work | 0 (ops inside the handler) | 0 | 0 |
| loop iteration, function entry, `return ok`, `return x, ok` | 0 | 0 | 0 |
| `_ = f()`, `x, _ := f()`, storing, passing | 0 | 0 | 0 |
| contract conditions | 0 | 0 | 0 |
| compile-time evaluation | as with traces on, whatever `--error-trace` says | the same; no step mark | — |
| **`return g(…)`, `return x, e` with a run-time error, outside an error branch, thin forwarders included** | **+1 `cbnz`** | **+1 `br`** | inlined into loops 0; not inlined gcc +1, clang +2; a `-> Error` sibling call 1 → 6 |
| the same with a detail operand (`return x, e, d`) | 0 (in the existing detail branch) | 0 | 0 |
| the same with defers (E-b) | **+2** (+1 with a detail) | +2 (+1) | +2 |
| the same with the result spilled or more than 8 results | +1 `ldr` more | +0 | +1 |
| `io.write_str` → `rt_write_str` → `out` | +2 | +1 (`rt_write_str` is a host function there) | gcc 0; clang −1, or +4 for `n == 0` |
| `fmt.print(w, "n=%\n", n)` | +10 | +7 | — |
| returns inside an error branch, `return _, K` | 0 | 0 | 0 |
| task switch / spawn (T1) | 1 store / 2 stores | 1 / 2 | 1 / 2 |
| `parallel` statement on one thread ([later]) | ~6 per statement | ~6 | ~6 |

That is the whole list. A forwarder called in a loop pays its +1 per
iteration, because the forward executes per iteration. Every entry is a
forwarding test except the second test at forwarding returns with defers
and no detail, which the user accepted (E-b; 0 such returns on a success
path in w1 and std, 4 in examples). With `--error-trace=off` no trace op
is emitted in run-time code.

Error path (executed instructions, gcc -O2 model of the ops; the native
stubs are of the same size): push (propagate) ~25; new (cut, push
origin/during) ~33; enter ~27; release ~29; ret (end `k` holds, cut, push,
hold) ~100; exit ~34. An `End` passed up three frames and handled by an
event-free `break` costs about 110.

Space: 272 bytes per thread of execution (27.2 MB at 10⁵ tasks, from
their stacks); one 40-byte site row per error-return site per
instantiation (tens of KB for w1); 4–5 cold instructions per native site
stub; about 150 instructions of native trace stubs per program.

## 5. Lowering per backend

### 5.1 IR (all backends)

Four ops, none a call (`ra.is_call` is false), none defining an IR
register, none creating an IR block:

| op | does | where |
|---|---|---|
| `trace_ret_if r, k, case, site, hold` | if `r` is not `ok`: end `k` holds, cut (`case`: source on top, nothing; handled error, above the handler's record; new, to the held record), push, and hold if `hold` (defers or a detail follow) | at every `return` of an error not comptime-known `ok`, **after the results are assigned**; `r` is the error **result register**, live to the `ret` anyway |
| `trace_exit_if r` | if `r` is not `ok`: cut above the return's record and release | after the defers of a return with `hold`, before its jump to the epilogue |
| `trace_enter` | hold the record on top | at the entry of a handler that does work |
| `trace_release` | end the innermost hold | on every exit of such a handler, after its own defers |

- The first two have a **form without the test** where the error is known
  not `ok` (a constant, the detail branch, a handler's own error); its
  operand is the error value `e`, not the result register.
- **Detail returns.** `return x, e, d` already lowers to
  `br isnt, bd, bj`; push and hold go at the start of `bd` (testless,
  operand `e`, live through `bd` because `bj` reads it), and without
  defers the exit at its end. Success path 0.
- **Returns with defers.** `trace_exit_if` goes in the return's own code
  before its jump to the shared `ensures` epilogue (`lower.w:1026`).
  `cleanup` (`lower.w:1099`) copies a bare `[frame_exit] ret` into its
  jumpers and forwards pure-`jmp` blocks, in one pass; with traces on, a
  tail's last block is `trace_exit_if r; jmp epi`, and when a defer ends
  in `if`/`else` the arms would keep `jmp join` (+3). So a **pre-pass**
  first rewrites each `[trace_exit_if r] jmp t`, `t` a bare `ret` block,
  into `[trace_exit_if r] [frame_exit] ret`, and the main pass copies such
  blocks into their jumpers (`bare_ret` accepts up to three
  instructions). The IR blocks are then the same with traces on and off.
- **Event-free handlers** (no trace-relevant call, no error `return`) emit
  no `trace_enter`/`trace_release`; this is the only elision.
- **Trace-free variants** for functions that contract conditions call and
  that may reach a trace op (the purity fixpoint computes the bit).
- `ir.clean` must not treat trace ops as barriers for removing dominated
  checks.

### 5.2 Native (aarch64)

```
  return f() in F                                  return f() with a defer (E-b)
  ---------------------------------------------    ------------------------------------------
      bl    f                                      main path:
      mov   x22, x0           // result moves        cbnz wR, .Ls1     push + hold
      mov   x13, x1           // x13: error result   <defers>
      cbnz  w13, .Ls17        // the one added       cbnz wR, .Ls2     exit
  .Lback17:                   //   instruction       b epilogue / ret
      …epilogue… ret                               stub area:
  .Ls17:                      // after-body stub     .Ls1: bl w_trace_ret;  b back
      mov   w10, w13          // the code            .Ls2: bl w_trace_exit; b back
      mov   w9, #17           // row, case, k
      bl    w_trace_push
      b     .Lback17
```

- `trace_ret_if`/`trace_exit_if` are a new kind of the existing
  after-body stubs (`stub()`/`emit_stubs`, `func.w`): one `cbnz` on the
  result register right after the result moves, the stub after the body
  (no `mov_imm` of the site, no `brk`; ends in `b back`). If the result
  register has no machine register, an `ldr` comes first (+2 there).
- **Hand-written stubs** emitted by `native.w` (like `memmove_stub`), not
  W code of `std/rt`, because w1-compiled code may clobber x13–x15 and
  d20–d31, live at a trace op: `w_trace_push` (~14 instructions),
  `w_trace_new` (~20), `w_trace_ret` (~60, saves LR), `w_trace_exit`,
  `w_trace_enter`, `w_trace_release` (15–20 each). They may clobber only
  x0–x12, x16, x17 and flags (x0–x8 are never live between IR
  instructions), reach the block through `mrs x16, tpidr_el0` and a fixed
  offset of `rt.State`, and take w9 (row, case, `k`; `movz`+`movk` when
  large) and w10 (the code; moved first). About 150 lines.
- Handlers: `bl w_trace_enter` / `bl w_trace_release` inside the handler
  block, which exists anyway.
- **Before ER3, in its own commit:** `eq`/`ne` against 0 followed by `br`
  emits one `cbz`/`cbnz` instead of `cmp` + `b.cond` (−1 at every existing
  error test), so its diff cannot hide ER3's.

### 5.3 Interpreter

- No trace op in `exec.w`'s hot `switch x.op`. `prep` expands
  `trace_ret_if r` into the existing `br r, T, next` plus out-of-line
  `T: .trace ret …; jmp next` at the end of the function's prepared code,
  and `trace_exit_if r` the same way. The testless forms are a plain
  `.trace`. All trace ops are one `.trace` case at the end of `rare`,
  dispatching on a sub-op.
- **Before ER3:** `br` tests all 64 bits (`r64(fp, x.a) != 0` instead of
  `& 0xFF`, `exec.w:152`; otherwise an error id that is a multiple of 256
  reads as `ok`), with a debug assertion at `br` (below 2³² for `Error`,
  at most 1 for `bool`). If it ever fires, the fallback is
  `ne64` + `br` at trace sites, only in programs with 256 or more error
  ids.
- No step mark: compile time always traces, so the flag cannot change
  whether an evaluation reaches its step limit. `cnt`/`icount` count the
  expanded instructions (said in `ir.md`).
- Fresh blocks per compile-time evaluation (nested ones save and restore
  the pointer); compile-time function values mapped to the run-time
  lowering; `host.w` boundary records; the test-runner reset.

### 5.4 C

Every op is a cold, out-of-line function in the program's C file
(`static W_RT W_COLD`, all referenced from one table `w_tr_keep`, so the
C89 fallback compiles them without warnings and gcc does not clone them).
Each op given an error returns it through `W_OPAQUE(e)`, and the call site
restores non-`ok`-ness with `W_NONZERO(e)`; both macros sit in cgen's GNU
`#if` block and are empty in the fallback. Sites are integer rows, never
addresses.

```c
r4 = f(r1, &r5);                                              /* return f(x) in -> (i64, Error) */
if (W_UNLIKELY(r5 != 0U)) { r5 = w_tr_ret(17U, r5); W_NONZERO(r5); }
*w_o2 = r5; return r4;

if (W_UNLIKELY(e != 0U)) { e = w_tr_ret(H | 9U, e); W_NONZERO(e); }   /* a return with defers */
…defers…
if (W_UNLIKELY(e != 0U)) { w_tr_exit(); }
return e;
```

### 5.5 Reading the trace

The block layout is one `std/raw` struct. `raw.trace_block()` is an
intrinsic that loads the block pointer at a fixed offset of `rt.State`
(`tpidr_el0` on native, `w_tp` on C, the thread's state in the
interpreter). `std/errors` walks the block in portable W, once for every
backend.

## 6. Implementation steps and tests

### 6.1 Steps

1. **Before ER3, each in its own commit:** the native `cbz`/`cbnz`
   fusion (§5.2); the interpreter's `br` on 64 bits with its assertion
   (§5.3).
2. **Checker:** error tests and guarded blocks; sources (the
   must-analysis, same-thread and compile-time exclusions, `&`, defers
   per exit edge, per instantiation); handlers; the push case of each
   `return`; the `rt.implements` tag and its E-new. ~200 lines.
3. **IR and lowering:** the four ops (`docs/ir.md`), placement after the
   result assignment, the detail branch, releases inside `defers_to`,
   event-free elision, trace-free variants keyed `(fn, mode)`, `cleanup`'s
   pre-pass, `ir.clean`. ~170 lines.
4. **Interpreter** (§5.3), the first backend to pass the tests. ~90.
5. **Native:** the stub kind and exit test (~35), the hand-written stubs
   (~150), the stub contract in `docs/native-aarch64.md`.
6. **C** (§5.4). ~40.
7. **`std/rt`:** tags on ~25 functions, boundary returns. ~35.
8. **std:** `raw.trace_block()`, `errors.trace`, `errors.write_trace`,
   `log.trace`, the trap-report and `testing` lines. ~90.
9. **Lints** `errors.trace_lost` (a `return` of the new-error case whose
   operand came from a call on some path; "test it in that block" when a
   guarded block lies between) and `errors.trace_unheld` (a trace read
   lexically inside an `if`/`switch` on an `Error` local that is not a
   handler). ~80. Run them over std and w1 and fix what they find:
   `fs.read_all`'s `if e != ok || k == 0 {` (`std/fs/fs.w:134`) and
   `cli.usage`'s `if e == ok { e = … }` chain are known cases.
10. **Gate tools** (§7) ~135, and the std/rt test-tree script ~40.
11. **Docs:** spec §10.4 (replacing `err.trace.buffer`), the
    `trap.report.backtrace` and `stmt.else.return` sentences, the
    std reference (the limit and std/rt's collapse stated), STYLE ("test
    everything about an error in one place", "do not take the address of
    an `Error` local", "log once: `log.failed`, plus `log.trace`"), the
    tutorial, a design.md decision entry.

About **1 065 lines of implementation code**, not counting the tests, the
shape programs and the docs. T1 later adds the per-task block and the
`wait` copy.

### 6.2 Tests

Conformance tests `tests/conformance/10-errors/trace_*` print
`errors.trace` from a handler and compare kinds, codes, locations and
function names, on the interpreter, C and native at `-O0` and `-O2`.

| group | tests |
|---|---|
| propagation | `trace_forward` (thin forwarders), `trace_else_return` (`else return`, `.v`; the site is the `return` keyword), `trace_value` (through a value, a task entry, a formatter), `trace_mapper`, `trace_instances` (`F(i64)`/`F(bool)`), `trace_site_macro`, `trace_generic` |
| "while handling" | `trace_during`, `trace_fallback`, `trace_outer_handled`, `trace_direct_in_handler`, `trace_handler_helper`, `trace_retry`, `trace_nested` |
| dropped when handled | `trace_drop` (`continue`/`break`/`return ok`), `trace_discard`, `trace_outside` (nothing held: empty) |
| the one rule | `trace_retest` (event-free first block keeps the path; one that calls starts a new trace; `switch` keeps it), `trace_loop_retest` (a guarded block in a loop; the `break`-out read loop), `trace_rehold`, `trace_merge`, `trace_read_loop`, `trace_indirect`, `trace_other_guard`, `trace_literal`, `trace_handler_assign`, `trace_else_if`, `trace_switch`, `trace_test_forms` (`ok != s`, `!(s == ok)` not guarded, `s != OK2`, `e != ok && f() != ok`, `\|\|` forms) |
| paths and exclusions | `trace_unsafe_defer`, `trace_defer_read`, `trace_defer_edges` (a block-level defer per copy), `trace_addr` (`&e`), `trace_ct_value` (`#run`), `trace_ct_between` (a `#run` constant between call and test is no event), `trace_static_if`, `trace_neutral` (builtins, `assert`, `@prof` are no events; `unwrap` is no source) |
| returns | `trace_defer`, `trace_ensures_defer` (the exit before the shared epilogue), `trace_detail` (a failing detail operand sits above the return's record and is removed) |
| capacity and reading | `trace_capacity` (40 levels: the newest 32, incomplete; a discarded 40-record chain evicts exactly as the rule says), `trace_held_lost`, `trace_read_truncate` |
| runtime | `trace_runtime` (origin `std/core.Fs.open`; a failing write), `trace_many_codes` (id 256 through a forward, on the interpreter too) |
| modes and effects | `trace_off` (`--error-trace=off`; a `#run` reading `errors.trace` gives the same constant in both modes), `trace_ct_table` (a `#run`-built function table called at run time, both modes), `trace_ct` (a `#run` trace is independent of other units), `trace_cond` (clauses at compile time and run time), `trace_other_results` (results after a failure are the same on and off) |
| later | `trace_task`, `trace_thread` (T1, T3); `trace_parallel`, `trace_parallel_assign`, `trace_parallel_read` ([later]: a test of a captured `err` in a body holds nothing; a call and its test inside the body are a source and a handler; a guarded block of a captured `err` in the body does not end its directness outside) |

Compiler tests with a test std tree (a script copies std, adds
`std/rt/ttest.w`, builds with `--std` on all three backends):
`trace_rt_nested` (one record, the outer member's), `trace_rt_callback`
(user code that fails after the boundary push leaves exactly
`[o member]`), negative `rt_untagged` (E-new). A `tests/run` golden file
checks the trap-report line of `else { panic(…) }`.

## 7. The ER3 gate

Native is the gate; C is a report. Single-program builds, dumps and counts
are light; steps 1, 2 and 4 over all of w1 and std include native
self-builds and run under the heavy-run lock, one after another.

**Tools** (~135 lines):

- `w1 dump-alloc` (native): per function, each IR register's machine
  register or stack slot, the `saves` list and the frame size.
- `tools/asmdiff`: a per-function disassembly diff normalising addresses
  and branch offsets.
- `--trace-test-twice` (hidden): emits each success-path test twice (the
  `ldr` too where the result is spilled), the copy branching to the same
  stub, which returns past both.
- `--trace-count` (hidden, native): a counter, printed at exit, of every
  error-path instruction traces execute: taken tests, per-site stubs,
  inline testless sequences, handler `bl`s, and the hand-written stubs
  with the iterations of their loops.
- `--pad-text=N,M` (hidden, native): N bytes of padding at the end of
  text, M at the end of rodata.
- `tools/pmu_count.c`: user-mode retired instructions through
  `perf_event_open` (works with `perf_event_paranoid` = 2; no `perf` or
  `valgrind` needed).

**Determinism.** Counts vary by up to 23 instructions with address-space
randomisation and were identical under `setarch -R` (a small program). So
every count runs under `setarch -R`, with `env -i` and the same variables,
from paths of the same length; two runs of the same binary must agree;
and **OFFP**, OFF padded to ON's text and rodata sizes, must count the
same as OFF (otherwise the gate reports the difference and uses OFFP as
its baseline).

**Steps.**

1. **Register allocation identical on and off.** `dump-alloc` with
   `--error-trace=off` and `=on` is equal for every function of w1 and
   std. Trace ops define no register and add no block (with `cleanup`'s
   pre-pass), so this catches an `is_call` slip, an op in a new block, a
   stretched interval or an IR-level copy.
2. **Static diff** (`asmdiff`, excluding the stub area). The only
   additions: one `cbnz`/`cbz` per `trace_ret_if` and per `trace_exit_if`
   on a success path (plus an `ldr` where the result register is not in a
   register, counted per site); `bl`s inside handler blocks and detail
   branches; nothing in any prologue or epilogue.
3. **The stub contract**, by W programs on native: live values in
   x13–x15, x19–x28, d8–d15 and d20–d31 across failing forwards,
   handlers, returns with defers and detail branches, checked afterwards.
4. **The dynamic count** (heavy). Build w1 natively as OFF, ON, ON2
   (`--trace-test-twice`), CNT (`--trace-count`) and OFFP; run the same
   self-compile under `setarch -R pmu_count`:

   ```
     T = ON2 - ON          the success-path tests and their ldrs (each is there twice in ON2)
     E = CNT's counter     every error-path instruction of traces
     C = ON - OFF for an empty main (the block's set-up at start)
     gate:  ON - OFF - T - E - C = 0
   ```

   A residue is success-path work that is not a forwarding test; steps
   1–2 localise it. T is reported split by kind (`trace_ret_if`,
   `trace_exit_if`, `ldr`).
5. **Interpreter.** Each shape's prepared code differs only by `br`s at
   trace ops and out-of-line `.trace` code; the hot switch has the same
   cases; the `br` assertion holds over the conformance suite; the
   equation of step 4 holds per shape with `--stats`, a `.trace`
   counting 1.

The shapes (W programs): forwarders called and not called in loops, three
results, function-valued results, guard clauses, prints, handlers with and
without work, event-free handlers in loops, returns with defers, with a
detail, with both, with `ensures`, a defer ending in `if`/`else`, a
spilled result, the read loop, and the worked examples of
`design-final.md` §7.

**C, informational:** the same shapes with `--target=c` on gcc and clang
at `-std=c89 -O2`, executed-instruction counts in the test's report; no C
delta fails it. The C89 fallback (GNU block off, `-pedantic-errors -Wall
-Wextra -Werror`) must compile.

## 8. Open points

- **Native costs are argued, not measured**: the claims rest on `ra.w`,
  today's emitted code and the placement above; §7 is their acceptance.
- **The full self-compile's determinism** under `setarch -R` was checked
  on a small program only; §7 requires it first.
- **The interpreter's compile-time function values**: the step that maps a
  compile-time lowering to the run-time one is named, not yet located in
  `ct.w`; ER3 confirms it when it adds the `(fn, mode)` key.
- **The `br` assertion**: if it fires, the fallback costs one dispatch per
  forward, only in programs with 256 or more error ids.
- **Parallel statements** ([later]): the same-thread clauses are argued,
  not modelled; with native threads, a calling thread that also runs
  chunks needs the same block swap as C.
- **C residues** (clang +5 at guard clauses and empty prints, +1 per
  iteration in one shape, thin `-> Error` forwarders losing their sibling
  call) are accepted; a C-only refinement could remove them later without
  touching the semantics.
- **E-a** (re-emitting a return's defers in the stub area so the success
  path pays +1 there, ~190 lines) can be added later as a pure backend
  change if a profile ever shows the second test. No trace changes.
