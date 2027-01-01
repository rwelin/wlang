> **Plan (approved 2026-12-31).** The user approved the recommendation and
> all ten decisions of §13: stackful cooperative tasks, many per OS thread,
> in the runtime and `std/task` (no new syntax); task groups joined with
> `defer task.join` plus a trap and a lint; `core.Canceled` and `Timeout`;
> shared-nothing threads that pass only sendable values; traps still end
> the whole program ("there is no guarantee that the program is in a
> consistent state after a trap; simple traps fit the liberal use of
> asserts"); the C target's stack switch in the runtime shim; run-to-
> completion plus `@task.atomic` now, `Versioned`/`Locked` later, no STM;
> smaller per-task limits; S7's HTTP server built on tasks from the start.
> The rationale is design.md decision 81. Milestones: `docs/roadmap.md`
> (T1–T3). API names in the sketches are provisional.
> **Retire:** each milestone moves what it implements into the spec (§15
> Tasks and Threads), the std reference and the tutorial, and deletes the
> matching sections here; the file is deleted when T3 is done.

# Long-lived concurrency for W: options and a recommendation

Context: this answers the open question `design.md` §15 "Long-lived
concurrency", spec `par.longlived`, and std-plan L8 / Q4.

Read for this: `docs/design.md` §1, §3 (references, frame region §3.3), §5,
§6, §8b, §9, §13, §15, decision log 5, 17, 21, 22, 28–33, 57, 61, 72;
`docs/spec.md` §9.8 (purity), §14 (memory), §15 (concurrency), §18.1–18.3;
`docs/std-plan.md` §1 (`Net`, `Clock`, `UiPlatform`), §2.13, §3.5–3.6, L8,
Q4; `docs/native-aarch64.md` §4–§6 (stack checks, `ctx_save`/`ctx_restore`,
`rt.State` in `TPIDR_EL0`); `std/rt/frame.w`; `compiler/src/interp/exec.w`
(explicit call stack); `docs/plans/debugger.md` (task identity as
pseudo-frames, DAP threads).

---

## 1. Summary

### 1.1 Eight facts about W that decide the question

```
 F1  References are 16 bytes {addr, gen, hoff}. A plain store is two words;
     another OS thread can read half old, half new = a forged reference.
     (The Pi 5's Cortex-A76 is Armv8.2: no LSE2, so even LDP/STP pairs are
     not single-copy atomic; CASP / LDXP-STXP would be needed on every
     reference load and store.)
 F2  No GC. "check gen, then access" is two steps; a free + reuse on
     another thread between them is a use-after-free. Frozen regions (§15.2)
     exist precisely to rule this out.
 F3  On ONE thread with no preemption, both F1 and F2 vanish: no torn
     references, and a free by another task happens before or after a
     check+access, never between. A stale reference held by task B after
     task A freed the object traps deterministically (generation check).
     W is already memory-safe under cooperative interleaving, for free.
 F4  Every capability operation is a call through a function value
     (§6, §9.8). So the only places where I/O can block are calls through
     function values, and a pure function can never block. Whether a call
     blocks the OS thread or suspends a task is a property of the
     capability IMPLEMENTATION, not of the calling function: W has no
     function colouring as long as suspension is stackful.
 F5  No closures. "spawn" takes an argument value and a function
     (task.spawn(&g, arg, f)); task blocks already restrict tasks to call
     statements (`par.task.form`). Checked: `spawn :: fn(g: *Group,
     arg: $A, f: fn(arg: A) -> Error) -> Error` typechecks and runs on w1.
 F6  Boxed locals live in a per-thread LIFO frame region (§14.6,
     std/rt/frame.w). Every suspended computation needs its own frame
     region, or its boxes must live elsewhere.
 F7  Strict C89 has no way to switch stacks (no makecontext, no threads).
 F8  Decisions 21 (no const / read-only references, final) and "no borrow
     checker" (§3) rule out Rust-style ownership and Pony-style reference
     capabilities as the race-freedom mechanism.
```

F1+F2+F8 together say: **safe code cannot share mutable memory between OS
threads** except in the forms W already has (frozen fork-join regions, own
slots, atomics on plain data). F3+F4 say: **many cooperative tasks on one
thread are safe and colour-free in W with no new type rules.** That is the
shape of the recommendation.

### 1.2 Comparison

Legend: ++ very good, + good, o workable, - poor, -- bad/blocked.

| # | Option | Language change | Impl. cost (rt + 3 backends) | Races / UAF in safe code | Debug / profile | HTTP, 10k idle | CPU pipeline | UI app | Comptime | Verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| 1a | Stackful tasks, N:1 per thread ("executor") | none (runtime intrinsics + std) | M: fiber switch in rt, multi-stack interp, C shim | ++ none possible (F3) | ++ real stacks, fp walk | + (2–4 pages each) | o (blocks executor) | + | + | **core** |
| 1b | Stackful M:N, work stealing (Go) | big: shared-memory rules or GC | L | -- (F1, F2) | + | ++ | + | + | o | no |
| 2a | Stackless async/await | big: `async`, `await`, frame types | L in all 3 backends | + (same as 1a on one thread) | - async backtraces | ++ (bytes each) | o | o | o | no |
| 2b | Colour-free stackless (comptime specialisation) / effect handlers | big | XL; blocked by F4 (indirect calls) | + | - | ++ | o | o | - | no |
| 3 | Structured concurrency (groups, cancel, deadlines) | none (std + lint + runtime trap) | S on top of 1a | + (no orphan tasks) | + | + | + | + | + | **API layer** |
| 4a | CSP channels | none (std generic) | S | ++ same-thread; sendable rule across | + | + | + | + | + | **std** |
| 4b | Actors / mailboxes | none (pattern over 4a) | S | ++ | + | + | o | + | o | pattern |
| 5a | Event loop + callbacks / explicit state structs (today's S7 plan) | none | S | ++ | - (inverted control) | ++ | - | o | o | substrate only |
| 5b | Completion I/O (io_uring) | none | M (native), n/a on C | n/a | o | ++ | n/a | o | n/a | later backend of 5a |
| 6a | STM (TVars, retry) | one inferred property | L | + (plain-data TVars) | o (retries) | o | o | o | - | not now |
| 6b | Optimistic versions, seqlocks, locked plain data | none (std) | S | + (plain data only) | + | o | + | + | - | std, later |
| 6c | Run-to-completion "atomic" sections on one executor | none or a macro | XS | ++ | + | + | n/a | + | + | **free with 1a** |
| 7 | Thread-per-core, shared-nothing | small: what a thread receives | M (thread start, sendable copy/handoff) | ++ (copy / handoff) | + | ++ | + | + | n/a | **multi-core layer** |
| 8a | Static ownership / ref capabilities | huge, contradicts F8 | XL | ++ | + | | | | | no |
| 8b | Runtime: atomic 16-byte refs + epoch reclamation (Fil-C-like) | none, but every ref load atomic | L, slow everywhere | + memory-safe, still racy | o | | | | | no |
| 8c | Isolated heaps per task / thread + copy or handoff | none (std, `requires` on type_info) | S–M | ++ | + | | | | | **yes** |
| 9 | OS threads + mutexes on shared data | needs 8a or 8b | M | -- in safe code | + | - | + | o | - | `unsafe` only |

### 1.3 Recommendation

A three-layer design in which the language changes very little:

```
  layer        what                                   where
  ---------    -------------------------------------  ---------------------------
  L3 multi-    N executors, one per OS thread           std/thread (+ small rt)
     core      (thread-per-core); copy or hand off
               sendable data through thread.Chan;
               SO_REUSEPORT for servers; parallel for
               stays the CPU tool
  L2 API       std/task: Executor, Group (nursery),     std/task (W code)
               spawn, cancel -> Canceled, deadlines
               -> Timeout, Chan(T), sleep; an evented
               Net/Clock built from sys.net/sys.clock
  L1 runtime   stackful tasks ("fibers"): own stack +   std/rt, interp, C shim
               own frame region each, pooled; switch;
               event loop on epoll (io_uring later)
```

1. **L1: stackful, cooperative tasks, N:1 per OS thread.** A task suspends
   only inside an executor-backed capability call (accept, recv, send,
   sleep, channel operations). Because of F3, *any* data may be shared
   between tasks of one executor, with no new rules; misuse of lifetimes
   traps as it does today. Because of F4, code written against `*Net` works
   unchanged whether `Net` blocks or suspends: `http.serve` is ordinary
   straight-line code, and the same handler runs in a unit test with the
   loopback fake and no executor at all.
2. **L2: structured concurrency in std.** Every task belongs to a group;
   a group is joined on every exit path (`defer task.join(&g)`); a task
   that finishes with an unjoined group traps; cancellation and deadlines
   are explicit errors (`Canceled`, `Timeout`) returned by the next
   suspending call. Channels are a std generic.
3. **L3: shared-nothing threads.** Long-lived OS threads each run their own
   executor and allocator. Between threads only *sendable* values travel:
   plain data is copied; a plain-data heap block (`[]u8` buffers, images)
   is handed off zero-copy by bumping its header generation (the sender's
   references become stale and trap; I2/I3 hold). Pointer graphs are
   deep-copied (a derive macro) into the receiver's arena. A server scales
   with one listening socket per executor (`SO_REUSEPORT`).
4. **"Transactions" come for free on one executor**: code between two
   suspension points is atomic, so a read-modify-write of shared server
   state needs no lock. Make it checkable with `@task.atomic { … }`
   (a trap if anything inside suspends). Cross-thread optimistic tools
   (seqlock `Versioned(T)`, a lock with epoch-scoped references,
   `Atomic`) are small std additions for plain data. STM is not needed.

**Language-level changes are small:** a spec subsection "Tasks" (where
suspension may happen, one frame region per task, a trap in any task ends
the program, tasks of one executor never run simultaneously), the
long-lived thread entry rule (what a thread receives instead of the parent's
capabilities), `core.Canceled`, and the decision of `par.longlived`.
Everything else is runtime intrinsics and std, per the rule of §8b.

**What I would not do:** async/await or any other function colouring;
preemptive M:N scheduling over shared memory; making every reference
load atomic; STM in the language; Pony capabilities or a borrow checker;
segmented or copying stacks; per-task trap recovery (a trap still ends the
program); callbacks as the user-facing model.

---

## 2. The running example

The same server in every section: listen, accept in a loop, handle each
connection (keep-alive: read requests until the peer closes), and count
requests in shared state. Names follow std-plan §1/§3.5–3.6 (`net.listen`,
`net.accept`, `net.stream`, `http.Handler`); `http.read_request` and
`http.write_response` are plausible server halves of the planned `http`.

The handler as a plain blocking function (this is the code we want users to
write, in every model):

```
App :: struct { pub hits: int; pub h: *http.Handler }

Conn :: struct { pub app: *App; pub n: *Net; pub alloc: *Allocator; pub sock: net.Socket }

handle_conn :: fn(c: Conn) -> Error {
    defer _ = net.close(c.n, c.sock)
    st := net.stream(c.n, c.sock)
    r := net.stream_reader(&st)
    w := net.stream_writer(&st)
    arena := mem.arena(c.alloc, 64 * 1024)
    defer mem.arena_release(&arena)
    while true {
        a := mem.arena_allocator(&arena)
        req, err := http.read_request(&r, a, http.ServerOptions.{})   // may block / suspend
        if err == core.End { return ok }                              // peer closed
        if err != ok { return err }
        c.app.hits += 1
        err = http.respond(c.app.h, &req, &w, a)                       // may block / suspend
        if err != ok { return err }
        mem.arena_reset(&arena)
    }
}
```

Today (S7 plan) this cannot serve two clients at once; the planned
single-threaded server inverts it into a poll loop over connection state
structs (option 5a).

---

## 3. Option 1: stackful coroutines (tasks / green threads)

### 3.1 Model

A task is a function call running on its own stack. When it calls an
operation that would block, the operation records what it waits for,
saves the task's registers and switches to the scheduler, which picks
another ready task or waits in the event loop.

```
 OS thread (one executor)
 +------------------------------------------------------------------+
 | scheduler loop                                                   |
 |   run queue: [T3] [T7] [T1]          timers: min-heap of deadlines|
 |   waiting:   T2 (recv fd 9)  T4 (accept fd 3)  T5 (chan full)     |
 |                                                                  |
 |   loop:  while run queue not empty: switch to head, it runs      |
 |          until it suspends or ends                                |
 |          epoll_wait(timeout = next deadline) -> make waiters ready|
 +------------------------------------------------------------------+
        |  switch = save x19-x28, d8-d15, x29, x30, sp; load the other's
        v
  T1 stack    T2 stack    T3 stack     each: [guard][machine stack ...]
  T1 frames   T2 frames   T3 frames          [frame headers|slots|boxes]
```

**N:1 (1a)**: all tasks of an executor share one OS thread; several
executors may exist (one per thread, option 7). **M:N (1b)**: tasks migrate
between threads by work stealing (Go, Java virtual threads, Tokio's
multi-threaded runtime). M:N needs tasks that share memory to be safe under
real parallelism, which F1/F2 forbid (§10). Crystal and early Node-style
designs, and Lua coroutines, are N:1; Go and Java are M:N.

### 3.2 Sketch (N:1, with option 3's groups)

```
task :: import "std/task"

main :: fn(sys: *System) -> int {
    ex, err := task.executor(sys.alloc, sys.net, sys.clock, task.Options.{})
    if err != ok { return 1 }
    defer task.executor_release(&ex)
    app := App.{ hits = 0, h = &my_handler }
    at, _ := net.parse_addr("0.0.0.0:8080")
    err = task.run(&ex, Server.{ ex = &ex, app = &app, alloc = sys.alloc, at = at }, serve)
    if err != ok { return 1 }
    return 0
}

Server :: struct { pub ex: *task.Executor; pub app: *App; pub alloc: *Allocator; pub at: net.Addr; pub reuse_port: bool }

serve :: fn(s: Server) -> Error {
    n := task.net(s.ex)                         // *Net whose ops suspend the task
    l, err := net.listen(n, .tcp, s.at, 512)   // reuse_port: a net.set option, §9
    if err != ok { return err }
    defer _ = net.close(n, l)
    g := task.group(s.ex, .independent)         // a child's error does not cancel siblings
    defer task.join(&g)                         // every exit path waits for the children
    while true {
        c, _, aerr := net.accept(n, l)          // suspends; Canceled on shutdown
        if aerr == core.Canceled { break }
        if aerr != ok { continue }
        serr := task.spawn(&g, Conn.{ app = s.app, n = n, alloc = s.alloc, sock = c }, handle_conn)
        if serr != ok { _ = net.close(n, c) }   // OutOfMemory: refuse this connection
    }
    return task.wait(&g)
}
```

`handle_conn` is §2's function, unchanged. `c.app.hits += 1` is safe:
tasks of one executor never run simultaneously, and there is no suspension
between the read and the write of `hits`.

### 3.3 Language vs library

Language: nothing new in syntax or types. The spec needs a "Tasks"
subsection (see §12.2): suspension only happens inside a call to an
operation of an executor-provided capability or a `std/task` primitive;
each task has its own frame region (`limit.rt.frames` per task, or a
smaller per-task minimum); traps end the program as in `par.loop.exits`;
an executor's tasks never run simultaneously.

Runtime (`std/rt`, three intrinsics or so): `fiber_new(stack, entry, arg)`,
`fiber_switch(from, to)`, and the per-fiber part of `rt.State` (stack limit,
frame-region cursor `fr_bsp`, depth `fr_d`, slot table). Everything else
(executor, event loop, timers, groups, channels, the evented `Net`) is W in
`std/task`.

### 3.4 Stacks and the frame region

Every task needs a machine stack *and* a frame region (F6). Strategies:

| Strategy | Notes for W |
|---|---|
| Fixed virtual reservation, lazily committed, guard page | **Recommended.** 64-bit address space is plentiful; the kernel commits pages on touch. The existing stack check (`native-aarch64.md` §4: limit in `rt.State` field 0) works per task if the switch updates the limit. |
| Segmented stacks | Hot-split problem (Go 1.2, Rust abandoned them); every call needs a check. No. |
| Growable by copying (Go ≥ 1.4) | W makes this *more* possible than in C: safe code cannot take the address of a machine-stack slot (boxed locals are in the frame region). But compiler-internal pointers into the stack exist (x29 chain, hidden-reference arguments and result locations, §5 optimisation semantics), so the backends would need precise stack maps. The frame region itself cannot move: references to boxes hold absolute addresses. Not worth it. |
| Boxes on the task's machine stack | Would break I1/I4 unless the stacks are pooled forever. Pooling is needed anyway (below), but it does not remove the need for headers that never become payload. Keep boxes in a per-task frame region. |

Layout per task, one mapping (fewer VMAs: Linux's default
`vm.max_map_count` is 65 530, and every guard page splits a mapping):

```
 low                                                              high
 [guard 16K][ machine stack, e.g. 1 MiB reserved ...... sp starts here ]
 [frame headers (pool)][slot table][saved table][ boxes ............. ]
              ^ headers stay mapped forever (I4) -> the whole block is pooled
```

**Pooling is required by the allocator contract**: frame headers must stay
mapped and never become payload (I1, I4). When a task ends, its block goes
back to the executor's pool with its generations already bumped by
`frame_exit`; the next task reuses it. Nothing is ever unmapped. This is
the same reasoning as `frame.w` on one thread, repeated per task.

Memory per idle task: the Pi 5 kernel uses 16 KiB pages (checked:
`getconf PAGESIZE` = 16384), so a task touches at least one stack page,
one header/slot page and one box page: about 48–64 KiB, plus its buffers.
10 000 idle keep-alive connections ≈ 0.5–0.7 GiB with 16 KiB pages (about
a quarter of that with 4 KiB pages). Today's per-thread limits
(64 MiB boxes, 65 536 frames) are fine as *virtual* reservations up to
some 10⁵ tasks, but a smaller per-task default (e.g. 1 MiB stack, 4 096
frames, 4 MiB boxes, all configurable in `task.Options`) is kinder. For a
million idle connections, the poll-loop layer (5a) remains available
underneath.

### 3.5 The three backends and compile time

- **Native aarch64**: easy. `ctx_save`/`ctx_restore` already exist
  (`native-aarch64.md` §5) and save exactly the callee-saved set; a switch
  also sets `sp`, the stack limit and the frame-region fields of
  `rt.State`. The initial frame of a task has x29 = x30 = 0 so frame-pointer
  walks (trap reports, `user_site`, the sampling profiler) stop at the
  task's entry. Estimate: 200–300 lines of `std/rt`.
- **IR interpreter** (`compiler/src/interp/exec.w`): easy, because W calls
  never recurse in the host: a task is a separate call stack plus frame
  region in the `Interp`, and a switch swaps them. One limit: a task cannot
  suspend while a host function is calling back into W (a nested `exec`);
  that traps (`suspend in host callback`). Estimate: 200–300 lines.
- **C target**: the generated code stays strict C89, but the switch must
  live in the C runtime shim (`compiler/rt/body.c`), next to the existing
  POSIX hook:
  1. GCC/Clang on aarch64 and x86-64: ~30 lines of inline assembly each,
     behind `#ifdef` (like the `__builtin_*_overflow` selection);
  2. other POSIX: `ucontext` where it exists (glibc; not musl), else
  3. a thread-baton fallback with pthreads: one OS thread per task and a
     single baton (mutex + condvar), so exactly one runs at a time: the same
     semantics, slower switches (~µs), heavier memory;
  4. `-DW_NO_POSIX` (C89 library only): `task.executor` returns
     `Unsupported`. A program that needs concurrency cannot run there; this
     matches "parallel loops run sequentially" only for fork-join, which
     needs no interleaving.
  `W_PROBE`'s stack budget becomes per task (saved/restored by the switch).
- **Compile time**: tasks work in the interpreter, so compile-time code may
  use executors with channels and generators; `#system`'s `net`/`clock`
  fail with `PermissionDenied` (§13.4), so there is no real I/O, and the
  scheduler is deterministic (FIFO), which keeps `ct.deterministic` and
  `ct.isolated` (all tasks belong to one evaluation's heap). The w1 checker
  itself could use tasks for its job queue ("a declaration whose dependency
  is not yet resolved suspends", design §12.2) instead of restarting units.

### 3.6 Interactions

- **Allocators**: no hidden allocation: `task.executor(alloc, …)` allocates
  task records and stack blocks from the allocator it is given, and
  `task.spawn` returns `OutOfMemory`. Allocators need no thread safety in
  N:1 (one thread). A task's arena is just a local of the task (§2).
- **Capabilities**: the executor *wraps* `sys.net` and `sys.clock` into an
  evented `Net` and `Clock` (non-blocking sockets, readiness via epoll,
  `sleep` = timer). User fakes (loopback `Net`, `fake_clock`) plug in the
  same way, which gives **deterministic simulation tests**: a fake net, a
  fake clock and a FIFO (or seeded-shuffle) scheduler make every
  interleaving reproducible (FoundationDB-style). File I/O: regular files
  are always "ready" for epoll, so an evented `Fs` either blocks the
  executor briefly (acceptable at first) or later uses io_uring (5b).
- **Errors**: unchanged: a task returns `Error`; `task.wait(&g)` returns
  the first non-`ok` (with `.fail_fast` groups it also cancels the
  siblings).
- **defer**: runs on every exit of the task's function, including after
  cancellation (cancellation is an error return, not unwinding).
- **Traps**: a trap in any task ends the program (one panic path, defers do
  not run), consistent with `par.loop.exits`. A server that must survive
  bugs uses a supervisor process. (Per-task recovery would need isolated
  heaps per task, §10.)
- **Purity and contracts**: unchanged. Pure functions never suspend (F4),
  so contracts and asserts never suspend either. The optimiser needs no
  new constraint: suspension happens only inside calls through function
  values, across which it already assumes all memory may change (§7.12).
- **parallel for inside a task** blocks the executor's thread (all its
  tasks) for the statement. That keeps frozen data sound (the other tasks,
  which could write the captures, do not run) and is fine for short
  batches; long CPU work goes to another thread (option 7).
- **Debugger**: real stacks, so `wdb` lists tasks as DAP threads
  (`debugger.md` already plans "task identity as a pseudo-frame"); the
  runtime keeps a task registry in `rt.State` (saved sp, x29, pc, state,
  what it waits for) so a debugger can walk suspended stacks with the same
  frame-pointer walk. Reverse stepping (D9) can record scheduling decisions.
- **Profiling**: the sampling profiler samples the running task's stack
  (frame pointers end at the task entry). `std/prof` zones are per-thread
  buffers; a zone open across a suspension would interleave with other
  tasks' zones and break nesting. Fix: zone events carry a task id and are
  written as Chrome-trace async events (`"b"`/`"e"` with `id`), or the
  executor closes and reopens a `task.wait` zone at each switch.

### 3.7 Fit

HTTP with many idle connections: good (see memory above). CPU pipeline:
cooperative tasks give no parallelism by themselves; combine with
`parallel for` or several executors. UI: the UI thread's frame loop becomes
the root task, `UiPlatform.events` is one more fd in the event loop, and
background file loading is a task; CPU-heavy work (atlas generation) goes
to a worker thread with a handed-off result buffer. Compiler: comptime
generators and the checker's job queue.

---

## 4. Option 2: stackless coroutines (async/await, state machines)

### 4.1 Model

Each `async fn` is compiled into a struct holding its live locals plus a
state number, and a `resume` function that is a `switch` on the state.
`await` returns to the caller when the awaited operation is not ready.

```
 async fn handle(c)            struct HandleFrame { state: u8; c: Conn; req: Request; err: Error; ... }
   read_request  (await)  ->   resume(f):  switch f.state {
   respond       (await)         case 0: start read; f.state = 1; return PENDING
                                 case 1: if !ready return PENDING; ...; f.state = 2 ...
                                 case 2: ... }
```

### 4.2 Sketch

```
handle_conn :: async fn(c: Conn) -> Error {
    ...
    req, err := await http.read_request(&r, a, opts)    // http.read_request must be async too
    ...
}
serve :: async fn(s: Server) -> Error {
    ...
    frame, err := mem.new(s.alloc, task.Frame(handle_conn).{})   // explicit frame storage (no hidden allocation)
    err = task.start(&g, frame, Conn.{ ... })
}
```

### 4.3 Analysis for W

- **Colouring**: `read_request` calls `io.read` through a `*Reader`
  function value; to await inside it, `Reader.read` must be async, so every
  stream consumer (`bufio`, `json`, `flate`, `png`…) needs an async twin.
  This is the Rust/C# split, and it contradicts F4's advantage.
- **Colour-free variants do not work with capabilities.** Zig's old
  "async-agnostic functions" inferred colour per call graph and was removed
  in 0.11; its 2025 redesign passes an `Io` interface explicitly
  (implementations: thread pool, green threads, later stackless), which is
  exactly W's capability injection. Comptime specialisation (compile each
  function twice, sync and async) fails at the point that matters: the
  suspending call is a call *through a function value* (the capability),
  and the compiler cannot know statically which implementation is behind
  it, so every function value call would have to be assumed async and
  every function compiled as a state machine.
- **Effect handlers** (OCaml 5, Koka, Effekt) are, operationally, one-shot
  continuations on fiber stacks, i.e. option 1 with typed effects. W's
  capability passing already *is* explicit handler passing (Effekt's
  "capability-passing style"); a separate effect system adds type rules for
  no new power.
- **Frame region conflict (F6)**: a boxed local alive across an `await`
  cannot live in the thread's LIFO frame region; it must move into the
  coroutine frame, whose headers then live in heap memory (I1/I4 apply).
- **Recursion and size**: frame size must be known (`size_of(Frame(f))`)
  unless frames are heap-allocated per call (hidden allocation). Recursive
  async functions need explicit boxing.
- **Implementation**: a lowering transform in w1 shared by the three
  backends (the IR is shared), but the debugger, the call table, trap
  `called from` sites, the sampling profiler and `user_site` all assume
  real stacks. Async backtraces need separate machinery.
- **Advantages**: bytes per suspended task (best for 10⁶ connections) and
  pure portable C89 output (no stack switch). Both are real, but the first
  is reachable through 5a for the rare server that needs it, and the
  second is covered by the C shim options of §3.5.

**Verdict**: no. It would split std in two and contradict W's main
structural advantage (capabilities as the only effect channel).

---

## 5. Option 3: structured concurrency

### 5.1 Model

Tasks are started inside a scope (Trio nursery, Kotlin `coroutineScope`,
Swift task group) and the scope does not end until all of them have ended.
Cancellation flows down the tree; errors flow up. This is W's existing
fork-join principle (`parallel` loops and task blocks complete before the
statement does), generalised to a dynamic number of tasks.

```
 serve (group g)
   |-- handle_conn #1 ---------x  (returned ConnectionReset; .independent: ignored)
   |-- handle_conn #2 ----------------------|
   |-- handle_conn #3 ------------|         |
   |                                        v
   +-- task.join(&g): waits here until every child has ended
 cancel(&g): every child's next suspending call returns Canceled
```

### 5.2 API sketch (`std/task`)

```
pub Policy :: enum { fail_fast; independent }
pub group  :: fn(ex: *Executor, p: Policy) -> Group
pub spawn  :: fn(g: *Group, arg: $A, f: fn(arg: A) -> Error) -> Error   // copies arg into the task
pub cancel :: fn(g: *Group)                                              // children see Canceled
pub deadline :: fn(g: *Group, at_ns: i64)                                // children see Timeout after it
pub wait   :: fn(g: *Group) -> Error        // joins; first error of a child (fail_fast: cancels the rest)
pub join   :: fn(g: *Group)                 // joins, discarding errors; a no-op after wait; for defer
pub check  :: fn(ex: *Executor) -> Error    // Canceled/Timeout for long pure loops; never suspends
```

How structure is enforced without closures or destructors:

1. `defer task.join(&g)` joins on every exit path (`defer` is block-scoped
   and statically lowered, §3.2).
2. **Runtime trap**: the runtime records each group in the task that
   created it; a task that ends while one of its groups still has live
   children traps `unjoined task group` at the `group` call. (`g` is a boxed
   local, so a child that kept `&g` past the parent's frame would trap
   `stale` anyway.)
3. **A std lint** (`#lint`, M4) flags `task.group(…)` without a following
   `defer task.join`.

A language construct (`concurrent(ex) { … }` like a task block) would only
cover a static number of tasks; servers need dynamic spawning, so a library
group is needed anyway.

**Cancellation is an error, not an exception**: the next (or current)
suspension of a cancelled task returns `core.Canceled` (a new shared error)
or `Timeout`; the must-use rule for errors (§8.2) makes it hard to drop.
Pure loops never see cancellation unless they call `task.check`. Per-call
timeouts stay where std-plan put them (`timeout_ns` in `dial`, options).

**Verdict**: yes, as the API of option 1; it is mostly std code, plus the
small runtime record for rule 2.

---

## 6. Option 4: message passing

### 6.1 CSP channels (Go, Occam)

Bounded queues; `send` suspends when full, `recv` when empty; `close` makes
`recv` return `End` after draining.

```
pub Chan :: fn($T: type) -> type
pub chan  :: fn($T: type, ex: *Executor, a: *Allocator, cap: int) -> (Chan(T), Error)
pub send  :: fn(c: *Chan($T), v: T) -> Error            // Closed, Canceled
pub recv  :: fn(c: *Chan($T)) -> (T, Error)             // End when closed and empty
pub close :: fn(c: *Chan($T))
```

A pipeline over a log stream, as tasks on one executor:

```
parse_stage :: fn(p: Pipe) -> Error {
    defer task.close(p.out)
    while true {
        line, err := task.recv(p.lines)
        if err == core.End { return ok }
        if err != ok { return err }
        rec, perr := parse(p.alloc, line)
        if perr != ok { continue }
        err = task.send(p.out, rec)
        if err != ok { return err }
    }
}
```

`select` over several channels without closures: an array of cases
(`task.select(cases[..]) -> (int, Error)`, where each case is built by
`task.on_recv(&c1)`/`task.on_send(&c2, v)` holding an `any`) or a std macro
`@task.select(…)` that expands into the polling calls. Within one executor
any `T` may be sent (same thread, F3). Across threads see 6.3.

### 6.2 Actors / mailboxes (Erlang, Pony)

An actor is a task that owns a state struct and reads a `Chan(Msg)` where
`Msg` is a union of requests; replies go back on a channel in the message.
In W this is a pattern over 6.1, not a construct. Its main use is
**owning shared state across threads**: a cache owned by one executor,
queried by others through messages (option 7). Erlang's isolation per actor
(copying messages, per-process heaps, "let it crash") would be the route to
per-task trap recovery; W does not need it in the first version.

### 6.3 Moving data between threads

W's tools for crossing a thread boundary safely:

```
 1. copy plain data            sender                 receiver
    (no refs at all)           [v: Job] --memcpy-->  [ring slot] --memcpy--> [v: Job]

 2. hand off a plain-data      sender's ref {a, g=7}       header gen 7 -> 8
    heap block (zero copy)     buf[0] after send: stale trap (deterministic)
    e.g. []u8, []f32, image    message carries {addr, header, len, gen=8}
                               receiver builds {a, g=8}: the only valid ref

 3. deep copy a pointer graph  @derive.clone(Tree, clone_tree) -> copies into
                               the receiver's arena (type_info, like json.derive)
```

- **Sendable** is a compile-time predicate in std written with
  `type_info` (§13.7): a type with no `*T`, `[]T`, `string`, `any` or
  function values reachable (function values point to code, which is
  shared, so those could be allowed). `thread.Chan(T)` has
  `requires thread.sendable(T)`: no new language feature, an error at the
  call site via the existing constant `requires` evaluation.
- **Handoff (2)** respects the allocator contract: bumping the header
  generation is a free followed by a re-allocation of the same block under
  a new generation (I2, I3). The bump happens on the sender's thread, so
  no other task of the sender can be between its check and its access
  (F3); the receiver accesses only after the channel's release/acquire.
  It needs either a thread-safe heap (per-thread caches plus remote-free
  lists, mimalloc-style) so the receiver may free the block, or a "return
  to sender" message. `thread.Buf` carries which.
- Graphs could in principle be handed off as a whole arena if every
  reference inside were re-stamped with the new generation (a type-directed
  walk generated from `type_info`); that costs about as much as copying and
  is more fragile, so copy (3) is the recommendation, or use `std/pool`
  handles (index + generation, plain data, decision 33) inside messages.

---

## 7. Option 5: event loop, callbacks, completion I/O

### 7.1 Readiness loop with explicit state structs (5a, today's S7 plan)

```
ConnState :: struct { sock: net.Socket; phase: Phase; inbuf: [8192]u8; have: int; out: []u8; sent: int }
Phase :: enum { reading; writing; closing }

serve_poll :: fn(n: *Net, a: *Allocator, l: net.Socket, app: *App) -> Error {
    conns: list.List(ConnState) = list.init(a)
    items: [1024]net.PollItem
    while true {
        k := fill_poll_items(l, &conns, items[..])            // one per conn, read or write interest
        m, err := net.poll(n, items[..k], -1)
        if err != ok { return err }
        for it in items[..k] {
            ... switch the conn's phase: recv into inbuf, try http.parse_request
            on the bytes so far (an incremental parser), build the response into
            out, send what the socket takes, move to the next phase ...
        }
    }
}
```

Callbacks (libuv, Node) are not available as such: no closures, so a
callback is a `fn(data: any, …)` pair, which is how capabilities are built
anyway; it gives inverted control flow either way.

- Pro: no runtime support at all; smallest per-connection state; works on
  every backend including C89 without POSIX (with `select`/`poll` only
  where the hook provides them); deterministic with fakes.
- Con: every protocol needs an incremental, resumable parser (HTTP, TLS
  later, WebSocket), written as a state machine by hand; the handler
  cannot simply call a blocking `Reader`, so `json`/`flate` streaming APIs
  need push variants; stacks in the debugger show only the loop.

### 7.2 Completion-based I/O (5b, io_uring)

Submit operations into a ring, harvest completions; fewer syscalls, true
async file I/O (which epoll cannot do), batched accept/recv. On Linux
aarch64 the native runtime can set it up with raw syscalls and `mmap`
(the Pi 5 kernel supports it). The buffers given to the kernel must stay
valid until completion: W's checked references do not help the kernel,
so buffers submitted to io_uring should be owned by the executor (a
registered buffer pool) rather than user slices whose block could be freed
before the completion (a use-after-free by the kernel, invisible to
generation checks).

**Verdict**: 5a stays as the low-level layer (and as the implementation
inside the executor). 5b is a later backend of the executor's event loop
behind the same `Net`; nothing above changes.

---

## 8. Option 6: transactional and optimistic models

### 8.1 Run-to-completion sections (6c): free with option 1a

On one executor, code between two suspension points runs atomically. Since
suspension can only happen in a capability call (F4), a read-modify-write
of shared state is already a transaction:

```
// two tasks transfer between accounts of a shared in-memory store; no lock
transfer :: fn(s: *Store, from: int, to: int, amount: i64) -> Error {
    if s.balance[from] < amount { return InsufficientFunds }
    s.balance[from] -= amount        // no suspension can happen between these lines:
    s.balance[to] += amount          // nothing here calls through a function value
    return log_transfer(s.log_net, from, to, amount)      // I/O after the update
}
```

Making the guarantee checkable:

- **Runtime**: `@task.atomic { … }` (a std statement macro) expands to
  `task.atomic_begin(ex)`, `defer task.atomic_end(ex)`, the block; a
  suspension while the counter is non-zero traps `suspend in atomic
  section`. Deterministic, one counter increment.
- **Static (optional)**: the purity pass could compute one more bit,
  "calls no function values" (purity minus the write rule, §9.8 rule 3).
  A block that calls only such functions provably cannot suspend. A lint
  can report violations; it does not need to be a language rule.

This is the JavaScript / Redis / single-threaded actor discipline, and
it covers most of what an HTTP server's shared state needs.

### 8.2 Optimistic versions and seqlocks (6b): across threads, plain data

```
 writer:  v = ver; ver = v+1 (odd)  write data  ver = v+2 (even)
 reader:  loop { v1 = ver; if odd: retry; copy data; v2 = ver;
                 if v1 == v2: done (consistent copy) }
              ^ the copy may be torn while racing; it is discarded
```

- `thread.Versioned(T)` (a seqlock): `T` must be plain data with no
  references (`requires thread.sendable(T)`), because a torn copy is read
  before it is validated; a torn *reference* must never be formed (F1).
  Good for read-mostly configuration, statistics, routing tables of plain
  data.
- **Optimistic concurrency control on application records**: a record
  carries a `version: u64`; an update reads version v, computes, and
  commits with `compare_swap(version, v, v+1)` or retries. With `std/pool`
  handles (index + generation) this is ABA-safe for deleted and reused
  slots: the handle's generation already detects "the record was replaced".
- **A lock with epoch-scoped references**: `thread.Locked(T)` for plain
  data `T` (handles allowed) whose storage is a heap block; `lock` returns a
  `*T`; `unlock` bumps the block's header generation, so any reference kept
  after unlock traps `stale` instead of racing. Monotonic generations make
  a stale reference never valid again, and the bump is ordered by the
  lock's release/acquire. (It does not extend to `T` with interior
  references: those would carry the old generation after the bump.)

**Can versioned cells reuse the header generations?** Not directly. The
header generation means *lifetime*: bumping it on every write would make
every reader's reference trap instead of retry. Copy-on-write (allocate a
new version, publish it, free the old) with readers validating "the
generation did not change" is RCU, and it is only safe across threads if
freed blocks are not reused while a reader may still be reading them,
which needs epoch-based reclamation (§10). What carries over is the
*technique* (monotonic 32-bit counters, handles with generations), not the
headers themselves.

### 8.3 Software transactional memory (6a)

```
 atomically:
   +-> run body: reads  -> log (TVar, version seen)
   |             writes -> log (TVar, new value)   (not yet visible)
   |   commit: lock the write set, check every read version unchanged
   |     ok      -> publish writes, bump versions, unlock -> done
   +-- conflict  -> discard the log, re-run the body
   retry (user): park until a TVar in the read set changes, then re-run
```

W-specific requirements:

- `TVar(T)` for plain-data `T` only (F1: values read speculatively may be
  torn; a TL2-style read validation discards them, but only if no
  reference was formed).
- The body may be re-run, so it must have **no effects other than through
  the transaction log**: no I/O, no allocation through function values, no
  writes to memory outside the log. W can check most of this statically
  with the "calls no function values" bit of 8.1 plus the write rule
  restricted to locals — i.e. the body is *pure* in §9.8's sense except
  for calls of `stm.read`/`stm.write`, which the purity pass would have to
  exempt (like `prof.record`, `fn.pure.instr`). Purity is whole-program and
  computed after checking (§9.8), so it cannot be a `requires` on the body
  function during checking; the check runs in the purity pass or a lint.
- `retry` needs scheduler integration (park the task or thread).

Cost: a runtime (logs, version clock, commit protocol, contention
management), one exemption in the purity rules, and debugging of retries.
Benefit: composable multi-variable updates *across threads*. Under the
recommended design, cross-thread shared state is rare (shared-nothing
executors, actors for shared caches), and single-executor state already
has 8.1. **Verdict**: not now; if a real need appears, it can be a std
library with one purity exemption.

---

## 9. Option 7: shared-nothing, thread-per-core

### 9.1 Model (Seastar, Glommio, nginx workers, Redis cluster)

One OS thread per core, each with its own executor, allocator, buffers and
sockets; no shared mutable data; cross-core communication by messages.

```
          kernel: SO_REUSEPORT spreads new connections
          /            |              |             \
   [core 0]        [core 1]       [core 2]       [core 3]
   executor        executor       executor       executor
   heap/arenas     heap/arenas    heap/arenas    heap/arenas
   listen fd       listen fd      listen fd      listen fd
   tasks...        tasks...       tasks...       tasks...
        \______________ thread.Chan (sendable only) _______/
                         e.g. to a cache-owner executor
```

### 9.2 Sketch

```
Boot :: struct { pub port: u16; pub index: int }           // sendable: plain data

main :: fn(sys: *System) -> int {
    n := thread.count(sys.threads)
    ts: [64]thread.Thread
    for i in 0..n {
        t, err := thread.start(sys.threads, Boot.{ port = 8080, index = i }, core_main)
        if err != ok { return 1 }
        ts[i] = t
    }
    for i in 0..n { _ = thread.wait(&ts[i]) }
    return 0
}

// A new thread receives its own System from the runtime, not the parent's
// capabilities (they hold `any` references and are not sendable).
core_main :: fn(sys: *System, b: Boot) -> Error {
    ex, err := task.executor(sys.alloc, sys.net, sys.clock, task.Options.{})
    if err != ok { return err }
    defer task.executor_release(&ex)
    app := App.{ hits = 0, h = &my_handler }                // per-core state: no sharing
    return task.run(&ex, Server.{ ex = &ex, app = &app, alloc = sys.alloc, at = net.with_port(net.any4(), b.port), reuse_port = true }, serve)
}
```

### 9.3 Analysis

- **How far it gets an HTTP server**: far. Each core runs §3.2 unchanged;
  the kernel balances accepts. Per-core counters are summed on demand by
  message. Long-lived connections can imbalance load; mitigations are a
  single accepting core that hands sockets to the least loaded core (a
  socket is a plain `{handle: u64}`, sendable), or Linux's
  `SO_INCOMING_CPU`.
- **What it needs from the language**: one rule: what a long-lived thread
  receives. Recommendation: `thread.start(pool, arg, entry: fn(sys:
  *System, arg: $A) -> Error)` with `requires thread.sendable(A)`, and the
  runtime builds a fresh `System` for the thread (the same OS resources:
  `net`, `clock`, `fs`, a per-thread heap view of the process heap;
  `stdout`/`stderr` serialised by the runtime). User-built capabilities
  cannot be sent; tests use one executor with fakes instead.
- **Allocators**: per-thread heaps make the open question "thread-safe
  allocators" mostly moot; only cross-thread frees of handed-off blocks
  need a remote-free list.
- **Fork-join stays**: a CPU-heavy pipeline is a `parallel for` (with
  worker arenas) inside one task, or a dedicated compute thread fed through
  a channel with handed-off buffers.
- **Debugging/profiling**: threads are ordinary OS threads (per-thread
  instrumentation buffers already exist, §15.5); tasks are listed per
  thread.

---

## 10. Option 8: how to get data-race freedom

| Approach | Fits W? | Why |
|---|---|---|
| Static ownership (Rust), reference capabilities (Pony `iso`/`val`/`ref`/`tag`), regions (Verona) | No | Decision 21 (no read-only reference type, final) and "no borrow checker" (§3); also a large type-system and compile-speed cost (§12). |
| Runtime: make shared memory safe under races (Fil-C) | No | Fil-C pairs atomic pointer/capability handling with a concurrent GC. W would need 16-byte atomic loads/stores of *every* reference (the compiler cannot know which memory is shared; on Armv8.2 that means CASP or LDXP/STXP loops) **and** epoch-based reclamation so that a block freed while another thread is between check and access is not reused yet. Memory-safe, but still racy, and slower everywhere. |
| Frozen data during fork-join (W today, §15.2) | Yes, keep | Sound by construction; covers CPU parallelism. |
| One thread, many cooperative tasks (F3) | Yes, add | No races possible; stale references trap. |
| Isolated heaps per thread + sendable copy / generation handoff (Erlang-like at thread granularity) | Yes, add | Checkable with `type_info` predicates; zero-copy for plain-data buffers via generation bump. |
| Atomics, seqlocks, locked plain data | Yes, std | Only for plain data (F1). |
| `unsafe` | Escape hatch | Already allowed to share (`design.md` §9); data races there are UB (§14.9). |

Isolated heaps *per task* (full Erlang) would additionally allow a trap to
kill only its task. It needs per-task allocators and no shared pointers
between tasks on the same thread, giving up the main convenience of F3.
Not recommended now; it can be revisited for a fault-isolated server mode.

---

## 11. Option 9 (for completeness): OS threads with mutexes

Plain threads sharing a heap with locks (pthreads, Java, C#) are the
mainstream model, and the one W cannot offer in safe code: a mutex
protects only what the programmer remembers to lock, and in W a forgotten
lock is not just a logic bug but a torn reference (F1) or a use-after-free
(F2). They remain available in `unsafe` code; std's safe forms are the
`Locked(T)`/`Versioned(T)` of 8.2.

---

## 12. The recommended design in more detail

### 12.1 Who does what

```
 user code      handle_conn(c: Conn) -> Error      plain blocking-style W
                   |  net.recv(c.n, ...)            (call through Net fn value)
 std/task       evented Net.recv: try recv; WouldBlock -> register fd in the
                   |  epoll set, park the current task, switch to the scheduler
 std/task       scheduler: run queue / timers / epoll_wait; wake the task
                   |  rt.fiber_switch(sched, task)
 std/rt         save/restore callee-saved regs, sp, stack limit, frame-region
                cursor (native: inline A64; C: shim; interp: swap call stacks)
```

### 12.2 Spec changes (small)

1. `par.longlived` decided: §15.7 "Tasks" [later]: an executor runs tasks
   one at a time on one thread; a task suspends only inside a call of an
   executor capability operation or a `std/task` primitive; a pure function
   never suspends; each task has its own frame region (limits per task);
   a trap in any task terminates the program; an executor's tasks never
   run simultaneously; scheduling order is unspecified but is a
   deterministic function of the capabilities' behaviour (fakes give
   reproducible runs).
2. §15.8 "Threads" (replacing the note of §15.5): `thread.start` with a
   sendable argument; the thread's entry receives a runtime-built
   `*System`; `thread.wait` returns the entry's `Error`.
3. `core.Canceled :: error "canceled"` in the shared error set.
4. `entry.sys.valid`: the parent's capabilities are valid on the thread
   that received them (main thread or a started thread); executor-wrapped
   capabilities are valid only inside tasks of their executor (a call from
   another thread or outside the executor traps `wrong executor`).
5. A trap kind and message each for `unjoined task group`, `suspend in
   atomic section`, `suspend in host callback` (interpreter), `wrong
   executor`.

Everything else (sendable predicate, channels, groups, `Versioned`,
`Locked`, handoff) is std with `requires` constraints and unsafe helpers.

### 12.3 Implementation order and rough cost

| Step | Content | Size (estimate) |
|---|---|---|
| 1 | `std/rt`: fibers on native (stack/frame-region block pool, switch, per-fiber state, task registry for trap reports and the debugger) | 300 lines W |
| 2 | interpreter: multiple call stacks, switch intrinsic, host-callback trap | 300 lines W |
| 3 | C shim: inline-asm switch (aarch64, x86-64), `ucontext`, baton fallback; `Unsupported` without POSIX | 250 lines C |
| 4 | `std/task`: executor, epoll event loop (poll on the C target), timers, groups, cancel/deadlines, `Chan`, evented `Net`/`Clock`, `@task.atomic`, lint | 1 500 lines W |
| 5 | `std/http` server on top (S7), straight-line handler | as planned |
| 6 | `std/thread`: `start`/`wait`, runtime `System` per thread, `sendable`, `thread.Chan`, buffer handoff, remote-free list in the runtime heap | 800 lines W |
| 7 | later: io_uring backend; `Versioned`, `Locked`; zone task ids | — |

Steps 1–5 give a concurrent single-core server and fit S7 directly
(std-plan Q4 would change from "ship single-threaded poll loop" to "ship
on tasks"). Step 6 is the multi-core step that std-plan L8 waits for.

### 12.4 How each target workload is served

| Workload | How |
|---|---|
| HTTP server, many idle connections | tasks per connection on N executors (SO_REUSEPORT); ~50–60 KiB per idle task on 16 KiB pages; 5a underneath for extreme counts |
| CPU-heavy pipeline | `parallel for` with worker arenas (unchanged); stages across threads via `thread.Chan` with handed-off buffers |
| UI app | the frame loop is a task; Wayland socket and timers in the event loop; background loading as tasks; atlas generation on a worker thread, result handed off |
| Compiler / compile-time code | comptime tasks and channels in the interpreter, deterministic; w1's job queue could use tasks |

---

## 13. Decisions for the user

1. **Concurrency model for I/O: stackful cooperative tasks, N:1 per OS
   thread** (vs async/await, vs callbacks/poll loops only, vs M:N).
   *Recommend stackful N:1*: no colouring, no new type rules, memory-safe
   by F3, debuggable with real stacks.
2. **Where it lives: runtime intrinsics + `std/task`, no new syntax**
   (vs a `spawn`/`go` statement or a `concurrent` block in the language).
   *Recommend library*, per §8b's rule; the language only specifies
   suspension points, per-task frame regions and the new traps.
3. **Structured concurrency enforcement: `defer task.join` + runtime trap
   on unjoined groups + a std lint** (vs a language scope construct, vs
   unstructured spawn). *Recommend the library form.*
4. **Cancellation as the error `core.Canceled` from the next suspending
   call; deadlines as `Timeout`.** *Recommend yes* (no exceptions, no
   unwinding; defers run normally).
5. **Multi-core: shared-nothing threads, each with its own executor, heap
   and runtime-built `System`; only sendable values cross threads (copy;
   zero-copy handoff of plain-data blocks by generation bump; deep copy of
   graphs by a derive macro)** (vs shared memory with locks, vs M:N).
   *Recommend shared-nothing.* Sub-decision: what a new thread receives;
   *recommend a fresh runtime `System`*, not the parent's capabilities.
6. **Traps: still end the whole program**, also in a server (vs per-task
   isolation, which needs isolated heaps per task). *Recommend keep*;
   resilience by a supervising process.
7. **C target: an inline-asm / `ucontext` / pthread-baton switch in the
   runtime shim, and `Unsupported` under `-DW_NO_POSIX`** (vs a stackless
   transform just for C). *Recommend the shim*; the generated C stays
   strict C89.
8. **Transactions: rely on run-to-completion between suspension points,
   with a checked `@task.atomic` block; seqlock `Versioned(T)` and
   `Locked(T)` for plain data across threads later; no STM now.**
   *Recommend this*; revisit STM only with a concrete cross-thread need.
9. **Per-task stack and frame-region sizes**: a smaller per-task default
   than today's per-thread `limit.rt.frames` (e.g. 1 MiB stack, 4 096
   frames, 4 MiB boxes, configurable), stated as its own minimum in the
   spec. *Recommend yes.*
10. **S7 scope**: build the HTTP server on tasks from the start (steps 1–5
    of §12.3) instead of shipping the poll-loop server first and rewriting
    it. *Recommend tasks first*; the poll API (`Net.poll`) stays as the
    substrate.
