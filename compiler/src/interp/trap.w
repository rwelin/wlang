// interp/trap.w: trap reports (spec §17.2) with the locations and messages
// of §17.3, and the formatting of message arguments (trap.format.values).

// ---- byte buffers -------------------------------------------------------------------------

// The bytes of string s (no copy; never written).
pub sbytes :: fn(s: string) -> []u8 {
    r := []u8.{}
    if len(s) == 0 { return r }
    unsafe { r = raw.make_slice(u8, raw.string_block(s), len(s)) }
    return r
}

pub ap :: fn(v: *vec.Vec(u8), a: *Allocator, s: string) { apb(v, a, sbytes(s)) }

pub apb :: fn(v: *vec.Vec(u8), a: *Allocator, b: []u8) {
    vec.reserve(v, a, v.n + len(b))
    for x in b { vec.push(v, a, x) }
}

pub apu :: fn(v: *vec.Vec(u8), a: *Allocator, x: u64) {
    tmp: [20]u8
    i := 20
    y := x
    while true {
        i -= 1
        tmp[i] = truncate(u8, y % 10) + '0'
        y /= 10
        if y == 0 { break }
    }
    apb(v, a, tmp[i..])
}

pub api :: fn(v: *vec.Vec(u8), a: *Allocator, x: i64) {
    if x < 0 {
        vec.push(v, a, '-')
        apu(v, a, 0 -% bitcast(u64, x))
        return
    }
    apu(v, a, cast(u64, x))
}

// The value x of kind k in decimal.
apk :: fn(v: *vec.Vec(u8), a: *Allocator, x: u64, k: u16) {
    if is_signed_k(k) { api(v, a, bitcast(i64, x)) } else { apu(v, a, x) }
}

apf :: fn(v: *vec.Vec(u8), a: *Allocator, x: f64, bits: int) {
    buf: [40]u8
    n := flt.format(x, bits, buf[..])
    apb(v, a, buf[..n])
}

// The canonical name of type t.
apt :: fn(it: *Interp, v: *vec.Vec(u8), t: u32) {
    s := types.name(it.tt, t, it.a)
    ap(v, it.a, s)
    str.free(it.a, s)
}

// ---- the report -------------------------------------------------------------------------------

pub site_loc :: fn(it: *Interp, v: *vec.Vec(u8), s: ir.Site) {
    f := &it.prog.files.items[s.file]
    ap(v, it.a, f.src.display)
    line, col := source.line_col(&f.src, it.a, s.off)
    vec.push(v, it.a, ':')
    api(v, it.a, cast(i64, line))
    vec.push(v, it.a, ':')
    api(v, it.a, cast(i64, col))
}

// Writes the report of a trap of kind `kind` at site k with the message
// in it.msg; closes the open zones (instr.zone.trap).
pub raise :: fn(it: *Interp, k: u32, kind: string) -> bool {
    a := it.a
    r := &it.report
    r.n = 0
    ap(r, a, "trap: ")
    ap(r, a, kind)
    ap(r, a, ": ")
    apb(r, a, vec.view(&it.msg))
    vec.push(r, a, '\n')
    s := it.m.sites.items[cast(int, k)]
    if k != 0 && s.file >= 0 {
        ap(r, a, "  at ")
        site_loc(it, r, s)
        ap(r, a, " in ")
        ap(r, a, it.m.funcs.items[cast(int, s.func)].name)
        vec.push(r, a, '\n')
        if s.cond_end > s.cond && (s.kind == .assert_ || s.kind == .audit_ || s.kind == .requires_ || s.kind == .ensures_) {
            ap(r, a, "  condition: ")
            src := it.prog.files.items[s.file].src.bytes
            t := ir.cond_text(a, src[s.cond..s.cond_end])
            apb(r, a, t)
            vec.free_slice(a, t)
            vec.push(r, a, '\n')
        }
        if s.kind == .requires_ && it.frames.n > 0 {
            cpc := it.frames.items[it.frames.n - 1].call_pc
            if cpc >= 0 {
                cs := it.code.items[cpc].e
                if cs != 0 && it.m.sites.items[cast(int, cs)].file >= 0 {
                    ap(r, a, "  called from ")
                    site_loc(it, r, it.m.sites.items[cast(int, cs)])
                    vec.push(r, a, '\n')
                }
            }
        }
    } else if it.frames.n > 0 {
        ap(r, a, "  in ")
        ap(r, a, it.m.funcs.items[cast(int, it.frames.items[it.frames.n - 1].f)].name)
        vec.push(r, a, '\n')
    }
    if it.ct && it.frames.n > 1 {
        // the compile-time call stack (ct.trap.error)
        i := it.frames.n - 1
        while i > 0 {
            cpc := it.frames.items[i].call_pc
            if cpc >= 0 {
                cs := it.code.items[cpc].e
                if cs != 0 && it.m.sites.items[cast(int, cs)].file >= 0 {
                    ap(r, a, "  called from ")
                    site_loc(it, r, it.m.sites.items[cast(int, cs)])
                    caller := it.m.funcs.items[cast(int, it.frames.items[i - 1].f)]
                    if caller.flags & ir.IRF_THUNK == 0 {
                        ap(r, a, " in ")
                        ap(r, a, caller.name)
                    }
                    vec.push(r, a, '\n')
                }
            }
            i -= 1
        }
    }
    it.trap_site = k
    it.trapped = true
    rec_close_all(it, true)
    return false
}

msg_start :: fn(it: *Interp) -> *vec.Vec(u8) {
    it.msg.n = 0
    return &it.msg
}

op_text :: fn(op: u8) -> string {
    switch op {
    case ir.OPK_ADD: return "+"
    case ir.OPK_SUB: return "-"
    case ir.OPK_MUL: return "*"
    case ir.OPK_NEG: return "unary -"
    case ir.OPK_ABS: return "abs"
    else: return "?"
    }
}

overflow_trap :: fn(it: *Interp, x: XIns) -> bool {
    v := msg_start(it)
    ap(v, it.a, "result of ")
    ap(v, it.a, op_text(it.m.sites.items[cast(int, x.e)].op))
    ap(v, it.a, " does not fit in ")
    apt(it, v, x.t)
    return raise(it, x.e, "overflow")
}

division_trap :: fn(it: *Interp, x: XIns, a: u64, minus1: bool) -> bool {
    v := msg_start(it)
    if !minus1 {
        if x.op == .div { ap(v, it.a, "division by zero") } else { ap(v, it.a, "remainder by zero") }
    } else {
        api(v, it.a, bitcast(i64, a))
        if x.op == .div { ap(v, it.a, " / -1 does not fit in ") } else { ap(v, it.a, " % -1 does not fit in ") }
        apt(it, v, x.t)
    }
    return raise(it, x.e, "division")
}

shift_trap :: fn(it: *Interp, x: XIns, n: u64, ck: u16) -> bool {
    v := msg_start(it)
    ap(v, it.a, "shift count ")
    apk(v, it.a, n, ck)
    ap(v, it.a, " is out of range for ")
    apt(it, v, x.t)
    return raise(it, x.e, "shift")
}

bounds_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    v := msg_start(it)
    ap(v, it.a, "index ")
    apk(v, it.a, r64(fp, x.a), cast(u16, x.d))
    ap(v, it.a, " out of range for length ")
    apu(v, it.a, r64(fp, x.b))
    return raise(it, x.e, "bounds")
}

slice_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    v := msg_start(it)
    ap(v, it.a, "slice ")
    api(v, it.a, bitcast(i64, r64(fp, x.a)))
    ap(v, it.a, "..")
    api(v, it.a, bitcast(i64, r64(fp, x.b)))
    ap(v, it.a, " out of range for length ")
    apu(v, it.a, r64(fp, x.c))
    return raise(it, x.e, "bounds")
}

strb_trap :: fn(it: *Interp, x: XIns, i: u64) -> bool {
    v := msg_start(it)
    ap(v, it.a, "index ")
    apu(v, it.a, i)
    ap(v, it.a, " is not on a code point boundary")
    return raise(it, x.e, "string boundary")
}

// A failed generation check of a reference with generation gen whose
// header is at h (readable: the header could be read).
stale_trap :: fn(it: *Interp, h: u64, gen: u32, e: u32, readable: bool) -> bool {
    v := msg_start(it)
    if !readable {
        ap(v, it.a, "a reference does not lead to an allocation header")
        return raise(it, e, "invalid access")
    }
    flags := get_u32(it, h + 4)
    if flags & F_POISON != 0 {
        ap(v, it.a, "access through a poison reference")
        return raise(it, e, "poison")
    }
    hg := get_u32(it, h)
    ap(v, it.a, "reference expects generation ")
    apu(v, it.a, cast(u64, gen))
    if flags & F_STATIC != 0 {
        ap(v, it.a, ", static header has generation ")
    } else if flags & F_FRAME != 0 {
        ap(v, it.a, ", frame header has generation ")
    } else {
        ap(v, it.a, ", heap header has generation ")
    }
    apu(v, it.a, cast(u64, hg))
    if flags & F_FRAME != 0 {
        ap(v, it.a, " (the local's frame has ended)")
    } else if hg == GEN_RETIRED && flags & F_STATIC == 0 {
        ap(v, it.a, " (retired)")
    }
    return raise(it, e, "stale")
}

check_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    v := msg_start(it)
    s := it.m.sites.items[cast(int, x.e)]
    kind := ir.site_name(s.kind)
    switch s.kind {
    case .assert_: ap(v, it.a, "assertion failed")
    case .audit_:
        ap(v, it.a, "audit failed")
        kind = "assert"
    case .requires_: ap(v, it.a, "precondition failed")
    case .ensures_: ap(v, it.a, "postcondition failed")
    case .unwrap: ap(v, it.a, "unwrap of none")
    case .placeholder: ap(v, it.a, "return with _ and an ok error")
    else: ap(v, it.a, "check failed")
    }
    return raise(it, x.e, kind)
}

type_id_name :: fn(it: *Interp, v: *vec.Vec(u8), tid: u32) {
    if tid == ir.HOST_TID {
        ap(v, it.a, "host")
        return
    }
    if cast(int, tid) < it.m.tname.n {
        sp := it.m.tname.items[cast(int, tid)]
        apb(v, it.a, ir.data_bytes(it.m, sp.off, sp.len))
        return
    }
    ap(v, it.a, "<unknown type>")
}

any_trap :: fn(it: *Interp, x: XIns, tid: u32) -> bool {
    v := msg_start(it)
    ap(v, it.a, "any holds ")
    type_id_name(it, v, tid)
    ap(v, it.a, ", not ")
    type_id_name(it, v, x.b)
    return raise(it, x.e, "any type")
}

cast_trap :: fn(it: *Interp, x: XIns, a: u64, sk: u16, why: int) -> bool {
    v := msg_start(it)
    apk(v, it.a, a, sk)
    if why == 0 {
        ap(v, it.a, " does not fit in ")
        apt(it, v, x.t)
    } else if why == 1 {
        ap(v, it.a, " is not a value of enum ")
        apt(it, v, x.t)
    } else {
        ap(v, it.a, " is not a Unicode scalar value")
    }
    return raise(it, x.e, "cast")
}

float_cast_trap :: fn(it: *Interp, x: XIns, f: f64, sk: u16, nan: bool) -> bool {
    v := msg_start(it)
    if nan {
        ap(v, it.a, "NaN cannot be converted to ")
    } else {
        bits := 64
        if sk == VK_F32 { bits = 32 }
        apf(v, it.a, f, bits)
        ap(v, it.a, " is out of range for ")
    }
    apt(it, v, x.t)
    return raise(it, x.e, "cast")
}

access_trap :: fn(it: *Interp, x: XIns) -> bool {
    v := msg_start(it)
    ap(v, it.a, "memory outside every allocation was accessed")
    return raise(it, x.e, "invalid access")
}

poison_call :: fn(it: *Interp, x: XIns, fv: u64) -> bool {
    v := msg_start(it)
    if fv == SEG_CODE << 32 {
        ap(v, it.a, "call of a poison function")
        return raise(it, x.e, "poison")
    }
    ap(v, it.a, "call of a value that is not a function")
    return raise(it, x.e, "invalid access")
}

// stack overflow (at the call that could not be completed).
resource_trap :: fn(it: *Interp, x: XIns, kind: string) -> bool {
    v := msg_start(it)
    if kind == "stack overflow" {
        ap(v, it.a, "more than 100000 nested calls or a full value stack")
    } else {
        ap(v, it.a, "the frame region is exhausted")
    }
    return raise(it, x.e, kind)
}

// frame region: at the call of the function whose boxes did not fit.
frame_region_trap :: fn(it: *Interp) -> bool {
    v := msg_start(it)
    ap(v, it.a, "the frame region (64 MiB of boxes) is exhausted")
    cpc := it.frames.items[it.frames.n - 1].call_pc
    k: u32 = 0
    if cpc >= 0 { k = it.code.items[cpc].e }
    return raise(it, k, "frame region")
}

unsupported_call :: fn(it: *Interp, x: XIns, f: u32) -> bool {
    it.need = f
    v := msg_start(it)
    ap(v, it.a, "the interpreter cannot run ")
    if cast(int, f) < it.m.funcs.n { ap(v, it.a, it.m.funcs.items[cast(int, f)].name) } else { ap(v, it.a, "this function") }
    ap(v, it.a, " (not supported by w1 yet)")
    return raise(it, x.e, "unsupported")
}

internal_trap :: fn(it: *Interp, x: XIns, msg: string) -> bool {
    v := msg_start(it)
    ap(v, it.a, msg)
    return raise(it, x.e, "internal error")
}

step_trap :: fn(it: *Interp, x: XIns) -> bool {
    v := msg_start(it)
    ap(v, it.a, "the compile-time step budget is exhausted")
    return raise(it, x.e, "step limit")
}

// The exit-code trap (entry.main.run) at site k.
pub exit_code_trap :: fn(it: *Interp, k: u32, status: i64) -> bool {
    v := msg_start(it)
    ap(v, it.a, "main returned ")
    api(v, it.a, status)
    ap(v, it.a, ", outside 0...255")
    return raise(it, k, "exit code")
}

// ---- trap instructions (panic, assert with a message, unsupported) --------------------------------

explicit_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    s := it.m.sites.items[cast(int, x.e)]
    v := msg_start(it)
    kind := ir.site_name(s.kind)
    if s.kind == .audit_ { kind = "assert" }
    if s.kind == .unsupported {
        ap(v, it.a, "this function uses a construct that w1 cannot lower yet")
        return raise(it, x.e, kind)
    }
    if !s.has_fmt {
        if s.kind == .assert_ { ap(v, it.a, "assertion failed") } else if s.kind == .audit_ { ap(v, it.a, "audit failed") }
        return raise(it, x.e, kind)
    }
    f := ir.data_bytes(it.m, s.fmt, s.fmt_len)
    l := cast(int, x.a)
    n := cast(int, it.xl.items[l])
    k := 0
    i := 0
    while i < len(f) {
        if f[i] == '%' {
            if i + 1 < len(f) && f[i + 1] == '%' {
                vec.push(v, it.a, '%')
                i += 2
                continue
            }
            if k < n {
                format_arg(it, v, fp, it.xl.items[l + 1 + 2 * k], it.xl.items[l + 2 + 2 * k])
                k += 1
            }
            i += 1
            continue
        }
        vec.push(v, it.a, f[i])
        i += 1
    }
    return raise(it, x.e, kind)
}

// Formats register `off` of W type t (trap.format.values).
format_arg :: unsafe fn(it: *Interp, v: *vec.Vec(u8), fp: rawptr, off: u32, t: u32) {
    tt := it.tt
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .f64: apf(v, it.a, rf64(fp, off), 64)
    case .f32: apf(v, it.a, cast(f64, rf32(fp, off)), 32)
    case .boolean:
        if r64(fp, off) & 0xFF != 0 { ap(v, it.a, "true") } else { ap(v, it.a, "false") }
    case .rune:
        tmp: [4]u8
        n := utf8_encode(truncate(u32, r64(fp, off)), tmp[..])
        apb(v, it.a, tmp[..n])
    case .string:
        q := at(fp, off)
        b, ok := view(it, raw.load(u64, q), raw.load(u64, raw.offset(q, 16)))
        if ok { apb(v, it.a, b) }
    case .error_val:
        error_text(it, v, truncate(u32, r64(fp, off)), false)
    case .enum_t:
        x := r64(fp, off)
        k := vk(it, bt)
        for i in 0..types.count(tt, bt) {
            mb := types.member(tt, bt, i)
            if ext(mb.value, k) == x {
                ap(v, it.a, intern.name(it.names, mb.name))
                return
            }
        }
        apk(v, it.a, x, k)
    else:
        if ir.class(tt, t) == .int_ {
            apk(v, it.a, r64(fp, off), vk(it, t))
        } else {
            ap(v, it.a, "<")
            apt(it, v, t)
            ap(v, it.a, ">")
        }
    }
}

// error_name(e) (or error_message(e) when message).
error_text :: fn(it: *Interp, v: *vec.Vec(u8), e: u32, message: bool) {
    if e == 0 {
        if message { ap(v, it.a, "no error") } else { ap(v, it.a, "ok") }
        return
    }
    if cast(int, e) >= it.m.err_name.n { return }
    sp := it.m.err_name.items[cast(int, e)]
    if message { sp = it.m.err_msg.items[cast(int, e)] }
    apb(v, it.a, ir.data_bytes(it.m, sp.off, sp.len))
}

pub utf8_encode :: fn(c: u32, out: []u8) -> int {
    if c < 0x80 {
        out[0] = truncate(u8, c)
        return 1
    }
    if c < 0x800 {
        out[0] = truncate(u8, 0xC0 | (c >> 6))
        out[1] = truncate(u8, 0x80 | (c & 0x3F))
        return 2
    }
    if c < 0x10000 {
        out[0] = truncate(u8, 0xE0 | (c >> 12))
        out[1] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
        out[2] = truncate(u8, 0x80 | (c & 0x3F))
        return 3
    }
    out[0] = truncate(u8, 0xF0 | (c >> 18))
    out[1] = truncate(u8, 0x80 | ((c >> 12) & 0x3F))
    out[2] = truncate(u8, 0x80 | ((c >> 6) & 0x3F))
    out[3] = truncate(u8, 0x80 | (c & 0x3F))
    return 4
}
