// check/call.w: calls (§7.6, §9.7), builtins (Appendix A, §7.9),
// variant constructors (§5.13) and composite literals (§7.7).

call :: fn(c: *Checker, n: u32, nd: ast.Node, expected: u32) -> Opnd {
    cn := node(c, nd.a)
    if cn.kind == .implicit_sel {
        if expected != 0 && absorbing(c, expected) {
            skip_args(c, nd)
            return unknown_opnd()
        }
        t := expected
        if t != 0 && tkind(c, t) == .opt { t = elem_of(c, t) }
        if t == 0 || tkind(c, t) != .union_t {
            err(c, 451, cn.tok, "'.name(payload)' needs an expected union type")
            return err_opnd()
        }
        o := type_member(c, t, cn.a, true)
        if o.mode == .err { return o }
        if o.mode != .variant {
            err(c, 455, cn.a, "this variant has no payload: write it without parentheses")
            return err_opnd()
        }
        return construct(c, n, nd, o.x, o.y)
    }
    f := expr1(c, nd.a, 0)
    switch f.mode {
    case .err: return f
    case .builtin: return builtin_call(c, n, nd, f.x, expected)
    case .generic: return generic_call(c, n, nd, cast(int, f.x), expected)
    case .variant: return construct(c, n, nd, f.x, f.y)
    case .type_:
        if absorbing(c, f.x) {
            skip_args(c, nd)
            return type_opnd(f.x)
        }
        if f.x == T_ERROR {
            // err.detail.where, err.detail.type: Error(D) as the last result
            if n != c.detail_node || c.file != c.detail_file || ast.list_len(c.t, nd.b) != 1 {
                err(c, 425, first_tok(c, nd.a), "'Error(...)' is permitted only as the last result of a function type, with one detail type")
                return err_opnd()
            }
            a := ast.list_at(c.t, nd.b, 0)
            d := type_expr(c, a)
            if d == T_ERR { return err_opnd() }
            if !absorbing(c, d) && !lit_zeroable(c, d) {
                err_at(c, 426, a, msg_type(c, "the detail type", d, " is not zeroable"))
                return err_opnd()
            }
            c.detail_ty = d
            return type_opnd(T_ERROR)
        }
        err(c, 464, first_tok(c, n), "a type cannot be called: write cast(T, x) for a conversion")
        return err_opnd()
    case .module, .novalue, .multi:
        if f.mode == .module {
            err(c, 311, first_tok(c, nd.a), "a module can only be used as the left operand of '.'")
            return err_opnd()
        }
        return expr_mode_err(c, f, nd.a)
    else:
    }
    if absorbing(c, f.ty) {
        skip_args(c, nd)
        return unknown_opnd()
    }
    if tkind(c, f.ty) != .func {
        if tkind(c, f.ty) == .union_t && known(f.val) && c.vals.items[f.val].kind == .union_ && is_variant_name(c, nd.a) {
            err(c, 455, cn.tok, "this variant has no payload: write it without parentheses")
            return err_opnd()
        }
        err(c, 459, first_tok(c, nd.a), msg_type(c, "a value of type", f.ty, " cannot be called"))
        return err_opnd()
    }
    ft := f.ty
    if c.ct_ctx > 0 && f.flags & O_DIRECT != 0 && c.fns.items[f.y].flags & F_FOREIGN != 0 {
        err(c, 904, first_tok(c, n), "a #foreign function cannot be called at compile time")
        return err_opnd()
    }
    // the call's own conditions come before the arguments (expr.call.order)
    if f.flags & O_DIRECT == 0 && c.fc.pure_mode > 0 {
        err(c, 603, first_tok(c, n), "a contract or assert cannot call through a function value")
        return err_opnd()
    }
    if !unsafe_ok(c, n, ft) { return err_opnd() }
    if !call_args(c, nd, ft) { return err_opnd() }
    if f.flags & O_DIRECT != 0 { return finish_call(c, n, nd, cast(int, f.y), ft) }
    return finish_call(c, n, nd, -1, ft)
}

// expr.call.unsafe: false after E0701 for a call of unsafe function type ft
// outside an unsafe context.
unsafe_ok :: fn(c: *Checker, n: u32, ft: u32) -> bool {
    if types.is_unsafe_fn(&c.tt, ft) && c.fc.unsafe_lvl == 0 {
        err(c, 701, first_tok(c, n), "an unsafe function can be called only in an unsafe context")
        return false
    }
    return true
}

// The end of every call's check, after its arguments: the purity edges and
// requirements (fn.pure.local, fn.contract.pure), the contract's record, the
// compile-time-only uses and results, and the result operand.  callee is
// the function called directly (-1: through a function value) and ft its
// type; the operand's x is ft (O_CALL).
finish_call :: fn(c: *Checker, n: u32, nd: ast.Node, callee: int, ft: u32) -> Opnd {
    if callee >= 0 {
        if c.fc.fn_ >= 0 { vec.push(&c.edges, c.a, Edge.{ from = c.fc.fn_, to = callee }) }
        if c.fc.pure_mode > 0 {
            vec.push(&c.preqs, c.a, PureReq.{ unit = c.unit, file = c.file, tok = first_tok(c, n), fn_ = callee })
        }
        const_call_record(c, n, nd, callee)
        ct_use(c, callee, first_tok(c, n))
    } else {
        impure(c)
        if sig_ct_only(c, ft) { ct_use(c, -1, first_tok(c, n)) }
    }
    if !ct_call_result(c, n, ft) { return err_opnd() }
    nr := types.nresults(&c.tt, ft)
    if nr == 0 { return Opnd.{ mode = .novalue, x = ft, flags = O_CALL } }
    if nr == 1 { return Opnd.{ mode = .value, ty = types.result(&c.tt, ft, 0), x = ft, flags = O_CALL } }
    return Opnd.{ mode = .multi, x = ft, flags = O_CALL }
}

// The results of a call (of function type ft) outside compile-time code
// must not be of compile-time-only types (type.type.no_runtime, E0485 at
// the call): the callee is compile-time-only and its results cannot exist
// at run time.
ct_call_result :: fn(c: *Checker, n: u32, ft: u32) -> bool {
    if ct_ok(c) { return true }
    for i in 0..types.nresults(&c.tt, ft) {
        if ct_only_type(c, types.result(&c.tt, ft, i)) {
            err_at(c, 485, n, "the result of a compile-time-only function cannot be used at run time")
            return false
        }
    }
    return true
}

// Is n `T.v` or `.v` (a variant selection)?
is_variant_name :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    if nd.kind == .implicit_sel { return true }
    if nd.kind != .select { return false }
    return c.a_ty[nd.a] == T_TYPE || node(c, nd.a).kind == .ident && c.a_val[nd.a] != 0 &&
        c.vals.items[c.a_val[nd.a]].kind == .type_
}

// The current function is locally impure.
impure :: fn(c: *Checker) {
    if c.fc.fn_ >= 0 { c.fns.items[c.fc.fn_].flags |= F_IMPURE_L }
}

// Checks the arguments of a call of function type ft; false after an error.
call_args :: fn(c: *Checker, nd: ast.Node, ft: u32) -> bool {
    np := types.nparams(&c.tt, ft)
    variadic := types.is_variadic(&c.tt, ft)
    fixed := np
    if variadic { fixed = np - 1 }
    na := ast.list_len(c.t, nd.b)
    for i in 0..na {
        arg := ast.list_at(c.t, nd.b, i)
        an := node(c, arg)
        if an.kind == .spread {
            if !variadic || i != na - 1 || i != fixed {
                err(c, 481, an.tok, "a spread must be the only argument for the variadic parameter")
                return false
            }
            pt := types.param(&c.tt, ft, np - 1)
            o := rvalue(c, expr(c, an.a, pt), an.a)
            if o.mode == .err { return false }
            if absorbing(c, o.ty) { continue }
            if tkind(c, o.ty) != .slice {
                err(c, 481, an.tok, "the operand of a spread must be a slice")
                return false
            }
            if convert(c, o, an.a, pt).mode == .err { return false }
            continue
        }
        if i < fixed {
            if expr_to(c, arg, types.param(&c.tt, ft, i)).mode == .err { return false }
            continue
        }
        if !variadic {
            err_at(c, 460, arg, "too many arguments")
            return false
        }
        et := elem_of(c, types.param(&c.tt, ft, np - 1))
        if et == T_ANY {
            if !any_arg(c, arg) { return false }
            continue
        }
        if expr_to(c, arg, et).mode == .err { return false }
    }
    if na < fixed {
        err(c, 461, first_tok(c, nd.a), "not enough arguments")
        return false
    }
    return true
}

// An argument for a `..any` parameter (fn.variadic.any).
any_arg :: fn(c: *Checker, arg: u32) -> bool {
    o := expr(c, arg, 0)
    if o.mode == .err { return false }
    if o.mode == .type_ {
        err_at(c, 485, arg, "a type cannot be passed as an any argument")
        return false
    }
    r := rvalue(c, o, arg)
    if r.mode == .err { return false }
    return absorbing(c, r.ty) || runtime_ok(c, r.ty, arg, false)
}

// Checks the arguments of a call whose callee type is unknown.
skip_args :: fn(c: *Checker, nd: ast.Node) {
    for arg in ast.list_items(c.t, nd.b) {
        an := node(c, arg)
        x := arg
        if an.kind == .spread { x = an.a }
        o := expr(c, x, T_UNKNOWN)
        if o.mode == .err { return }
    }
}

// ---- generic names and signatures (instantiation: generic.w) ------------------------------------

// The generic names of fn_expr n: `$T` parameters and `$T` in parameter types.
generic_names :: fn(c: *Checker, n: u32, out: *vec.Vec(u32)) {
    fe := node(c, n)
    for prm in ast.list_items(c.t, fe.a) {
        pn := node(c, prm)
        if pn.flags & ast.DOLLAR != 0 { vec.push(out, c.a, tok_name(c, pn.tok)) }
        dollar_names(c, pn.a, out)
    }
    for r in ast.list_items(c.t, fe.b) { dollar_names(c, r, out) }    // generic.infer.expected
}

dollar_names :: fn(c: *Checker, n: u32, out: *vec.Vec(u32)) {
    if n == 0 { return }
    nd := node(c, n)
    switch nd.kind {
    case .dollar: vec.push(out, c.a, tok_name(c, nd.a))
    case .ptr_type, .opt_type, .slice_type, .paren, .unary, .deref, .select, .distinct_type:
        dollar_names(c, nd.a, out)
    case .array_type, .binary, .index:
        dollar_names(c, nd.a, out)
        dollar_names(c, nd.b, out)
    case .call:
        dollar_names(c, nd.a, out)
        for x in ast.list_items(c.t, nd.b) { dollar_names(c, x, out) }
    else:
    }
}

// Does the type expression at n mention one of the names (or a `$`)?
mentions :: fn(c: *Checker, n: u32, names: []u32) -> bool {
    if n == 0 { return false }
    nd := node(c, n)
    switch nd.kind {
    case .dollar: return true
    case .ident:
        nm := tok_name(c, nd.tok)
        for x in names {
            if x == nm { return true }
        }
        return false
    case .ptr_type, .opt_type, .slice_type, .paren, .unary, .deref, .distinct_type, .select:
        return mentions(c, nd.a, names)
    case .array_type, .binary, .index:
        return mentions(c, nd.a, names) || mentions(c, nd.b, names)
    case .call:
        if mentions(c, nd.a, names) { return true }
        for x in ast.list_items(c.t, nd.b) {
            if mentions(c, x, names) { return true }
        }
        return false
    case .fn_expr:
        for x in ast.list_items(c.t, nd.a) {
            if mentions(c, node(c, x).a, names) { return true }
        }
        for x in ast.list_items(c.t, nd.b) {
            if mentions(c, x, names) { return true }
        }
        return false
    case .result:
        return mentions(c, nd.a, names)
    case .struct_type, .union_type, .enum_type:
        return true
    else:
        return false
    }
}

// The approximate signature of generic fn_expr n: parameter and result
// types that do not mention a generic name are computed, the others are
// `unknown`.  A `$T: type` parameter gets `type`.
generic_sig :: fn(c: *Checker, n: u32) -> u32 {
    fe := node(c, n)
    names: vec.Vec(u32)
    defer vec.free(&names, c.a)
    generic_names(c, n, &names)
    np := ast.list_len(c.t, fe.a)
    nr := ast.list_len(c.t, fe.b)
    sig := vec.make(u32, c.a, np + nr + 2)
    defer vec.free_slice(c.a, sig)
    sig[0] = cast(u32, np)
    sig[np + 1] = cast(u32, nr)
    variadic := false
    d: u32 = 0
    for i in 0..np {
        pn := node(c, ast.list_at(c.t, fe.a, i))
        t := T_UNKNOWN
        if !mentions(c, pn.a, vec.view(&names)) {
            t = type_expr(c, pn.a)
            if t == T_ERR { return T_ERR }
        }
        if pn.flags & ast.VARIADIC != 0 {
            variadic = true
            if !absorbing(c, t) { t = types.slice(&c.tt, t) }
        }
        sig[1 + i] = t
    }
    for i in 0..nr {
        r := ast.list_at(c.t, fe.b, i)
        if node(c, r).kind == .result { r = node(c, r).a }
        t := T_UNKNOWN
        if !mentions(c, r, vec.view(&names)) {
            if i == nr - 1 {
                t, d = last_result(c, r)
            } else {
                t = type_expr(c, r)
            }
            if t == T_ERR { return T_ERR }
        }
        sig[np + 2 + i] = t
    }
    return types.func_d(&c.tt, sig, fe.flags & ast.UNSAFE != 0, variadic, d)
}

// The generic intrinsics of std/raw (load, store, make_ptr, make_slice,
// block_of, slice_block, spec §18.5) are typed here, without
// instantiation: their result types follow from the arguments, so std code
// using them is fully typed for lowering.  Returns false
// for other generic functions.
raw_generic :: fn(c: *Checker, n: u32, nd: ast.Node, fi: int, o: *Opnd) -> bool {
    f := c.fns.items[fi]
    if f.sym == 0 { return false }
    nm := name_str(c, c.syms.items[f.sym].name)
    na := ast.list_len(c.t, nd.b)
    if c.prog.modules.items[f.module].path == "std/ast" || is_lint_tag(c, f) {
        // the tag queries: ?Tag for their last argument Tag
        if na == 0 || nm != "type_tag" && nm != "field_tag" && nm != "member_tag" && nm != "variant_tag" && nm != "tag" { return false }
        al := ast.list_at(c.t, nd.b, na - 1)
        v := c.a_val[al]
        if c.a_ty[al] != T_TYPE || v <= V_DEFER || c.vals.items[v].kind != .type_ { return false }
        o.ty = types.opt(&c.tt, cast(u32, c.vals.items[v].bits))
        return true
    }
    if c.prog.modules.items[f.module].path != "std/raw" { return false }
    targ: u32 = 0
    if na > 0 {
        a0 := ast.list_at(c.t, nd.b, 0)
        v := c.a_val[a0]
        if c.a_ty[a0] == T_TYPE && v > V_DEFER && c.vals.items[v].kind == .type_ { targ = cast(u32, c.vals.items[v].bits) }
    }
    if nm == "load" {
        if targ == 0 { return false }
        o.ty = targ
        return true
    }
    if nm == "make_ptr" {
        if targ == 0 { return false }
        o.ty = types.ptr(&c.tt, targ)
        return true
    }
    if nm == "make_slice" {
        if targ == 0 { return false }
        o.ty = types.slice(&c.tt, targ)
        return true
    }
    if nm == "store" {
        if na != 2 || absorbing(c, c.a_ty[ast.list_at(c.t, nd.b, 1)]) { return false }
        return true
    }
    if nm == "block_of" || nm == "slice_block" {
        if na != 1 { return false }
        at := c.a_ty[ast.list_at(c.t, nd.b, 0)]
        if absorbing(c, at) { return false }
        k := tkind(c, at)
        return nm == "block_of" && k == .ptr || nm == "slice_block" && k == .slice
    }
    return false
}

// Is parameter i of generic function fi (or of an instantiation) a `$`
// value or type parameter?
pub dollar_param :: fn(c: *Checker, fi: int, i: int) -> bool {
    f := c.fns.items[fi]
    fl := &c.prog.files.items[f.file]
    t := &fl.parsed.tree
    fe := t.nodes.items[f.node]
    if i >= ast.list_len(t, fe.a) { return false }
    return t.nodes.items[ast.list_at(t, fe.a, i)].flags & ast.DOLLAR != 0
}

generic_call1 :: fn(c: *Checker, n: u32, nd: ast.Node, fi: int) -> Opnd {
    gt := c.fns.items[fi].ty
    if gt == 0 || absorbing(c, gt) {
        skip_args(c, nd)
        if c.fns.items[fi].flags & F_TYPEFN != 0 { return type_opnd(T_UNKNOWN) }
        return unknown_opnd()
    }
    np := types.nparams(&c.tt, gt)
    variadic := types.is_variadic(&c.tt, gt)
    na := ast.list_len(c.t, nd.b)
    for i in 0..na {
        arg := ast.list_at(c.t, nd.b, i)
        an := node(c, arg)
        pt := T_UNKNOWN
        if i < np { pt = types.param(&c.tt, gt, i) }
        if variadic && i >= np - 1 {
            pt = types.param(&c.tt, gt, np - 1)
            if an.kind != .spread && !absorbing(c, pt) { pt = elem_of(c, pt) }
        }
        x := arg
        if an.kind == .spread { x = an.a }
        if pt == T_TYPE || absorbing(c, pt) {
            o := expr(c, x, T_UNKNOWN)
            if o.mode == .err { return o }
            if pt != T_TYPE && dollar_param(c, fi, i) && o.mode != .type_ {
                _, okv := ct_value(c, o, x, "an argument for a $ parameter must be known at compile time")
                if !okv { return err_opnd() }
            }
            continue
        }
        if dollar_param(c, fi, i) {
            o := expr_to(c, x, pt)
            if o.mode == .err { return o }
            _, okv := ct_value(c, o, x, "an argument for a $ parameter must be known at compile time")
            if !okv { return err_opnd() }
            continue
        }
        if pt == T_ANY && variadic && i >= np - 1 && an.kind != .spread {
            if !any_arg(c, x) { return err_opnd() }
            continue
        }
        if expr_to(c, x, pt).mode == .err { return err_opnd() }
    }
    if !variadic && na > np && np > 0 {
        err_at(c, 460, ast.list_at(c.t, nd.b, np), "too many arguments")
        return err_opnd()
    }
    if c.fns.items[fi].flags & F_TYPEFN != 0 { return type_opnd(T_UNKNOWN) }
    if !unsafe_ok(c, n, gt) { return err_opnd() }
    return finish_call(c, n, nd, fi, gt)
}

// ---- variant constructors (type.union.construct) ---------------------------------------------------

construct :: fn(c: *Checker, n: u32, nd: ast.Node, ut: u32, vi: u32) -> Opnd {
    vt := types.variant(&c.tt, ut, cast(int, vi)).ty
    na := ast.list_len(c.t, nd.b)
    for i in 0..na {
        an := node(c, ast.list_at(c.t, nd.b, i))
        if an.kind == .spread {
            err(c, 481, an.tok, "a spread is not permitted in a variant constructor")
            return err_opnd()
        }
    }
    if na > 1 {
        err_at(c, 460, ast.list_at(c.t, nd.b, 1), "a variant constructor takes exactly one payload")
        return err_opnd()
    }
    if na == 0 {
        err(c, 461, first_tok(c, nd.a), "a variant constructor takes exactly one payload")
        return err_opnd()
    }
    arg := ast.list_at(c.t, nd.b, 0)
    o := expr_to(c, arg, vt)
    if o.mode == .err { return o }
    v: u32 = 0
    if known(o.val) { v = new_val(c, Val.{ kind = .union_, ty = ut, bits = cast(u64, vi), a = o.val }) }
    if o.val == V_DEFER { v = V_DEFER }
    return value_opnd(ut, v)
}

// ---- composite literals (§7.7) ------------------------------------------------------------------------

composite :: fn(c: *Checker, n: u32, nd: ast.Node, expected: u32) -> Opnd {
    t: u32 = 0
    infer := false
    wrap: u32 = 0
    if nd.a != 0 {
        tn := node(c, nd.a)
        if tn.kind == .array_type {
            o := array_type(c, nd.a, tn, true)
            if o.mode == .err { return o }
            t = o.x
            infer = o.y == 1
        } else {
            t = type_expr(c, nd.a)
        }
        if t == T_ERR { return err_opnd() }
    } else {
        if expected != 0 && absorbing(c, expected) {
            for el in ast.list_items(c.t, nd.b) {
                x := el
                if node(c, el).kind == .field_init { x = node(c, el).a }
                if expr(c, x, T_UNKNOWN).mode == .err { return err_opnd() }
            }
            return unknown_opnd()
        }
        if expected == 0 || expected == T_TYPE {
            err(c, 451, nd.tok, "'.{' needs an expected type")
            return err_opnd()
        }
        t = expected
        if tkind(c, t) == .opt {
            if ast.list_len(c.t, nd.b) == 0 {
                return value_opnd(t, new_val(c, Val.{ kind = .opt_none, ty = t }))
            }
            wrap = t
            t = elem_of(c, t)
        }
    }
    if absorbing(c, t) {
        for el in ast.list_items(c.t, nd.b) {
            x := el
            if node(c, el).kind == .field_init { x = node(c, el).a }
            if expr(c, x, T_UNKNOWN).mode == .err { return err_opnd() }
        }
        return unknown_opnd()
    }
    r := lit_body(c, n, nd, t, infer)
    if r.mode == .err || wrap == 0 { return r }
    v: u32 = 0
    if known(r.val) { v = new_val(c, Val.{ kind = .opt_some, ty = wrap, a = r.val }) }
    return value_opnd(wrap, v)
}

lit_body :: fn(c: *Checker, n: u32, nd: ast.Node, t: u32, infer: bool) -> Opnd {
    ne := ast.list_len(c.t, nd.b)
    lt := first_tok(c, n)
    if ne == 0 {
        if infer {
            return value_opnd(types.array(&c.tt, t, 0), zero_val(c, types.array(&c.tt, t, 0)))
        }
        if types.get(&c.tt, types.base(&c.tt, t)).flags & types.F_BAD != 0 { return err_opnd() }
        if !lit_zeroable(c, t) {
            err(c, 473, lt, msg_type(c, "the type", t, " is not zeroable, so it has no empty literal"))
            return err_opnd()
        }
        return value_opnd(t, zero_val(c, t))
    }
    if infer { return array_lit(c, nd, t, t, lt, true) }
    bt := types.base(&c.tt, t)
    if types.get(&c.tt, bt).flags & types.F_BAD != 0 { return err_opnd() }
    switch tkind(c, bt) {
    case .struct_t: return struct_lit(c, nd, t, bt, lt)
    case .array: return array_lit(c, nd, t, bt, lt, false)
    case .union_t:
        err(c, 474, lt, "a union value is built with a variant constructor, not a literal")
        return err_opnd()
    else:
        if infer { return array_lit(c, nd, t, t, lt, true) }
        err(c, 475, lt, msg_type(c, "a non-empty literal of type", t, " is not permitted"))
        return err_opnd()
    }
}

// Is t zeroable (computing its layout; an incomplete type is a cycle)?
lit_zeroable :: fn(c: *Checker, t: u32) -> bool {
    culprit: u32 = 0
    st := types.layout(&c.tt, t, &culprit)
    if st == .incomplete { return types.zeroable_shallow(&c.tt, t) }
    if st != .ok_ { return true }
    return types.zeroable(&c.tt, t)
}

// The module a composite literal with token lt was written in: for one
// spliced from a quote, the quote's module (macro.hyg.access).
literal_module :: fn(c: *Checker, lt: u32) -> int {
    tk := c.toks[lt]
    if tk.flags & lex.SYNTH != 0 && tk.kind == .dotbrace && tk.aux != 0 { return cast(int, tk.aux) - 1 }
    return c.module
}

struct_lit :: fn(c: *Checker, nd: ast.Node, t: u32, bt: u32, lt: u32) -> Opnd {
    nf := types.count(&c.tt, bt)
    if types.get(&c.tt, bt).module != literal_module(c, nd.tok) {
        for i in 0..nf {
            if !types.field(&c.tt, bt, i).is_pub {
                err(c, 315, lt, "outside its module, a struct with internal fields has only the empty literal")
                return err_opnd()
            }
        }
    }
    given := vec.make(u32, c.a, nf + 1)
    defer vec.free_slice(c.a, given)
    all_known := true
    deferred := false
    for el in ast.list_items(c.t, nd.b) {
        en := node(c, el)
        if en.kind != .field_init {
            err_at(c, 469, el, "the elements of a struct literal must be 'field = value'")
            return err_opnd()
        }
        name := tok_name(c, en.tok)
        i := types.find_field(&c.tt, bt, name)
        if i < 0 {
            err(c, 453, en.tok, msg_name(c, "the struct has no field", name, ""))
            return err_opnd()
        }
        if given[i] != 0 {
            err(c, 470, en.tok, msg_name(c, "the field", name, " is given twice"))
            return err_opnd()
        }
        o := expr_to(c, en.a, types.field(&c.tt, bt, i).ty)
        if o.mode == .err { return o }
        if o.val == V_DEFER { deferred = true }
        if !known(o.val) { all_known = false }
        given[i] = o.val
        if o.val == 0 || o.val == V_DEFER { given[i] = 0xFFFF_FFFF }
    }
    for i in 0..nf {
        if given[i] == 0 {
            ft := types.field(&c.tt, bt, i).ty
            if !lit_zeroable(c, ft) {
                err(c, 472, lt, msg_name(c, "the literal must give the field", types.field(&c.tt, bt, i).name, " (its type is not zeroable)"))
                return err_opnd()
            }
        }
    }
    if deferred { return value_opnd(t, V_DEFER) }
    if !all_known { return value_opnd(t, 0) }
    start := c.velems.n
    for i in 0..nf {
        v := given[i]
        if v == 0 { v = zero_val(c, types.field(&c.tt, bt, i).ty) }
        vec.push(&c.velems, c.a, v)
    }
    return value_opnd(t, new_val(c, Val.{ kind = .agg, ty = t, a = cast(u32, start), b = cast(u32, nf) }))
}

// An array literal; with infer, t is the element type and the length is
// the element count.
array_lit :: fn(c: *Checker, nd: ast.Node, t: u32, bt: u32, lt: u32, infer: bool) -> Opnd {
    ne := ast.list_len(c.t, nd.b)
    et := t
    at := t
    if !infer {
        et = elem_of(c, bt)
        if types.get(&c.tt, bt).len != cast(i64, ne) {
            // elements are checked for their form first (E0469)
            for el in ast.list_items(c.t, nd.b) {
                if node(c, el).kind == .field_init {
                    err_at(c, 469, el, "the elements of an array literal are positional")
                    return err_opnd()
                }
            }
            err(c, 471, lt, "an array literal must give all elements or none")
            return err_opnd()
        }
    } else {
        at = types.array(&c.tt, et, cast(i64, ne))
        culprit: u32 = 0
        if types.layout(&c.tt, at, &culprit) == .too_big {
            err(c, 420, lt, "the array type is too large (2^62 bytes or more)")
            return err_opnd()
        }
    }
    start := c.scratch.n
    all_known := true
    deferred := false
    for el in ast.list_items(c.t, nd.b) {
        if node(c, el).kind == .field_init {
            c.scratch.n = start
            err_at(c, 469, el, "the elements of an array literal are positional")
            return err_opnd()
        }
        o := expr_to(c, el, et)
        if o.mode == .err {
            c.scratch.n = start
            return o
        }
        if o.val == V_DEFER { deferred = true }
        if !known(o.val) { all_known = false }
        vec.push(&c.scratch, c.a, o.val)
    }
    if deferred || !all_known {
        c.scratch.n = start
        if deferred { return value_opnd(at, V_DEFER) }
        return value_opnd(at, 0)
    }
    vs := c.velems.n
    for i in start..c.scratch.n { vec.push(&c.velems, c.a, c.scratch.items[i]) }
    c.scratch.n = start
    return value_opnd(at, new_val(c, Val.{ kind = .agg, ty = at, a = cast(u32, vs), b = cast(u32, ne) }))
}

// ---- builtins (Appendix A) -------------------------------------------------------------------------------

// Argument i of call nd.
arg_n :: fn(c: *Checker, nd: ast.Node, i: int) -> u32 { return ast.list_at(c.t, nd.b, i) }

// Checks the argument count of a builtin call (builtin.args.count).
nargs :: fn(c: *Checker, nd: ast.Node, k: int) -> bool {
    na := ast.list_len(c.t, nd.b)
    for i in 0..na {
        an := node(c, arg_n(c, nd, i))
        if an.kind == .spread {
            err(c, 481, an.tok, "a spread is not permitted in a builtin call")
            return false
        }
    }
    if na > k {
        err_at(c, 460, arg_n(c, nd, k), "too many arguments")
        return false
    }
    if na < k {
        err(c, 461, first_tok(c, nd.a), "not enough arguments")
        return false
    }
    return true
}

// A type argument (E0467 if it is not a type).
type_arg :: fn(c: *Checker, n: u32) -> u32 {
    o := expr(c, n, 0)
    if o.mode == .err { return T_ERR }
    if o.mode != .type_ {
        if absorbing(c, o.ty) { return T_UNKNOWN }
        err_at(c, 467, n, "a type is expected here")
        return T_ERR
    }
    return o.x
}

// A value argument.
val_arg :: fn(c: *Checker, n: u32, expected: u32) -> Opnd {
    o := expr(c, n, expected)
    if o.mode == .err { return o }
    if o.mode == .type_ {
        err_at(c, 467, n, "a value is expected here")
        return err_opnd()
    }
    return rvalue(c, o, n)
}

bad_arg :: fn(c: *Checker, n: u32, msg: string) -> Opnd {
    err_at(c, 467, n, msg)
    return err_opnd()
}

builtin_call :: fn(c: *Checker, n: u32, nd: ast.Node, id: u32, expected: u32) -> Opnd {
    b := cast(B, id)
    na := ast.list_len(c.t, nd.b)
    switch b {
    case .len:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if absorbing(c, o.ty) { return value_opnd(T_INT, 0) }
        bt := types.base(&c.tt, o.ty)
        switch tkind(c, bt) {
        case .array: return value_opnd(T_INT, int_val(c, T_INT, cast(u64, types.get(&c.tt, bt).len)))
        case .ptr:
            pt := types.base(&c.tt, elem_of(c, bt))
            if absorbing(c, pt) { return value_opnd(T_INT, 0) }
            if tkind(c, pt) == .array { return value_opnd(T_INT, int_val(c, T_INT, cast(u64, types.get(&c.tt, pt).len))) }
        case .slice: return value_opnd(T_INT, 0)
        case .string:
            if known(o.val) { return value_opnd(T_INT, int_val(c, T_INT, cast(u64, len(val_str(c, o.val))))) }
            if o.val == V_DEFER { return value_opnd(T_INT, V_DEFER) }
            return value_opnd(T_INT, 0)
        else:
        }
        return bad_arg(c, a, msg_type(c, "len is not defined on", o.ty, ""))
    case .cast, .truncate, .bitcast:
        if !nargs(c, nd, 2) { return err_opnd() }
        t := type_arg(c, arg_n(c, nd, 0))
        if t == T_ERR { return err_opnd() }
        a := arg_n(c, nd, 1)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if absorbing(c, t) || absorbing(c, o.ty) { return value_opnd(t, 0) }
        if b == .cast { return cast_op(c, n, nd, t, o, a) }
        if b == .truncate {
            if !types.is_integer(&c.tt, t) || !types.is_integer(&c.tt, o.ty) ||
               types.bits(bkind(c, t)) > types.bits(bkind(c, o.ty)) {
                return bad_arg(c, a, msg_types(c, "truncate cannot convert", o.ty, " to ", t))
            }
            v: u32 = o.val
            if known(v) { v = int_val(c, t, norm(int_kind(c, t), c.vals.items[v].bits)) }
            return value_opnd(t, v)
        }
        fk := bkind(c, o.ty)
        tk := bkind(c, t)
        w1 := bitcast_class(fk)
        if w1 == 0 || w1 != bitcast_class(tk) {
            return bad_arg(c, a, msg_types(c, "bitcast cannot convert", o.ty, " to ", t))
        }
        v: u32 = o.val
        if known(v) {
            x := c.vals.items[v]
            bits := x.bits
            if fk == .f32 {
                bits = cast(u64, bitcast(u32, cast(f32, bitcast(f64, bits))))
            }
            if tk == .f32 {
                v = float_val(c, t, cast(f64, bitcast(f32, truncate(u32, bits))))
            } else if tk == .f64 {
                v = new_val(c, Val.{ kind = .float_, ty = t, bits = bits })
            } else {
                v = int_val(c, t, norm(tk, bits))
            }
        }
        return value_opnd(t, v)
    case .to_any:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if !absorbing(c, o.ty) && tkind(c, o.ty) != .ptr { return bad_arg(c, a, "to_any needs a pointer") }
        return value_opnd(T_ANY, 0)
    case .from_any:
        if !nargs(c, nd, 2) { return err_opnd() }
        t := type_arg(c, arg_n(c, nd, 0))
        if t == T_ERR { return err_opnd() }
        a := arg_n(c, nd, 1)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if !absorbing(c, o.ty) && o.ty != T_ANY { return bad_arg(c, a, "from_any needs an any") }
        if absorbing(c, t) { return unknown_opnd() }
        return value_opnd(types.ptr(&c.tt, t), 0)
    case .any_is:
        if !nargs(c, nd, 2) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if !absorbing(c, o.ty) && o.ty != T_ANY { return bad_arg(c, a, "any_is needs an any") }
        if type_arg(c, arg_n(c, nd, 1)) == T_ERR { return err_opnd() }
        return value_opnd(T_BOOL, 0)
    case .any_id, .any_type_name:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if !absorbing(c, o.ty) && o.ty != T_ANY { return bad_arg(c, a, "the argument must be an any") }
        if b == .any_id { return value_opnd(types.T_U32, 0) }
        return value_opnd(T_STRING, 0)
    case .is_zeroable, .size_of, .align_of, .type_name, .type_id:
        if !nargs(c, nd, 1) { return err_opnd() }
        t, dyn := type_query_arg(c, arg_n(c, nd, 0))
        if t == T_ERR { return err_opnd() }
        if dyn {
            // a type value of compile-time-only code: computed when executed
            switch b {
            case .size_of, .align_of: return value_opnd(T_INT, 0)
            case .type_name: return value_opnd(T_STRING, 0)
            case .type_id: return value_opnd(types.T_U32, 0)
            else: return value_opnd(T_BOOL, 0)
            }
        }
        return type_query(c, n, b, t)
    case .type_info, .field_info, .member_info, .variant_info, .param_info, .result_info:
        return info_call(c, n, nd, b)
    case .static_id, .static_key, .static_count, .static_at:
        return static_call(c, n, nd, b)
    case .type_of:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := expr(c, a, 0)
        if o.mode == .err { return o }
        if o.mode == .type_ { return type_opnd(T_TYPE) }
        o = rvalue(c, o, a)
        if o.mode == .err { return o }
        return type_opnd(o.ty)
    case .unwrap:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, 0)
        if o.mode == .err { return o }
        if absorbing(c, o.ty) { return unknown_opnd() }
        if tkind(c, o.ty) != .opt { return bad_arg(c, a, "unwrap needs an optional") }
        v: u32 = o.val
        if known(v) {
            x := c.vals.items[v]
            if x.kind == .opt_none {
                _ = trap_at(c, n, .other)
                return err_opnd()
            }
            v = x.a
        }
        return value_opnd(elem_of(c, o.ty), v)
    case .min, .max:
        if !nargs(c, nd, 2) { return err_opnd() }
        exp := expected
        if exp == T_TYPE { exp = 0 }
        x, y := operands_exp(c, arg_n(c, nd, 0), arg_n(c, nd, 1), exp)
        if x.mode == .err { return x }
        if y.mode == .err { return y }
        if x.mode == .type_ { return bad_arg(c, arg_n(c, nd, 0), "a value is expected here") }
        if y.mode == .type_ { return bad_arg(c, arg_n(c, nd, 1), "a value is expected here") }
        if absorbing(c, x.ty) || absorbing(c, y.ty) { return unknown_opnd() }
        k := bkind(c, x.ty)
        if !types.is_integer_kind(k) && k != .f32 && k != .f64 && k != .rune {
            return bad_arg(c, arg_n(c, nd, 0), msg_type(c, "min and max are not defined on", x.ty, ""))
        }
        if x.ty != y.ty { return bad_arg(c, arg_n(c, nd, 1), "min and max need two values of the same type") }
        v := both_known(x.val, y.val)
        if v == 2 {
            a := c.vals.items[x.val]
            bb := c.vals.items[y.val]
            first := false
            if k == .f32 || k == .f64 {
                first = float_minmax_first(bitcast(f64, a.bits), bitcast(f64, bb.bits), b == .max)
            } else {
                first = (b == .min) == int_cmp(int_kind(c, x.ty), .lt, a.bits, bb.bits)
            }
            if first { v = x.val } else { v = y.val }
        }
        return value_opnd(x.ty, v)
    case .abs:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, expected)
        if o.mode == .err { return o }
        if absorbing(c, o.ty) { return unknown_opnd() }
        k := bkind(c, o.ty)
        if !types.is_signed_kind(k) && k != .f32 && k != .f64 {
            return bad_arg(c, a, msg_type(c, "abs is not defined on", o.ty, ""))
        }
        v: u32 = o.val
        if known(v) {
            x := c.vals.items[v]
            if k == .f32 || k == .f64 {
                f := bitcast(f64, x.bits)
                if f < 0.0 { f = -f }
                v = float_val(c, o.ty, f)
            } else if bitcast(i64, x.bits) < 0 {
                r, tr := int_binop(k, .minus, 0, x.bits)
                if tr != .none_ {
                    _ = trap_at(c, n, tr)
                    return err_opnd()
                }
                v = int_val(c, o.ty, r)
            }
        }
        return value_opnd(o.ty, v)
    case .add_checked, .sub_checked, .mul_checked:
        if !nargs(c, nd, 2) { return err_opnd() }
        x, y := operands(c, arg_n(c, nd, 0), arg_n(c, nd, 1))
        if x.mode == .err { return x }
        if y.mode == .err { return y }
        if x.mode == .type_ { return bad_arg(c, arg_n(c, nd, 0), "a value is expected here") }
        if y.mode == .type_ { return bad_arg(c, arg_n(c, nd, 1), "a value is expected here") }
        t := x.ty
        if absorbing(c, t) || absorbing(c, y.ty) {
            t = T_UNKNOWN
        } else {
            if !types.is_integer(&c.tt, t) { return bad_arg(c, arg_n(c, nd, 0), "the checked operations are defined on integers only") }
            if t != y.ty { return bad_arg(c, arg_n(c, nd, 1), "the operands must have the same type") }
        }
        sig := [4]u32.{ 0, 2, t, T_BOOL }
        return Opnd.{ mode = .multi, x = types.func(&c.tt, sig[..], false, false) }
    case .error_name, .error_message:
        if !nargs(c, nd, 1) { return err_opnd() }
        a := arg_n(c, nd, 0)
        o := val_arg(c, a, T_ERROR)
        if o.mode == .err { return o }
        if !absorbing(c, o.ty) && o.ty != T_ERROR { return bad_arg(c, a, "the argument must be an Error") }
        v: u32 = 0
        if o.val == V_DEFER { v = V_DEFER }
        if known(o.val) { v = str_val(c, error_text(c, cast(u32, c.vals.items[o.val].bits), b == .error_name)) }
        return value_opnd(T_STRING, v)
    case .panic:
        if c.fc.pure_mode > 0 {
            err(c, 604, first_tok(c, n), "a contract or assert cannot call panic")
            return err_opnd()
        }
        impure(c)
        if na == 0 {
            err(c, 461, first_tok(c, nd.a), "panic needs a message")
            return err_opnd()
        }
        for i in 0..na {
            an := node(c, arg_n(c, nd, i))
            if an.kind == .spread {
                err(c, 481, an.tok, "a spread is not permitted in a panic message")
                return err_opnd()
            }
        }
        m := arg_n(c, nd, 0)
        mn := node(c, m)
        if mn.kind != .string_lit {
            err_at(c, 610, m, "the message must be a string literal")
            return err_opnd()
        }
        if !format_args(c, mn.tok, nd.b, 1) { return err_opnd() }
        return Opnd.{ mode = .novalue }
    case .old:
        if !c.fc.in_ensures {
            err(c, 605, first_tok(c, nd.a), "'old' is permitted only in an ensures clause")
            return err_opnd()
        }
        if c.fc.in_old {
            err(c, 606, first_tok(c, nd.a), "'old' cannot be nested")
            return err_opnd()
        }
        if !nargs(c, nd, 1) { return err_opnd() }
        c.fc.in_old = true
        o := val_arg(c, arg_n(c, nd, 0), expected)
        c.fc.in_old = false
        if o.mode == .err { return o }
        if o.mode == .place { o.mode = .value }
        return o
    case .build_option:
        if !nargs(c, nd, 1) { return err_opnd() }
        an := arg_n(c, nd, 0)
        o := expr_to(c, an, T_STRING)
        if o.mode == .err { return o }
        if o.val == V_DEFER || absorbing(c, o.ty) { return value_opnd(T_STRING, V_DEFER) }
        if o.val == 0 && needs_ct(c, an) {
            v, okv := ct_eval_expr(c, an, T_STRING, first_tok(c, an))
            if !okv { return err_opnd() }
            o.val = v
            c.a_val[an] = v
        }
        if o.val == 0 {
            err_at(c, 486, an, "the build option's name must be known at compile time")
            return err_opnd()
        }
        v := option_value(c, val_str(c, o.val))
        if v == "?" {
            err_at(c, 913, an, "not a build option (instrument, audit, target)")
            return err_opnd()
        }
        return value_opnd(T_STRING, str_val(c, v))
    else:
        return err_opnd()
    }
}

// The static registry builtins (spec §13.11).  Their results are not
// comptime-known (ct.registry.ct); static_id adds its key to the registry
// (ct.registry.def).
static_call :: fn(c: *Checker, n: u32, nd: ast.Node, b: B) -> Opnd {
    sid := staticid_type(c)
    if sid == 0 { return err_opnd() }
    if b == .static_key {
        if !nargs(c, nd, 1) { return err_opnd() }
        o := expr_to(c, arg_n(c, nd, 0), sid)
        if o.mode == .err { return o }
        return value_opnd(T_STRING, 0)
    }
    k := 1
    if b != .static_count { k = 2 }
    if !nargs(c, nd, k) { return err_opnd() }
    if b != .static_id && c.ct_ctx > 0 {
        err(c, 905, first_tok(c, n), "static registries are complete only after checking: this cannot be evaluated at compile time")
        return err_opnd()
    }
    an := arg_n(c, nd, 0)
    r, dyn := type_query_arg(c, an)
    if r == T_ERR { return err_opnd() }
    if dyn {
        err_at(c, 486, an, "the registry must be known at compile time")
        return err_opnd()
    }
    switch b {
    case .static_count:
        return value_opnd(T_INT, 0)
    case .static_at:
        o := expr_to(c, arg_n(c, nd, 1), T_INT)
        if o.mode == .err { return o }
        return value_opnd(sid, 0)
    else:
    }
    kn := arg_n(c, nd, 1)
    o := expr_to(c, kn, T_STRING)
    if o.mode == .err { return o }
    if o.val == V_DEFER || absorbing(c, o.ty) || absorbing(c, r) { return value_opnd(sid, 0) }
    if o.val == 0 && needs_ct(c, kn) {
        v, okv := ct_eval_expr(c, kn, T_STRING, first_tok(c, kn))
        if !okv { return err_opnd() }
        o.val = v
        c.a_val[kn] = v
    }
    if o.val == 0 {
        err_at(c, 486, kn, "the key must be known at compile time")
        return err_opnd()
    }
    _ = static_entry(c, r, o.val, true)
    return value_opnd(sid, 0)
}

// The type argument of a type builtin: a type, or in compile-time-only
// code a `type` value that is not comptime-known (ct.typeinfo.known; then
// dyn is set and the result is computed when the code is executed).
type_query_arg :: fn(c: *Checker, n: u32) -> (u32, bool) {
    o := expr(c, n, 0)
    if o.mode == .err { return T_ERR, false }
    if o.mode == .type_ { return o.x, false }
    if absorbing(c, o.ty) || o.val == V_DEFER { return T_UNKNOWN, false }
    if o.ty == T_TYPE && value_mode(o) {
        if known(o.val) { return cast(u32, c.vals.items[o.val].bits), false }
        if ct_ok(c) { return 0, true }
    }
    err_at(c, 467, n, "a type is expected here")
    return T_ERR, false
}

// type_info(T) and its accessors (ct.typeinfo.def).  With comptime-known
// arguments the result is comptime-known: computed by compile-time
// execution of the call, after checking the accessor's requirements
// (E0444) and that T is complete (E0907, ct.typeinfo.complete).
info_call :: fn(c: *Checker, n: u32, nd: ast.Node, b: B) -> Opnd {
    k := 2
    if b == .type_info { k = 1 }
    if !nargs(c, nd, k) { return err_opnd() }
    t, dyn := type_query_arg(c, arg_n(c, nd, 0))
    if t == T_ERR { return err_opnd() }
    iv: u32 = 0
    if k == 2 {
        o := expr_to(c, arg_n(c, nd, 1), T_INT)
        if o.mode == .err { return o }
        iv = o.val
        if iv == 0 && !ct_ok(c) {
            v, okv := ct_value(c, o, arg_n(c, nd, 1), "the index must be known at compile time outside compile-time code")
            if !okv { return err_opnd() }
            iv = v
        }
    }
    rt := T_TYPE
    switch b {
    case .type_info: rt = c.info.type_info
    case .field_info: rt = c.info.field
    case .member_info: rt = c.info.member
    case .variant_info: rt = c.info.variant
    else:
    }
    if absorbing(c, t) || iv == V_DEFER { return value_opnd(rt, V_DEFER) }
    if dyn || (k == 2 && !known(iv)) { return value_opnd(rt, 0) }
    i: i64 = 0
    if k == 2 { i = bitcast(i64, c.vals.items[iv].bits) }
    if !info_ready(c, n, b, t, i) { return err_opnd() }
    c.a_ty[n] = rt
    v, okv := ct_eval_expr(c, n, rt, first_tok(c, n))
    if !okv { return err_opnd() }
    return value_opnd(rt, v)
}

// Can accessor b read part i of type t: t is complete (E0907) and of the
// kind b reads, and i is in range (the builtin's requires, E0444)?
info_ready :: fn(c: *Checker, n: u32, b: B, t: u32, i: i64) -> bool {
    ty := types.get(&c.tt, t).*
    k := ty.kind
    if (k == .struct_t || k == .enum_t || k == .union_t || k == .distinct_t) && ty.flags & types.F_DEFINED == 0 {
        err(c, 907, first_tok(c, n), "the type's definition is not complete: it depends on this evaluation")
        return false
    }
    if ty.flags & types.F_BAD != 0 { return false }
    count := -1
    switch b {
    case .field_info:
        if k == .struct_t {
            count = cast(int, ty.count)
            culprit: u32 = 0
            st := types.layout(&c.tt, t, &culprit)
            if st == .incomplete || st == .cycle {
                err(c, 907, first_tok(c, n), "the type's layout is not complete: it depends on this evaluation")
                return false
            }
            if st != .ok_ { return false }
        }
    case .member_info:
        if k == .enum_t { count = cast(int, ty.count) }
    case .variant_info:
        if k == .union_t { count = cast(int, ty.count) }
    case .param_info:
        if k == .func { count = types.nparams(&c.tt, t) }
    case .result_info:
        if k == .func { count = types.nresults(&c.tt, t) }
    else:
        return true
    }
    if i < 0 || i >= cast(i64, count) {
        _ = trap_at(c, n, .other)
        return false
    }
    return true
}

// ct.build.option: the value of build option name, "?" if there is none.
option_value :: fn(c: *Checker, name: []u8) -> string {
    if bytes_is(name, "instrument") {
        if c.opt.instrument == "" { return "off" }
        return c.opt.instrument
    }
    if bytes_is(name, "audit") {
        if c.opt.audits { return "on" }
        return "off"
    }
    if bytes_is(name, "target") {
        if c.opt.target == "" { return "interp" }
        return c.opt.target
    }
    return "?"
}

bytes_is :: fn(b: []u8, s: string) -> bool {
    if len(b) != len(s) { return false }
    for i in 0..len(b) {
        if b[i] != s[i] { return false }
    }
    return true
}

bitcast_class :: fn(k: types.Kind) -> int {
    switch k {
    case .f32, .i32, .u32: return 32
    case .f64, .i64, .u64: return 64
    else: return 0
    }
}

// error_name / error_message of the error declared by symbol s (0: ok).
pub error_text :: fn(c: *Checker, s: u32, want_name: bool) -> string {
    if s == 0 {
        if want_name { return "ok" }
        return "no error"
    }
    sy := c.syms.items[s]
    fl := &c.prog.files.items[sy.file]
    if want_name {
        b := str.builder(c.ma)
        _ = str.append(&b, c.prog.modules.items[sy.module].path)
        _ = str.append(&b, ".")
        _ = str.append(&b, name_str(c, sy.name))
        return str.finish(&b)
    }
    d := fl.parsed.tree.nodes.items[sy.node]
    e := fl.parsed.tree.nodes.items[d.b]
    return lex.string_value(&fl.lexed, e.a)
}

// size_of, align_of, … of type t.
type_query :: fn(c: *Checker, n: u32, b: B, t: u32) -> Opnd {
    if absorbing(c, t) {
        switch b {
        case .size_of, .align_of: return value_opnd(T_INT, V_DEFER)
        case .type_name: return value_opnd(T_STRING, V_DEFER)
        case .type_id: return value_opnd(types.T_U32, 0)
        else: return value_opnd(T_BOOL, V_DEFER)
        }
    }
    switch b {
    case .type_name:
        return value_opnd(T_STRING, str_val(c, types.name(&c.tt, t, c.ma)))
    case .type_id:
        if c.ct_ctx > 0 {
            err(c, 905, first_tok(c, n), "type ids are assigned after checking: type_id cannot be evaluated at compile time")
            return err_opnd()
        }
        return value_opnd(types.T_U32, 0)
    else:
    }
    culprit: u32 = 0
    st := types.layout(&c.tt, t, &culprit)
    if st == .incomplete {
        type_cycle(c, culprit)
        return err_opnd()
    }
    if st != .ok_ { return err_opnd() }
    switch b {
    case .size_of: return value_opnd(T_INT, int_val(c, T_INT, cast(u64, types.tsize(&c.tt, t))))
    case .align_of: return value_opnd(T_INT, int_val(c, T_INT, cast(u64, types.talign(&c.tt, t))))
    else: return value_opnd(T_BOOL, bool_val(c, types.zeroable(&c.tt, t)))
    }
}

// A type's layout is needed while it is being defined (decl.order.cycle).
type_cycle :: fn(c: *Checker, t: u32) {
    s := types.get(&c.tt, t).decl
    if s == 0 || c.syms.items[s].file != c.file {
        err(c, 309, first_tok(c, 0), "the type's definition needs its own layout")
        return
    }
    c.syms.items[s].flags |= S_ERR
    err(c, 309, c.syms.items[s].tok, "the type's definition needs its own size or layout")
}

// cast(T, x) (expr.conv.table) and its folding.
cast_op :: fn(c: *Checker, n: u32, nd: ast.Node, t: u32, o: Opnd, a: u32) -> Opnd {
    if t == o.ty { return value_opnd(t, o.val) }
    fk := bkind(c, o.ty)
    tk := bkind(c, t)
    // distinct T <-> T
    if tkind(c, t) == .distinct_t && elem_of(c, t) == o.ty || tkind(c, o.ty) == .distinct_t && elem_of(c, o.ty) == t {
        return value_opnd(t, retype(c, o.val, t))
    }
    // bytes (expr.conv.bytes)
    if types.base(&c.tt, t) == types.T_BYTES || types.base(&c.tt, o.ty) == types.T_BYTES {
        return bytes_cast(c, n, t, o, a)
    }
    fi := types.is_integer_kind(fk)
    ti := types.is_integer_kind(tk)
    ff := fk == .f32 || fk == .f64
    tf := tk == .f32 || tk == .f64
    if fk == .rawptr && t == types.T_UINT || tk == .rawptr && o.ty == types.T_UINT {
        if c.fc.unsafe_lvl == 0 {
            err(c, 702, first_tok(c, n), "a cast between rawptr and uint is permitted only in unsafe code")
            return err_opnd()
        }
        return value_opnd(t, 0)
    }
    ok_ := (fi || fk == .enum_t || fk == .rune || fk == .boolean) && ti ||
           fi && (tf || tk == .enum_t || tk == .rune) || ff && (ti || tf)
    if !ok_ {
        if (fk == .rawptr || tk == .rawptr) && c.fc.unsafe_lvl == 0 && (fi || ti) {
            err(c, 702, first_tok(c, n), "a cast between rawptr and uint is permitted only in unsafe code")
            return err_opnd()
        }
        return bad_arg(c, a, msg_types(c, "cast cannot convert", o.ty, " to ", t))
    }
    if !known(o.val) { return value_opnd(t, o.val) }
    x := c.vals.items[o.val]
    if ff {
        f := bitcast(f64, x.bits)
        if tf { return value_opnd(t, float_val(c, t, f)) }
        // float -> integer: truncate; NaN or out of range traps
        if f != f {
            _ = trap_at(c, n, .cast)
            return err_opnd()
        }
        ik := tk
        if types.is_signed_kind(ik) {
            w := types.bits(ik)
            lim := 1.0
            for i in 0..w - 1 { lim *= 2.0 }
            if f >= lim || f <= -lim - 1.0 {
                _ = trap_at(c, n, .cast)
                return err_opnd()
            }
            return value_opnd(t, int_val(c, t, bitcast(u64, cast(i64, f))))
        }
        w := types.bits(ik)
        lim := 1.0
        for i in 0..w { lim *= 2.0 }
        if f >= lim || f <= -1.0 {
            _ = trap_at(c, n, .cast)
            return err_opnd()
        }
        return value_opnd(t, int_val(c, t, cast(u64, f)))
    }
    // the source as an exact integer (neg, magnitude)
    sk := int_kind(c, o.ty)
    neg := types.is_signed_kind(sk) && bitcast(i64, x.bits) < 0
    if tf {
        f := 0.0
        if neg { f = cast(f64, bitcast(i64, x.bits)) } else { f = cast(f64, x.bits) }
        return value_opnd(t, float_val(c, t, f))
    }
    dk := int_kind(c, t)
    if neg && !types.is_signed_kind(dk) || !fits(dk, x.bits) && !(neg && fits(dk, x.bits)) ||
       !neg && types.is_signed_kind(dk) && bitcast(i64, x.bits) < 0 {
        _ = trap_at(c, n, .cast)
        return err_opnd()
    }
    if !neg && !types.is_signed_kind(dk) && !fits(dk, x.bits) {
        _ = trap_at(c, n, .cast)
        return err_opnd()
    }
    if tk == .enum_t {
        et := types.base(&c.tt, t)
        found := false
        for i in 0..types.count(&c.tt, et) {
            if types.member(&c.tt, et, i).value == x.bits { found = true }
        }
        if !found {
            _ = trap_at(c, n, .cast)
            return err_opnd()
        }
    }
    if tk == .rune && (x.bits > 0x10FFFF || x.bits >= 0xD800 && x.bits <= 0xDFFF) {
        _ = trap_at(c, n, .cast)
        return err_opnd()
    }
    return value_opnd(t, int_val(c, t, x.bits))
}

// cast to or from bytes: from a string (a view), from a comptime-known
// [N]u8 (static data), between bytes and []u8 in unsafe code (a view).
bytes_cast :: fn(c: *Checker, n: u32, t: u32, o: Opnd, a: u32) -> Opnd {
    ft := types.base(&c.tt, o.ty)
    tt := types.base(&c.tt, t)
    u8s := types.slice(&c.tt, types.T_U8)
    if tt == types.T_BYTES && ft == T_STRING { return value_opnd(t, retype(c, o.val, t)) }
    if tt == types.T_BYTES && tkind(c, ft) == .array && elem_of(c, ft) == types.T_U8 {
        if o.val == V_DEFER { return value_opnd(t, V_DEFER) }
        if !known(o.val) {
            err_at(c, 486, a, "the array must be known at compile time")
            return err_opnd()
        }
        start := c.vbytes.n
        for i in 0..cast(int, types.get(&c.tt, ft).len) {
            ev := agg_elem(c, o.val, i, types.T_U8)
            vec.push(&c.vbytes, c.a, truncate(u8, c.vals.items[ev].bits))
        }
        return value_opnd(t, new_val(c, Val.{ kind = .str_, ty = t, a = cast(u32, start), b = cast(u32, c.vbytes.n - start) }))
    }
    if tt == types.T_BYTES && ft == u8s || tt == u8s && ft == types.T_BYTES {
        if c.fc.unsafe_lvl == 0 {
            err(c, 702, first_tok(c, n), "a cast between bytes and []u8 is permitted only in unsafe code")
            return err_opnd()
        }
        return value_opnd(t, 0)
    }
    return bad_arg(c, a, msg_types(c, "cast cannot convert", o.ty, " to ", t))
}

// Value v with type t (for distinct conversions).
retype :: fn(c: *Checker, v: u32, t: u32) -> u32 {
    if !known(v) { return v }
    x := c.vals.items[v]
    x.ty = t
    return new_val(c, x)
}

// Checks the format arguments of a panic or assert message (assert.format.*):
// the list `args` from index `from` against the `%` placeholders of the
// STRING token msg.
format_args :: fn(c: *Checker, msg: u32, args: u32, from: int) -> bool {
    s := lex.string_value(c.lx, msg)
    holes := 0
    i := 0
    while i < len(s) {
        if s[i] == '%' {
            if i + 1 < len(s) && s[i + 1] == '%' {
                i += 2
                continue
            }
            holes += 1
        }
        i += 1
    }
    na := ast.list_len(c.t, args) - from
    if holes != na {
        err(c, 611, msg, "the number of '%' placeholders differs from the number of arguments")
        return false
    }
    for k in from..ast.list_len(c.t, args) {
        a := ast.list_at(c.t, args, k)
        o := val_arg(c, a, 0)
        if o.mode == .err { return false }
        if absorbing(c, o.ty) { continue }
        switch bkind(c, o.ty) {
        case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .f32, .f64, .boolean, .rune, .string, .enum_t, .error_val:
        else:
            err_at(c, 612, a, msg_type(c, "a value of type", o.ty, " cannot be formatted"))
            return false
        }
    }
    return true
}

// ---- constant-argument requires clauses (fn.requires.const_args) -----------------------------------

// Records a direct call whose callee has requires clauses, with the
// values of its arguments, for evaluation after all bodies are checked
// (const_calls).
const_call_record :: fn(c: *Checker, n: u32, nd: ast.Node, fi: int) {
    f := c.fns.items[fi]
    if f.flags & F_FOREIGN != 0 || f.node == 0 { return }
    fl := &c.prog.files.items[f.file]
    t := &fl.parsed.tree
    fe := t.nodes.items[f.node]
    if fe.kind != .fn_expr || fe.c == 0 { return }
    has := false
    for k in ast.list_items(t, t.extra.items[fe.c]) {
        if t.nodes.items[k].flags & ast.ENSURES == 0 { has = true }
    }
    if !has { return }
    ft := f.ty
    np := types.nparams(&c.tt, ft)
    variadic := types.is_variadic(&c.tt, ft)
    start := c.cargs.n
    na := ast.list_len(c.t, nd.b)
    nvar := -1
    for i in 0..np {
        v: u32 = 0
        if variadic && i == np - 1 {
            if na > 0 && node(c, ast.list_at(c.t, nd.b, na - 1)).kind == .spread {
                nvar = -1
            } else {
                nvar = na - (np - 1)
            }
        } else if i < na {
            v = c.a_val[ast.list_at(c.t, nd.b, i)]
            if !known(v) { v = 0 }
        }
        vec.push(&c.cargs, c.a, v)
    }
    vec.push(&c.ccalls, c.a, ConstCall.{ unit = c.unit, file = c.file, tok = first_tok(c, n), fn_ = fi,
        args = cast(u32, start), nvar = nvar })
}

// fn.requires.const_args: evaluates the requires clauses of the recorded
// calls whose referenced parameters all received comptime-known arguments.
// A clause that calls functions is evaluated by executing them
// (fn.requires.const_calls); a clause that traps or exceeds
// limit.ct.clause is left to the run-time check (fn.requires.const_limit).
const_calls :: fn(c: *Checker) {
    k := 0
    while k < c.ccalls.n {
        r := c.ccalls.items[k]
        k += 1
        f := c.fns.items[r.fn_]
        if f.flags & F_DONE == 0 || f.params == 0 { continue }
        set_file(c, f.file)
        c.unit = r.unit
        did := false
        if f.ictx != 0 { did = inst_enter(c, f.ictx) }
        fe := node(c, f.node)
        bad := false
        msg := ""
        for kk in ast.list_items(c.t, c.t.extra.items[fe.c]) {
            kn := node(c, kk)
            if kn.flags & ast.ENSURES != 0 { continue }
            if kn.flags & ast.AUDIT != 0 { continue }   // fn.requires.ct_audit
            v, ok_ := ceval(c, kn.a, r, f)
            if !ok_ || c.vals.items[v].kind != .int_ { continue }
            if c.vals.items[v].bits == 0 {
                bad = true
                msg = violated_msg(c, r, f, kn.a)
                break
            }
        }
        if did { inst_leave(c, f.ictx) }
        if bad {
            set_file(c, r.file)
            err(c, 608, r.tok, msg)
        }
    }
}

// The E0608 message for the violated clause e of f (in f's file): the
// clause and, for a comparison, the values of its operands.
violated_msg :: fn(c: *Checker, r: ConstCall, f: Func, e: u32) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, "the call's comptime-known arguments violate a requires clause of ")
    _ = str.append(&b, fn_display(c, r.fn_))
    _ = str.append(&b, "\n    condition: ")
    syn.write_node(c.a, c.names, &c.tt, syn.file_tree(c.prog, c.file), e, &b)
    x := e
    while node(c, x).kind == .paren { x = node(c, x).a }
    xn := node(c, x)
    if xn.kind == .binary && (xn.op == .eq || xn.op == .ne || xn.op == .lt || xn.op == .le || xn.op == .gt || xn.op == .ge) {
        l, okl := ceval(c, xn.a, r, f)
        rv, okr := ceval(c, xn.b, r, f)
        if okl && okr {
            sep := "\n    "
            if !is_literal(c, xn.a) {
                _ = str.append(&b, sep)
                syn.write_node(c.a, c.names, &c.tt, syn.file_tree(c.prog, c.file), xn.a, &b)
                _ = str.append(&b, " is ")
                write_ct_val(c, l, &b)
                sep = ", "
            }
            if !is_literal(c, xn.b) {
                _ = str.append(&b, sep)
                syn.write_node(c.a, c.names, &c.tt, syn.file_tree(c.prog, c.file), xn.b, &b)
                _ = str.append(&b, " is ")
                write_ct_val(c, rv, &b)
            }
        }
    }
    return str.finish(&b)
}

is_literal :: fn(c: *Checker, n: u32) -> bool {
    switch node(c, n).kind {
    case .int_lit, .float_lit, .char_lit, .string_lit, .true_lit, .false_lit, .none_lit: return true
    else: return false
    }
}

// A call of function fi with constant arguments inside a constant-argument
// clause (fn.requires.const_calls), executed with the clause budget;
// results are cached by (function, argument values).
clause_call :: fn(c: *Checker, fi: int, args: []u32, t: u32, at: u32) -> (u32, bool) {
    // the cache: records [fn, nargs, args…, result]
    i := 0
    while i < c.ccache.n {
        n := cast(int, c.ccache.items[i + 1])
        if cast(int, c.ccache.items[i]) == fi && n == len(args) {
            same := true
            for j in 0..n {
                if !val_eq(c, c.ccache.items[i + 2 + j], args[j]) {
                    same = false
                    break
                }
            }
            if same {
                v := c.ccache.items[i + 2 + n]
                return v, v != 0
            }
        }
        i += n + 3
    }
    v, ok_ := ct_call(c, fi, args, t, at, true)
    if !ok_ { v = 0 }
    vec.push(&c.ccache, c.a, cast(u32, fi))
    vec.push(&c.ccache, c.a, cast(u32, len(args)))
    for x in args { vec.push(&c.ccache, c.a, x) }
    vec.push(&c.ccache, c.a, v)
    return v, ok_
}

// Evaluates clause expression n (in the callee's file) with the arguments
// of call r; false if it cannot be evaluated.
ceval :: fn(c: *Checker, n: u32, r: ConstCall, f: Func) -> (u32, bool) {
    an := &c.ann.items[c.file]
    nd := node(c, n)
    if known(an.val[n]) && nd.kind != .ident { return an.val[n], true }
    switch nd.kind {
    case .ident:
        s := an.sym[n]
        if s == 0 { return 0, false }
        np := types.nparams(&c.tt, f.ty)
        if s >= f.params && s < f.params + cast(u32, np) {
            v := c.cargs.items[cast(int, r.args + s - f.params)]
            return v, v != 0
        }
        v := an.val[n]
        return v, known(v)
    case .paren:
        return ceval(c, nd.a, r, f)
    case .unary:
        x, ok_ := ceval(c, nd.a, r, f)
        if !ok_ { return 0, false }
        t := an.ty[n]
        xv := c.vals.items[x]
        k := bkind(c, t)
        switch nd.op {
        case .bang: return bool_val(c, xv.bits == 0), true
        case .tilde: return int_val(c, t, norm(int_kind(c, t), ~xv.bits)), true
        case .minus:
            if k == .f32 || k == .f64 { return float_val(c, t, -bitcast(f64, xv.bits)), true }
            res, tr := int_binop(int_kind(c, t), .minus, 0, xv.bits)
            if tr != .none_ { return 0, false }
            return int_val(c, t, res), true
        else:
            return 0, false
        }
    case .binary:
        op := nd.op
        x, ok1 := ceval(c, nd.a, r, f)
        if op == .andand || op == .oror {
            if !ok1 { return 0, false }
            p := c.vals.items[x].bits != 0
            if op == .andand && !p { return c.v_false, true }
            if op == .oror && p { return c.v_true, true }
            y, ok2 := ceval(c, nd.b, r, f)
            return y, ok2
        }
        if !ok1 { return 0, false }
        y, ok2 := ceval(c, nd.b, r, f)
        if !ok2 { return 0, false }
        lt := an.ty[nd.a]
        if absorbing(c, lt) || lt == T_TYPE { return 0, false }
        xv := c.vals.items[x]
        yv := c.vals.items[y]
        k := bkind(c, lt)
        if is_cmp(op) {
            res := false
            if k == .f32 || k == .f64 {
                res = float_cmp(op, bitcast(f64, xv.bits), bitcast(f64, yv.bits))
            } else if xv.kind == .int_ && yv.kind == .int_ {
                res = int_cmp(int_kind(c, lt), op, xv.bits, yv.bits)
            } else {
                res = val_eq(c, x, y) == (op == .eq)
            }
            return bool_val(c, res), true
        }
        t := an.ty[n]
        if k == .f32 || k == .f64 { return float_val(c, t, float_binop(op, bitcast(f64, xv.bits), bitcast(f64, yv.bits))), true }
        if op == .shl || op == .shr {
            res, tr := int_shift(int_kind(c, t), op == .shl, xv.bits, int_kind(c, an.ty[nd.b]), yv.bits)
            if tr != .none_ { return 0, false }
            return int_val(c, t, res), true
        }
        res, tr := int_binop(int_kind(c, t), op, xv.bits, yv.bits)
        if tr != .none_ { return 0, false }
        return int_val(c, t, res), true
    case .call:
        cs := an.sym[nd.a]
        if cs != 0 && c.syms.items[cs].kind != .builtin {
            // a function call: executed if its arguments are comptime-known
            // (fn.requires.const_calls)
            cv := an.val[nd.a]
            if !known(cv) || c.vals.items[cv].kind != .fn_ { return 0, false }
            g := cast(int, c.vals.items[cv].bits)
            gt := c.fns.items[g].ty
            if gt == 0 || absorbing(c, gt) || types.is_variadic(&c.tt, gt) || types.nresults(&c.tt, gt) < 1 { return 0, false }
            na := ast.list_len(c.t, nd.b)
            if na != types.nparams(&c.tt, gt) { return 0, false }
            args := vec.make(u32, c.a, na + 1)
            defer vec.free_slice(c.a, args)
            for i in 0..na {
                av, oka := ceval(c, ast.list_at(c.t, nd.b, i), r, f)
                if !oka { return 0, false }
                args[i] = av
            }
            return clause_call(c, g, args[..na], types.result(&c.tt, gt, 0), first_tok(c, n))
        }
        if cs == 0 || c.syms.items[cs].kind != .builtin || c.syms.items[cs].aux != cast(u32, B.len) { return 0, false }
        if ast.list_len(c.t, nd.b) != 1 { return 0, false }
        a := ast.list_at(c.t, nd.b, 0)
        s := an.sym[a]
        np := types.nparams(&c.tt, f.ty)
        if node(c, a).kind == .ident && s == f.params + cast(u32, np - 1) && types.is_variadic(&c.tt, f.ty) {
            if r.nvar < 0 { return 0, false }
            return int_val(c, T_INT, cast(u64, r.nvar)), true
        }
        x, ok_ := ceval(c, a, r, f)
        if !ok_ || c.vals.items[x].kind != .str_ { return 0, false }
        return int_val(c, T_INT, cast(u64, len(val_str(c, x)))), true
    else:
        return 0, false
    }
}

// min/max of floats (builtin.minmax.float): whether the result is the
// first operand. A NaN operand is the result (the first if both are);
// otherwise the smaller (larger) value, with -0.0 below +0.0.
float_minmax_first :: fn(p: f64, q: f64, is_max: bool) -> bool {
    if p != p { return true }
    if q != q { return false }
    if p < q { return !is_max }
    if q < p { return is_max }
    neg := bitcast(u64, p) >> 63 != 0
    return is_max != neg
}
