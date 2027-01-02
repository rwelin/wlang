# The linux-aarch64 target of w1

This document describes w1's native backend (milestone 7a):
`w1 build --target=linux-aarch64 [-o OUT] [--test [--all]] PROG` writes a
static ELF64 executable for Linux on AArch64 directly — w1 has its own
instruction encoder and ELF writer and needs no assembler, linker or C
library. Everything observable is specified in `docs/spec.md`; this
document fixes what the spec leaves to the implementation (the internal
ABI, memory layout and runtime) so that the backend can be rewritten from
it. Spec rules that concern native targets: `mem.target.lp64`,
`mem.target.frame_pointers`, `mem.target.native_foreign`, `ctarget.stack`
("native targets detect stack overflow"), `limit.rt.calls`,
`limit.rt.frames`, `trap.path.*`, `trap.report.*`, `generic.any.host`.

Sources: `compiler/src/native/` (the code generator) and `std/rt/` (the
runtime, W code compiled with every native program).

| File | Contents |
|---|---|
| `native/native.w` | driver: functions to emit, entry/memmove/memset stubs, read-only data and tables, relocation and layout (the runtime interface `RT_*` is in `backend/backend.w`, shared with the C target) |
| `native/a64.w` | A64 instruction encodings |
| `native/func.w` | translation of one IR function (`docs/ir.md`) |
| `native/ra.w` | register allocation |
| `native/elf.w` | ELF header and program headers |
| `std/rt/rt.w` | state, start-up, exit, abort |
| `std/rt/os.w` | the platform layer: Linux system calls here, the functions of the C shim `std/rt/c` on the C target |
| `std/rt/trap.w` | the trap path, call-table lookup, message arguments, string/name helpers |
| `std/rt/heap.w` | runtime allocator (`core.alloc.runtime`) |
| `std/rt/frame.w` | frame region (boxed locals) |
| `std/rt/sys.w` | the `System`: capabilities on Linux system calls |
| `std/rt/test.w` | test runner (`--test`) |
| `std/rt/instr.w` | instrumentation output (§23) |
| `std/rt/buf.w` | byte buffers (with a static header: viewed as slices, written through a `Writer`) |
| `std/rt/flt`, `std/rt/value`, `std/rt/report` (modules of their own) | exact float formatting (used by the compiler and `std/fmt` too); writing a value from the value table (`trap.format.values`, used by `std/fmt` too); the text of every report (used by the interpreter too) |

## 1. Building

The driver loads `std/rt` in addition to the program's imports when the
target is `linux-aarch64` (`load.Root.runtime`), checks the whole program,
and calls `native.generate`. Functions are lowered on demand
(`lower.lower`): the roots are `main` (or the selected tests), the
runtime's `start` (`start_tests` in a test build) and the traps every
function may reach (`trap`, `trap_stale`, `trap_stack`); every `call`,
every `func` value and every function value in a blob relocation adds its
target, and every instruction adds the runtime functions of §5 its code may
call (`backend.rt_calls`: the trap of its check, the `mb_*` of a message's
arguments, `frame_enter`, `streq`, …). Like any function, a runtime
function is emitted only if it is reachable.

A program that uses a `#foreign` function (a `callf`, or a `func`/blob
value of a foreign function, in reachable code) is not built
(`mem.target.native_foreign`): the driver prints
`w1: cannot build PROG: #foreign functions are not supported on the
linux-aarch64 target (mem.target.native_foreign)` and exits with status 1.

The output file is opened with `OpenMode.write_executable`
(`core.fs.executable`): mode 0666 minus the umask, plus an execute bit for
each read bit, so it can be run directly.

## 2. The executable

One `PT_LOAD` segment, read + execute, file offset 0 mapped at
`0x400000` (alignment 64 KiB, so it loads with 4K, 16K and 64K pages), and
a `PT_GNU_STACK` header (non-executable stack). The segment holds, in
order:

1. the ELF header and the two program headers (`0x100` bytes);
2. the code (entry stub at `0x400100` = `e_entry`, memmove and memset
   stubs, then the functions in discovery order, each followed by its trap
   stubs);
3. the read-only data, 16-aligned: blobs (constant aggregates, with
   absolute addresses patched in), zero templates of types whose zero value
   is not all-zero bytes, the test table, function table, type-name and
   error tables, the site table, the call table, the program info table;
4. the static data region, 16-aligned: `[poison header 16][64 zero bytes]
   [static header][strings]` exactly as `design.md` §13.1 describes for the
   C target: the poison header (gen 0, flags STATIC|POISON, size 64) at
   +0, the static header (gen 0, flags STATIC, size n) at +80, the
   program's string bytes from +96. A string literal at data offset `off`
   is `{addr = base + 96 + off, gen 0, hoff 16 + off, len}`; the poison
   reference is `{base + 16, gen 0xFFFFFFFF, hoff 16}`.

After the segment (not loaded) come a symbol table for debuggers and
profilers (`perf`, `gdb`, `objdump`): `.symtab` with a local `STT_FUNC`
symbol for `_start`, `w_memmove`, `w_memset` and every function (its
display name, e.g. `main.main`, `std/rt.frame_enter`; value and size of
its code including its trap stubs), its `.strtab`, a `.shstrtab`, and five
section headers (null, `.text` covering the whole segment, `.symtab`,
`.strtab`, `.shstrtab`). The loader ignores all of it.

Nothing in the segment is written at run time (the static data is never
written: `decl.const.no_refs`). All mutable memory is obtained with
`mmap` by the runtime.

Addresses in code are formed with `adrp` + `add` (PC-relative); calls are
`bl` (±128 MiB). Absolute addresses in read-only data (function values in
blobs, string references in blobs, the info table's pointers) are patched
by the linker step (`native.link`).

## 3. Registers and calling convention

General registers:

| Register | Use |
|---|---|
| x0–x7 | arguments and results |
| x8 | address of the result area of results passed in memory |
| x9–x12 | code-generator scratch (never allocated) |
| x13–x15 | allocatable, caller-saved |
| x16, x17 | scratch for addresses and large immediates (`IP0`, `IP1`) |
| x18 | not used (platform register) |
| x19–x28 | allocatable, callee-saved |
| x29 | frame pointer (always) |
| x30 | link register |
| sp | stack pointer, 16-aligned |

Vector registers: d0–d7 float arguments and results; d8–d15 callee-saved
(allocatable); v16–v19 scratch; d20–d31 allocatable, caller-saved.

Parameters are assigned in order, each taking the next free registers of
its class:

- an integer-class value (integers, `bool`, `rune`, enums, `Error`,
  `rawptr`, function values; `ir.class == int_`): the next X register;
- a float: the next D register (`f32` in the S view);
- an aggregate (references, slices, strings, `any`, optionals, structs,
  arrays, unions) of at most 24 bytes: `ceil(size / 8)` consecutive X
  registers, if that many are left (the bytes of the value in order,
  little-endian, padding unspecified);
- a larger aggregate: by reference — the caller passes the address of a
  copy it owns in the next X register (or a stack slot), and the callee
  copies it into its own slot at entry;
- what does not fit in registers goes to the outgoing argument area at
  `[sp + off]` of the caller (8-byte slots in order, aggregates rounded
  up to 8 bytes), read by the callee at `[x29 + 16 + off]`.

Results use the same rules (x0–x7, d0–d7), except that a result larger
than 24 bytes, or one that no longer fits in registers, is returned in
memory: the caller passes in x8 the address of a result area, where the
callee stores those results at their 8-byte-slot offsets.

**Error details** (spec §10.5, `docs/ir.md` §4.7). A function whose detail
type D has a nonzero size takes one more integer-class argument after its
parameters: the address of the caller's detail slot, or 0 when the caller
does not receive the detail (next free X register, else the next 8-byte
stack slot). The callee saves it in a frame slot at entry; `dstore` loads
it and stores the value there if it is not 0. For a call that receives the
detail, the caller zeroes the detail register's home first (its frame
slot, or the scratch area for a detail held in a machine register, loaded
back after the call); a forwarding call passes the caller's own saved slot
pointer. Functions with a plain `Error` (`NoDetail`) or another zero-size
detail take no extra argument.

Integer values in registers are always **normalised**: sign- or
zero-extended from their width to 64 bits according to their type
(`bool` is 0 or 1). Every value written to a register by generated code
keeps this invariant, so comparisons and conversions use 64-bit
instructions.

Calls through function values (`calli`) use the same convention: a
function value is the address of the function's code. The poison
function value is the address of `rt.poison_fn`, which traps.

## 4. Frames

Prologue of every function:

```
stp  x29, x30, [sp, #-16]!
mov  x29, sp
[stack check]
sub  sp, sp, #FRAME
[stores of the callee-saved registers used]
```

and the epilogue restores them, then `mov sp, x29; ldp x29, x30, [sp], #16;
ret`. The frame (below the saved pair) holds, from `sp` up: the outgoing
argument area, the slots of IR registers that are not in machine registers
(8-byte aligned, 16 for values of 16 bytes and more), 32 bytes of scratch,
the saved x8 (functions with memory results), the frame-region base,
generation and header offset (functions with boxed locals), the result
area for calls with memory results, and the callee-saved register save
area. So `x29` always points at the saved `{x29, x30}` pair
(`mem.target.frame_pointers`); the entry stub sets x29 = x30 = 0 before
the first call, which ends the chain.

**Stack checks** (`ctarget.stack`). The main thread runs on a stack the
entry stub maps: `0x4110000` bytes (64 MiB + 1 MiB + 64 KiB, with
`MAP_NORESERVE`), the lowest 64 KiB made inaccessible (guard). The runtime
state's first word is the stack limit, `base + 0x110000`. Functions in a
recursive component of the call graph (`backend.recursive`: Tarjan's
algorithm over direct calls; a `calli` may reach every address-taken
function of its type) and functions with frames over 16 KiB check at
entry:

```
mrs  x16, tpidr_el0
ldr  x16, [x16]
sub  x17, sp, #FRAME
cmp  x17, x16
b.lo stack_overflow_stub
```

The stub calls `rt.trap_stack`, which reports `stack overflow` at the call
that created the failing function's frame (found through the call table
from the return address in its frame record). The 1 MiB between the guard
and the limit is the trap path's reserve: the report lowers the limit to
`base + 0x20000` while it runs. Non-recursive call chains with frames under
16 KiB are not checked; their depth is bounded by the program, and the
guard page turns a pathological overflow into `SIGSEGV`.

## 5. Interface between generated code and the runtime

The runtime is ordinary W code (module `std/rt`, compiled with the native
calling convention). Generated code calls these functions directly
(`backend.RT_NAMES`); arguments are in the registers of §3:

| Function | Called for |
|---|---|
| `start(sp0, stack_base)` (`start_tests` in a test build) | by the entry stub, on the new stack |
| `trap(site, text, len)` | checks with a fixed message (overflow, division, `assert`, `unwrap`, …) |
| `trap_requires(site)` | a failed `requires` (report with `called from`) |
| `trap_bounds(site, i, signed, n)`, `trap_slice(site, lo, hi, n)`, `trap_strb(site, i)` | bounds and string-boundary checks |
| `trap_stale(site, header, gen)` | generation checks (stale, poison) |
| `trap_shift(site, n, signed, type text, len)`, `trap_cast(site, v, signed, why, type text, len)`, `trap_fcast(site, v: f64, bits, nan, type text, len)` | shift and conversion checks |
| `trap_any(site, have, want)` | `from_any` type check |
| `mb_text`, `mb_str`, `mb_int`, `mb_uint`, `mb_float`, `mb_bool`, `mb_rune`, `mb_error`, `mb_value(addr, node)`, then `trap_msg(site)` | formatted `assert`/`panic` messages (`trap.format.values`; `mb_value` walks an aggregate argument's node of the value table) |
| `trap_stack(site)`, `trap_unreachable(site)`, `poison_fn()` | stack overflow, `unreachable`, poison function values |
| `frame_enter(n) -> (base, gen, hoff)`, `frame_exit()` | boxed locals (§14.6) |
| `streq(a, b, n) -> bool` | string `==` after both generation checks |
| `rt_type_name(tid)`, `rt_error_name(id)`, `rt_error_message(id)` -> string | the `type_name`/`error_name`/`error_message` intrinsics |
| `utf8_decode(addr, len, i) -> (rune, size)` | the `utf8_decode` intrinsic |
| `prof_now()`, `prof_record(kind, id, at, amount)`, `static_key(id)` | instrumentation and static ids (ir.md §4.8) |
| `value_words(off, n) -> []u32`, `value_names(off, n) -> string` | the value table in the static data (ir.md §4.7) |
| `tr_ret(x, code)`, `tr_exit()`, `tr_enter()`, `tr_release()` | the error-trace ops (ir.md §4.10), through the trace wrappers below |
| `rt_trace_block()`, `rt_trace_site(site, which)` | the `trace_block`/`trace_site` intrinsics |

Every check is an inline compare and a conditional branch to a **trap
stub** placed after the function body; the stub loads the trap's
arguments (site index and the values in scratch registers) and calls the
runtime function, which never returns. The success path carries nothing
but the compare and branch.

**Error-trace ops.** A tested trace op (`trace_ret` or `trace_exit` with `IRI_TESTED`,
`trace_release_ok`) is one `cbnz`/`cbz` on the 32-bit error register to an
after-body stub of kind `ST_TRACE`; the stub calls a trace wrapper and
branches back. The untested ops call the wrapper inline.

```
      bl    f                     // return f() in F
      mov   x13, x1               // the error result
      cbnz  w13, .Ls17            // the one instruction on the success path
  .Lback17:
      … epilogue … ret
  .Ls17:                          // after the body
      mov   w10, w13              // the code
      mov   x9, #(site<<32 | packed)
      bl    w_tr_ret
      b     .Lback17
```

The four **trace wrappers** (`native.trace_wrapper`, emitted only when the
program uses the ops) are hand-written: a trace op may sit where x13–x15 and
d20–d31 hold live values, which W code of the runtime may clobber, so a
wrapper saves x29/x30, x13–x15 and d20–d31 (a 144-byte frame), moves
`x0 = x9`, `w1 = w10` for `tr_ret`, calls the W function of `std/rt/etrace.w`
and restores them. x0–x12, x16, x17 and the flags are free at a trace op.

**Runtime intrinsics.** These `std/rt` functions (and `raw.syscall`) have
placeholder bodies; lowering turns their calls into the platform
intrinsics of `ir.Intrin` (`ir.md` §4.7; only for a code generator,
`Lowerer.platform`), which the code generator compiles inline:
`raw.syscall(n, a0..a5) -> int` (spec `std.raw.syscall`; `svc #0`, x8 =
n; std modules outside `std/rt` may use it too), `tp()`/`set_tp(p)` (`TPIDR_EL0`), `fp()` (the calling
function's x29), `info()` (the address of the program info table),
`ctx_save(buf) -> int` / `ctx_restore(buf, v)` (a `setjmp`/`longjmp`
pair: `buf` receives sp, x29, a resume address, x19–x28, d8–d15;
`ctx_save` returns 0, and 1… when resumed; the register allocator treats
it as a call).

**Sites.** A site is an index into the site table (11 `u32` per site:
kind, location `PATH:LINE:COL`, function display name, condition text and
the expansion notes of a site in spliced code (`trap.report.expansion`),
each an offset/length pair into the static data's texts, then 1 if the
function is in std, else 0). Generated code
passes site indices as immediates.

**Call table.** For every call instruction in generated code: the word
index of its return address and its site, with bit 31 set when the call
is in a non-std function and bit 30 when it is in the runtime; sorted by
address (functions are emitted in order). The runtime finds:

- the `called from` line of a `requires` trap and the location of a
  `frame region` trap: the call site of the frame that called the runtime
  (`caller_site`); calls from the runtime (of `main`, of tests) have none;
- the location of `bad free` and of capability traps: the call into the
  runtime function itself;
- the leak-report location of an allocation by the test allocator, and
  the `called from` line of a trap located in std: the innermost call
  outside std on the frame-pointer chain (`user_call`,
  `test.output.format`, `trap.report.std_caller`).

These walks are the platform layer's (`std/rt/os.w` `entry_site`,
`call_site`, `user_site`); the C target, which has no frame-pointer
chain, keeps the same sites in globals the generated code sets
(`compiler/README.md`, the C target).

**Program info.** A table of 8-byte fields (`backend.INFO_*`, shared with
the C target, which fills the same table at start-up): addresses
of the texts, site table, call table, code, function table, type-name
table, static-key table, error name/message tables, `main`, the test table;
counts; the exit-code site; the trace and summary paths (text offsets).
Whether the build runs tests or is instrumented is not in the table: the
test build's entry point is `start_tests`, and the runtime reads
`build_option("instrument")`.

## 6. The runtime

The runtime is portable W except its platform layer, `std/rt/os.w`
(memory, file descriptors, clocks, the environment, exit and abort, call
sites, the stack budget, the test context): on this target system calls,
the frame-pointer walk and `ctx_save`/`ctx_restore`; on the C target
(`build_option("target") == "c"`) `#foreign` calls of the C shim
(`std/rt/c/body.c`). The C target compiles the same runtime.

State. W has no module variables; the runtime's state is one
`rt.State` in an anonymous mapping, with a 16-byte static header (gen 0,
flags STATIC) before it so that checked references reach it; its address
is in `TPIDR_EL0` (`rt.state()`). Field 0 is the stack limit (§4).

Start-up (`rt.start`): map the state, protect the guard, read the info
table, record `argc`/`argv`/`envp` from the kernel's initial stack, map the
frame region, build the `System` and call `main` (or the test runner),
then flush and `exit_group(status)`; `main` returning a value outside
0…255 traps `exit code` at `main`'s name (`entry.main.exit`).

Exit and the panic path (`trap.path.*`, `design.md` §13.1): a trap
report is built in a buffer; in a test it is appended to the test's
output and the runner resumes (`ctx_restore`); otherwise the runtime
flushes stdout, writes the report to fd 2, writes instrumentation output,
restores the default action of `SIGABRT`, unblocks it and sends it to
itself (`tgkill`), falling back to `exit_group(134)`.

Output. `stdout` is buffered (64 KiB; writes of 64 KiB and more go
directly; flushed before any write to fd 2, at exit and before a trap
report); `stderr` is unbuffered. `stdin` reads loop until the buffer is
full or end of file (as C `fread`).

Heap (`core.alloc.runtime`). Blocks are `[meta 64][header 16][payload]`,
carved from 4 MiB chunks (blocks over 1 MiB get their own mapping); size
classes of 16 bytes up to 2 KiB, then powers of two from 4 KiB; freed
blocks keep their header (generation bumped) and are reused from a
per-class free list; retired (generation 0xFFFFFFFF) and over-aligned
blocks are never reused; memory is never unmapped, so every header stays
readable and stale references are always detected. Meta: live-list links,
payload address, capacity, allocation sequence number, requested size,
allocation site, owner (1 main allocator, 2 test allocator), class, live
flag. `free` traps `bad free` for static data, frame headers, headers
not made by this allocator, a dead block (double free), another
allocator's block and interior references (a hash set of the headers
the allocator made tells its blocks from foreign memory).

Frame region (`limit.rt.frames`): a pool of 65536 + 1024 frame headers
and 64 MiB of boxes in one mapping; as `design.md` §3.3.

The `System` (§18.2): the capability structs and their data live in
static-header host chunks; capability data is an `any` holding a
`*rt.Host` (`generic.any.host`: kind and argument). The `Fs` uses
`openat` (modes `read` → `O_RDONLY`, `write_create` →
`O_WRONLY|O_CREAT|O_TRUNC`, `append` → `O_WRONLY|O_CREAT|O_APPEND`, all
`O_CLOEXEC`, permissions 0666), `fstat` (a directory opened for reading
is `IsDirectory`), `getdents64` (names sorted bytewise, `.` and `..`
omitted, allocated through the given allocator), `unlinkat` (an empty
directory is removed too, like C `remove`); errno values map to errors
(`core.fs.errors`: ENOENT NotFound, EACCES/EPERM PermissionDenied, EISDIR,
ENOTDIR, EEXIST, EINVAL, ENOMEM, else IoFailure). A path containing a NUL
byte is `InvalidArgument`. The `Clock` uses `clock_gettime`
(`CLOCK_MONOTONIC`, `CLOCK_REALTIME`); `Process.env` searches the initial
environment.

Tests (`--test`): the runner prints `test NAME ... ok|FAIL`, captured
output and leak reports exactly as `w test` (§19); a trap resumes the
runner, which resets the frame region.

Instrumentation (`--instrument=zones` at build time, `instr.flag.build`):
events and totals in runtime buffers; the trace file (Chrome trace JSON,
timestamps in microseconds with three decimals) and the summary (sorted
`zone`/`count` lines; `-` writes to stderr) are written at exit and after
a trap; with neither path given the trace goes to `w-trace.json`.

Floats are formatted exactly (`trap.format.float`, `fmt.write_float`)
by the same code as the interpreter's (`std/rt/flt`), and every report
above (traps, test results, leaks, trace, summary) is written by the
interpreter's code too (`std/rt/report`, on a `Writer` over a runtime
buffer).

## 7. Code generation

Each IR register has a home: a machine register chosen by the register
allocator, or a stack slot (always for aggregates). Integer constants
defined once in block 0 are not materialised in a home: each use loads the
immediate (`movz`/`movn`/`movk`), or encodes it in the instruction
(`add`/`sub`/`cmp` with a 12-bit immediate, `chkbounds` against a
constant length).

**Register allocation** (`native/ra.w`) is linear scan over one live
interval per IR register: instructions are numbered in block order (reads
at 2i, writes at 2i + 1), block liveness is iterated to a fixed point, and
each register's interval is [first, last] position where it is live or
defined (parameters from -1). An interval that contains a call (a call,
indirect call, a runtime call — `frame_enter`/`frame_exit`, zones,
counters, string `==`, the intrinsics implemented in the runtime — or a
`trap`, whose operands are read between the runtime's formatting calls)
gets a callee-saved register, others prefer caller-saved ones. Intervals
are processed by start; when none is free the active interval of the same
class ending last is spilled (keeps its slot). In a function that calls
`ctx_save`, registers live across a call stay in their slots (a
`ctx_restore` resumes with the callee-saved registers of the save). A
register keeps its machine register for its whole interval, so blocks
need no moves at their edges. The callee-saved registers used are saved in
the prologue.

The IR arrives cleaned (`ir.clean`, docs/ir.md §9.1): dead pure
instructions and dominated generation and bounds checks are gone.
Instructions are translated one at a time through the scratch registers,
with these combinations:

- a comparison whose only use is the `br` right after it sets the flags
  and branches (`b.cond`, inverted to fall through to the next block);
- a `refidx`/`refoff` whose only uses are the `chkgen` and one `load` or
  `store` right after it is not materialised: the generation check is done
  on the base reference (same header, same generation) and the access
  uses the address `base + index·size` (or `+ offset`) in `x16`.

The IR's semantics are those of `docs/ir.md` and the C target
(`cgen/cfunc.w`), in particular:

- checked arithmetic: `adds`/`subs` + `b.vs`/`b.hs`/`b.lo` for 64-bit
  types, `smulh`/`umulh` for 64-bit multiplication; narrower types compute
  in 64 bits and compare with the re-extended result;
- division: zero check and (signed) `MIN / -1` check, then `sdiv`/`udiv`
  (`msub` for `%`);
- shifts: count `>= width` traps (unsigned compare also catches negative
  counts);
- conversions: range checks against the destination's bounds, enum
  membership against the sorted runs of member values, rune range and
  surrogates; float → integer checks NaN and the exact bounds of the C
  target before `fcvtzs`/`fcvtzu`; `f64 → f32` is `fcvt` (round to
  nearest, overflow to infinity);
- float `min`/`max`: NaN operands first, then `fmin`/`fmax` (which order
  -0.0 below +0.0);
- generation checks: `{addr, gen|hoff}` loaded as a pair, header at
  `addr - hoff`, 32-bit compare of the generations;
- string `==`: lengths, then (if non-empty) both generation checks and
  `rt.streq`;
- copies of more than 256 bytes and fills call the memmove/memset stubs,
  which clobber only x9–x11, x16, x17 and the flags.
