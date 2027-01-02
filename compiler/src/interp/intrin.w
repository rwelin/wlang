// interp/intrin.w: the intrinsics (ir.md §4.7: std/raw, spec §18.5, and
// type_name, error_name, error_message, utf8_decode, static_key, prof_now,
// prof_record, the value table of std/rt/value) and the
// fixed #foreign table (ir.md §7.4).

// Operand helpers for typed lists [n, (offset, type)…].
lo :: fn(it: *Interp, l: u32, i: int) -> u32 { return it.xl.items[cast(int, l) + 1 + 2 * i] }

intrinsic :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    k := cast(ir.Intrin, cast(u8, x.v))
    b := x.b
    c := x.c
    switch k {
    case .offset:
        w64(fp, lo(it, c, 0), r64(fp, lo(it, b, 0)) +% r64(fp, lo(it, b, 1)))
    case .diff:
        w64(fp, lo(it, c, 0), r64(fp, lo(it, b, 0)) -% r64(fp, lo(it, b, 1)))
    case .load:
        p, ok := ptr(it, r64(fp, lo(it, b, 0)), cast(u64, x.d))
        if !ok { return access_trap(it, x) }
        load_val(at(fp, lo(it, c, 0)), p, vk(it, x.t), x.d)
    case .store:
        p, ok := ptr(it, r64(fp, lo(it, b, 0)), cast(u64, x.d))
        if !ok { return access_trap(it, x) }
        store_val(p, at(fp, lo(it, b, 1)), vk(it, x.t), x.d)
    case .copy:
        n := r64(fp, lo(it, b, 2))
        if n == 0 { return true }
        d, okd := ptr(it, r64(fp, lo(it, b, 0)), n)
        s, oks := ptr(it, r64(fp, lo(it, b, 1)), n)
        if !okd || !oks { return access_trap(it, x) }
        raw.copy(d, s, cast(int, n))
    case .fill:
        n := r64(fp, lo(it, b, 2))
        if n == 0 { return true }
        d, ok := ptr(it, r64(fp, lo(it, b, 0)), n)
        if !ok { return access_trap(it, x) }
        raw.fill(d, truncate(u8, r64(fp, lo(it, b, 1))), cast(int, n))
    case .header_gen, .header_flags, .header_size:
        h, ok := ptr(it, r64(fp, lo(it, b, 0)), 16)
        if !ok { return access_trap(it, x) }
        v: u64 = 0
        if k == .header_gen { v = cast(u64, raw.load(u32, h)) } else if k == .header_flags { v = cast(u64, raw.load(u32, raw.offset(h, 4))) } else { v = raw.load(u64, raw.offset(h, 8)) }
        w64(fp, lo(it, c, 0), v)
    case .bump_gen:
        h, ok := ptr(it, r64(fp, lo(it, b, 0)), 16)
        if !ok { return access_trap(it, x) }
        g := raw.load(u32, h)
        if g != GEN_RETIRED { g += 1 }
        raw.store(h, g)
        w64(fp, lo(it, c, 0), b2u(g != GEN_RETIRED))
    case .make_ptr, .make_slice, .make_string:
        q := at(fp, lo(it, b, 0))
        addr := raw.load(u64, q)
        hdr := raw.load(u64, raw.offset(q, 8))
        h, ok := ptr(it, hdr, 16)
        if !ok { return access_trap(it, x) }
        d := at(fp, lo(it, c, 0))
        raw.store(d, addr)
        raw.store(raw.offset(d, 8), raw.load(u32, h))
        raw.store(raw.offset(d, 12), truncate(u32, addr -% hdr))
        if k != .make_ptr { raw.store(raw.offset(d, 16), r64(fp, lo(it, b, 1))) }
    case .block_of, .slice_block, .string_block:
        q := at(fp, lo(it, b, 0))
        size := cast(u64, x.d)
        if k != .block_of {
            n := raw.load(u64, raw.offset(q, 16))
            if k == .slice_block { size = n * cast(u64, x.d) } else { size = n }
            if k == .slice_block && n > 0 && !check_gen(it, q, x.e) { return false }
        } else if !check_gen(it, q, x.e) {
            return false
        }
        addr := raw.load(u64, q)
        d := at(fp, lo(it, c, 0))
        raw.store(d, addr)
        raw.store(raw.offset(d, 8), addr -% cast(u64, raw.load(u32, raw.offset(q, 12))))
        raw.store(raw.offset(d, 16), size)
    case .type_size, .type_align, .type_zeroable, .type_info, .field_info, .member_info, .variant_info, .param_info,
         .result_info:
        return type_query(it, k, x, fp)
    case .code:
        return code_op(it, x, fp)
    case .trace_block:
        raw.store(at(fp, lo(it, c, 0)), it.tblk)
    case .trace_site:
        t := trace_site_text(it, truncate(u32, r64(fp, lo(it, b, 0))), r64(fp, lo(it, b, 1)))
        put_str(it, fp, lo(it, c, 0), ir.data_string(it.m, t), cast(u32, len(t)))
        str.free(it.a, t)
    case .value_words, .value_names:
        value_table(it)
        sp := it.vwords
        if k == .value_names { sp = it.vnames }
        put_str(it, fp, lo(it, c, 0), sp.off, sp.len)
    case .type_name:
        tid := truncate(u32, r64(fp, lo(it, b, 0)))
        off: u32 = 0
        n: u32 = 0
        if it.ct {
            // compile time: a type id is the type index (ir.md §8)
            nm := types.name(it.tt, tid, it.a)
            off = ir.data_string(it.m, nm)
            n = cast(u32, len(nm))
            str.free(it.a, nm)
        } else if tid == ir.HOST_TID {
            off = ir.data_string(it.m, "host")
            n = 4
        } else if cast(int, tid) < it.m.tname.n {
            sp := it.m.tname.items[cast(int, tid)]
            off = sp.off
            n = sp.len
        }
        put_str(it, fp, lo(it, c, 0), off, n)
    case .error_name, .error_message:
        e := truncate(u32, r64(fp, lo(it, b, 0)))
        off: u32 = 0
        n: u32 = 0
        if e == 0 {
            s := "ok"
            if k == .error_message { s = "no error" }
            off = ir.data_string(it.m, s)
            n = cast(u32, len(s))
        } else if cast(int, e) < it.m.err_name.n {
            sp := it.m.err_name.items[cast(int, e)]
            if k == .error_message { sp = it.m.err_msg.items[cast(int, e)] }
            off = sp.off
            n = sp.len
        }
        put_str(it, fp, lo(it, c, 0), off, n)
    case .utf8_decode:
        q := at(fp, lo(it, b, 0))
        i := r64(fp, lo(it, b, 1))
        n := raw.load(u64, raw.offset(q, 16))
        if !check_gen(it, q, x.e) { return false }
        bs, ok := view(it, raw.load(u64, q), n)
        if !ok || i >= n { return access_trap(it, x) }
        r, size := utf8_decode(bs, cast(int, i))
        w64(fp, lo(it, c, 0), cast(u64, r))
        w64(fp, lo(it, c, 1), cast(u64, size))
    case .static_key:
        id := cast(int, truncate(u32, r64(fp, lo(it, b, 0))))
        sp := ir.Span.{}
        if id < it.m.keys.n { sp = it.m.keys.items[id] }
        put_str(it, fp, lo(it, c, 0), sp.off, sp.len)
    case .prof_now:
        w64(fp, lo(it, c, 0), bitcast(u64, now(it)))
    case .prof_record:
        if it.instrument && !it.ct {
            rec_event(it, r64(fp, lo(it, b, 0)), truncate(u32, r64(fp, lo(it, b, 1))), bitcast(i64, r64(fp, lo(it, b, 2))),
                bitcast(i64, r64(fp, lo(it, b, 3))))
        }
    else:
        return internal_trap(it, x, "unknown intrinsic")
    }
    return true
}

// A static string reference of data[off .. off+n) into register `off` of fp.
// Builds the value table (std/rt/value) for the type ids named so far:
// all at run time, those used so far at compile time (type indices).
value_table :: fn(it: *Interp) {
    m := it.m
    if it.vals_n == m.tid_type.n { return }
    v := ir.values_init(it.a, it.tt, it.names, m.tid_type.n)
    defer ir.values_release(&v)
    for i in 1..m.tid_type.n { ir.value_root(&v, cast(u32, i), m.tid_type.items[i]) }
    it.vwords = ir.Span.{ off = ir.data_words(m, vec.view(&v.words)), len = cast(u32, v.words.n) }
    it.vnames = ir.Span.{ off = ir.data_str(m, vec.view(&v.names)), len = cast(u32, v.names.n) }
    it.vals_n = m.tid_type.n
}

put_str :: unsafe fn(it: *Interp, fp: rawptr, r: u32, off: u32, n: u32) {
    sync_data(it)
    tmp: [24]u8
    str_ref(off, n, tmp[..])
    raw.copy(at(fp, r), raw.slice_block(tmp[..]).addr, 24)
}

// The code point at byte i of valid UTF-8 b and its length.
pub utf8_decode :: fn(b: []u8, i: int) -> (u32, int) {
    c := cast(u32, b[i])
    if c < 0x80 { return c, 1 }
    need := 1
    v := c & 0x1F
    if c >= 0xF0 {
        need = 3
        v = c & 0x07
    } else if c >= 0xE0 {
        need = 2
        v = c & 0x0F
    }
    for k in 1..need + 1 {
        if i + k >= len(b) { return 0xFFFD, 1 }
        v = (v << 6) | (cast(u32, b[i + k]) & 0x3F)
    }
    return v, need + 1
}

// ---- #foreign (the fixed table) ----------------------------------------------------------------

FOREIGN_NAMES :: [7]string.{ "", "strlen", "memcpy", "memset", "puts", "putchar", "abs" }

foreign_index :: fn(it: *Interp, off: u32, n: u32) -> u32 {
    b := ir.data_bytes(it.m, off, n)
    for i in 1..7 {
        s := ir.sbytes(FOREIGN_NAMES[i])
        if len(s) == len(b) {
            same := true
            for j in 0..len(b) {
                if s[j] != b[j] { same = false }
            }
            if same { return cast(u32, i) }
        }
    }
    return 0
}

// The NUL-terminated bytes at address p.
cstr :: fn(it: *Interp, p: u64) -> ([]u8, bool) {
    s := p >> 32
    o := p & 0xFFFF_FFFF
    if s >= cast(u64, it.segs.n) { return it.scratch[..0], false }
    sg := &it.segs.items[cast(int, s)]
    k := o
    while k < sg.size && sg.buf[cast(int, k)] != 0 { k += 1 }
    if k >= sg.size { return it.scratch[..0], false }
    return sg.buf[cast(int, o)..cast(int, k)], true
}

foreign_call :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    b := x.b
    c := x.c
    res: u64 = 0
    switch x.a {
    case 1:
        s, ok := cstr(it, r64(fp, lo(it, b, 0)))
        if !ok { return access_trap(it, x) }
        res = cast(u64, len(s))
    case 2, 3:
        n := r64(fp, lo(it, b, 2))
        dst := r64(fp, lo(it, b, 0))
        res = dst
        if n > 0 {
            d, okd := ptr(it, dst, n)
            if !okd { return access_trap(it, x) }
            if x.a == 2 {
                s, oks := ptr(it, r64(fp, lo(it, b, 1)), n)
                if !oks { return access_trap(it, x) }
                raw.copy(d, s, cast(int, n))
            } else {
                raw.fill(d, truncate(u8, r64(fp, lo(it, b, 1))), cast(int, n))
            }
        }
    case 4:
        s, ok := cstr(it, r64(fp, lo(it, b, 0)))
        if !ok { return access_trap(it, x) }
        if !host_out(it, it.host.run_stdout, s) { return false }
        nl := [1]u8.{ '\n' }
        if !host_out(it, it.host.run_stdout, nl[..]) { return false }
        res = 1
    case 5:
        ch := [1]u8.{ truncate(u8, r64(fp, lo(it, b, 0))) }
        if !host_out(it, it.host.run_stdout, ch[..]) { return false }
        res = r64(fp, lo(it, b, 0))
    case 6:
        v := bitcast(i64, r64(fp, lo(it, b, 0)))
        if v < 0 { v = 0 - v }
        res = bitcast(u64, v)
    else:
        w := rep_kind(it, "unsupported")
        report.put(&w, "#foreign functions outside the interpreter's fixed table cannot be called")
        return raise(it, x.e)
    }
    if it.xl.items[cast(int, c)] > 0 {
        t := it.xl.items[cast(int, c) + 2]
        w64(fp, lo(it, c, 0), ext(res, vk(it, t)))
    }
    return true
}
