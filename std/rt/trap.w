// std/rt/trap.w: trap reports (spec §17.2) and the panic path
// (design.md §13.1), and the helpers generated code calls for strings,
// names and formatting.
//
// A site is an index into the program's site table: 8 u32 per site (kind,
// location, function and condition texts as offset/length pairs).  The
// call table maps the return address of every call in generated code to
// its site (bits 0-29) and whether the call is in non-std code (bit 31) or
// in the runtime (bit 30); walking the frame-pointer chain through it
// gives "called from" lines, the location of a stack overflow and the
// innermost user call of an allocation.

CALL_USER : u32 : 0x8000_0000
CALL_RT   : u32 : 0x4000_0000
SITE_MASK : u32 : 0x3FFF_FFFF

site_field :: fn(st: *State, k: u32, i: int) -> u64 {
    return cast(u64, ld32(st.sites + cast(uint, 32 * cast(int, k) + 4 * i)))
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
user_site :: fn(st: *State, f: uint) -> u32 {
    p := f
    while p != 0 {
        e := call_entry(st, cast(uint, ld64(p + 8)))
        if e & CALL_USER != 0 { return e & SITE_MASK }
        p = cast(uint, ld64(p))
    }
    return 0
}

// ---- reports --------------------------------------------------------------------------------

rep_begin :: fn(st: *State) {
    // the rest of the trap path may use the stack reserve
    st.stack_lim = st.stack_base + 0x20000
    st.rep.n = 0
    buf_str(&st.rep, "trap: ")
}

rep_kinds :: fn(st: *State, kind: string) {
    rep_begin(st)
    buf_str(&st.rep, kind)
    buf_str(&st.rep, ": ")
}

rep_kind :: fn(st: *State, k: u32) {
    rep_begin(st)
    buf_text(&st.rep, st, site_field(st, k, 0), site_field(st, k, 1))
    buf_str(&st.rep, ": ")
}

rep_end :: fn(st: *State, k: u32, cs: u32) {
    b := &st.rep
    buf_byte(b, '\n')
    if k != 0 && site_field(st, k, 3) > 0 {
        buf_str(b, "  at ")
        buf_text(b, st, site_field(st, k, 2), site_field(st, k, 3))
        buf_str(b, " in ")
        buf_text(b, st, site_field(st, k, 4), site_field(st, k, 5))
        buf_byte(b, '\n')
        if site_field(st, k, 7) > 0 {
            buf_str(b, "  condition: ")
            buf_text(b, st, site_field(st, k, 6), site_field(st, k, 7))
            buf_byte(b, '\n')
        }
        if cs != 0 && site_field(st, cs, 3) > 0 {
            buf_str(b, "  called from ")
            buf_text(b, st, site_field(st, cs, 2), site_field(st, cs, 3))
            buf_byte(b, '\n')
        }
    }
    deliver(st)
}

// The end of every trap: in a test, back to the runner; otherwise flush
// stdout, report to fd 2, instrumentation output, SIGABRT.
deliver :: fn(st: *State) {
    if st.instrument { close_zones(st, true) }
    if st.in_test {
        buf_put(&st.tout, st.rep.p, st.rep.n)
        st.stack_lim = st.stack_lim0
        ctx_restore(ctx_addr(st), 1)
    }
    flush_out(st)
    if st.rep.n > 0 { _ = write_fd(2, st.rep.p, st.rep.n) }
    if st.instrument { instr_out(st) }
    abort()
}

ctx_addr :: fn(st: *State) -> uint {
    unsafe { return cast(uint, raw.block_of(&st.ctx).addr) }
}

// ---- the traps of generated code ------------------------------------------------------------

trap :: fn(k: u32, moff: u32, mlen: u32) {
    st := state()
    rep_kind(st, k)
    buf_text(&st.rep, st, cast(u64, moff), cast(u64, mlen))
    rep_end(st, k, 0)
}

trap_requires :: fn(k: u32) {
    st := state()
    cs := caller_site(st, cast(uint, ld64(fp())))
    rep_kind(st, k)
    buf_str(&st.rep, "precondition failed")
    rep_end(st, k, cs)
}

trap_bounds :: fn(k: u32, i: u64, sgn: u64, n: u64) {
    st := state()
    rep_kinds(st, "bounds")
    buf_str(&st.rep, "index ")
    buf_u64(&st.rep, i, sgn != 0)
    buf_str(&st.rep, " out of range for length ")
    buf_uint(&st.rep, n)
    rep_end(st, k, 0)
}

trap_slice :: fn(k: u32, lo: u64, hi: u64, n: u64) {
    st := state()
    rep_kinds(st, "bounds")
    buf_str(&st.rep, "slice ")
    buf_int(&st.rep, bitcast(i64, lo))
    buf_str(&st.rep, "..")
    buf_int(&st.rep, bitcast(i64, hi))
    buf_str(&st.rep, " out of range for length ")
    buf_uint(&st.rep, n)
    rep_end(st, k, 0)
}

trap_strb :: fn(k: u32, i: u64) {
    st := state()
    rep_kinds(st, "string boundary")
    buf_str(&st.rep, "index ")
    buf_uint(&st.rep, i)
    buf_str(&st.rep, " is not on a code point boundary")
    rep_end(st, k, 0)
}

trap_stale :: fn(k: u32, h: uint, gen: u32) {
    st := state()
    hg := ld32(h)
    flags := ld32(h + 4)
    if flags & raw.FLAG_POISON != 0 {
        rep_kinds(st, "poison")
        buf_str(&st.rep, "access through a poison reference")
        rep_end(st, k, 0)
    }
    rep_kinds(st, "stale")
    buf_str(&st.rep, "reference expects generation ")
    buf_uint(&st.rep, cast(u64, gen))
    if flags & raw.FLAG_STATIC != 0 {
        buf_str(&st.rep, ", static header has generation ")
    } else if flags & raw.FLAG_FRAME != 0 {
        buf_str(&st.rep, ", frame header has generation ")
    } else {
        buf_str(&st.rep, ", heap header has generation ")
    }
    buf_uint(&st.rep, cast(u64, hg))
    if flags & raw.FLAG_FRAME != 0 {
        buf_str(&st.rep, " (the local's frame has ended)")
    } else if hg == raw.GEN_RETIRED && flags & raw.FLAG_STATIC == 0 {
        buf_str(&st.rep, " (retired)")
    }
    rep_end(st, k, 0)
}

trap_shift :: fn(k: u32, n: u64, sgn: u64, toff: u32, tlen: u32) {
    st := state()
    rep_kinds(st, "shift")
    buf_str(&st.rep, "shift count ")
    buf_u64(&st.rep, n, sgn != 0)
    buf_str(&st.rep, " is out of range for ")
    buf_text(&st.rep, st, cast(u64, toff), cast(u64, tlen))
    rep_end(st, k, 0)
}

trap_cast :: fn(k: u32, v: u64, sgn: u64, why: u64, toff: u32, tlen: u32) {
    st := state()
    rep_kinds(st, "cast")
    buf_u64(&st.rep, v, sgn != 0)
    if why == 0 {
        buf_str(&st.rep, " does not fit in ")
        buf_text(&st.rep, st, cast(u64, toff), cast(u64, tlen))
    } else if why == 1 {
        buf_str(&st.rep, " is not a value of enum ")
        buf_text(&st.rep, st, cast(u64, toff), cast(u64, tlen))
    } else {
        buf_str(&st.rep, " is not a Unicode scalar value")
    }
    rep_end(st, k, 0)
}

trap_fcast :: fn(k: u32, v: f64, bits: int, nan: int, toff: u32, tlen: u32) {
    st := state()
    rep_kinds(st, "cast")
    if nan != 0 {
        buf_str(&st.rep, "NaN cannot be converted to ")
    } else {
        buf_float(&st.rep, v, bits)
        buf_str(&st.rep, " is out of range for ")
    }
    buf_text(&st.rep, st, cast(u64, toff), cast(u64, tlen))
    rep_end(st, k, 0)
}

buf_tid :: fn(st: *State, b: *Buf, tid: u32) {
    if tid == 0 || cast(u64, tid) >= info_at(st, INFO_NTNAMES) {
        buf_str(b, "<unknown type>")
        return
    }
    p := cast(uint, info_at(st, INFO_TNAMES)) + 8 * cast(uint, tid)
    buf_text(b, st, cast(u64, ld32(p)), cast(u64, ld32(p + 4)))
}

trap_any :: fn(k: u32, have: u32, want: u32) {
    st := state()
    rep_kinds(st, "any type")
    buf_str(&st.rep, "any holds ")
    buf_tid(st, &st.rep, have)
    buf_str(&st.rep, ", not ")
    buf_tid(st, &st.rep, want)
    rep_end(st, k, 0)
}

trap_msg :: fn(k: u32) {
    st := state()
    rep_kind(st, k)
    buf_put(&st.rep, st.msg.p, st.msg.n)
    st.msg.n = 0
    rep_end(st, k, 0)
}

// Stack overflow: the call that could not complete is the one that created
// the caller's frame (the function whose prologue failed).
trap_stack :: fn(k: u32) {
    st := state()
    st.stack_lim = st.stack_base + 0x20000
    cs := caller_site(st, cast(uint, ld64(fp())))
    rep_kinds(st, "stack overflow")
    buf_str(&st.rep, "the call stack budget is exhausted")
    rep_end(st, cs, 0)
}

trap_frame :: fn(st: *State, k: u32) {
    rep_kinds(st, "frame region")
    buf_str(&st.rep, "the frame region (64 MiB of boxes) is exhausted")
    rep_end(st, k, 0)
}

trap_unreachable :: fn(k: u32) {
    st := state()
    rep_kinds(st, "internal error")
    buf_str(&st.rep, "unreachable code was executed")
    rep_end(st, k, 0)
}

trap_invalid :: fn(st: *State, k: u32) {
    rep_kinds(st, "invalid access")
    buf_str(&st.rep, "memory outside every allocation was accessed")
    rep_end(st, k, 0)
}

// The function value of a poison function (any type): called through it.
poison_fn :: fn() {
    st := state()
    cs := caller_site(st, fp())
    rep_kinds(st, "poison")
    buf_str(&st.rep, "call of a poison function")
    rep_end(st, cs, 0)
}

trap_badfree :: fn(st: *State, k: u32, m: string, gen: bool, g: u32) {
    rep_kinds(st, "bad free")
    buf_str(&st.rep, m)
    if gen {
        buf_uint(&st.rep, cast(u64, g))
        buf_str(&st.rep, " is no longer live)")
    }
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

mb_int :: fn(x: i64) {
    st := state()
    buf_int(&st.msg, x)
}

mb_uint :: fn(x: u64) {
    st := state()
    buf_uint(&st.msg, x)
}

mb_float :: fn(bits: int, x: f64) {
    st := state()
    buf_float(&st.msg, x, bits)
}

mb_bool :: fn(b: bool) {
    st := state()
    if b { buf_str(&st.msg, "true") } else { buf_str(&st.msg, "false") }
}

mb_rune :: fn(r: rune) {
    st := state()
    buf_rune(&st.msg, cast(u32, r))
}

mb_error :: fn(e: u32) {
    st := state()
    buf_str(&st.msg, rt_error_name(e))
}

buf_rune :: fn(b: *Buf, c: u32) {
    if c < 0x80 {
        buf_byte(b, truncate(u8, c))
    } else if c < 0x800 {
        buf_byte(b, truncate(u8, 0xC0 | c >> 6))
        buf_byte(b, truncate(u8, 0x80 | c & 0x3F))
    } else if c < 0x10000 {
        buf_byte(b, truncate(u8, 0xE0 | c >> 12))
        buf_byte(b, truncate(u8, 0x80 | c >> 6 & 0x3F))
        buf_byte(b, truncate(u8, 0x80 | c & 0x3F))
    } else {
        buf_byte(b, truncate(u8, 0xF0 | c >> 18))
        buf_byte(b, truncate(u8, 0x80 | c >> 12 & 0x3F))
        buf_byte(b, truncate(u8, 0x80 | c >> 6 & 0x3F))
        buf_byte(b, truncate(u8, 0x80 | c & 0x3F))
    }
}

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

fmt_f64 :: fn(buf: uint, n: uint, k: u32, x: f64) -> int {
    st := state()
    t: [48]u8
    m := format_float(x, 64, t[..])
    if n < cast(uint, m) { trap_invalid(st, k) }
    for i in 0..m { st8(buf + cast(uint, i), t[i]) }
    return m
}

buf_float :: fn(b: *Buf, x: f64, bits: int) {
    t: [48]u8
    m := format_float(x, bits, t[..])
    buf_bytes(b, t[..m])
}
