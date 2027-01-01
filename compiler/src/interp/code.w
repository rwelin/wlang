// interp/code.w: ir.Intrin.code, the operations on code values (spec
// §24; compile time only): the std/ast primitives, quotes and the failure
// capture of macro calls, on the checker's code store (syn); the
// operations that need the checker go to the host (module ct).  A code value
// is a u32 handle of the store; ast.Node values are written and read in
// the layout of the union type of the register (its variants and their
// payload fields in the order of std/ast, syn.Fields).

// The host of compile-time execution (module ct, check/supplied.w): the
// operations that need the checker (syn.Op.decl_of and after) and the
// value conversion `.value`, the checker value of the bytes of a value (for
// ast.value and unquoted values; Call.val 0: not materialisable).  op
// returns "" or the message of a requires trap.
//
//     std/lint.callee ─lower─> Intrin.code .callee ─code_op─> host.op(.callee, q) ─ct─> check.lint_callee
//                                                            (operands, results: arg, set … on q)
pub Host :: struct {
    pub ctx: any
    pub op:  fn(ctx: any, op: syn.Op, q: *Call) -> string
}

// The operands (typed list b) and results (typed list c) of a host
// operation in the frame fp; for `.value`, the value at frame offset at of
// type ty, and the answer.
pub Call :: struct {
    it:       *Interp
    fp:       rawptr
    b:        u32
    c:        u32
    at:       u32
    pub ty:   u32
    pub val:  u32
    pub text: string
}

// The 64 bits of operand i of q.
pub arg_u64 :: fn(q: *Call, i: int) -> u64 {
    unsafe { return r64(q.fp, lo(q.it, q.b, i)) }
}

// The string operand i of q.
pub arg_str :: fn(q: *Call, i: int) -> string {
    unsafe { return get_str(q.it, q.fp, lo(q.it, q.b, i)) }
}

// The type of result i of q.
pub res_type :: fn(q: *Call, i: int) -> u32 { return lt(q.it, q.c, i) }

// Sets result i of q to the 64 bits v, the string s, the bytes b.
pub set :: fn(q: *Call, i: int, v: u64) {
    unsafe { w64(q.fp, lo(q.it, q.c, i), v) }
}

pub set_str :: fn(q: *Call, i: int, s: string) {
    unsafe { set_string(q.it, q.fp, lo(q.it, q.c, i), s) }
}

pub set_bytes :: fn(q: *Call, i: int, b: []u8) {
    sync_data(q.it)
    unsafe {
        d := at(q.fp, lo(q.it, q.c, i))
        for k in 0..len(b) { raw.store(raw.offset(d, k), b[k]) }
    }
}

// The bytes of the value of q.ty at q.at (a new array of a).
pub value_bytes :: fn(q: *Call, a: *Allocator) -> []u8 {
    n := cast(int, ir.size(q.it.tt, q.ty))
    b := vec.make(u8, a, n)
    unsafe {
        p := at(q.fp, q.at)
        for i in 0..n { b[i] = raw.load(u8, raw.offset(p, i)) }
    }
    return b
}

// The type of operand i of typed list l.
lt :: fn(it: *Interp, l: u32, i: int) -> u32 { return it.xl.items[cast(int, l) + 2 + 2 * i] }

code_trap :: fn(it: *Interp, x: XIns, msg: string) -> bool {
    w := rep_kind(it, "requires")
    report.put(&w, msg)
    return raise(it, x.e)
}

// The string operand at frame offset r.
get_str :: unsafe fn(it: *Interp, fp: rawptr, r: u32) -> string {
    q := at(fp, r)
    b, okv := view(it, raw.load(u64, q), raw.load(u64, raw.offset(q, 16)))
    if !okv { return "" }
    s, err := str.view_bytes(b)
    if err != ok { return "" }
    return s
}

// Writes string s (copied into static data) to frame offset r.
set_string :: unsafe fn(it: *Interp, fp: rawptr, r: u32, s: string) {
    off := ir.data_string(it.m, s)
    put_str(it, fp, r, off, cast(u32, len(s)))
}

// A string reference to s (in static data) at d.
str_at :: unsafe fn(it: *Interp, d: rawptr, s: string) {
    off := ir.data_string(it.m, s)
    sync_data(it)
    tmp: [24]u8
    str_ref(off, cast(u32, len(s)), tmp[..])
    raw.copy(d, raw.slice_block(tmp[..]).addr, 24)
}

r32 :: unsafe fn(fp: rawptr, off: u32) -> u32 { return truncate(u32, r64(fp, off)) }

code_op :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    if it.store == none { return internal_trap(it, x, "no code store") }
    s := unwrap(it.store)
    tt := it.tt
    op := cast(syn.Op, cast(u8, x.a))
    b := x.b
    c := x.c
    switch op {
    case .node:
        f := syn.decode(s, r32(fp, lo(it, b, 0)))
        write_node(it, at(fp, lo(it, c, 0)), lt(it, c, 0), f)
    case .make:
        f := read_node(it, at(fp, lo(it, b, 0)), lt(it, b, 0))
        if !syn.valid(s, f) { return code_trap(it, x, "ast.make: the node is not valid (ast.valid)") }
        w64(fp, lo(it, c, 0), cast(u64, syn.make(s, f)))
    case .valid:
        w64(fp, lo(it, c, 0), b2u(syn.valid(s, read_node(it, at(fp, lo(it, b, 0)), lt(it, b, 0)))))
    case .category:
        w64(fp, lo(it, c, 0), cast(u64, syn.category(s, r32(fp, lo(it, b, 0)))))
    case .equal:
        w64(fp, lo(it, c, 0), b2u(syn.equal(s, r32(fp, lo(it, b, 0)), r32(fp, lo(it, b, 1)))))
    case .children:
        w64(fp, lo(it, c, 0), cast(u64, syn.children(s, r32(fp, lo(it, b, 0)))))
    case .count:
        h := r32(fp, lo(it, b, 0))
        if syn.category(s, h) != .list { return code_trap(it, x, "ast.len: the code is not a list") }
        w64(fp, lo(it, c, 0), cast(u64, syn.count(s, h)))
    case .at:
        h := r32(fp, lo(it, b, 0))
        i := bitcast(i64, r64(fp, lo(it, b, 1)))
        if syn.category(s, h) != .list || i < 0 || i >= cast(i64, syn.count(s, h)) {
            return code_trap(it, x, "ast.at: not a list, or the index is out of range")
        }
        w64(fp, lo(it, c, 0), cast(u64, syn.at(s, h, cast(int, i))))
    case .list:
        items, ok := code_slice(it, fp, lo(it, b, 0))
        defer vec.free_slice(it.a, items)
        if !ok { return code_trap(it, x, "ast.list: invalid slice") }
        w64(fp, lo(it, c, 0), cast(u64, syn.list(s, items)))
    case .push:
        h := r32(fp, lo(it, b, 0))
        if syn.category(s, h) != .list { return code_trap(it, x, "ast.push: the code is not a list") }
        w64(fp, lo(it, c, 0), cast(u64, syn.push(s, h, r32(fp, lo(it, b, 1)))))
    case .concat:
        w64(fp, lo(it, c, 0), cast(u64, syn.concat(s, r32(fp, lo(it, b, 0)), r32(fp, lo(it, b, 1)))))
    case .is_name:
        w64(fp, lo(it, c, 0), b2u(syn.is_name(get_str(it, fp, lo(it, b, 0)))))
    case .ident, .fresh:
        nm := get_str(it, fp, lo(it, b, 0))
        if !syn.is_name(nm) { return code_trap(it, x, "the name is not an identifier (ast.is_name)") }
        h: u32 = 0
        if op == .ident { h = syn.ident(s, nm, 0) } else { h = syn.fresh(s, nm) }
        w64(fp, lo(it, c, 0), cast(u64, h))
    case .value:
        uv := unquote_val(it, fp, lo(it, b, 0), lt(it, b, 0))
        if uv.kind == 0 { return code_trap(it, x, "ast.value: the value cannot be materialised") }
        h := syn.value_code(s, uv)
        w64(fp, lo(it, c, 0), cast(u64, h))
    case .source:
        d := at(fp, lo(it, c, 0))
        ot := lt(it, c, 0)
        raw.fill(d, 0, cast(int, ir.size(tt, ot)))
        if t := syn.source(s, r32(fp, lo(it, b, 0))) {
            str_at(it, d, t)
        } else {
            opt_none(it, d, ot)
        }
    case .format:
        set_string(it, fp, lo(it, c, 0), syn.format(s, r32(fp, lo(it, b, 0))))
    case .cat:
        set_string(it, fp, lo(it, c, 0), syn.cat(s, get_str(it, fp, lo(it, b, 0)), get_str(it, fp, lo(it, b, 1))))
    case .parse:
        h, off, msg := syn.parse_text(s, get_str(it, fp, lo(it, b, 0)), r64(fp, lo(it, b, 1)) != 0, it.a)
        w64(fp, lo(it, c, 0), cast(u64, h))
        w64(fp, lo(it, c, 1), cast(u64, off))
        set_string(it, fp, lo(it, c, 2), msg)
    case .with_pos:
        w64(fp, lo(it, c, 0), cast(u64, syn.with_pos(s, r32(fp, lo(it, b, 0)), r32(fp, lo(it, b, 1)))))
    case .doc:
        d := at(fp, lo(it, c, 0))
        ot := lt(it, c, 0)
        raw.fill(d, 0, cast(int, ir.size(tt, ot)))
        if t := syn.doc(s, r32(fp, lo(it, b, 0))) {
            str_at(it, d, t)
        } else {
            opt_none(it, d, ot)
        }
    case .quote:
        return quote(it, x, fp, s)
    case .fail:
        e := r32(fp, lo(it, b, 0))
        s.failed = e != 0
        if e == 0 { return true }
        msg := "error"
        if cast(int, e) < it.m.err_msg.n {
            sp := it.m.err_msg.items[cast(int, e)]
            m2, err := str.view_bytes(ir.data_bytes(it.m, sp.off, sp.len))
            if err == ok { msg = m2 }
        }
        s.fail_msg = syn.own_string(s, msg)
        s.fail_name = ""
        if cast(int, e) < it.m.err_name.n {
            sp := it.m.err_name.items[cast(int, e)]
            nm, errn := str.view_bytes(ir.data_bytes(it.m, sp.off, sp.len))
            if errn == ok { s.fail_name = syn.own_string(s, nm) }
        }
        s.fail_at = 0
        s.fail_note = ""
        if r64(fp, lo(it, b, 2)) != 0 {
            dt := lt(it, b, 1)
            d := at(fp, lo(it, b, 1))
            s.fail_at = raw.load(u32, raw.offset(d, cast(int, types.field(tt, dt, 0).off)))
            nq := raw.offset(d, cast(int, types.field(tt, dt, 1).off))
            nb, okn := view(it, raw.load(u64, nq), raw.load(u64, raw.offset(nq, 16)))
            if okn {
                note, err2 := str.view_bytes(nb)
                if err2 == ok { s.fail_note = syn.own_string(s, note) }
            }
        }
    case .heap:
        // the allocator of lint runs: the host's (one heap for every
        // evaluation, ct.isolated; nothing is freed)
        if it.host.ct_alloc == 0 {
            afns := [2]u32.{ H_ALLOC, H_FREE }
            it.host.ct_alloc = cap(it, 48, host_obj(it, O_ALLOC, 1), afns[..])
        }
        w64(fp, lo(it, c, 0), it.host.ct_alloc)
        w64(fp, lo(it, c, 0) + 8, (it.host.ct_alloc & 0xFFFF_FFFF) << 32)
    case .none_: return internal_trap(it, x, "unknown code operation")
    else:
        q := Call.{ it = it, fp = fp, b = b, c = c }
        msg := unwrap(it.host_ct).op(unwrap(it.host_ct).ctx, op, &q)
        if msg != "" { return code_trap(it, x, msg) }
    }
    return true
}

// The handles of the []code at frame offset r (a new array).
code_slice :: unsafe fn(it: *Interp, fp: rawptr, r: u32) -> ([]u32, bool) {
    q := at(fp, r)
    n := raw.load(u64, raw.offset(q, 16))
    out := vec.make(u32, it.a, cast(int, n))
    bs, ok := view(it, raw.load(u64, q), 4 * n)
    if !ok { return out, false }
    for i in 0..cast(int, n) {
        out[i] = cast(u32, bs[4 * i]) | cast(u32, bs[4 * i + 1]) << 8 | cast(u32, bs[4 * i + 2]) << 16 | cast(u32, bs[4 * i + 3]) << 24
    }
    return out, true
}

// The absent value of optional type ot at d (zeroed).
opt_none :: unsafe fn(it: *Interp, d: rawptr, ot: u32) {
    switch ir.opt_niche(it.tt, ot) {
    case 1:
    case 2: raw.store(raw.offset(d, 16), ~cast(u64, 0))
    else:
    }
}

// The unquote value (code.quote.convert) of the operand of type t at
// frame offset r (kind 0: not materialisable).
unquote_val :: unsafe fn(it: *Interp, fp: rawptr, r: u32, t: u32) -> syn.UVal {
    tt := it.tt
    if t == types.T_CODE { return syn.UVal.{ kind = syn.U_CODE, h = r32(fp, r) } }
    if t == types.T_STRING { return syn.UVal.{ kind = syn.U_STRING, s = get_str(it, fp, r) } }
    if t == types.T_TYPE { return syn.UVal.{ kind = syn.U_TYPE, h = r32(fp, r) } }
    if types.kind(tt, t) == .slice && types.get(tt, t).elem == types.T_CODE {
        items, ok := code_slice(it, fp, r)
        if !ok { return syn.UVal.{} }
        return syn.UVal.{ kind = syn.U_ITEMS, items = items }
    }
    q := Call.{ it = it, fp = fp, at = r, ty = t }
    host := unwrap(it.host_ct)
    _ = host.op(host.ctx, .value, &q)
    if q.val == 0 { return syn.UVal.{} }
    return syn.UVal.{ kind = syn.U_VALUE, h = q.val, ty = t, s = q.text }
}

quote :: unsafe fn(it: *Interp, x: XIns, fp: rawptr, s: *syn.Store) -> bool {
    b := x.b
    f := cast(int, r64(fp, lo(it, b, 0)))
    q := r32(fp, lo(it, b, 1))
    uq: vec.Vec(u32)
    defer vec.free(&uq, it.a)
    syn.unquotes(syn.file_tree(it.prog, f), q, it.a, &uq)
    uv: vec.Vec(syn.UVal)
    defer {
        for i in 0..uv.n { vec.free_slice(it.a, uv.items[i].items) }
        vec.free(&uv, it.a)
    }
    for i in 0..uq.n / 2 {
        v := unquote_val(it, fp, lo(it, b, 2 + i), lt(it, b, 2 + i))
        if v.kind == 0 { return code_trap(it, x, "an unquoted value cannot be materialised") }
        vec.push(&uv, it.a, v)
    }
    h, msg := syn.quote(s, f, q, vec.view(&uq), vec.view(&uv))
    if msg != "" { return code_trap(it, x, msg) }
    w64(fp, lo(it, x.c, 0), cast(u64, h))
    return true
}

// ---- ast.Node ------------------------------------------------------------------------------------

// Writes node f as a value of union type ut at d.
write_node :: unsafe fn(it: *Interp, d: rawptr, ut: u32, f: syn.Fields) {
    tt := it.tt
    raw.fill(d, 0, cast(int, ir.size(tt, ut)))
    vi := cast(int, f.v)
    stn(d, 0, cast(u64, vi), ir.union_tag_size(tt, ut))
    pt := types.variant(tt, ut, vi).ty
    if pt == 0 { return }
    p := raw.offset(d, cast(int, ir.union_payload_off(tt, ut)))
    if types.kind(tt, types.base(tt, pt)) == .struct_t {
        for i in 0..types.count(tt, pt) {
            fd := types.field(tt, pt, i).*
            put_scalar(it, raw.offset(p, cast(int, fd.off)), fd.ty, f.x[i], f.s[i])
        }
        return
    }
    put_scalar(it, p, pt, f.x[0], f.s[0])
}

put_scalar :: unsafe fn(it: *Interp, d: rawptr, t: u32, x: u64, s: string) {
    if t == types.T_STRING {
        str_at(it, d, s)
        return
    }
    stn(d, 0, x, cast(int, ir.size(it.tt, t)))
}

// Reads a node from a value of union type ut at d.
read_node :: unsafe fn(it: *Interp, d: rawptr, ut: u32) -> syn.Fields {
    tt := it.tt
    f := syn.Fields.{}
    vi := ldn(d, ir.union_tag_size(tt, ut))
    if vi >= cast(u64, types.count(tt, ut)) { return f }
    f.v = cast(syn.V, cast(u8, vi))
    pt := types.variant(tt, ut, cast(int, vi)).ty
    if pt == 0 { return f }
    p := raw.offset(d, cast(int, ir.union_payload_off(tt, ut)))
    if types.kind(tt, types.base(tt, pt)) == .struct_t {
        for i in 0..types.count(tt, pt) {
            fd := types.field(tt, pt, i).*
            get_scalar(it, raw.offset(p, cast(int, fd.off)), fd.ty, &f, i)
        }
        return f
    }
    get_scalar(it, p, pt, &f, 0)
    return f
}

get_scalar :: unsafe fn(it: *Interp, d: rawptr, t: u32, f: *syn.Fields, i: int) {
    if t == types.T_STRING {
        b, okv := view(it, raw.load(u64, d), raw.load(u64, raw.offset(d, 16)))
        if !okv { return }
        s, err := str.view_bytes(b)
        if err == ok { f.s[i] = s }
        return
    }
    f.x[i] = ldn(d, cast(int, ir.size(it.tt, t)))
}

// The n low bytes at d (little-endian).
ldn :: unsafe fn(d: rawptr, n: int) -> u64 {
    v: u64 = 0
    for k in 0..n { v |= cast(u64, raw.load(u8, raw.offset(d, k))) << cast(u64, 8 * k) }
    return v
}
