// check/texpr.w: type expressions (spec §5, §5.20, type.expr.position),
// function signatures (§9.2, §9.3, §9.7) and the definitions of nominal
// types (§5.11–§5.13, §5.18).

// The type denoted by the type expression at n (E0401 if it is not one).
type_expr :: fn(c: *Checker, n: u32) -> u32 {
    if n == 0 { return T_ERR }
    c.ct_ctx += 1               // a compile-time position (ct.where.positions)
    o := expr(c, n, 0)
    c.ct_ctx -= 1
    switch o.mode {
    case .type_: return o.x
    case .err: return T_ERR
    else:
    }
    if o.ty == T_UNKNOWN { return T_UNKNOWN }
    if o.ty == T_TYPE && value_mode(o) {
        // a type value of compile-time-only code (ct.only.body)
        if o.val == V_DEFER { return T_UNKNOWN }
        if known(o.val) && c.vals.items[o.val].kind == .type_ { return cast(u32, c.vals.items[o.val].bits) }
        err_at(c, 486, n, "a type in a type position must be known at compile time")
        return T_ERR
    }
    err_at(c, 401, n, "a type is expected here")
    return T_ERR
}

// A variable, binding or other run-time use of a value of type t: a
// compile-time-only type is permitted only in compile-time code
// (type.type.no_runtime, ct.only.body; E0485 at n, a token if tok).
runtime_ok :: fn(c: *Checker, t: u32, n: u32, tok: bool) -> bool {
    if ct_ok(c) || !ct_only_type(c, t) { return true }
    if tok {
        err(c, 485, n, msg_type(c, "a value of the compile-time-only type", t, " cannot exist at run time"))
    } else {
        err_at(c, 485, n, msg_type(c, "a value of the compile-time-only type", t, " cannot exist at run time"))
    }
    return false
}

// ---- type constructors in expressions ------------------------------------------

type_op :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    switch nd.kind {
    case .ptr_type:
        e := type_expr(c, nd.a)
        if types.is_absorbing(&c.tt, e) { return type_opnd(e) }
        return type_opnd(types.ptr(&c.tt, e))
    case .slice_type:
        e := type_expr(c, nd.a)
        if types.is_absorbing(&c.tt, e) { return type_opnd(e) }
        return type_opnd(types.slice(&c.tt, e))
    case .opt_type:
        e := type_expr(c, nd.a)
        if types.is_absorbing(&c.tt, e) { return type_opnd(e) }
        if types.kind(&c.tt, e) == .opt {
            err(c, 403, nd.tok, "an optional of an optional (??T) is not a type")
            return type_opnd(T_ERR)
        }
        return type_opnd(types.opt(&c.tt, e))
    else:
        return array_type(c, n, nd, false)
    }
}

type_opnd :: fn(t: u32) -> Opnd {
    if t == T_ERR { return Opnd.{ mode = .err, ty = T_ERR } }
    return Opnd.{ mode = .type_, ty = T_TYPE, x = t }
}

// [N]T; `[_]T` only where infer is set (a composite literal's type,
// type.array.infer_len), returned with length -1.
array_type :: fn(c: *Checker, n: u32, nd: ast.Node, infer: bool) -> Opnd {
    ln := node(c, nd.a)
    if ln.kind == .ident && tok_name(c, ln.tok) == c.n_blank {
        if !infer {
            err(c, 405, nd.tok, "[_] is permitted only in the type of a composite literal")
            return type_opnd(T_ERR)
        }
        e := type_expr(c, nd.b)
        if types.is_absorbing(&c.tt, e) { return type_opnd(e) }
        return Opnd.{ mode = .type_, ty = T_TYPE, x = e, y = 1 }
    }
    lo := expr(c, nd.a, T_INT)
    if lo.mode == .err { return type_opnd(T_ERR) }
    if !value_mode(lo) || !types.is_integer(&c.tt, lo.ty) {
        if lo.ty == T_UNKNOWN { return type_opnd(T_UNKNOWN) }
        err_at(c, 406, nd.a, "an array length must be an integer")
        return type_opnd(T_ERR)
    }
    if lo.val == V_DEFER || lo.ty == T_UNKNOWN {
        _ = type_expr(c, nd.b)
        return type_opnd(T_UNKNOWN)
    }
    if lo.val == 0 {
        lv0, okv := ct_value(c, lo, nd.a, "an array length must be known at compile time")
        if !okv { return type_opnd(T_ERR) }
        if lv0 == V_DEFER {
            _ = type_expr(c, nd.b)
            return type_opnd(T_UNKNOWN)
        }
        lo.val = lv0
    }
    lv := c.vals.items[lo.val]
    if types.is_signed(&c.tt, lo.ty) && bitcast(i64, lv.bits) < 0 {
        err_at(c, 408, nd.a, "an array length must not be negative")
        return type_opnd(T_ERR)
    }
    e := type_expr(c, nd.b)
    if types.is_absorbing(&c.tt, e) { return type_opnd(e) }
    if lv.bits >= cast(u64, types.MAX_SIZE) {
        err(c, 420, nd.tok, "the array type is too large (2^62 bytes or more)")
        return type_opnd(T_ERR)
    }
    at := types.array(&c.tt, e, bitcast(i64, lv.bits))
    culprit: u32 = 0
    if types.layout(&c.tt, at, &culprit) == .too_big {
        err(c, 420, nd.tok, "the array type is too large (2^62 bytes or more)")
        return type_opnd(T_ERR)
    }
    return type_opnd(at)
}

// ---- function signatures --------------------------------------------------------------

// The function type of fn_expr n (a literal or a function type).  For a
// literal (fi >= 0) the parameters are also checked for the body.
signature :: fn(c: *Checker, n: u32, fi: int) -> u32 {
    fe := node(c, n)
    is_type := fe.flags & ast.FN_TYPE != 0
    np := ast.list_len(c.t, fe.a)
    nr := ast.list_len(c.t, fe.b)
    sig := vec.make(u32, c.a, np + nr + 2)
    defer vec.free_slice(c.a, sig)
    sig[0] = cast(u32, np)
    sig[np + 1] = cast(u32, nr)
    variadic := false
    bad := false
    d: u32 = 0
    for i in 0..np {
        prm := ast.list_at(c.t, fe.a, i)
        pn := node(c, prm)
        name := tok_name(c, pn.tok)
        for j in 0..i {
            qn := node(c, ast.list_at(c.t, fe.a, j))
            if tok_name(c, qn.tok) == name && name != c.n_blank {
                err(c, 305, pn.tok, msg_name(c, "duplicate parameter", name, ""))
            }
        }
        if pn.flags & ast.DOLLAR != 0 {
            err(c, 422, pn.tok - 1, "a function type cannot have $ parameters")
            bad = true
            continue
        }
        if is_type && has_dollar(c, pn.a) {
            err(c, 422, dollar_tok(c, pn.a), "a function type cannot have $ parameters")
            bad = true
            continue
        }
        t := type_expr(c, pn.a)
        if pn.flags & ast.VARIADIC != 0 {
            if i != np - 1 || t == T_TYPE {
                err(c, 615, pn.tok + 2, "only the last parameter can be variadic, and not with type 'type'")
                bad = true
                continue
            }
            variadic = true
            if !types.is_absorbing(&c.tt, t) { t = types.slice(&c.tt, t) }
        }
        if t == T_ERR { bad = true }
        sig[1 + i] = t
    }
    for i in 0..nr {
        r := ast.list_at(c.t, fe.b, i)
        rn := node(c, r)
        tn := r
        if rn.kind == .result {
            tn = rn.a
            name := tok_name(c, rn.tok)
            for j in 0..i {
                qn := node(c, ast.list_at(c.t, fe.b, j))
                if tok_name(c, qn.tok) == name {
                    err(c, 616, rn.tok, msg_name(c, "duplicate result name", name, ""))
                }
            }
            for prm in ast.list_items(c.t, fe.a) {
                if tok_name(c, node(c, prm).tok) == name {
                    err(c, 616, rn.tok, msg_name(c, "the result name", name, " is also a parameter name"))
                }
            }
        }
        t: u32 = 0
        if i == nr - 1 {
            t, d = last_result(c, tn)
        } else {
            t = type_expr(c, tn)
        }
        if t == T_ERR { bad = true }
        sig[np + 2 + i] = t
    }
    if bad { return T_ERR }
    for i in 0..len(sig) {
        if sig[i] == T_UNKNOWN && i != 0 && i != np + 1 { return T_UNKNOWN }
    }
    if d != 0 && absorbing(c, d) { return T_UNKNOWN }
    return types.func_d(&c.tt, sig, fe.flags & ast.UNSAFE != 0, variadic, d)
}

// err.detail.form: the type of the last result at type expression tn,
// which may be written Error(D), and its detail type (0: NoDetail or none).
last_result :: fn(c: *Checker, tn: u32) -> (u32, u32) {
    sn := c.detail_node
    sf := c.detail_file
    sd := c.detail_ty
    e := tn
    while node(c, e).kind == .paren { e = node(c, e).a }
    c.detail_node = e
    c.detail_file = c.file
    c.detail_ty = 0
    t := type_expr(c, tn)
    d := c.detail_ty
    c.detail_node = sn
    c.detail_file = sf
    c.detail_ty = sd
    if d != 0 && d == nodetail_type(c) { d = 0 }
    return t, d
}

dollar_tok :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    if nd.kind == .dollar { return nd.tok }
    if nd.a != 0 && has_dollar(c, nd.a) { return dollar_tok(c, nd.a) }
    if nd.kind == .call {
        for x in ast.list_items(c.t, nd.b) {
            if has_dollar(c, x) { return dollar_tok(c, x) }
        }
    }
    if nd.b != 0 && has_dollar(c, nd.b) { return dollar_tok(c, nd.b) }
    return nd.tok
}

// ---- display names (fn.name.display) ----------------------------------------------------

module_path :: fn(c: *Checker, m: int) -> string { return c.prog.modules.items[m].path }

fn_display :: fn(c: *Checker, fi: int) -> string {
    f := c.fns.items[fi]
    b := str.builder(c.ma)
    if f.flags & F_INST != 0 {
        _ = str.append(&b, fn_display(c, c.insts.items[cast(int, f.inst)].gen))
        write_inst_args(c, f.inst, &b)
        return str.finish(&b)
    }
    if f.sym != 0 {
        sy := c.syms.items[f.sym]
        if sy.flags & S_LOCAL != 0 && f.outer >= 0 {
            _ = str.append(&b, fn_display(c, f.outer))
        } else {
            _ = str.append(&b, module_path(c, f.module))
        }
        _ = str.append(&b, ".")
        _ = str.append(&b, sym_display(c, f.sym))
    } else {
        if f.outer >= 0 {
            _ = str.append(&b, fn_display(c, f.outer))
        } else {
            _ = str.append(&b, module_path(c, f.module))
        }
        _ = str.append(&b, ".fn@")
        fl := &c.prog.files.items[f.file]
        line, col := source_line_col(c, f.file, cast(int, fl.lexed.toks.items[fl.parsed.tree.nodes.items[f.node].tok].pos))
        _ = str.append_int(&b, cast(i64, line))
        _ = str.append(&b, ":")
        _ = str.append_int(&b, cast(i64, col))
    }
    return str.finish(&b)
}

source_line_col :: fn(c: *Checker, f: int, off: int) -> (int, int) {
    return source.line_col(&c.prog.files.items[f].src, c.a, off)
}

// The canonical name of a nominal type: of a constant (module or block
// scope) or anonymous (type.name.canonical).
nominal_name :: fn(c: *Checker, s: u32, kw: u32, kind_word: string) -> string {
    b := str.builder(c.ma)
    if s != 0 {
        sy := c.syms.items[s]
        if sy.flags & S_LOCAL != 0 && c.fc.fn_ >= 0 {
            _ = str.append(&b, fn_display(c, c.fc.fn_))
        } else {
            _ = str.append(&b, module_path(c, c.module))
        }
        _ = str.append(&b, ".")
        _ = str.append(&b, sym_display(c, s))
        return str.finish(&b)
    }
    _ = str.append(&b, module_path(c, c.module))
    _ = str.append(&b, ".<")
    _ = str.append(&b, kind_word)
    _ = str.append(&b, " ")
    _ = str.append(&b, c.prog.files.items[c.file].src.display)
    _ = str.append(&b, ":")
    line, col := source_line_col(c, c.file, tok_pos(c, kw))
    _ = str.append_int(&b, cast(i64, line))
    _ = str.append(&b, ":")
    _ = str.append_int(&b, cast(i64, col))
    _ = str.append(&b, ">")
    return str.finish(&b)
}

// ---- nominal types ----------------------------------------------------------------------

kind_word :: fn(k: Kind) -> string {
    switch k {
    case .struct_type: return "struct"
    case .enum_type: return "enum"
    case .union_type: return "union"
    else: return "distinct"
    }
}

nominal_kind :: fn(k: Kind) -> types.Kind {
    switch k {
    case .struct_type: return .struct_t
    case .enum_type: return .enum_t
    case .union_type: return .union_t
    else: return .distinct_t
    }
}

// The nominal type declared as the whole value of constant s.  The symbol
// gets its value before the members are evaluated, so that they can refer
// to the type.
nominal_decl :: fn(c: *Checker, s: u32, n: u32, local: bool) -> u32 {
    nd := node(c, n)
    t := types.nominal(&c.tt, nominal_kind(nd.kind), c.module, nominal_name(c, s, nd.tok, kind_word(nd.kind)))
    types.get(&c.tt, t).decl = s
    p := &c.syms.items[s]
    p.ty = T_TYPE
    p.val = type_val(c, t)
    old_state := p.state
    p.state = 2
    define_nominal(c, t, n)
    c.syms.items[s].state = old_state
    check_layout(c, t, c.syms.items[s].tok)
    return t
}

// An anonymous nominal type (a struct/enum/union/distinct expression that
// is not the whole value of a constant).
nominal_anon :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    t := types.nominal(&c.tt, nominal_kind(nd.kind), c.module, nominal_name(c, 0, nd.tok, kind_word(nd.kind)))
    define_nominal(c, t, n)
    check_layout(c, t, nd.tok)
    return t
}

// E0419 / E0420 for a newly defined type, at token at.
check_layout :: fn(c: *Checker, t: u32, at: u32) {
    if types.get(&c.tt, t).flags & types.F_BAD != 0 { return }
    culprit: u32 = 0
    st := types.layout(&c.tt, t, &culprit)
    if st == .cycle {
        err(c, 419, at, "the type contains itself by value (use a pointer, slice or optional pointer)")
    } else if st == .too_big {
        err(c, 420, at, "the type is too large (2^62 bytes or more)")
    }
}

define_nominal :: fn(c: *Checker, t: u32, n: u32) {
    nd := node(c, n)
    switch nd.kind {
    case .struct_type: define_struct(c, t, nd)
    case .enum_type: define_enum(c, t, nd)
    case .union_type: define_union(c, t, nd)
    else:
        b := type_expr(c, nd.a)
        if b == T_TYPE {
            err(c, 421, nd.tok, "distinct type is not permitted")
            types.mark_bad(&c.tt, t)
            return
        }
        if b == T_ERR {
            types.mark_bad(&c.tt, t)
            return
        }
        types.define_distinct(&c.tt, t, b)
    }
}

define_struct :: fn(c: *Checker, t: u32, nd: ast.Node) {
    fs: vec.Vec(types.Field)
    defer vec.free(&fs, c.a)
    bad := false
    for f in ast.list_items(c.t, nd.a) {
        fnode := node(c, f)
        name := tok_name(c, fnode.tok)
        for i in 0..fs.n {
            if fs.items[i].name == name {
                err(c, 410, fnode.tok, msg_name(c, "duplicate field", name, ""))
                bad = true
            }
        }
        ft := type_expr(c, fnode.a)
        if ft == T_ERR { bad = true }
        vec.push(&fs, c.a, types.Field.{ name = name, ty = ft, is_pub = fnode.flags & ast.PUB != 0, tok = fnode.tok })
    }
    types.define_struct(&c.tt, t, vec.view(&fs))
    if bad { types.mark_bad(&c.tt, t) }
    item_tags(c, t, nd.a, 1)
}

// The tags of the fields, members or variants (which 1, 2, 3) of list l
// of nominal type t.
item_tags :: fn(c: *Checker, t: u32, l: u32, which: u8) {
    for i in 0..ast.list_len(c.t, l) {
        tl := node(c, ast.list_at(c.t, l, i)).b
        if tl != 0 { eval_tags(c, tl, t, which, i) }
    }
}

define_enum :: fn(c: *Checker, t: u32, nd: ast.Node) {
    backing := types.T_U32
    if nd.a != 0 {
        backing = type_expr(c, nd.a)
        if backing == T_ERR {
            types.mark_bad(&c.tt, t)
            return
        }
        if !types.is_integer_kind(types.kind(&c.tt, backing)) && backing != T_UNKNOWN {
            err_at(c, 414, nd.a, "an enum's backing type must be an integer type")
            types.mark_bad(&c.tt, t)
            return
        }
    }
    n := ast.list_len(c.t, nd.b)
    if n == 0 {
        err(c, 413, nd.tok, "an enum needs at least one member")
        types.mark_bad(&c.tt, t)
        return
    }
    ms: vec.Vec(types.Member)
    defer vec.free(&ms, c.a)
    k := types.kind(&c.tt, backing)
    next: u64 = 0
    next_ok := true
    bad := false
    for mi in ast.list_items(c.t, nd.b) {
        mn := node(c, mi)
        name := tok_name(c, mn.tok)
        for i in 0..ms.n {
            if ms.items[i].name == name {
                err(c, 411, mn.tok, msg_name(c, "duplicate enum member", name, ""))
                bad = true
            }
        }
        v := next
        if mn.a != 0 {
            c.fit_override = mn.tok
            o := expr(c, mn.a, backing)
            c.fit_override = 0
            if o.mode == .err {
                bad = true
                continue
            }
            o = convert(c, o, mn.a, backing)
            if o.mode == .err {
                bad = true
                continue
            }
            ev, okv := ct_value(c, o, mn.a, "an enum member's value must be known at compile time")
            if !okv || ev == V_DEFER {
                bad = true
                continue
            }
            v = c.vals.items[ev].bits
        } else if !next_ok {
            err(c, 416, mn.tok, msg_name(c, "the value of", name, " does not fit the enum's backing type"))
            bad = true
            continue
        }
        if backing != T_UNKNOWN {
            for i in 0..ms.n {
                if ms.items[i].value == v {
                    err(c, 417, mn.tok, msg_name(c, "the member", name, " has the same value as an earlier one"))
                    bad = true
                }
            }
        }
        vec.push(&ms, c.a, types.Member.{ name = name, value = v, tok = mn.tok })
        // the next implicit value: v + 1 in the backing type
        if backing != T_UNKNOWN {
            r, trap := int_binop(k, .plus, v, 1)
            next = r
            next_ok = trap == .none_
        }
    }
    types.define_enum(&c.tt, t, backing, vec.view(&ms))
    if bad { types.mark_bad(&c.tt, t) }
    item_tags(c, t, nd.b, 2)
}

define_union :: fn(c: *Checker, t: u32, nd: ast.Node) {
    n := ast.list_len(c.t, nd.a)
    if n == 0 {
        err(c, 413, nd.tok, "a union needs at least one variant")
        types.mark_bad(&c.tt, t)
        return
    }
    if n > 65536 {
        err(c, 418, nd.tok, "a union can have at most 65536 variants")
        types.mark_bad(&c.tt, t)
        return
    }
    vs: vec.Vec(types.Variant)
    defer vec.free(&vs, c.a)
    bad := false
    // duplicate names: a hash set over the names (unions can be large)
    sz := 16
    while sz < 2 * n + 16 { sz *= 2 }
    seen := vec.make(u32, c.a, sz)
    defer vec.free_slice(c.a, seen)
    mask := sz - 1
    for vi in ast.list_items(c.t, nd.a) {
        vn := node(c, vi)
        name := tok_name(c, vn.tok)
        h := cast(int, name *% 0x9E3779B1) & mask
        dup := false
        while seen[h] != 0 {
            if seen[h] == name { dup = true }
            h = (h + 1) & mask
        }
        if dup {
            err(c, 412, vn.tok, msg_name(c, "duplicate variant", name, ""))
            bad = true
        } else {
            seen[h] = name
        }
        vt: u32 = 0
        if vn.a != 0 {
            vt = type_expr(c, vn.a)
            if vt == T_ERR { bad = true }
        }
        vec.push(&vs, c.a, types.Variant.{ name = name, ty = vt, tok = vn.tok })
    }
    types.define_union(&c.tt, t, vec.view(&vs))
    if bad { types.mark_bad(&c.tt, t) }
    item_tags(c, t, nd.a, 3)
}
