// std/rt/etrace.w: the error trace of the compiled targets (spec §10.4,
// docs/ir.md §4.10).
//
// Each thread of execution has a trace block that `State.trace` points to
// (for the main thread and the tests, `State.tb`):
//
//   ring[32] {sk: u32, code: u32}   sk = site << 9 | back << 3 | ends << 2 | kind
//   n, held, lo, depth: u32         at 256, 260, 264, 268      272 bytes
//
// n is the height (records pushed minus removed), held the height + 1 of
// the held record (0: none), lo the low watermark (records below it are
// lost), depth the number of holds in effect. A held record's `back` is
// how far below it the previously held record is (0: none; 32: 32 or
// more, that record is lost). A site is a row of the site table. The
// interpreter has the same operations (compiler/src/interp/trace.w), and
// std/errors reads the block.
//
// The generated code calls tr_ret, tr_exit, tr_enter and tr_release, on
// the error path only: linux-aarch64 through hand-written wrappers that
// keep every register the code may hold a value in
// (compiler/src/native/native.w trace_wrapper), c directly.

TB_N     : uint : 256
TB_HELD  : uint : 260
TB_LO    : uint : 264
TB_DEPTH : uint : 268
TB_CAP   : int : 32

K_ORIGIN : u32 : 0
K_DURING : u32 : 1
K_PROP   : u32 : 2

// The packed operand of a return (ir.tr_pack): k in bits 0-7, i in 8-15,
// the case in 16-17 (0 its error's record is on top, 1 the handled error
// of the handler i holds above, 2 a new error), hold in bit 20.
CASE_TOP     : u32 : 0
CASE_HANDLED : u32 : 1
HOLD         : u32 : 0x10_0000

tg :: fn(b: uint, off: uint) -> int { return cast(int, ld32(b + off)) }
ts :: fn(b: uint, off: uint, v: int) { st32(b + off, truncate(u32, cast(u64, v))) }
tslot :: fn(b: uint, k: int) -> uint { return b + cast(uint, (k % TB_CAP) * 8) }
tback :: fn(b: uint, k: int) -> int { return cast(int, ld32(tslot(b, k)) >> 3 & 63) }

tpush :: fn(b: uint, site: u32, kind: u32, code: u32) {
    n := tg(b, TB_N)
    st32(tslot(b, n), site << 9 | kind)
    st32(tslot(b, n) + 4, code)
    n += 1
    ts(b, TB_N, n)
    if n - tg(b, TB_LO) > TB_CAP { ts(b, TB_LO, n - TB_CAP) }
}

tcut :: fn(b: uint, n2: int) {
    ts(b, TB_N, n2)
    if n2 < tg(b, TB_LO) { ts(b, TB_LO, n2) }
}

tprev :: fn(b: uint, held: int, d: int) -> int {
    if d <= 0 { return 0 }
    r := held - 1
    lo := tg(b, TB_LO)
    if r < lo || tback(b, r) == TB_CAP { return lo }
    return r - tback(b, r) + 1
}

tset_back :: fn(b: uint, p: int) {
    r := tg(b, TB_N) - 1
    if r < 0 || r < tg(b, TB_LO) { return }
    k := 0
    if p != 0 { k = r - (p - 1) }
    if k > TB_CAP { k = TB_CAP }
    if k < 0 { k = 0 }
    a := tslot(b, r)
    st32(a, ld32(a) & ~cast(u32, 63 << 3) | cast(u32, k) << 3)
}

twalk :: fn(b: uint, k: int) -> int {
    h := tg(b, TB_HELD)
    d := tg(b, TB_DEPTH)
    for i in 0..k {
        d -= 1
        h = tprev(b, h, d)
    }
    return h
}

trelease :: fn(b: uint) {
    d := tg(b, TB_DEPTH) - 1
    if d < 0 { d = 0 }
    ts(b, TB_DEPTH, d)
    ts(b, TB_HELD, tprev(b, tg(b, TB_HELD), d))
}

// A return of error code that pushes (err.trace.push): x is the site row
// << 32 | the packed operand.
tr_ret :: fn(x: u64, code: u32) {
    b := state().trace
    if b == 0 { return }
    site := truncate(u32, x >> 32)
    p := truncate(u32, x)
    k := cast(int, p & 0xFF)
    ev := twalk(b, k)
    lost := ev != 0 && ev - 1 < tg(b, TB_LO)
    c := p >> 16 & 3
    if c == CASE_TOP {
        tpush(b, site, K_PROP, code)
    } else if c == CASE_HANDLED {
        tcut(b, twalk(b, cast(int, p >> 8 & 0xFF)))
        tpush(b, site, K_PROP, code)
    } else {
        held := tg(b, TB_HELD)
        tcut(b, held)
        if held != 0 { tpush(b, site, K_DURING, code) } else { tpush(b, site, K_ORIGIN, code) }
    }
    if lost { ev = tg(b, TB_LO) }
    if p & HOLD != 0 {
        tset_back(b, ev)
        ts(b, TB_HELD, tg(b, TB_N))
        ts(b, TB_DEPTH, tg(b, TB_DEPTH) - k + 1)
    } else {
        ts(b, TB_HELD, ev)
        ts(b, TB_DEPTH, tg(b, TB_DEPTH) - k)
    }
}

// The end of a holding return, after its defers: everything above its
// record is removed and its hold ends.
tr_exit :: fn() {
    b := state().trace
    if b == 0 { return }
    tcut(b, tg(b, TB_HELD))
    trelease(b)
}

// A handler's block is entered: it holds the record on top.
tr_enter :: fn() {
    b := state().trace
    if b == 0 { return }
    tset_back(b, tg(b, TB_HELD))
    ts(b, TB_HELD, tg(b, TB_N))
    ts(b, TB_DEPTH, tg(b, TB_DEPTH) + 1)
}

// A handler's block is left: its hold ends.
tr_release :: fn() {
    b := state().trace
    if b != 0 { trelease(b) }
}

// std/rt/value.trace_block.
rt_trace_block :: fn() -> uint { return state().trace }

// std/rt/value.trace_site: the location (which 0) or function (1) text
// of site row k.
rt_trace_site :: fn(k: u32, which: int) -> string {
    st := state()
    i := 2
    if which != 0 { i = 4 }
    return text(st, site_field(st, k, i), site_field(st, k, i + 1))
}

// Starts a thread of execution (main, a test) on an empty trace.
trace_reset :: fn(st: *State) {
    unsafe { st.trace = cast(uint, raw.slice_block(st.tb[..]).addr) }
    mfill(st.trace, 0, 272)
}
