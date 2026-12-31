// interp/code.w: ir.Intrin.code, the operations on code values (spec
// §24; compile time only): the std/ast primitives, quotes and the failure
// capture of macro calls, on the checker's code store (syn).  A code value
// is a u32 handle of the store; ast.Node values are written and read in
// the layout of the union type of the register (its variants and their
// payload fields in the order of std/ast, syn.Fields).

// The hook that turns compile-time values into value nodes (module ct):
// the checker value of the bytes of a value of type t and its canonical
// text (0: not materialisable).
pub ValueHook :: struct {
    pub ctx: any
    pub f:   fn(ctx: any, b: []u8, t: u32) -> (u32, string)
    // ast.decl_of(t): the code of t's declaration (0: absent)
    pub decl: fn(ctx: any, t: u32) -> u32
    // a tag query (which: 0 type_tag, 1 field_tag, 2 member_tag, 3
    // variant_tag): writes the ?Tag value (type ot) into out; false if i
    // is not an index of t's fields, members or variants
    pub tag: fn(ctx: any, t: u32, which: int, i: i64, ot: u32, out: []u8) -> bool
    // a std/lint query (syn.LINT_OPS), answered by the checker
    pub lint: fn(ctx: any, q: *LintQ)
}

// A std/lint query: the operation and its operands (h a code, i and j
// integers, s the strings), and its results.
pub LintQ :: struct {
    pub op: u32
    pub h:  u32
    pub i:  i64
    pub j:  i64
    pub s:  [3]string
    // results
    pub rh: u32         // a code
    pub rt: u32         // a type (0: none)
    pub rb: bool
    pub ri: i64
    pub rj: i64
    pub rs: string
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
set_str :: unsafe fn(it: *Interp, fp: rawptr, r: u32, s: string) {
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
    op := x.a
    b := x.b
    c := x.c
    switch op {
    case syn.OP_NODE:
        f := syn.decode(s, r32(fp, lo(it, b, 0)))
        write_node(it, at(fp, lo(it, c, 0)), lt(it, c, 0), f)
    case syn.OP_MAKE:
        f := read_node(it, at(fp, lo(it, b, 0)), lt(it, b, 0))
        if !syn.valid(s, f) { return code_trap(it, x, "ast.make: the node is not valid (ast.valid)") }
        w64(fp, lo(it, c, 0), cast(u64, syn.make(s, f)))
    case syn.OP_VALID:
        w64(fp, lo(it, c, 0), b2u(syn.valid(s, read_node(it, at(fp, lo(it, b, 0)), lt(it, b, 0)))))
    case syn.OP_CATEGORY:
        w64(fp, lo(it, c, 0), cast(u64, syn.category(s, r32(fp, lo(it, b, 0)))))
    case syn.OP_EQUAL:
        w64(fp, lo(it, c, 0), b2u(syn.equal(s, r32(fp, lo(it, b, 0)), r32(fp, lo(it, b, 1)))))
    case syn.OP_CHILDREN:
        w64(fp, lo(it, c, 0), cast(u64, syn.children(s, r32(fp, lo(it, b, 0)))))
    case syn.OP_COUNT:
        h := r32(fp, lo(it, b, 0))
        if syn.category(s, h) != .list { return code_trap(it, x, "ast.len: the code is not a list") }
        w64(fp, lo(it, c, 0), cast(u64, syn.count(s, h)))
    case syn.OP_AT:
        h := r32(fp, lo(it, b, 0))
        i := bitcast(i64, r64(fp, lo(it, b, 1)))
        if syn.category(s, h) != .list || i < 0 || i >= cast(i64, syn.count(s, h)) {
            return code_trap(it, x, "ast.at: not a list, or the index is out of range")
        }
        w64(fp, lo(it, c, 0), cast(u64, syn.at(s, h, cast(int, i))))
    case syn.OP_LIST:
        items, ok := code_slice(it, fp, lo(it, b, 0))
        defer vec.free_slice(it.a, items)
        if !ok { return code_trap(it, x, "ast.list: invalid slice") }
        w64(fp, lo(it, c, 0), cast(u64, syn.list(s, items)))
    case syn.OP_PUSH:
        h := r32(fp, lo(it, b, 0))
        if syn.category(s, h) != .list { return code_trap(it, x, "ast.push: the code is not a list") }
        w64(fp, lo(it, c, 0), cast(u64, syn.push(s, h, r32(fp, lo(it, b, 1)))))
    case syn.OP_CONCAT:
        w64(fp, lo(it, c, 0), cast(u64, syn.concat(s, r32(fp, lo(it, b, 0)), r32(fp, lo(it, b, 1)))))
    case syn.OP_IS_NAME:
        w64(fp, lo(it, c, 0), b2u(syn.is_name(get_str(it, fp, lo(it, b, 0)))))
    case syn.OP_IDENT, syn.OP_FRESH:
        nm := get_str(it, fp, lo(it, b, 0))
        if !syn.is_name(nm) { return code_trap(it, x, "the name is not an identifier (ast.is_name)") }
        h: u32 = 0
        if op == syn.OP_IDENT { h = syn.ident(s, nm, 0) } else { h = syn.fresh(s, nm) }
        w64(fp, lo(it, c, 0), cast(u64, h))
    case syn.OP_VALUE:
        uv := unquote_val(it, fp, lo(it, b, 0), lt(it, b, 0))
        if uv.kind == 0 { return code_trap(it, x, "ast.value: the value cannot be materialised") }
        h := syn.value_code(s, uv)
        w64(fp, lo(it, c, 0), cast(u64, h))
    case syn.OP_SOURCE:
        d := at(fp, lo(it, c, 0))
        ot := lt(it, c, 0)
        raw.fill(d, 0, cast(int, ir.size(tt, ot)))
        if t := syn.source(s, r32(fp, lo(it, b, 0))) {
            str_at(it, d, t)
        } else {
            opt_none(it, d, ot)
        }
    case syn.OP_FORMAT:
        set_str(it, fp, lo(it, c, 0), syn.format(s, r32(fp, lo(it, b, 0))))
    case syn.OP_CAT:
        set_str(it, fp, lo(it, c, 0), syn.cat(s, get_str(it, fp, lo(it, b, 0)), get_str(it, fp, lo(it, b, 1))))
    case syn.OP_PARSE:
        h, off, msg := syn.parse_text(s, get_str(it, fp, lo(it, b, 0)), r64(fp, lo(it, b, 1)) != 0, it.a)
        w64(fp, lo(it, c, 0), cast(u64, h))
        w64(fp, lo(it, c, 1), cast(u64, off))
        set_str(it, fp, lo(it, c, 2), msg)
    case syn.OP_WITH_POS:
        w64(fp, lo(it, c, 0), cast(u64, syn.with_pos(s, r32(fp, lo(it, b, 0)), r32(fp, lo(it, b, 1)))))
    case syn.OP_DECL_OF:
        hook := unwrap(it.value)
        w64(fp, lo(it, c, 0), cast(u64, hook.decl(hook.ctx, r32(fp, lo(it, b, 0)))))
    case syn.OP_DOC:
        d := at(fp, lo(it, c, 0))
        ot := lt(it, c, 0)
        raw.fill(d, 0, cast(int, ir.size(tt, ot)))
        if t := syn.doc(s, r32(fp, lo(it, b, 0))) {
            str_at(it, d, t)
        } else {
            opt_none(it, d, ot)
        }
    case syn.OP_TAG:
        hook := unwrap(it.value)
        ot := lt(it, c, 0)
        out := vec.make(u8, it.a, cast(int, ir.size(tt, ot)))
        defer vec.free_slice(it.a, out)
        if !hook.tag(hook.ctx, r32(fp, lo(it, b, 0)), cast(int, r64(fp, lo(it, b, 2))), bitcast(i64, r64(fp, lo(it, b, 1))), ot, out) {
            return code_trap(it, x, "the index is not one of a field, member or variant of the type")
        }
        sync_data(it)
        d := at(fp, lo(it, c, 0))
        for k in 0..len(out) { raw.store(raw.offset(d, k), out[k]) }
    case syn.QUOTE:
        return quote(it, x, fp, s)
    case syn.FAIL:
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
    else:
        if op > syn.LINT_OP { return lint_op(it, x, fp) }
        return internal_trap(it, x, "unknown code operation")
    }
    return true
}

// A std/lint operation (syn.LINT_OPS): the operands of the query by the
// signature of its function in std/lint, the results back.
lint_op :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) -> bool {
    b := x.b
    c := x.c
    q := LintQ.{ op = x.a }
    switch x.a {
    case syn.L_HEAP:
        // the allocator of lint runs: the host's (one heap for every
        // evaluation, ct.isolated; nothing is freed)
        if it.host.ct_alloc == 0 {
            afns := [2]u32.{ H_ALLOC, H_FREE }
            it.host.ct_alloc = cap(it, 48, host_obj(it, O_ALLOC, 1), afns[..])
        }
        w64(fp, lo(it, c, 0), it.host.ct_alloc)
        w64(fp, lo(it, c, 0) + 8, (it.host.ct_alloc & 0xFFFF_FFFF) << 32)
        return true
    case syn.L_ITEMS, syn.L_PATH:
        q.i = bitcast(i64, r64(fp, lo(it, b, 0)))
    case syn.L_ITEM:
        q.i = bitcast(i64, r64(fp, lo(it, b, 0)))
        q.j = bitcast(i64, r64(fp, lo(it, b, 1)))
    case syn.L_TARGET, syn.L_POSITION:
        q.h = r32(fp, lo(it, b, 0))
    case syn.L_EMIT:
        q.s[0] = get_str(it, fp, lo(it, b, 0))
        q.s[1] = get_str(it, fp, lo(it, b, 1))
        q.i = bitcast(i64, r64(fp, lo(it, b, 2)))
        q.j = bitcast(i64, r64(fp, lo(it, b, 3)))
        q.s[2] = get_str(it, fp, lo(it, b, 4))
    else:
        q.h = r32(fp, lo(it, b, 1))         // (v: *View, c: code)
    }
    hook := unwrap(it.value)
    hook.lint(hook.ctx, &q)
    switch x.a {
    case syn.L_ITEMS:
        w64(fp, lo(it, c, 0), bitcast(u64, q.ri))
    case syn.L_PATH, syn.L_MODULE_OF:
        set_str(it, fp, lo(it, c, 0), q.rs)
    case syn.L_EXPR_TYPE, syn.L_DENOTED:
        w64(fp, lo(it, c, 0), cast(u64, q.rt))
        w64(fp, lo(it, c, 1), b2u(q.rt != 0))
    case syn.L_TARGET:
        w64(fp, lo(it, c, 0), bitcast(u64, q.ri))
        w64(fp, lo(it, c, 1), cast(u64, q.rh))
        set_str(it, fp, lo(it, c, 2), q.rs)
    case syn.L_BUILTIN, syn.L_PURE:
        w64(fp, lo(it, c, 0), b2u(q.rb))
    case syn.L_POSITION:
        set_str(it, fp, lo(it, c, 0), q.rs)
        w64(fp, lo(it, c, 1), bitcast(u64, q.ri))
        w64(fp, lo(it, c, 2), bitcast(u64, q.rj))
    case syn.L_EMIT:
    else:
        w64(fp, lo(it, c, 0), cast(u64, q.rh))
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
    hook := unwrap(it.value)
    n := cast(int, ir.size(tt, t))
    b := vec.make(u8, it.a, n)
    defer vec.free_slice(it.a, b)
    p := at(fp, r)
    for i in 0..n { b[i] = raw.load(u8, raw.offset(p, i)) }
    v, text := hook.f(hook.ctx, b, t)
    if v == 0 { return syn.UVal.{} }
    return syn.UVal.{ kind = syn.U_VALUE, h = v, ty = t, s = text }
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
