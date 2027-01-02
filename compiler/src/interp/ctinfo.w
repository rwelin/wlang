// interp/ctinfo.w: the compile-time type queries (ir.Intrin.type_size …
// result_info): the type builtins applied to a type value that is not
// comptime-known, in compile-time-only code (spec ct.typeinfo.known).
// They read the checker's type table; a `type` value is its type index
// (ir.md §8).  The results have the layouts of the universe types
// TypeInfo, FieldInfo, MemberInfo and VariantInfo, whose variants and
// fields are in the order of spec ct.typeinfo (types.Info).

// Executes type query k; false after a trap.  A type whose definition is
// not complete stops the evaluation (`incomplete`, E0907 for the checker).
type_query :: unsafe fn(it: *Interp, k: ir.Intrin, x: XIns, fp: rawptr) -> bool {
    tt := it.tt
    t := truncate(u32, r64(fp, lo(it, x.b, 0)))
    i: i64 = 0
    if it.xl.items[cast(int, x.b)] > 1 { i = bitcast(i64, r64(fp, lo(it, x.b, 1))) }
    r := lo(it, x.c, 0)
    rt := it.xl.items[cast(int, x.c) + 2]
    if t == 0 || cast(int, t) >= tt.types.n { return query_trap(it, x, "not a type") }
    ty := types.get(tt, t).*
    kd := ty.kind
    if (kd == .struct_t || kd == .enum_t || kd == .union_t || kd == .distinct_t) && ty.flags & types.F_DEFINED == 0 {
        it.incomplete = t
        return query_trap(it, x, "the type's definition is not complete")
    }
    if k == .type_size || k == .type_align || k == .type_zeroable || k == .field_info {
        culprit: u32 = 0
        st := types.layout(tt, t, &culprit)
        if st == .incomplete || st == .cycle {
            it.incomplete = t
            return query_trap(it, x, "the type's layout is not complete")
        }
    }
    switch k {
    case .type_size:
        w64(fp, r, cast(u64, types.tsize(tt, t)))
        return true
    case .type_align:
        w64(fp, r, cast(u64, types.talign(tt, t)))
        return true
    case .type_zeroable:
        w64(fp, r, b2u(types.zeroable(tt, t)))
        return true
    case .param_info, .result_info:
        n := 0
        if kd == .func && k == .param_info { n = types.nparams(tt, t) }
        if kd == .func && k == .result_info { n = types.nresults(tt, t) }
        if kd != .func { return req_trap(it, x, "type_info(T).function != none") }
        if i < 0 || i >= cast(i64, n) { return req_trap(it, x, "0 <= i && i < N") }
        if k == .param_info { w64(fp, r, cast(u64, types.param(tt, t, cast(int, i)))) } else { w64(fp, r, cast(u64, types.result(tt, t, cast(int, i)))) }
        return true
    else:
    }
    d := at(fp, r)
    raw.fill(d, 0, cast(int, ir.size(tt, rt)))
    switch k {
    case .type_info:
        write_info(it, d, rt, t)
    case .field_info:
        if kd != .struct_t { return req_trap(it, x, "type_info(T).record != none") }
        if i < 0 || i >= cast(i64, ty.count) { return req_trap(it, x, "0 <= i && i < N") }
        f := types.field(tt, t, cast(int, i)).*
        put_name(it, d, rt, 0, f.name)
        put_field(it, d, rt, 1, cast(u64, f.ty))
        put_field(it, d, rt, 2, cast(u64, f.off))
        put_field(it, d, rt, 3, b2u(f.is_pub))
    case .member_info:
        if kd != .enum_t { return req_trap(it, x, "type_info(T).enumeration != none") }
        if i < 0 || i >= cast(i64, ty.count) { return req_trap(it, x, "0 <= i && i < N") }
        mb := types.member(tt, t, cast(int, i)).*
        put_name(it, d, rt, 0, mb.name)
        put_field(it, d, rt, 1, mb.value)
    else:
        // variant_info
        if kd != .union_t { return req_trap(it, x, "type_info(T).tagged != none") }
        if i < 0 || i >= cast(i64, ty.count) { return req_trap(it, x, "0 <= i && i < N") }
        v := types.variant(tt, t, cast(int, i)).*
        put_name(it, d, rt, 0, v.name)
        put_field(it, d, rt, 1, b2u(v.ty != 0))
        p := v.ty
        if p == 0 { p = it.nodetail }
        put_field(it, d, rt, 2, cast(u64, p))
    }
    return true
}

query_trap :: fn(it: *Interp, x: XIns, what: string) -> bool {
    w := rep_kind(it, "requires")
    it.rp.query = true
    report.put(&w, what)
    return raise(it, x.e)
}

// A query whose requirement req fails: the report of a static one
// (trap.report.query.computed).
req_trap :: fn(it: *Interp, x: XIns, req: string) -> bool {
    it.qcond = req
    return query_trap(it, x, "precondition failed")
}

// TypeInfo (union type ut) of type t at d (zeroed).
write_info :: unsafe fn(it: *Interp, d: rawptr, ut: u32, t: u32) {
    tt := it.tt
    ty := types.get(tt, t).*
    iv := types.Info.boolean
    pay: u64 = 0
    pt: u32 = 0             // a struct payload: written field by field
    switch ty.kind {
    case .boolean: iv = .boolean
    case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64: iv = .integer
    case .f32:
        iv = .float
        pay = 32
    case .f64:
        iv = .float
        pay = 64
    case .rune: iv = .rune
    case .string:
        iv = .string
        if t == types.T_BYTES { iv = .bytes_value }
    case .error_val: iv = .error_value
    case .any: iv = .any_value
    case .rawptr: iv = .raw_pointer
    case .type_val: iv = .type_value
    case .code_val: iv = .code_value
    case .array: iv = .array
    case .slice:
        iv = .slice
        pay = cast(u64, ty.elem)
    case .ptr:
        iv = .pointer
        pay = cast(u64, ty.elem)
    case .opt:
        iv = .optional
        pay = cast(u64, ty.elem)
    case .struct_t:
        iv = .record
        pay = cast(u64, ty.count)
    case .enum_t: iv = .enumeration
    case .union_t:
        iv = .tagged
        pay = cast(u64, ty.count)
    case .func: iv = .function
    else:
        iv = .distinct_type
        pay = cast(u64, ty.elem)
    }
    vi := cast(int, iv)
    stn(d, 0, cast(u64, vi), ir.union_tag_size(tt, ut))
    p := raw.offset(d, cast(int, ir.union_payload_off(tt, ut)))
    pt = types.variant(tt, ut, vi).ty
    if pt == 0 { return }
    switch iv {
    case .integer:
        put_field(it, p, pt, 0, b2u(types.is_signed_kind(ty.kind)))
        put_field(it, p, pt, 1, cast(u64, types.bits(ty.kind)))
    case .array:
        put_field(it, p, pt, 0, cast(u64, ty.len))
        put_field(it, p, pt, 1, cast(u64, ty.elem))
    case .enumeration:
        put_field(it, p, pt, 0, cast(u64, ty.elem))
        put_field(it, p, pt, 1, cast(u64, ty.count))
    case .function:
        dt := types.detail(tt, t)
        if dt == 0 { dt = it.nodetail }
        put_field(it, p, pt, 0, cast(u64, types.nparams(tt, t)))
        put_field(it, p, pt, 1, cast(u64, types.nresults(tt, t)))
        put_field(it, p, pt, 2, cast(u64, dt))
        put_field(it, p, pt, 3, b2u(types.is_unsafe_fn(tt, t)))
        put_field(it, p, pt, 4, b2u(types.is_variadic(tt, t)))
    else:
        stn(p, 0, pay, cast(int, ir.size(tt, pt)))
    }
}

// Field i (a scalar or a type) of struct st at d.
put_field :: unsafe fn(it: *Interp, d: rawptr, st: u32, i: int, v: u64) {
    f := types.field(it.tt, st, i).*
    stn(d, f.off, v, cast(int, ir.size(it.tt, f.ty)))
}

// Field i (a string) of struct st at d: the interned name nm.
put_name :: unsafe fn(it: *Interp, d: rawptr, st: u32, i: int, nm: u32) {
    s := intern.name(it.names, nm)
    off := ir.data_string(it.m, s)
    sync_data(it)
    tmp: [24]u8
    str_ref(off, cast(u32, len(s)), tmp[..])
    raw.copy(raw.offset(d, cast(int, types.field(it.tt, st, i).off)), raw.slice_block(tmp[..]).addr, 24)
}

// The n low bytes of v at d + off (little-endian).
stn :: unsafe fn(d: rawptr, off: i64, v: u64, n: int) {
    for k in 0..n { raw.store(raw.offset(d, cast(int, off) + k), truncate(u8, v >> cast(u64, 8 * k))) }
}
