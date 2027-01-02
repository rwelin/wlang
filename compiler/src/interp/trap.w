// interp/trap.w: trap reports (spec §17.2) with the locations and messages
// of §17.3, and the formatting of message arguments (trap.format.values);
// the text is written by std/rt/report.

// ---- byte buffers -------------------------------------------------------------------------

// The string viewing the bytes b (valid while b is).
pub bstr :: fn(b: []u8) -> string {
    if len(b) == 0 { return "" }
    s := ""
    unsafe { s = raw.make_string(raw.slice_block(b), len(b)) }
    return s
}

// ---- the report writer (std/rt/report writes the text) ----------------------------------------

// A Writer appending to a byte vector.
pub VecOut :: struct {
    pub v: *vec.Vec(u8)
    pub a: *Allocator
}

pub writer :: fn(o: *VecOut) -> core.Writer {
    return core.Writer.{ data = to_any(o), write = vo_write, write_str = vo_write_str }
}

vo_write :: fn(data: any, b: []u8) -> Error {
    o := from_any(VecOut, data)
    vec.push_bytes(o.v, o.a, b)
    return ok
}

vo_write_str :: fn(data: any, s: string) -> Error {
    o := from_any(VecOut, data)
    vec.push_bytes(o.v, o.a, ir.sbytes(s))
    return ok
}

// A Writer appending to the report (it.report).
rep_writer :: fn(it: *Interp) -> core.Writer {
    return core.Writer.{ data = to_any(it), write = rep_write, write_str = rep_write_str }
}

rep_write :: fn(data: any, b: []u8) -> Error {
    it := from_any(Interp, data)
    vec.push_bytes(&it.report, it.a, b)
    return ok
}

rep_write_str :: fn(data: any, s: string) -> Error { return rep_write(data, ir.sbytes(s)) }

// The report's writer, the report emptied: the start of every trap.
pub rep :: fn(it: *Interp) -> core.Writer {
    it.report.n = 0
    it.rp.msg = 0
    it.rp.query = false
    return rep_writer(it)
}

// The same, after the report's head for a trap of kind `kind`.
pub rep_kind :: fn(it: *Interp, kind: string) -> core.Writer {
    w := rep(it)
    report.head(&w, kind)
    it.rp.msg = it.report.n
    return w
}

// The canonical name of type t (allocated).
type_text :: fn(it: *Interp, t: u32) -> string { return types.name(it.tt, t, it.a) }

// ---- the report -------------------------------------------------------------------------------

// The location of site k: "FILE:LINE:COL" ("" when it has none;
// allocated otherwise, free_text).
pub site_text :: fn(it: *Interp, k: u32) -> string {
    s := it.m.sites.items[cast(int, k)]
    if k == 0 || s.file < 0 { return "" }
    b := str.builder(it.a)
    source.write_pos(&b, &it.prog.files.items[s.file].src, it.a, s.off)
    return str.finish(&b)
}

free_text :: fn(it: *Interp, s: string) {
    if len(s) > 0 { str.free(it.a, s) }
}

// The call site of the frame at depth i (0: none).
call_site :: fn(it: *Interp, i: int) -> u32 {
    cpc := it.frames.items[i].call_pc
    if cpc < 0 { return 0 }
    return it.code.items[cpc].e
}

// The site of the innermost call made by a function outside std (0: none):
// the "called from" of a trap located in std (trap.report.std_caller).
user_call :: fn(it: *Interp) -> u32 {
    i := it.frames.n - 1
    while i > 0 {
        if it.m.funcs.items[cast(int, it.frames.items[i - 1].f)].flags & ir.IRF_STD == 0 { return call_site(it, i) }
        i -= 1
    }
    return 0
}

// Ends the report of a trap at site k (its first line is written): the
// location lines (and the compile-time call stack, ct.trap.error); closes
// the open zones (instr.zone.trap).
pub raise :: fn(it: *Interp, k: u32) -> bool {
    a := it.a
    w := rep_writer(it)
    it.rp.msg_end = it.report.n
    it.rp.cond.n = 0
    s := it.m.sites.items[cast(int, k)]
    it.rp.func = it.m.funcs.items[cast(int, s.func)].name
    if s.name.len > 0 { it.rp.func = bstr(ir.data_bytes(it.m, s.name.off, s.name.len)) }
    cs0 := it.qcond
    it.qcond = ""
    loc := site_text(it, k)
    if len(loc) > 0 {
        cond := ir.site_cond(it.m, s, it.prog.files.items[s.file].src.bytes, a)
        defer vec.free_slice(a, cond)
        // the caller of a failed precondition; a trap statement's report
        // has its own (has_fmt) and may show another function's name
        caller := ""
        n := it.frames.n
        if s.kind == .requires_ && !s.has_fmt && n > 0 && (n < 2 || it.m.funcs.items[cast(int, it.frames.items[n - 2].f)].flags & ir.IRF_CALL == 0) {
            caller = site_text(it, call_site(it, n - 1))     // (a call thunk's call has no source)
        } else if !it.ct && it.m.funcs.items[cast(int, s.func)].flags & ir.IRF_STD != 0 {
            caller = site_text(it, user_call(it))
        }
        cs := bstr(cond)
        if len(cs0) > 0 { cs = cs0 }
        vec.push_bytes(&it.rp.cond, a, ir.sbytes(cs))
        report.location(&w, loc, it.rp.func, cs, caller)
        it.rp.frames = it.report.n
        if s.notes.len > 0 { report.put(&w, bstr(ir.data_bytes(it.m, s.notes.off, s.notes.len))) }
        free_text(it, caller)
        free_text(it, loc)
    } else {
        report.location(&w, "", "", "", "")
        it.rp.frames = it.report.n
        if it.frames.n > 0 { report.in_func(&w, it.m.funcs.items[cast(int, it.frames.items[it.frames.n - 1].f)].name) }
    }
    if it.ct && it.frames.n > 1 {
        i := it.frames.n - 1
        while i > 0 {
            caller := it.m.funcs.items[cast(int, it.frames.items[i - 1].f)]
            cl := ""
            if caller.flags & ir.IRF_CALL == 0 { cl = site_text(it, call_site(it, i)) }
            if len(cl) > 0 {
                name := ""
                if caller.flags & ir.IRF_THUNK == 0 { name = caller.name }
                if caller.flags & ir.IRF_THUNK != 0 && len(caller.name) > 0 && caller.name[0] == '@' {
                    // a macro's thunk (lower.macro_thunk): its call is the invocation
                    b := str.builder(a)
                    _ = str.append(&b, "the expansion of ")
                    _ = str.append(&b, caller.name)
                    _ = str.append(&b, " at ")
                    _ = str.append(&b, cl)
                    free_text(it, cl)
                    cl = str.finish(&b)
                }
                report.called_from(&w, cl, name)
                free_text(it, cl)
            }
            i -= 1
        }
    }
    rep_trace(it, &w)
    it.trap_site = k
    rec_close_all(it, true)
    return false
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
    w := rep_kind(it, "overflow")
    report.put(&w, "result of ")
    report.put(&w, op_text(it.m.sites.items[cast(int, x.e)].op))
    report.put(&w, " does not fit in ")
    t := type_text(it, x.t)
    report.put(&w, t)
    str.free(it.a, t)
    return raise(it, x.e)
}

division_trap :: fn(it: *Interp, x: XIns, a: u64, minus1: bool) -> bool {
    w := rep_kind(it, "division")
    if !minus1 {
        if x.op == .div { report.put(&w, "division by zero") } else { report.put(&w, "remainder by zero") }
    } else {
        report.put_int(&w, bitcast(i64, a))
        if x.op == .div { report.put(&w, " / -1 does not fit in ") } else { report.put(&w, " % -1 does not fit in ") }
        t := type_text(it, x.t)
        report.put(&w, t)
        str.free(it.a, t)
    }
    return raise(it, x.e)
}

shift_trap :: fn(it: *Interp, x: XIns, n: u64, ck: u16) -> bool {
    t := type_text(it, x.t)
    w := rep(it)
    report.shift(&w, n, is_signed_k(ck), t)
    str.free(it.a, t)
    return raise(it, x.e)
}

bounds_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    w := rep(it)
    report.bounds(&w, r64(fp, x.a), is_signed_k(cast(u16, x.d)), r64(fp, x.b))
    return raise(it, x.e)
}

slice_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    w := rep(it)
    report.slice(&w, bitcast(i64, r64(fp, x.a)), bitcast(i64, r64(fp, x.b)), r64(fp, x.c))
    return raise(it, x.e)
}

strb_trap :: fn(it: *Interp, x: XIns, i: u64) -> bool {
    w := rep(it)
    report.string_boundary(&w, i)
    return raise(it, x.e)
}

// A failed generation check of a reference with generation gen whose
// header is at h (readable: the header could be read).
stale_trap :: fn(it: *Interp, h: u64, gen: u32, e: u32, readable: bool) -> bool {
    w := rep(it)
    if !readable {
        report.head(&w, "invalid access")
        report.put(&w, "a reference does not lead to an allocation header")
    } else {
        report.stale(&w, gen, get_u32(it, h), get_u32(it, h + 4))
    }
    return raise(it, e)
}

check_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    s := it.m.sites.items[cast(int, x.e)]
    w := rep_kind(it, ir.report_kind(s.kind))
    report.put(&w, ir.check_message(s.kind))
    return raise(it, x.e)
}

type_id_name :: fn(it: *Interp, tid: u32) -> string {
    if tid == ir.HOST_TID { return "host" }
    if cast(int, tid) < it.m.tname.n {
        sp := it.m.tname.items[cast(int, tid)]
        return bstr(ir.data_bytes(it.m, sp.off, sp.len))
    }
    return "<unknown type>"
}

any_trap :: fn(it: *Interp, x: XIns, tid: u32) -> bool {
    w := rep(it)
    report.any_type(&w, type_id_name(it, tid), type_id_name(it, x.b))
    return raise(it, x.e)
}

cast_trap :: fn(it: *Interp, x: XIns, a: u64, sk: u16, why: report.CastFail) -> bool {
    t := type_text(it, x.t)
    w := rep(it)
    report.cast_int(&w, a, is_signed_k(sk), why, t)
    str.free(it.a, t)
    return raise(it, x.e)
}

float_cast_trap :: fn(it: *Interp, x: XIns, f: f64, sk: u16, nan: bool) -> bool {
    bits := 64
    if sk == VK_F32 { bits = 32 }
    t := type_text(it, x.t)
    w := rep(it)
    report.cast_float(&w, f, bits, nan, t)
    str.free(it.a, t)
    return raise(it, x.e)
}

access_trap :: fn(it: *Interp, x: XIns) -> bool {
    w := rep_kind(it, "invalid access")
    report.put(&w, "memory outside every allocation was accessed")
    return raise(it, x.e)
}

poison_call :: fn(it: *Interp, x: XIns, fv: u64) -> bool {
    w := rep(it)
    if fv == SEG_CODE << 32 {
        report.poison_call(&w)
    } else {
        report.head(&w, "invalid access")
        report.put(&w, "call of a value that is not a function")
    }
    return raise(it, x.e)
}

// stack overflow (at the call that could not be completed).
resource_trap :: fn(it: *Interp, x: XIns, kind: string) -> bool {
    w := rep_kind(it, kind)
    if kind == "stack overflow" {
        report.put(&w, "more than 100000 nested calls or a full value stack")
    } else {
        report.put(&w, "the frame region is exhausted")
    }
    return raise(it, x.e)
}

// frame region: at the call of the function whose boxes did not fit.
frame_region_trap :: fn(it: *Interp) -> bool {
    w := rep(it)
    report.frame_region(&w)
    return raise(it, call_site(it, it.frames.n - 1))
}

unsupported_call :: fn(it: *Interp, x: XIns, f: u32) -> bool {
    it.need = f
    w := rep_kind(it, "unsupported")
    report.put(&w, "the interpreter cannot run ")
    if cast(int, f) < it.m.funcs.n { report.put(&w, it.m.funcs.items[cast(int, f)].name) } else { report.put(&w, "this function") }
    report.put(&w, " (not supported by w1 yet)")
    return raise(it, x.e)
}

internal_trap :: fn(it: *Interp, x: XIns, msg: string) -> bool {
    w := rep_kind(it, "internal error")
    report.put(&w, msg)
    return raise(it, x.e)
}

step_trap :: fn(it: *Interp, x: XIns) -> bool {
    w := rep_kind(it, "step limit")
    report.put(&w, "the compile-time step budget is exhausted")
    return raise(it, x.e)
}

// The exit-code trap (entry.main.run) at site k.
pub exit_code_trap :: fn(it: *Interp, k: u32, status: i64) -> bool {
    w := rep(it)
    report.exit_code(&w, status)
    return raise(it, k)
}

// ---- trap instructions (panic, assert with a message) --------------------------------

explicit_trap :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    s := it.m.sites.items[cast(int, x.e)]
    w := rep_kind(it, ir.report_kind(s.kind))
    if !s.has_fmt {
        report.put(&w, ir.trap_message(s.kind))
        return raise(it, x.e)
    }
    f := ir.data_bytes(it.m, s.fmt, s.fmt_len)
    l := cast(int, x.a)
    n := cast(int, it.xl.items[l])
    k := 0
    i := 0
    from := 0
    while i < len(f) {
        if f[i] != '%' {
            i += 1
            continue
        }
        report.put_bytes(&w, f[from..i])
        if i + 1 < len(f) && f[i + 1] == '%' {
            report.put(&w, "%")
            i += 2
        } else {
            if k < n {
                format_arg(it, &w, fp, it.xl.items[l + 1 + 2 * k], it.xl.items[l + 2 + 2 * k])
                k += 1
            }
            i += 1
        }
        from = i
    }
    report.put_bytes(&w, f[from..])
    return raise(it, x.e)
}

// Formats register `off` of W type t (trap.format.values).
format_arg :: unsafe fn(it: *Interp, w: *core.Writer, fp: rawptr, off: u32, t: u32) {
    tt := it.tt
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .f64: report.put_float(w, rf64(fp, off), 64)
    case .f32: report.put_float(w, cast(f64, rf32(fp, off)), 32)
    case .boolean: report.put_bool(w, r64(fp, off) & 0xFF != 0)
    case .rune: report.put_rune(w, truncate(u32, r64(fp, off)))
    case .string:
        q := at(fp, off)
        b, ok := view(it, raw.load(u64, q), raw.load(u64, raw.offset(q, 16)))
        if ok { report.put_bytes(w, b) }
    case .error_val:
        e := truncate(u32, r64(fp, off))
        if e == 0 {
            report.put(w, "ok")
        } else if cast(int, e) < it.m.err_name.n {
            sp := it.m.err_name.items[cast(int, e)]
            report.put_bytes(w, ir.data_bytes(it.m, sp.off, sp.len))
        }
    case .enum_t:
        x := r64(fp, off)
        k := vk(it, bt)
        for i in 0..types.count(tt, bt) {
            mb := types.member(tt, bt, i)
            if ext(mb.value, k) == x {
                report.put(w, intern.name(it.names, mb.name))
                return
            }
        }
        report.put_num(w, x, is_signed_k(k))
    case .opt, .array, .slice, .struct_t, .union_t:
        write_value(it, w, at(fp, off), t, false, 0)
    else:
        if types.is_integer(tt, t) {
            report.put_num(w, r64(fp, off), is_signed_k(vk(it, t)))
        } else {
            put_type(it, w, t)
        }
    }
}

// "<" the name of t ">".
put_type :: fn(it: *Interp, w: *core.Writer, t: u32) {
    tn := type_text(it, t)
    report.put(w, "<")
    report.put(w, tn)
    report.put(w, ">")
    str.free(it.a, tn)
}

// Writes the value of type t at host address p as std/rt/value writes
// it from its table (the compiled targets): the same rule over the
// interpreter's memory. nested: a part of an aggregate.
write_value :: unsafe fn(it: *Interp, w: *core.Writer, p: rawptr, t: u32, nested: bool, depth: int) {
    tt := it.tt
    bt := types.base(tt, t)
    kd := types.kind(tt, bt)
    if depth > value.MAX_DEPTH && kd != .enum_t && ir.described(kd) {
        report.put(w, "...")
        return
    }
    switch kd {
    case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64:
        report.put_num(w, load_int(p, tt, bt), types.is_signed(tt, bt))
    case .f64: _ = value.write_float(w, raw.load(f64, p), 64)
    case .f32: _ = value.write_float(w, cast(f64, raw.load(f32, p)), 32)
    case .boolean: report.put_bool(w, raw.load(u8, p) != 0)
    case .rune:
        r := raw.load(rune, p)
        if nested { _ = value.write_rune_quoted(w, r) } else { _ = value.write_rune(w, r) }
    case .string:
        b, ok := view(it, raw.load(u64, p), raw.load(u64, raw.offset(p, 16)))
        if !ok { return }
        if nested { _ = value.write_quoted(w, bstr(b), '"') } else { report.put_bytes(w, b) }
    case .error_val:
        e := raw.load(u32, p)
        if e == 0 {
            report.put(w, "ok")
        } else if cast(int, e) < it.m.err_name.n {
            sp := it.m.err_name.items[cast(int, e)]
            report.put_bytes(w, ir.data_bytes(it.m, sp.off, sp.len))
        }
    case .enum_t:
        x := load_int(p, tt, bt)
        for i in 0..types.count(tt, bt) {
            mb := types.member(tt, bt, i)
            if ir.norm_bits(tt, bt, mb.value) == x {
                if nested { report.put(w, ".") }
                report.put(w, intern.name(it.names, mb.name))
                return
            }
        }
        report.put_num(w, x, ir.int_signed(tt, bt))
    case .opt:
        e := types.get(tt, bt).elem
        there := false
        switch ir.opt_niche(tt, bt) {
        case 0: there = raw.load(u8, raw.offset(p, cast(int, ir.size(tt, e)))) != 0
        case 1: there = raw.load(u64, p) != 0
        else: there = raw.load(u64, raw.offset(p, 16)) != 0xFFFF_FFFF_FFFF_FFFF
        }
        if there { write_value(it, w, p, e, nested, depth + 1) } else { report.put(w, "none") }
    case .array:
        ty := types.get(tt, bt)
        write_elems(it, w, p, cast(int, ty.len), ty.elem, depth)
    case .slice:
        e := types.get(tt, bt).elem
        n := raw.load(u64, raw.offset(p, 16))
        b, ok := view(it, raw.load(u64, p), n * cast(u64, ir.size(tt, e)))
        if !ok || n == 0 {
            report.put(w, "[]")
            return
        }
        write_elems(it, w, raw.slice_block(b).addr, cast(int, n), e, depth)
    case .struct_t:
        report.put(w, ".{")
        for i in 0..types.count(tt, bt) {
            fd := types.field(tt, bt, i).*
            if i > 0 { report.put(w, ", ") }
            report.put(w, intern.name(it.names, fd.name))
            report.put(w, " = ")
            write_value(it, w, raw.offset(p, cast(int, fd.off)), fd.ty, true, depth + 1)
        }
        report.put(w, "}")
    case .union_t:
        tag := cast(int, raw.load(u8, p))
        if ir.union_tag_size(tt, bt) == 2 { tag = cast(int, raw.load(u16, p)) }
        vr := types.variant(tt, bt, tag).*
        report.put(w, ".")
        report.put(w, intern.name(it.names, vr.name))
        if vr.ty == 0 { return }
        report.put(w, "(")
        write_value(it, w, raw.offset(p, cast(int, ir.union_payload_off(tt, bt))), vr.ty, true, depth + 1)
        report.put(w, ")")
    else:
        put_type(it, w, t)
    }
}

// "[" the n elements of type e at p "]".
write_elems :: unsafe fn(it: *Interp, w: *core.Writer, p: rawptr, n: int, e: u32, depth: int) {
    es := cast(int, ir.size(it.tt, e))
    report.put(w, "[")
    for i in 0..n {
        if i > 0 { report.put(w, ", ") }
        write_value(it, w, raw.offset(p, i * es), e, true, depth + 1)
    }
    report.put(w, "]")
}

// The integer (or enum) of type t at p, zero- or sign-extended to 64 bits.
load_int :: unsafe fn(p: rawptr, tt: *types.Table, t: u32) -> u64 {
    x: u64 = 0
    switch ir.int_bits(tt, t) {
    case 8: x = cast(u64, raw.load(u8, p))
    case 16: x = cast(u64, raw.load(u16, p))
    case 32: x = cast(u64, raw.load(u32, p))
    else: x = raw.load(u64, p)
    }
    return ir.norm_bits(tt, t, x)
}
