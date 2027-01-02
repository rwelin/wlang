// std/rt/trap.w: trap reports (spec §17.2) and the panic path
// (design.md §13.1), and the helpers generated code calls for strings,
// names and formatting.
//
// A site is an index into the program's site table: report.SITE_FIELDS
// u32 per site (the kind, location, function, condition and notes texts
// as offset/length pairs).  On
// linux-aarch64 the call table maps the return address of every call in
// generated code to its site (bits 0-29) and whether the call is in
// non-std code (bit 31) or in the runtime (bit 30); walking the
// frame-pointer chain through it gives "called from" lines, the location
// of a stack overflow and the innermost user call of an allocation (the c
// target has no call table: os.w entry_site, call_site, user_site).

CALL_USER : u32 : 0x8000_0000
CALL_RT   : u32 : 0x4000_0000
SITE_MASK : u32 : 0x3FFF_FFFF

site_field :: fn(st: *State, k: u32, i: int) -> u64 {
    return cast(u64, ld32(st.sites + cast(uint, 4 * (report.SITE_FIELDS * cast(int, k) + i))))
}

// The call-table entry of return address ra (0: none).
call_entry :: fn(st: *State, ra: uint) -> u32 {
    if ra < st.code || ra >= st.code_end { return 0 }
    w := cast(u32, (ra - st.code) / 4)
    lo := 0
    hi := st.ncalls
    while lo < hi {
        mid := (lo + hi) / 2
        x := ld32(st.calls + cast(uint, 8 * mid))
        if x == w { return ld32(st.calls + cast(uint, 8 * mid + 4)) | 0 }
        if x < w { lo = mid + 1 } else { hi = mid }
    }
    return 0
}

// The site of the call that created the frame with frame pointer f (0 for
// calls from the runtime).
caller_site :: fn(st: *State, f: uint) -> u32 {
    if f == 0 { return 0 }
    e := call_entry(st, cast(uint, ld64(f + 8)))
    if e & CALL_RT != 0 { return 0 }
    return e & SITE_MASK
}

// The site of the innermost call outside std on the chain starting at frame f.
user_call :: fn(st: *State, f: uint) -> u32 {
    p := f
    while p != 0 {
        e := call_entry(st, cast(uint, ld64(p + 8)))
        if e & CALL_USER != 0 { return e & SITE_MASK }
        p = cast(uint, ld64(p))
    }
    return 0
}

// ---- reports (std/rt/report) ------------------------------------------------------------------

// The report's writer, emptied: the start of every trap.
rep :: fn(st: *State) -> *core.Writer {
    // the rest of the trap path may use the stack reserve
    stack_reserve(st)
    st.rep.n = 0
    return &st.repw
}

// Field i of site k as text ("" for no site).
site_text :: fn(st: *State, k: u32, i: int) -> string {
    if k == 0 { return "" }
    return text(st, site_field(st, k, i), site_field(st, k, i + 1))
}

// The report of a trap whose message is the static text of site k.
rep_kind :: fn(st: *State, k: u32) -> *core.Writer {
    w := rep(st)
    report.head(w, site_text(st, k, 0))
    return w
}

// Ends the report of a trap at site k (cs: the call site of a failed
// precondition) and delivers it.  A trap located in std is "called from"
// the innermost call in non-std code (c: only test builds keep it, w_us).
rep_end :: fn(st: *State, k: u32, cs: u32) {
    c := cs
    if c == 0 && k != 0 && site_field(st, k, report.SITE_STD) != 0 { c = user_site(st, fp()) }
    report.location(&st.repw, site_text(st, k, 2), site_text(st, k, 4), site_text(st, k, 6), site_text(st, c, 2))
    report.put(&st.repw, site_text(st, k, 8))
    rep_trace(st)
    deliver(st)
}

// The trace of the error being handled, if any (trap.report.backtrace).
rep_trace :: fn(st: *State) {
    if st.trace == 0 { return }
    words: [68]u32
    for i in 0..68 { words[i] = ld32(st.trace + cast(uint, 4 * i)) }
    recs: [32]u64
    nr, inc := report.held_trace(words[..], recs[..])
    if nr == 0 && !inc { return }
    w := &st.repw
    if nr > 0 { report.trace_head(w, rt_error_name(truncate(u32, recs[0]))) }
    last: u32 = 0
    for i in 0..nr {
        r := recs[i]
        site := truncate(u32, r >> 32) >> 9
        code := truncate(u32, r)
        name := ""
        if i == 0 || code != last { name = rt_error_name(code) }
        last = code
        report.trace_line(w, r, site_text(st, site, 4), site_text(st, site, 2), name)
    }
    if inc {
        if nr == 0 { report.trace_head(w, "?") }
        report.trace_lost(w)
    }
}

// The end of every trap: in a test, back to the runner; otherwise flush
// stdout, report to fd 2, instrumentation output, SIGABRT.
deliver :: fn(st: *State) {
    if INSTRUMENT { close_zones(st, true) }
    if st.in_test {
        buf_put(&st.tout, st.rep.p, st.rep.n)
        stack_restore(st)
        resume(st)
    }
    flush_out(st)
    if st.rep.n > 0 { _ = write_fd(2, st.rep.p, st.rep.n) }
    if INSTRUMENT { instr_out(st) }
    abort()
}

// ---- the traps of generated code ------------------------------------------------------------

trap :: fn(k: u32, moff: u32, mlen: u32) {
    st := state()
    report.put(rep_kind(st, k), text(st, cast(u64, moff), cast(u64, mlen)))
    rep_end(st, k, 0)
}

trap_requires :: fn(k: u32) {
    st := state()
    cs := entry_site(st, fp())
    report.put(rep_kind(st, k), "precondition failed")
    rep_end(st, k, cs)
}

trap_bounds :: fn(k: u32, i: u64, sgn: u32, n: u64) {
    st := state()
    report.bounds(rep(st), i, sgn != 0, n)
    rep_end(st, k, 0)
}

trap_slice :: fn(k: u32, lo: u64, hi: u64, n: u64) {
    st := state()
    report.slice(rep(st), bitcast(i64, lo), bitcast(i64, hi), n)
    rep_end(st, k, 0)
}

trap_strb :: fn(k: u32, i: u64) {
    st := state()
    report.string_boundary(rep(st), i)
    rep_end(st, k, 0)
}

trap_stale :: fn(k: u32, h: uint, gen: u32) {
    st := state()
    report.stale(rep(st), gen, ld32(h), ld32(h + 4))
    rep_end(st, k, 0)
}

trap_shift :: fn(k: u32, n: u64, sgn: u32, toff: u32, tlen: u32) {
    st := state()
    report.shift(rep(st), n, sgn != 0, text(st, cast(u64, toff), cast(u64, tlen)))
    rep_end(st, k, 0)
}

trap_cast :: fn(k: u32, v: u64, sgn: u32, why: u32, toff: u32, tlen: u32) {
    st := state()
    // (no checked enum conversion: its failure would trap here again)
    f := report.CastFail.range
    if why == 1 { f = .enum_value } else if why == 2 { f = .scalar }
    report.cast_int(rep(st), v, sgn != 0, f, text(st, cast(u64, toff), cast(u64, tlen)))
    rep_end(st, k, 0)
}

trap_fcast :: fn(k: u32, v: f64, bits: u32, nan: u32, toff: u32, tlen: u32) {
    st := state()
    report.cast_float(rep(st), v, cast(int, bits), nan != 0, text(st, cast(u64, toff), cast(u64, tlen)))
    rep_end(st, k, 0)
}

trap_any :: fn(k: u32, have: u32, want: u32) {
    st := state()
    report.any_type(rep(st), any_type_text(have), any_type_text(want))
    rep_end(st, k, 0)
}

any_type_text :: fn(tid: u32) -> string {
    if tid == 0 { return "<unknown type>" }
    return rt_type_name(tid)
}

trap_msg :: fn(k: u32) {
    st := state()
    report.put_bytes(rep_kind(st, k), buf_view(&st.msg))
    st.msg.n = 0
    rep_end(st, k, 0)
}

// Stack overflow: the call that could not complete, site k on c (the
// probe is at the call); on linux-aarch64 the one that created the
// caller's frame (the function whose prologue failed).
trap_stack :: fn(k: u32) {
    st := state()
    stack_reserve(st)
    cs := k
    if !C { cs = caller_site(st, cast(uint, ld64(fp()))) }
    w := rep(st)
    report.head(w, "stack overflow")
    report.put(w, "the call stack budget is exhausted")
    rep_end(st, cs, 0)
}

trap_frame :: fn(st: *State, k: u32) {
    report.frame_region(rep(st))
    rep_end(st, k, 0)
}

trap_unreachable :: fn(k: u32) {
    st := state()
    w := rep(st)
    report.head(w, "internal error")
    report.put(w, "unreachable code was executed")
    rep_end(st, k, 0)
}

// The function value of a poison function (any type): called through it.
poison_fn :: fn() {
    st := state()
    cs := call_site(st, fp())
    report.poison_call(rep(st))
    rep_end(st, cs, 0)
}

trap_badfree :: fn(st: *State, k: u32, why: report.BadFree, g: u32) {
    report.bad_free(rep(st), why, g)
    rep_end(st, k, 0)
}

// ---- message arguments (trap.format.values) -------------------------------------------------

mb_text :: fn(off: u32, n: u32) {
    st := state()
    buf_text(&st.msg, st, cast(u64, off), cast(u64, n))
}

mb_str :: fn(s: string) {
    st := state()
    buf_str(&st.msg, s)
}

mb_int :: fn(x: i64) { report.put_int(&state().msgw, x) }

mb_uint :: fn(x: u64) { report.put_uint(&state().msgw, x) }

mb_float :: fn(bits: u32, x: f64) { report.put_float(&state().msgw, x, cast(int, bits)) }

mb_bool :: fn(b: bool) { report.put_bool(&state().msgw, b) }

mb_rune :: fn(r: rune) { report.put_rune(&state().msgw, cast(u32, r)) }

mb_error :: fn(e: u32) { report.put(&state().msgw, rt_error_name(e)) }

// An optional, array, slice, struct or union at p, described by node k
// of the value table.
mb_value :: fn(p: uint, k: u32) {
    unsafe { _ = value.write_node(&state().msgw, cast(rawptr, p), k) }
}

// The value table (std/rt/value.words and names) at offset off of the
// static data: n words, n bytes of names.
value_words :: fn(off: u32, n: u32) -> []u32 {
    st := state()
    unsafe {
        b := raw.Block.{ addr = cast(rawptr, st.text + cast(uint, off)), header = cast(rawptr, st.static_h), size = cast(int, n) * 4 }
        return raw.make_slice(u32, b, cast(int, n))
    }
}

value_names :: fn(off: u32, n: u32) -> string { return text(state(), cast(u64, off), cast(u64, n)) }

// ---- intrinsic helpers --------------------------------------------------------------------

// Byte equality of n > 0 bytes (both generation-checked by the caller).
streq :: fn(a: uint, b: uint, n: uint) -> bool {
    i: uint = 0
    while i + 8 <= n {
        if ld64(a + i) != ld64(b + i) { return false }
        i += 8
    }
    while i < n {
        if ld8(a + i) != ld8(b + i) { return false }
        i += 1
    }
    return true
}

rt_type_name :: fn(tid: u32) -> string {
    st := state()
    if cast(u64, tid) >= info_at(st, INFO_NTNAMES) { return "<unknown type>" }
    p := cast(uint, info_at(st, INFO_TNAMES)) + 8 * cast(uint, tid)
    return text(st, cast(u64, ld32(p)), cast(u64, ld32(p + 4)))
}

rt_error_name :: fn(id: u32) -> string {
    st := state()
    if id == 0 { return text(st, info_at(st, INFO_OK), 2) }
    if cast(u64, id) >= info_at(st, INFO_NERRS) { return "<unknown error>" }
    p := cast(uint, info_at(st, INFO_ERRN)) + 8 * cast(uint, id)
    return text(st, cast(u64, ld32(p)), cast(u64, ld32(p + 4)))
}

rt_error_message :: fn(id: u32) -> string {
    st := state()
    if id == 0 { return text(st, info_at(st, INFO_NOERR), 8) }
    if cast(u64, id) >= info_at(st, INFO_NERRS) { return "<unknown error>" }
    p := cast(uint, info_at(st, INFO_ERRM)) + 8 * cast(uint, id)
    return text(st, cast(u64, ld32(p)), cast(u64, ld32(p + 4)))
}

// The code point at byte i of the n bytes at s (i < n, checked), and its size.
utf8_decode :: fn(s: uint, n: uint, i: uint) -> (u32, int) {
    c := cast(u32, ld8(s + i))
    if c < 0x80 { return c, 1 }
    need: uint = 1
    v := c & 0x1F
    if c >= 0xF0 {
        need = 3
        v = c & 0x07
    } else if c >= 0xE0 {
        need = 2
        v = c & 0x0F
    }
    for k in 1..need + 1 {
        if i + k >= n { return 0xFFFD, 1 }
        v = v << 6 | cast(u32, ld8(s + i + k)) & 0x3F
    }
    return v, cast(int, need + 1)
}
