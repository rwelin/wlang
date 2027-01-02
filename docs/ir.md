# The W intermediate representation

This document specifies the IR that w1 lowers checked functions into,
the interpreter that executes it, and how compile-time execution uses
them. w1 implements it in `compiler/src/ir` (the module, `ir.w`: the
names below such as `ir.Module`, `ir.class` and `IRF_FRAME` are
declared there), `lower`, `interp` and `ct`. The backends (§9) consume
it. `docs/spec.md` is authoritative for the language; this document only
describes how the language is represented. `compiler/README.md` describes
w1's modules in more detail.

## 1. Design summary

- **Typed and register-based.** Every function has an unbounded set of
  virtual registers `%1 … %n`, each with one W type (`m.regs`). Parameters
  are `%1 … %nparams`. Values of every type, including structs, arrays,
  unions, optionals, slices and strings, live in registers.
- **Basic blocks with explicit control flow.** A function is a list of
  blocks; every block ends with exactly one terminator (`jmp`, `br`,
  `switch`, `ret`, `trap`, `unreachable`). Block 0 is the entry. There is no
  fall-through.
- **Not SSA.** A register may be assigned in several places (a variable is
  one register for its whole lifetime; loop counters are updated in place).
  This keeps lowering a single pass over the AST with no φ placement, keeps
  the dump close to the source, and is what both consumers want: the
  interpreter and the C backend map a register to one frame slot / one C
  local, and the native fast tier allocates one stack slot per register.
  An optimising tier can build SSA from it later (registers that are
  assigned once — most temporaries — are already SSA).
- **All safety checks are explicit instructions** (`chkgen`, `chkbounds`,
  `chkslice`, `chkstrb`, `chk`, `chktid`) or explicit trapping variants of
  arithmetic carrying a *site*. Nothing in the IR traps implicitly except
  the operations listed in §4 as trapping. A backend that implements every
  instruction as specified gets exactly the traps of spec §17.
- **Defer is lowered statically.** There is no defer instruction: the
  deferred statements are copied onto every exit path (spec §8.8).
- **Layout comes from the type table.** Offsets in `extract`/`insert`,
  `load`/`store`, `refoff` are byte offsets computed from the type
  table's layouts (`compiler/src/types`), which are the target (C, LP64, little-endian) layouts of spec
  §5 / §14.2. The IR is therefore target-specific in its constants but
  every target shares one layout.
- **Flat arrays, 32-bit indices.** All IR lives in one module (`ir.Module`,
  `m` below): functions, instructions, blocks, register types, operand lists,
  constants, sites, static data, blobs and relocations are flat arrays
  indexed by `u32`. Index 0 of every table means "none".

## 2. Types and register classes

A register's type is a type-table id (`compiler/src/types`). Backends classify it:

| Class (`ir.class`) | Types | Interpreter holds it as |
|---|---|---|
| `.int_` | `bool`, all integers, `rune`, `Error`, enums, `rawptr`, function types, `type` | 64-bit word, normalised (sign- or zero-extended from the type's width; `bool` is 0/1) |
| `.float_` | `f32`, `f64` | `double` (an `f32` holds a value rounded to binary32) |
| `.agg` | everything else: structs, arrays, unions, optionals, slices, strings, `*T`, `any` | bytes in target layout |

Widths: `ir.int_bits` (bool 8, rune/Error/type 32, rawptr/fn 64, enums their
backing type), `ir.int_signed`. Sizes and alignments: `ir.size`, `ir.align`
(`type` values are 4 bytes).

Fixed layouts used by instructions (spec §14.2): a reference has
`addr` u64 @0, `gen` u32 @8, `hoff` u32 @12; slices and strings add
`len` u64 @16; `any` adds the type id u32 @16.

Optionals (`types.niche`): `?*T`, `?any`, `?fn` are *niche* optionals
(none = `addr` 0; 1), `?[]T`, `?string` are niche on `len` (none = len
`0xFFFF_FFFF_FFFF_FFFF`; 2); all others are *flag* optionals: the payload
at offset 0 and a `bool` "present" at offset `size_of(T)` (0). Unions: the
tag (u8 or u16, the union type's `c`) at 0, the payload at
`ir.union_payload_off`.

## 3. Module structure

```
ir.Module m
  funcs   Func[]     {cfn, tst, ty, flags, name, file, nparams, reg0, nregs, block0, nblocks, box_size, nres}
  blocks  Block[]    instruction ranges: m.ins[first .. first+n)
  ins     Ins[]      {op, ty, dst, a, b, c, site, …}
  regs    u32[]      register types: m.regs[reg0 + r - 1]
  lists   u32[]      operand lists: [n, item1 … itemn]; list 0 is empty
  consts  u64[]      scalar constants (bit patterns)
  sites   Site[]     {kind, file, off, func, cond, fmt, …}
  data    u8[]       static data: deduplicated string bytes (offset 0 = "")
  blobs   Blob[]     aggregate constants (bytes in bbytes, relocations)
  relocs  Reloc[]    {at, kind, target, len}
  err_name/err_msg   per error id (0 = ok): data offset + length
  tname              per type id: data offset + length of the type's name
```

- An IR function is created for a checked function on first reference
  (`lower.func_of`) and lowered on demand (`lower.lower`). Blocks of one
  function are contiguous in `m.blocks`, their instructions contiguous in
  `m.ins` in block order.
- `Func.name` is the display name used in dumps and trap reports
  (`main.f`, `std/fmt.print`, `test "name"`, `main.f.fn@3:9` for literals).
- Flags: `IRF_LOWERED`, `IRF_FRAME` (has boxed locals), `IRF_THUNK`
  (compile-time thunk, §8), `IRF_TEST`.
- **Constants.** `const` loads `m.consts[a]` normalised to the
  destination type (float constants are f64 bit patterns; an `f32`
  destination rounds). Aggregate constants are *blobs*: target-layout
  bytes plus relocations for what is only known at load/link time:
  `RELOC_STR` (a string reference to `data[target]`, length `len`),
  `RELOC_FN` (function value of IR function `target`), `RELOC_POISON_PTR`
  (the poison reference of §5.21 in the 16 bytes at `at`), `RELOC_POISON_FN`.
- **Static data** is one region covered by the static header (spec §14.4):
  a string literal is `str a, b` = reference to `data[a .. a+b)` with
  `gen 0`. `ir.data_str` deduplicates.
- **Sites** describe a trap location: kind (`ir.SiteKind`, which selects the
  trap kind of spec §17.1), source position (file, byte offset), the IR
  function containing it, and for `assert`/`audit`/`requires`/`ensures`
  the condition's source text (`cond`), for `assert`/`panic` with a message
  the format string (`fmt`), and for arithmetic the operator token (`op`).
  Every trapping instruction has a site; the success path carries nothing
  else. Call instructions have a `call` site too (the "called from" line of
  a `requires` report or of a trap located in std, and the allocation
  sites of leak reports).
- A site may carry two fixed texts in `data`: `notes` (lines written after
  the location: the expansion lines of spliced code, the `called from`
  lines of a trap statement) and `name`, a `Span` that overrides the
  function's display name in the report. `backend.site_text` applies the
  override for cgen and native; the interpreter's `raise` applies it too,
  and takes the `called from` caller from the frame only for sites
  without a format (`has_fmt`): a trap statement's report carries its own.

## 4. Instructions

Notation: `dst`, `a`, `b`, `c` are registers unless stated; `T` is the
instruction's `type` field; *T-site* means the instruction traps with its
site's kind when the stated condition holds. All integer arithmetic is on
the operand type `T` (both operands have type `T` except shift counts).

### 4.1 Values

| Op | Operands | Meaning |
|---|---|---|
| `const` | dst, a = const index | dst = consts[a] (scalar types; a float constant is the value of its type — an `f32` constant is rounded to binary32 — see below) |
| `blob` | dst, a = blob | dst = the blob's bytes, relocated (any type; scalar types read the bytes) |
| `str` | dst, a = data offset, b = length | dst = static string |
| `zero` | dst | dst = zero value of its type (all zero bytes, except none-`len` niches of `?[]T`/`?string`, see `lower/lexpr.w`) |
| `func` | dst, a = IR function | dst = function value |
| `mov` | dst, a | dst = a. Registers of different classes but equal size may be moved (niche optional ↔ payload) |

How a constant is encoded is the implementation's choice: w1 keeps every
constant as its target bit pattern (an `f32` in the low 32
bits) and dumps it in hex (`const 0x3fc00000`). Only the value is part of
the contract; `w dump-ir` output is not normative (golden tests are per
implementation).

### 4.2 Arithmetic

| Op | Meaning |
|---|---|
| `add sub mul` | integers: **T-site `overflow`** if the result is not representable; floats: IEEE |
| `div rem` | integers: **T-site `division`** if b = 0 or (signed) a = MIN and b = −1; truncating, remainder has the dividend's sign; floats: IEEE `div` |
| `neg` `abs` | integers: **T-site `overflow`** for MIN (unsigned `neg` traps unless 0); floats: sign bit / IEEE |
| `addw subw mulw` | wrapping (integers only) |
| `and or xor not` | bitwise |
| `shl shr` | b is any integer type; **T-site `shift`** if b < 0 or b ≥ width; `shl` discards bits, `shr` is arithmetic for signed types |
| `lnot` | `bool` negation |
| `min max` | signed/unsigned/float per T |
| `addc subc mulc` | dst = wrapped result, c (a register, written) = `true` if no overflow (`add_checked` …) |
| `eq ne lt le gt ge` | dst `bool`; T = operand type. Integers/enums/`rune`/`Error`/`type`/`fn`/`rawptr`: value; floats: IEEE; `string`: contents (when the lengths are equal and non-zero both strings are generation-checked: **T-site `stale`**); `*T`: address; `any`: address and type id |

### 4.3 Conversions (`type` = result type; source type = register type of a)

| Op | Meaning |
|---|---|
| `cast` | spec §7.9 `cast`: int→int **T-site `cast`** if the value does not fit; int→enum traps unless a member; int→`rune` traps unless a scalar value; int→float rounds to nearest (one rounding); float→int truncates, traps on NaN or out of range; float→float rounds (overflow → ±inf); `distinct` and same-layout aggregate casts are moves |
| `trunc` | keep the low bits |
| `bitcast` | reinterpret between f32/i32/u32 or f64/i64/u64 |

### 4.4 Aggregates in registers

| Op | Meaning |
|---|---|
| `extract` | dst = the bytes of register a at constant offset b, as dst's type |
| `insert` | the bytes of register dst at offset b = register a (dst is read and written; T = a's type) |
| `extracti` | dst = element (index register b) of array register a; T = element type. The index has been bounds-checked |
| `inserti` | element b of array register dst = a |

### 4.5 References and memory

| Op | Meaning |
|---|---|
| `chkgen a` | **T-site `stale`** unless `load_u32(a.addr − a.hoff) == a.gen`; the report says `poison` when the header has the POISON flag. a is any reference-shaped register (`*T`, slice, string, `any`) |
| `load` | dst = memory at a.addr + b (constant), dst's type. No check (preceded by `chkgen` or known frame-local) |
| `store` | memory at a.addr + b = c; T = stored type. `c = 0` stores the zero value (types whose zero value is all zero bytes) |
| `refoff` | dst = a with addr and hoff advanced by constant b (`&p.f`) |
| `refidx` | dst = a with addr and hoff advanced by b × size_of(pointee of dst) (`&s[i]`) |
| `subslice` | dst = a[b .. c] (a: slice, string or `*[N]T`; bounds already checked): addr/hoff advanced by b × element size, len = c − b |
| `frameref` | dst = reference to this invocation's boxes at constant offset a (spec §14.6), gen = the frame header's current generation |
| `mkany` | dst = `any{ref a, type id b (constant)}` |

The generation check and the access are separate instructions so that a
backend may remove dominated checks (spec §14.5). Loads and stores of
boxed locals of the current function carry no `chkgen`: their frame is
alive by construction.

### 4.6 Checks and traps

| Op | Meaning |
|---|---|
| `chkbounds a, b` | **T-site `bounds`** unless 0 ≤ a < b (unsigned compare) |
| `chkslice a, b, c` | **T-site `bounds`** unless 0 ≤ a ≤ b ≤ c |
| `chkstrb a, b` | **T-site `string boundary`** if index b (0 ≤ b ≤ len, already checked) of string a is inside a code point. Reading the byte at b < len generation-checks a (**`stale`**) |
| `chk a` | **T-site** (the site's kind: `assert`, `requires`, `ensures`, `unwrap`, `placeholder` …) unless bool a |
| `chktid a, b` | **T-site `any type`** unless `any` a has type id b |
| `trap a` | terminator: trap with the site's kind; a = list of message arguments formatting the site's `fmt` (`panic`, `assert` with a message) |

### 4.7 Calls

Results are written to the registers of the list `dst` (list 0: none).

| Op | Operands |
|---|---|
| `call` | a = IR function, b = argument list |
| `calli` | a = function value register, b = argument list; calling the poison function traps (`poison`) |
| `callf` | a = data offset of the `#foreign` symbol, c = its length, b = argument list (C ABI; ≤ 1 result) |
| `intrin` | a = intrinsic (`ir.Intrin`), b = argument list, T = the `$T` of a generic `std/raw` intrinsic |
| `dstore a` | stores a into this invocation's error-detail slot, if it has one (below) |

Intrinsics (which function of std is one: `check/supplied.w`): the
`std/raw` functions (spec §18.5; `make_ptr`/`make_slice`
read the generation from the header; `block_of`/`slice_block` (non-empty)
generation-check), `type_name(id)`, `error_name(e)`, `error_message(e)`,
`utf8_decode(s, i) -> (rune, size)` (generation-checked; used by `for c in
s`), `static_key`, `prof_now` and `prof_record` (§4.8), `value_words` and
`value_names` (the value table below), and, in the compile-time module only, the type queries `type_size`,
`type_align`, `type_zeroable`, `type_info`, `field_info`, `member_info`,
`variant_info`, `param_info` and `result_info` of a `type` value that is
not comptime-known (spec `ct.typeinfo.known`; the result type is the
destination's; `interp/ctinfo.w`), and, for a code generator only
(`Lowerer.platform`), the **platform intrinsics** of the runtime: calls of
the placeholder functions `tp`, `set_tp`, `fp`, `info`, `ctx_save`,
`ctx_restore` of `std/rt` and, on linux-aarch64, of `std/raw.syscall`
(`docs/native-aarch64.md` §5; the C target compiles `tp`, `set_tp`, `fp`
and `info` as C and has no use for the others). Arguments are evaluated left to right
before the call. The flag `checked` (`IRI_CHECKED`, set only by the
cleanup of §9.1) on `block_of` and `utf8_decode` says that their
generation check is dominated by an earlier one and is omitted.

**The value table** (`ir/values.w`, spec `trap.format.values`): the
words and names that `std/rt/value` walks to write a value. A node is a
kind word followed by the words of its kind (the layout is documented in
`std/rt/value/value.w`); `words()[0]` is the number of type ids and
`words()[1 + id]` the node of type id `id` (0: not described). Nodes for
the parts of aggregates have no type ids. A code generator builds the
table after `backend.close` knows the functions it emits, from the type
ids of the `mkany`s it emits and the aggregate arguments of `trap`s, and
puts it in the static data; `value_words`/`value_names` return it. The
interpreter builds it from its own type ids on first use. Two flags keep
it out of programs that never write such a value: `IRI_VARG` on a
`mkany` that passes an argument to a `..any` parameter, and `IRI_LAZY`
on the `func` in `std/rt/value.formatter`, which `backend.close`
replaces by `zero` unless some `IRI_VARG` `mkany` outside the runtime
has a described type or a `trap` has an aggregate argument.

Passing a register to a call is **by value**: the callee's parameter is a
new register holding a copy of the argument (an aggregate register is
copied as a whole), and the callee cannot observe later changes to the
caller's register, nor the caller changes to the parameter (parameters are
immutable, spec §9.2). Whether a backend passes a large aggregate as a
hidden reference to a caller-owned copy instead of in registers or on the
stack is a backend decision that spec §7.13 permits because it cannot
change the program's behaviour; the IR does not express it.

A call of an instantiation of a generic function (spec §12) is an
ordinary `call` of that instantiation's IR function: compile-time (`$`)
arguments are not passed, only the runtime ones, in parameter order.

**Error details** (spec §10.5). A function whose last result is
`Error(D)` has, besides its results, a *detail slot*: the caller's place
for the detail. Its IR results are the ordinary ones (the `Error` last);
the detail is not a result. Two `call`/`calli` flags say what the call does
with the callee's slot:

- `detail` (`IRI_DETAIL`): the caller receives the detail. The last
  register of `dst` is the detail (type D); it is zero before the callee
  runs (the backend zeroes it), and after the call it holds what the
  callee stored, or zero.
- `fwd` (`IRI_DFWD`): forwarding (`return f(...)`, spec
  `err.detail.forward`, and `x := f(...) else return` with identical
  detail types, `stmt.else.return`): the callee gets this invocation's
  own slot, so its detail reaches this function's caller directly. (A
  callee stores its slot only when it returns an error, so after a
  successful call the slot still holds zero.)

Without either flag the callee has no slot and its detail stores do
nothing. Inside a function, `dstore a` (no result) stores a — a value of
the function's detail type — into its slot if the caller gave one; lowering
emits it on the error path of `return e, d` after evaluating d (only when e
is not `ok`, spec `err.detail.eval`). A detail type of size 0 (`NoDetail`,
`struct {}`) has no slot at all: lowering emits neither flag nor `dstore`,
and the detail register of an N+1 binding is a `zero`. Backends pass the
slot as a hidden trailing pointer argument (0: none), only for functions
whose detail type has a size, so plain `Error` functions pay nothing.

### 4.8 Static ids and instrumentation

Spec §13.11, §23.9. A `StaticId` is a struct of one `u32`, its number: after checking, keys get the numbers 1… in the order (registry type, key bytes), so that `static_id(R, k)` is a constant, `static_count(R)` a constant and `static_at(R, i)` a bounds check and an addition. The module's key table `keys` (per number: the key, a data span; 0 is `""`) goes into the executable (the info table's `INFO_KEYS`/`INFO_NKEYS`). In the compile-time module the number of a key is its registry entry + 1, and the table grows as `static_id` calls are lowered; `static_count` and `static_at` lower to a trap of the site kind `ct_whole` (E0905).

| Intrinsic | Meaning |
|---|---|
| `static_key(id) -> string` | the key of number `id` (`u32`), `""` if none |
| `prof_now() -> int` | the runtime's monotonic clock in ns from its first reading |
| `prof_record(kind, id, at, amount)` | four `int`s: append an event to the current thread's buffer (kind 0 begins a zone, 1 ends the innermost open zone, 2 adds `amount` to counter `id`) |

- Direct calls of `prof.now` and `prof.record` (`std/prof`) lower to `prof_now` (wrapped into a `Stamp`) and `prof_record` (the kind, the id's number and the stamp's field as `int`s); the arguments are lowered as for any call. Without `--instrument=zones`, and in the compile-time module (`instr.ct`), neither intrinsic is emitted (a stamp is zero). The stubs' bodies are calls of themselves, so a function value of either reaches the same intrinsic.
- `prof_now` is pure; `prof_record` does not trap, read or write program memory, and is not an observable effect, but it stays in order with calls (zones must stay nested).
- The runtime (`interp/instr.w`, `std/rt/instr.w`, the text in `std/rt/report`) pairs the events into zones, names them by the key table, closes every open zone at a trap (marked `"args": {"trap": true}` in the trace) and writes the outputs after the trap report.

### 4.9 Frames and control flow

| Op | Meaning |
|---|---|
| `frame_enter a` | first instruction of a function with boxed locals: obtain the frame header and a bytes of boxes (spec §14.6); traps `frame region` when exhausted |
| `frame_exit` | before every `ret` of such a function: pop the boxes, bump the frame header's generation |
| `jmp a` | to block a |
| `br a, b, c` | to block b if bool a, else c |
| `switch a, b, c` | b = list of (constant index, block) pairs; to the block whose constant equals integer a, else c |
| `ret a` | return the registers of list a |
| `unreachable` | cannot execute (exhaustive switches, ends of functions that cannot fall off) |

### 4.10 The error trace

Spec §10.4. Every thread of execution has a 272-byte trace block: a ring of
32 records and four counters. The plan (`lower/ltrace.w`) is a pre-pass over
each function body that mirrors the lowering: it decides which Error locals
are direct reads (a bitset, joined by AND at merges, loops iterated to a
fixed point), which guarded blocks are handlers that hold, and what each
`return` of an error pushes.

```
  block (per thread)            record (8 bytes)
  +-----------------------+     +-------------------------------+--------+
  | ring[32] {sk, code}   |     | site<<9 | back<<3 | ends<<2 | kind | code |
  +-----------------------+     +-------------------------------+--------+
  | n | held | lo | depth |     kind: 0 origin, 1 during, 2 propagate, 3 spawn
  +-----------------------+     back: records to the one below in the trace
```

| Op | Meaning |
|---|---|
| `trace_ret a, b, c` | the push of the return of `ret` below, of Error register a; b packs k (bits 0-7), i (8-15), the case (16-17: top, handled, new) and hold (20); c its `trace` site |
| `trace_exit a` | after the defers of a return that holds: cut above its record, end its hold |
| `trace_enter` | at the entry of a handler that does work: hold the record on top |
| `trace_release` | on every exit of such a handler, after its defers |
| `trace_release_ok a` | on an exit of a handler by a `return` whose error a may be `ok`: release only if a is `ok` (a non-`ok` return ended the hold itself) |

- `trace_ret` and `trace_exit` are **tested** (flag `IRI_TESTED`, dumped
  `trace_ret_if`, `trace_exit_if`) when a may be `ok`: they happen only if
  it is not; untested, a is known not `ok`.
- A `return` ends the k innermost holds, cuts the stack (`top`: the source's
  record is on top; `handled`: above handler i's record; `new`: above the
  held record), pushes `propagate`, `during` or `origin`, and holds the
  record if defers or a detail operand follow (`trace_exit…` then ends it).
- The tested ops come **after the results are assigned**, on the error
  result register, so the success path pays one compare-and-branch at a
  forwarding return and nothing elsewhere: returns inside an error branch,
  of a constant error or with a detail operand use the testless forms in
  code that runs only on failure. Event-free handlers emit nothing.
- In `std/rt` and `std/rt/report` only functions tagged
  `#tag implements("Type.member")` trace (case `new`, at a `trace` site
  whose fmt is the member's display name, `std/core.Fs.open`).
- `--error-trace=off` (`Lowerer.trace`) emits no trace op in the program's
  module; the compile-time module always traces. Calls within contract
  conditions reach **trace-free variants** (`IRF_NOTRACE`, `callee_of`):
  copies of the callee lowered without trace ops.
- None of the ops is a call for register allocation, none defines a
  register, and `ir.clean` does not treat them as barriers.

| Intrinsic | Meaning |
|---|---|
| `trace_block() -> uint` | the address of the current thread's trace block (`std/rt/value`, for `std/errors`) |
| `trace_site(site, which) -> string` | the file (0) or function (1) text of a site |

## 5. Lowering

One pass over a checked function body, using the checker's per-node
annotations (the type, the constant value, the symbol, the implicit
conversion).

- **Prologue.** Block 0 holds `frame_enter` (dropped if there are no
  boxes), then every constant and frame reference of the function,
  materialised once and cached by value; these registers are never written.
  Code starts in block 1 (merged into block 0 at the end when possible).
- **Variables.** A local lives in one register, except *memory locals* —
  boxed locals (`S_BOXED`) and locals whose type contains an array by
  value — which live in the frame's boxes (`frameref` + `load`/`store`,
  no generation check). Each memory local has its own box for the whole
  invocation (spec §14.6). A declaration adopts a fresh temporary as the
  variable's register when possible. Parameters and bindings (`for`, `if
  v :=`, `case .v(x)`) are immutable registers.
- **Expressions.** Constant-valued nodes become `const`/`str`/
  `blob`/`func`/`zero`. Evaluation order is left to right. `&&`/`||`/`!`
  in conditions lower to branches; as values they materialise a `bool`.
  Implicit conversions: `T → ?T` (wrap), `..any` boxing
  (the value is stored in a per-call-site box and `mkany` refers to it),
  `_` (the poison value of §5.21: zero for zeroable types, poison
  references/functions, the first enum member).
- **Places.** A place is either a register (+ constant offset: fields of a
  register variable, updated with `insert`) or memory: a base reference +
  constant offset + up to four pending index steps. Steps are resolved on
  access: each emits `chkbounds` against the static array length or the
  slice's `len`, then `refidx`; then `chkgen` (unless frame-local) and
  `load`/`store`. So `a.b[i].c = x` on a struct reached through a pointer
  is: bounds check, `refidx`, `chkgen`, `store` at the field offset.
  `p op= e` evaluates the place once.
- **Multiple assignment** evaluates places, then values (copied out of
  variable registers), then stores left to right (spec §8.1).
- **Calls.** Arguments are lowered with conversions; variadic arguments
  are stored in a per-call-site box array and passed as a slice (`..s`
  passes the slice itself). Calls to `std/raw` functions become
  `intrin`. `#foreign` calls become `callf`.
- **Control flow.** `if`, `while`, `for` (ranges, slices, `*[N]T`, array
  places and array values, strings via `utf8_decode`, `&x` forms),
  labelled `break`/`continue`, `switch` (values, enum members, unions
  and pointers to unions via the tag, `any` via the type id; bindings are
  copies of the payload / generation-checked loads). Range bounds and
  iterated sequences are evaluated once.
- **Defer.** A stack of deferred statements per open block; every exit
  path (end of block, `break`/`continue` to an outer loop, `return`) emits
  the deferred statements of the blocks it leaves, innermost first.
- **Return.** Values are evaluated, a `return _, e` checks that `e` is
  not `ok` (`chk`, site `placeholder`), the values are moved to the result
  registers, defers run, then control reaches the epilogue: `ensures`
  clauses (only when the last result is an `Error` equal to `ok`, or
  always when there is no `Error` result), `frame_exit`, `ret`.
- **Contracts.** `requires` clauses are checked at entry (site kind
  `requires`; the report's "called from" line is the caller's call site, so
  the caller is blamed); `old(e)` values are computed at entry after the
  requires clauses; `ensures` run in the epilogue (blaming the callee).
  `audit` clauses and statements are lowered only when audits are enabled
  (`lower.init`'s `audits`: default on, off with `--release` or `--audit=off`).
- **Reachability.** The checker marks statements of instantiations (and of
  functions nested in them) per instance: a statically unreachable rest of a
  block (spec `stmt.reach.static`) becomes `unreachable`; a static `if` or
  `switch` lowers only the selected branch or clause.
- **Trap statements** (spec `ct.trap.stmt`). A marked statement, or an
  excluded operand (the right operand of `&&`/`||`, an `assert`'s message
  arguments, a `return`'s detail operand), is lowered as its source-order
  prefix up to the trapping node, then the trap:

  ```
  stmt:   return pair(log(sys) + a[i], field_info(t, 0).offset)
  ir:     call log; chkbounds i, len; load a[i]      (the prefix)
          trap [] (site: requires, "precondition failed", the report's
                   location, condition, name override and notes)
          unreachable
  ```

  Left places are lowered with `place()` (their checks deferred, then
  dropped); `p op= e` loads `p` first; compile-time operands come first.
  For an unfolded fold, the fold's node itself is lowered (it traps as a
  run-time operation with constant operands) and the prefix ends there.
- **Cleanups** at the end of each function: jump threading, `jmp` to a
  bare `ret` becomes `ret`, a block whose only predecessor jumps to it is
  merged, unreachable blocks and NOPs are dropped, blocks are renumbered
  in creation order (so the dump is stable).

## 6. Dump format (`w dump-ir`)

```
func NAME : TYPE
  params N, regs M[, box B]
  bK:
    %D TYPE = op operands  !site-kind line:col ["condition"]
```

Stores, checks, jumps and calls without results print no `%D TYPE =`.
Calls print `(%r1 T1, %r2 T2) = call f(%a, %b)`, followed by ` detail` or ` fwd` for the detail-slot flags (§4.7). Blobs print their bytes in hex
and relocations as `@offset=…`. `w dump-ir` prints the root module's
functions in declaration order (`--all`: every module), `--release` lowers
without audits. With `--target=T` it prints instead every function a build
for T emits (std/rt's, instances and trace-free variants included), lowered
and cleaned as the code generator gets them, in code order; for
linux-aarch64 each block line carries the byte offset of its code in the
function's (`bK: @OFF`) and a last `stubs: @OFF` that of the out-of-line
code. The details of the format are each implementation's own
(`compiler/SPEC-GAPS.md` G27): it is a debugging aid, free to change, and
no tool reads it; w1's golden tests check one line of it
(`compiler/tests/golden/dump_cond`).

## 7. The interpreter

### 7.1 Memory model

The interpreter does not hand out host pointers. A W address is a 64-bit
*virtual* address `segment << 32 | offset`; each segment is one host
buffer of at most 4 GiB that only the interpreter points into (so it can be
reallocated), and every access checks the offset against the segment's
size — wrong unsafe code gets a trap (`invalid access`), never host memory
corruption. This matters for compile-time execution (spec §13.1: "unsafe
raw accesses are checked against the interpreter's allocations").

| Segment | Contents |
|---|---|
| 0 | none: address 0 is never valid |
| 1 code | no memory. A function value is `1 << 32 | IR function id`; id 0 is the poison function; `HOSTBIT | k` is host function k |
| 2 static | [0, 16) the poison header (gen 0, STATIC\|POISON, size 64), 64 zero bytes, the static header at 80 (gen 0, STATIC), string data from 96 (`m.data`) |
| 3 frame | the frame region: a header pool (2 MiB, 131 072 headers), then a 64 MiB box stack |
| 4 host | objects made by the host (the System, capability structs, `args`, `env` results) under a static header |
| 5… | one segment per heap allocation: header at offset 0, payload at max(16, align) |

Headers, generations and flags are exactly those of spec §14.3; `free`
bumps the generation, releases the payload and keeps the 16-byte header
readable forever (I1, I4), so a stale reference into freed memory always
finds a header whose generation differs. The frame region follows the
recommended layout of `design.md` §3.3 (`slot[depth]` → header; a retired header
is replaced from the pool; `design.md` §3.3). The pool size is
implementation-defined: spec `limit.rt.frames` requires only that 10 000
nested invocations with boxed locals (and 64 MiB of boxes) fit, so a
recursion of boxed frames deeper than the pool may trap `frame region`
before the call limit traps `stack overflow` (both resource traps are
implementation-defined beyond the minimums, `trap.msg.impl_defined`).
w1 uses a 2 MiB pool (131 072 headers).

### 7.2 Prepared code

Each IR function is translated on its first call into prepared
instructions (`XIns`: 16-bit op, 16-bit variant, five 32-bit operands):
registers become byte offsets in the frame (integer and float registers
take one 8-byte slot, aggregates their size rounded to 8), operand types
become variants (integer kind = width + signedness, float width, byte
size), constants are decoded and relocated, and jump targets become
instruction indices. The main loop is a `switch` over prepared
instructions with an explicit call stack: W recursion never recurses in C
(only host functions that call back into W, e.g. `fs.list_dir` calling the
allocator, nest). Frames live on a fixed 32 MiB value stack; more than
100 000 frames or a full value stack trap with `stack overflow`. No
per-instruction allocation happens.

The trace ops are not in the hot `switch`: `prepare` expands each tested
op into the existing `br` on the error register plus an out-of-line
`.trace_ret` (with a sub-op for ret, exit, enter and release) and `jmp`
back at the end of the function's prepared code, so the success path runs
the one `br` the design counts. Instruction counts (`--ct-steps`,
profiles) count the expanded code. A fresh trace block is taken for each
compile-time evaluation and for `main` and each test; host capabilities
that fail push one record at their member (`interp/trace.w`).

64-bit integers are `unsigned long` when that type is exactly 64 bits;
otherwise (and with `-DW_EMULATE_I64`, tested by `make test-emul`) the
`u64` module's two-halves emulation is used. Memory is little-endian
target layout regardless of the host.

### 7.3 Traps

A trap formats the report of spec §17.2 and `longjmp`s to the innermost
protected call (a test, a compile-time evaluation or `main`):

```
trap: <kind>: <message>
  at <file>:<line>:<col> in <function>
  condition: <source text>          (assert, audit, requires, ensures)
  called from <file>:<line>:<col>   (requires; a trap located in std)
```

Files of std modules print as `std/<module>/<file>.w`. `w run` writes the
report to stderr after flushing stdout and exits with status 134 (what
`abort()` gives in a shell). Kinds beyond spec §17.1 that only the
interpreter can produce: `invalid access` (unsafe code broke an
invariant; spec `trap.kinds.ub`), `unsupported` (a `#foreign` function
outside the interpreter's host table, spec `build.driver.run_foreign`)
and `step limit` (compile time only, reported as E0902). An
implementation may also report its own defects (w1: `internal error`
for an executed `unreachable` or an unknown instruction); those are not
trap kinds (spec `trap.kinds.only`).

### 7.4 The host System

`w run` builds a `System` (spec §18.2) in the host segment. Every
capability's `data` is an `any` with the reserved type id `0xFFFFFFF0`
(`any_type_name` prints `host`) referring to a small host object; its
function fields are host functions:

- `alloc`: one segment per allocation (honours the allocator contract,
  rejects bad alignment, traps `bad free` on double free, interior, static
  or frame references);
- `stdout`/`stderr`/`stdin`: C stdio; `fs`: `fopen`/`fread`/`fwrite`/
  `fseek`/`remove`, directory listing through the POSIX hook;
  `clock`: `clock_gettime` (C89 `clock`/`time` with `-DW_NO_POSIX`);
  `process.env`: `getenv`.
- `#foreign` calls use a fixed table: `strlen`, `memcpy`, `memset`,
  `puts`, `putchar`, `abs` (a `"lib:"` prefix is ignored).

`w test` runs each test of the root module in the same interpreter: a
trap fails the test (and resets the call stack and frame region); the
test `System` has empty `args`, captured `stdout`/`stderr` (printed only
on failure) and a leak-checking `alloc`: allocations made through it and
not freed when the test returns fail the test, listing the size and the
allocation site in user code. Output: `test "name" ... ok|FAIL`, then
`N passed, M failed`; exit status 1 if any test failed.

## 8. Compile-time execution and generics

Compile-time execution (spec §13) uses this IR and this interpreter inside
the checker. w1's implementation (`check/ctexec.w`, `check/generic.w` and
`ct/`) is described in `compiler/README.md` "Generics and compile-time
execution"; the points that concern the IR are:

- **Two IR modules.** Compile-time code runs in a *compile-time module*
  (`lower.init_ct`: audits on, no instrumentation) with an interpreter
  whose trap reports include the compile-time call stack. It lives only
  while checking: the program's module is lowered afresh afterwards, so
  nothing of compile-time execution reaches the program except
  materialised values. Error ids are numbered before checking (error
  declarations are syntactic), so compile-time code sees the final ids.
  Type ids are not: in the compile-time module a type's id is its type
  index, used internally by `any`; `type_id` itself traps at compile time
  and `type_name` of an id uses the type's name directly.
- **Thunks.** A constant position whose expression did not fold
  (constant initialisers, array lengths, enum values, `$` arguments, case
  values, `#run` operands; spec §13.1) is lowered into a nullary IR
  function (`IRF_THUNK`, `lower.thunk`) and run. The result bytes are
  converted to a checker value by the type's target layout (numbers, bool,
  rune, enums, `Error`, strings copied out, function values, type values,
  and arrays/structs/optionals/unions of these — spec §13.3; references,
  slices, `any`, `rawptr` are rejected). The value is stored on the
  expression, so later stages see a folded constant and lowering
  materialises it (a blob, strings into static data).
- **Suspension.** A function is executable once its body is checked. A
  call of a function whose body is not checked yet stops the run; the
  checker checks that body and runs the evaluation again. Cycles are
  reported at the expression of the cycle's first evaluation in source
  order (spec `ct.cycle.report`).
- **Limits.** Each evaluation has a step limit (`--ct-steps`, default
  10⁹, spec §13.5); spec `limit.ct.step_count` allows any count that
  charges every call and loop iteration and no more than one step per
  instruction (w1 charges jumps, branches and calls). Exceeding it or any
  trap is a compile error at the constant position with the trap report
  and the compile-time call stack.
- **Constant-argument requires** (spec §9.5). After checking, a requires
  clause of a direct call whose used parameters all have comptime-known
  arguments (a variadic parameter only through `len`) is evaluated by a
  thunk of the callee's clause with the parameters bound to constants
  (`lower.call_thunk`). Step limit 10⁵; on exceeding it the check is left
  to run time. Results are cached by (function, clause, argument values).
- **Instantiations** (spec §12). Every instantiation is a checker
  function with its own annotations of the generic's subtree, so
  instantiations are lowered whenever they are needed, at compile time or
  after checking. Its IR function has only the runtime parameters; `$`
  parameters are constants inside the body.

## 9. The consumers

- **The C backend** (w1 `cgen`; design.md §13.1,
  `compiler/README.md`). One C local per register; `extract`/`insert`
  become member accesses (the layouts are the C layouts) or `memcpy`;
  each trapping instruction becomes a pre-check calling a cold trap of the
  runtime (`std/rt`, compiled with the program as on native) with its site;
  `frame_enter`/`frame_exit` call the runtime's frame region. Static data becomes one C array behind the static and
  poison headers; blob relocations become initialisers.
- **The native backend** (w1 `native`, `docs/native-aarch64.md`). Each
  instruction becomes a short fixed sequence over registers given by a
  linear-scan allocator; sites become entries of a static table read by
  the runtime's trap path (`std/rt`).

In w1 both backends start from the same program pass (`backend`): it
lowers on demand everything reachable from the roots (main, the tests or
the library, plus the runtime's entry point; every instruction adds the
runtime functions its code may call, `backend.rt_calls`), cleans each
function (§9.1),
finds the address-taken functions and the recursive components of the
call graph (a `calli` may reach every address-taken function of its type;
these get stack probes), and numbers the trap sites the code refers to
and gives their texts. The operand table (`ir.roles`, with `ir.uses` and
`ir.defs` over it), the definition and read counts `clean` leaves, and the
integer helpers (`ir.norm_bits`, `ir.int_range`, `ir.cast_checks`,
zero templates) are shared too.

### 9.1 The cleanup (`ir.clean`, w1)

Before a backend translates a function, w1 rewrites it in place:

1. A check dominated by an equal earlier check in the same block is
   removed (spec `opt.check.dominated`): a `chkgen` of a header checked
   since the block began with no call (`call`, `calli`, `callf`),
   `frame_exit` or memory-writing or runtime-calling intrinsic in between
   (a reference derived by `mov`, `refoff`, `refidx` or `subslice` has
   its base's header; a redefinition starts a new version); a `chkbounds`
   of the same unchanged registers as an earlier one (at most 16 per block
   are remembered), or of block-0 integer constants defined once that
   pass. The generation check of `block_of` and `utf8_decode` counts as a
   check, and is flagged `checked` when dominated.
2. Pure instructions (no effect, no trap: values, wrapping and float
   arithmetic, non-string comparisons, unchecked casts, aggregates,
   `load`, reference arithmetic, `frameref`, `mkany`, the reading
   intrinsics) whose results no remaining instruction reads are removed.
   One backward pass over the function counts reads; a pure instruction
   whose result is not read yet is set aside, and is kept after all (with
   what it reads, transitively) when an earlier instruction turns out to
   read it. This finds the same instructions as iterating to a fixed
   point.
3. Each block that changed is compacted in place: its kept instructions
   move to its front and its length shrinks (the slots after it are
   unused). The counts of definitions and reads of each register
   (`Cleaner.ndef`, `Cleaner.nuse`) are left for the backends.

The interpreter executes uncleaned IR; the result is the same, since
only checks that cannot fail and values nobody reads are removed.
