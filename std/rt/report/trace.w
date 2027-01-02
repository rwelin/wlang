// trace.w: the error trace's block operations and its part of a trap
// report (spec §10.4, docs/ir.md §4.10), over a block that the runtime
// (std/rt/etrace.w) and the interpreter (compiler/src/interp/trace.w)
// each reach through a Trace.
//
// The block, 68 u32 words:
//
//   ring[32] {sk, code}      sk = site << 9 | back << 3 | ends << 2 | kind
//   n, held, lo, depth       words 64, 65, 66, 67
//
// n is the height (records pushed minus removed), held the height + 1 of
// the held record (0: none), lo the low watermark (records below it are
// lost), depth the number of holds in effect. A held record's `back` is
// how far below it the previously held record is (0: none; 32: 32 or
// more, that record is lost). std/errors reads the block.

// A trace block: ld and st read and write its word i (0 to 67).
pub Trace :: struct {
    pub data: any
    pub ld:   fn(data: any, i: int) -> u32
    pub st:   fn(data: any, i: int, v: u32)
}

W_N     :: 64
W_HELD  :: 65
W_LO    :: 66
W_DEPTH :: 67
CAP     :: 32

pub K_ORIGIN : u32 : 0
pub K_DURING : u32 : 1
pub K_PROP   : u32 : 2

// The packed operand of a failing return (compiler/src/ir tr_pack): k in
// bits 0-7, i in 8-15, the case in 16-17 (0 its error's record is on
// top, 1 the handled error of the handler i holds above, 2 a new error),
// hold in bit 20.
CASE_TOP     : u32 : 0
CASE_HANDLED : u32 : 1
HOLD         : u32 : 0x10_0000

tg :: fn(t: Trace, i: int) -> int { return cast(int, t.ld(t.data, i)) }
ts :: fn(t: Trace, i: int, v: int) { t.st(t.data, i, truncate(u32, cast(u64, v))) }
tback :: fn(t: Trace, k: int) -> int { return cast(int, t.ld(t.data, 2 * (k % CAP)) >> 3 & 63) }

tpush :: fn(t: Trace, site: u32, kind: u32, code: u32) {
    audit(site < 0x80_0000)                 // sk keeps 23 bits of site
    n := tg(t, W_N)
    t.st(t.data, 2 * (n % CAP), site << 9 | kind)
    t.st(t.data, 2 * (n % CAP) + 1, code)
    n += 1
    ts(t, W_N, n)
    if n - tg(t, W_LO) > CAP { ts(t, W_LO, n - CAP) }
}

tcut :: fn(t: Trace, n2: int) {
    ts(t, W_N, n2)
    if n2 < tg(t, W_LO) { ts(t, W_LO, n2) }
}

tprev :: fn(t: Trace, held: int, d: int) -> int {
    if d <= 0 { return 0 }
    r := held - 1
    lo := tg(t, W_LO)
    if r < lo || tback(t, r) == CAP { return lo }
    return r - tback(t, r) + 1
}

tset_back :: fn(t: Trace, p: int) {
    r := tg(t, W_N) - 1
    if r < 0 || r < tg(t, W_LO) { return }
    k := 0
    if p != 0 { k = r - (p - 1) }
    if k > CAP { k = CAP }
    if k < 0 { k = 0 }
    i := 2 * (r % CAP)
    t.st(t.data, i, t.ld(t.data, i) & ~cast(u32, 63 << 3) | cast(u32, k) << 3)
}

twalk :: fn(t: Trace, k: int) -> int {
    h := tg(t, W_HELD)
    d := tg(t, W_DEPTH)
    for i in 0..k {
        d -= 1
        h = tprev(t, h, d)
    }
    return h
}

// A failing return of error code at site (err.trace.push); p is its
// packed operand.
pub trace_ret :: fn(t: Trace, p: u32, site: u32, code: u32) {
    k := cast(int, p & 0xFF)
    ev := twalk(t, k)
    lost := ev != 0 && ev - 1 < tg(t, W_LO)
    c := p >> 16 & 3
    if c == CASE_TOP {
        tpush(t, site, K_PROP, code)
    } else if c == CASE_HANDLED {
        tcut(t, twalk(t, cast(int, p >> 8 & 0xFF)))
        tpush(t, site, K_PROP, code)
    } else {
        held := tg(t, W_HELD)
        tcut(t, held)
        if held != 0 { tpush(t, site, K_DURING, code) } else { tpush(t, site, K_ORIGIN, code) }
    }
    if lost { ev = tg(t, W_LO) }
    if p & HOLD != 0 {
        tset_back(t, ev)
        ts(t, W_HELD, tg(t, W_N))
        ts(t, W_DEPTH, tg(t, W_DEPTH) - k + 1)
    } else {
        ts(t, W_HELD, ev)
        ts(t, W_DEPTH, tg(t, W_DEPTH) - k)
    }
}

// The end of a holding return, after its defers: everything above its
// record is removed and its hold ends.
pub trace_exit :: fn(t: Trace) {
    tcut(t, tg(t, W_HELD))
    trace_release(t)
}

// A handler's block is entered: it holds the record on top.
pub trace_enter :: fn(t: Trace) {
    tset_back(t, tg(t, W_HELD))
    ts(t, W_HELD, tg(t, W_N))
    ts(t, W_DEPTH, tg(t, W_DEPTH) + 1)
}

// A handler's block is left: its hold ends.
pub trace_release :: fn(t: Trace) {
    d := tg(t, W_DEPTH) - 1
    if d < 0 { d = 0 }
    ts(t, W_DEPTH, d)
    ts(t, W_HELD, tprev(t, tg(t, W_HELD), d))
}

// Writes the trace of the error being handled, if a record is held
// (trap.report.backtrace):
//
//   "  trace of the error being handled (CODE):"      (no "(CODE)" when lost)
//   "    FUNCTION  LOCATION  CODE[  (origin)]"        (CODE when it changes)
//   "    while handling:"                             (between a during record and the next)
//   "    … earlier entries lost"                      (when incomplete)
//
// text writes a record's text to w: which 0 the location of site x, 1 its
// function or capability member, 2 the name of error code x.
pub write_held :: fn(w: *Writer, t: Trace, text: fn(data: any, w: *Writer, which: int, x: u32)) {
    held := tg(t, W_HELD)
    if held == 0 { return }
    n := tg(t, W_N)
    lo := tg(t, W_LO)
    k := held - 1
    put(w, "  trace of the error being handled")
    if k < lo || k >= n {
        put(w, ":\n")
        trace_lost(w)
        return
    }
    put(w, " (")
    text(t.data, w, 2, t.ld(t.data, 2 * (k % CAP) + 1))
    put(w, "):\n")
    last: u32 = 0
    for i in 0..CAP {
        sk := t.ld(t.data, 2 * (k % CAP))
        code := t.ld(t.data, 2 * (k % CAP) + 1)
        put(w, "    ")
        text(t.data, w, 1, sk >> 9)
        put(w, "  ")
        text(t.data, w, 0, sk >> 9)
        if i == 0 || code != last {
            put(w, "  ")
            text(t.data, w, 2, code)
        }
        last = code
        if sk & 3 == K_ORIGIN { put(w, "  (origin)") }
        put(w, "\n")
        if sk & 3 == K_ORIGIN { return }
        k -= 1
        if sk & 4 != 0 || k < lo || i == CAP - 1 { break }
        // between a during entry and the next one, as errors.write_trace
        if sk & 3 == K_DURING { put(w, "    while handling:\n") }
    }
    trace_lost(w)
}

trace_lost :: fn(w: *Writer) { put(w, "    … earlier entries lost\n") }
