// check/generic.w: generic functions and type functions (spec §12):
// inference by pattern matching (§12.2), instantiation with its cache
// (generic.inst.cache), compile-time requires clauses at the call
// (generic.req.inst), instantiation bodies checked per instantiation with
// their own annotation sets (generic.body.per_inst), type functions
// executed at compile time and memoized (§12.3), local generics
// (§12.6), display and canonical names of instantiations.
//
// A generic's signature is evaluated in the *generic context*: the
// generic's file and module, no locals but its bound names (constants),
// and for a local generic the enclosing block-scope names forbidden
// (E0811).  The arguments of a call are checked in the caller's context;
// inference alternates between the two (`gen_enter` / `gen_leave`).
//
// An instantiation's annotations live in its own arrays for the generic's
// nodes lo ..= hi; `inst_swap` exchanges them with the file's annotation
// arrays, so that checking and lowering an instantiation read and write
// the file's arrays as for any function.  Swaps nest (each is undone by
// the same swap before anything else touches the range).

MAX_INST_DEPTH :: 100        // limit.inst.depth

// ---- annotation sets ---------------------------------------------------------------------------

// Exchanges the annotation set of instantiation (or scratch set) ii with
// the file's annotation arrays (an involution).
pub inst_swap :: fn(c: *Checker, ii: u32) {
    inn := &c.insts.items[ii]
    an := c.ann.items[inn.file]
    k := 0
    n := cast(int, inn.lo)
    hi := cast(int, inn.hi)
    while n <= hi {
        t := an.ty[n]
        an.ty[n] = inn.ty[k]
        inn.ty[k] = t
        s := an.sym[n]
        an.sym[n] = inn.sym[k]
        inn.sym[k] = s
        v := an.val[n]
        an.val[n] = inn.val[k]
        inn.val[k] = v
        n += 1
        k += 1
    }
}

// Puts the annotations of instantiation ii into the file's arrays unless
// they are there already; true if it did (then inst_leave undoes it).
pub inst_enter :: fn(c: *Checker, ii: u32) -> bool {
    if c.insts.items[ii].on { return false }
    inst_swap(c, ii)
    c.insts.items[ii].on = true
    g := c.insts.items[ii].gen
    if c.insts.items[ii].fn_ >= 0 && g >= 0 { c.fns.items[g].active += 1 }
    return true
}

pub inst_leave :: fn(c: *Checker, ii: u32) {
    inst_swap(c, ii)
    c.insts.items[ii].on = false
    g := c.insts.items[ii].gen
    if c.insts.items[ii].fn_ >= 0 && g >= 0 { c.fns.items[g].active -= 1 }
}

new_ann_set :: fn(c: *Checker, ii: u32) {
    inn := &c.insts.items[ii]
    k := cast(int, inn.hi - inn.lo) + 1
    inn.ty = vec.make(u32, c.a, k)
    inn.sym = vec.make(u32, c.a, k)
    inn.val = vec.make(u32, c.a, k)
}

// The scratch annotation set of generic fi (inference and signatures
// while one of its instantiations is active).
scratch_of :: fn(c: *Checker, fi: int) -> u32 {
    if c.fns.items[fi].scratch != 0 { return c.fns.items[fi].scratch }
    gf := c.fns.items[fi]
    vec.push(&c.insts, c.a, Inst.{ gen = fi, fn_ = -1, lo = gf.lo, hi = gf.node, file = gf.file })
    ii := cast(u32, c.insts.n - 1)
    new_ann_set(c, ii)
    c.fns.items[fi].scratch = ii
    return ii
}

// After checking: the generics' own node ranges hold no annotations (only
// instantiations have them), so later phases scanning whole files see none.
clear_generic_ranges :: fn(c: *Checker) {
    for fi in 0..c.fns.n {
        f := c.fns.items[fi]
        if f.flags & F_GENERIC == 0 || f.lo == 0 { continue }
        an := c.ann.items[f.file]
        n := cast(int, f.lo)
        while n <= cast(int, f.node) {
            an.ty[n] = 0
            an.sym[n] = 0
            an.val[n] = 0
            n += 1
        }
    }
}

// ---- declaration ------------------------------------------------------------------------------------

// The generic function or type function declared as the value v of
// constant s (generic.decl.form); local: at block scope.
generic_decl :: fn(c: *Checker, s: u32, v: u32, local: bool) {
    sy := c.syms.items[s]
    d := node(c, sy.node)
    if d.a != 0 {
        err(c, 809, sy.tok, "a generic function cannot have a declared type")
        set_err(c, s)
        return
    }
    fi := new_func(c, s, v, c.fc.fn_)
    fe := node(c, v)
    c.fns.items[fi].flags |= F_GENERIC
    c.fns.items[fi].lo = c.t.extra.items[fe.c + 2]
    if is_typefn(c, v) { c.fns.items[fi].flags |= F_TYPEFN }
    sv := save(c)
    if local {
        // generic.local.scope: the names of the enclosing scopes are out of reach
        c.fns.items[fi].flags |= F_LOCALGEN
        c.fns.items[fi].encl = cast(u32, c.encl_names.n)
        for i in c.loc_floor..c.locals.n { vec.push(&c.encl_names, c.a, c.locals.items[i].name) }
        if c.encl >= 0 {
            // nested in a local generic: its forbidden names too
            ef := c.fns.items[c.encl]
            for i in 0..cast(int, ef.nencl) { vec.push(&c.encl_names, c.a, c.encl_names.items[cast(int, ef.encl) + i]) }
        }
        c.fns.items[fi].nencl = cast(u32, c.encl_names.n) - c.fns.items[fi].encl
        u := c.unit
        _ = enter(c, -1, u, c.module)
        c.encl = fi
    }
    good := generic_signature(c, v)
    gt: u32 = T_ERR
    if good { gt = generic_sig(c, v) }
    restore(c, sv)
    if !good {
        set_err(c, s)
        return
    }
    c.fns.items[fi].ty = gt
    p := &c.syms.items[s]
    p.flags |= S_GENERIC
    p.aux = cast(u32, fi)
    p.ty = T_UNKNOWN
    p.val = new_val(c, Val.{ kind = .fn_, ty = T_UNKNOWN, bits = cast(u64, fi) })
}

// Is name a forbidden enclosing name of local generic fi?
encl_has :: fn(c: *Checker, fi: int, name: u32) -> bool {
    f := c.fns.items[fi]
    for i in 0..cast(int, f.nencl) {
        if c.encl_names.items[cast(int, f.encl) + i] == name { return true }
    }
    return false
}

// ---- the inference context -----------------------------------------------------------------------

GenCtx :: struct {
    fi:      int
    names:   vec.Vec(u32)       // the generic names (first occurrences, in order)
    vals:    vec.Vec(u32)       // their bindings (0: unbound)
    syms:    vec.Vec(u32)       // the local constant of each name
    swapped: u32                // the scratch set swapped in by gen_enter (0: none)
}

gen_init :: fn(c: *Checker, fi: int) -> GenCtx {
    g := GenCtx.{ fi = fi }
    gf := c.fns.items[fi]
    sv := save(c)
    set_file(c, gf.file)
    all: vec.Vec(u32)
    defer vec.free(&all, c.a)
    generic_names(c, gf.node, &all)
    for nm in vec.view(&all) {
        dup := false
        for x in vec.view(&g.names) {
            if x == nm { dup = true }
        }
        if dup { continue }
        vec.push(&g.names, c.a, nm)
        vec.push(&g.vals, c.a, 0)
        vec.push(&g.syms, c.a, new_sym(c, Sym.{ kind = .const_, state = 2, name = nm, file = gf.file, module = gf.module,
            ty = T_ERR, flags = S_LOCAL }))
    }
    restore(c, sv)
    return g
}

gen_free :: fn(c: *Checker, g: *GenCtx) {
    vec.free(&g.names, c.a)
    vec.free(&g.vals, c.a)
    vec.free(&g.syms, c.a)
}

gen_index :: fn(g: *GenCtx, name: u32) -> int {
    for i in 0..g.names.n {
        if g.names.items[i] == name { return i }
    }
    return -1
}

gen_bind :: fn(c: *Checker, g: *GenCtx, i: int, v: u32) {
    // a function of a definition check is pending: never executed (generic.def.pending)
    if dc_here(c) && dc_code_val(c, v) {
        gen_bind(c, g, i, V_DEFER)
        return
    }
    g.vals.items[i] = v
    p := &c.syms.items[g.syms.items[i]]
    p.val = v
    if v > V_DEFER && c.vals.items[v].kind == .type_ { p.ty = T_TYPE } else if v > V_DEFER { p.ty = c.vals.items[v].ty }
    // an unknown binding (pending, in a definition check) has an unknown type (generic.def.pending)
    if v == V_DEFER { p.ty = T_UNKNOWN }
}

// Binds name to v, or checks an existing binding: 0 ok, 2 bound to
// something else (generic.infer.twice).
gen_bind_check :: fn(c: *Checker, g: *GenCtx, name: u32, v: u32) -> int {
    i := gen_index(g, name)
    if i < 0 { return 1 }
    cur := g.vals.items[i]
    if cur == 0 {
        gen_bind(c, g, i, v)
        return 0
    }
    if same_ct_val(c, cur, v) { return 0 }
    return 2
}

// Equality of compile-time arguments (generic.inst.cache: types by
// identity, values by value, strings by content).
same_ct_val :: fn(c: *Checker, a: u32, b: u32) -> bool {
    if a == b { return true }
    if a <= V_DEFER || b <= V_DEFER { return false }
    x := c.vals.items[a]
    y := c.vals.items[b]
    if x.kind == .type_ || y.kind == .type_ { return x.kind == y.kind && x.bits == y.bits }
    if x.kind == .agg && y.kind == .agg {
        if x.b != y.b { return false }
        for i in 0..cast(int, x.b) {
            if !same_ct_val(c, c.velems.items[cast(int, x.a) + i], c.velems.items[cast(int, y.a) + i]) { return false }
        }
        return true
    }
    if x.kind == .union_ && y.kind == .union_ {
        if x.bits != y.bits { return false }
        if x.a == 0 || y.a == 0 { return x.a == y.a }
        return same_ct_val(c, x.a, y.a)
    }
    if x.kind == .opt_some && y.kind == .opt_some { return same_ct_val(c, x.a, y.a) }
    return val_eq(c, a, b)
}

// Enters the generic context of g (see the top of the file).
gen_enter :: fn(c: *Checker, g: *GenCtx) -> Saved {
    gf := c.fns.items[g.fi]
    dg := dc_here(c)
    sv := enter(c, gf.file, c.unit, gf.module)
    c.md.dc_gen = dg
    if gf.flags & F_LOCALGEN != 0 { c.encl = g.fi }
    for i in 0..g.names.n {
        if g.vals.items[i] != 0 { vec.push(&c.locals, c.a, Local.{ name = g.names.items[i], sym = g.syms.items[i] }) }
    }
    c.fc.locals = c.locals.n
    g.swapped = 0
    if gf.active > 0 {
        sc := scratch_of(c, g.fi)
        if inst_enter(c, sc) { g.swapped = sc }
    }
    c.md.gen_sig = 1
    return sv
}

gen_leave :: fn(c: *Checker, g: *GenCtx, sv: Saved) {
    if g.swapped != 0 { inst_leave(c, g.swapped) }
    g.swapped = 0
    restore(c, sv)
}

// Does pattern p (generic file) contain a `$name` that is not bound yet?
has_unbound :: fn(c: *Checker, g: *GenCtx, p: u32) -> bool {
    if !has_dollar(c, p) { return false }
    ns: vec.Vec(u32)
    defer vec.free(&ns, c.a)
    dollar_names(c, p, &ns)
    for nm in vec.view(&ns) {
        i := gen_index(g, nm)
        if i >= 0 && g.vals.items[i] == 0 { return true }
    }
    return false
}

// Matches type t against pattern p (generic.infer.order), binding
// variables: 0 matched, 1 mismatch (E0804), 2 bound twice (E0805), 3 an
// error was reported.  In the generic context.
gen_match :: fn(c: *Checker, g: *GenCtx, p: u32, t: u32) -> int {
    nd := node(c, p)
    if !has_unbound(c, g, p) {
        pt := type_expr(c, p)
        if pt == T_ERR { return 3 }
        if absorbing(c, pt) || pt == t { return 0 }
        return 1
    }
    switch nd.kind {
    case .dollar:
        return gen_bind_check(c, g, tok_name(c, nd.a), type_val(c, t))
    case .paren:
        return gen_match(c, g, nd.a, t)
    case .ptr_type:
        if tkind(c, t) != .ptr { return 1 }
        return gen_match(c, g, nd.a, elem_of(c, t))
    case .slice_type:
        if tkind(c, t) != .slice { return 1 }
        return gen_match(c, g, nd.a, elem_of(c, t))
    case .opt_type:
        if tkind(c, t) != .opt { return 1 }
        return gen_match(c, g, nd.a, elem_of(c, t))
    case .array_type:
        if tkind(c, t) != .array { return 1 }
        ln := node(c, nd.a)
        n := types.get(&c.tt, t).len
        if ln.kind == .dollar {
            r := gen_bind_check(c, g, tok_name(c, ln.a), int_val(c, T_INT, cast(u64, n)))
            if r != 0 { return r }
        } else {
            lo := expr(c, nd.a, T_INT)
            if lo.mode == .err { return 3 }
            lv, okv := ct_value(c, lo, nd.a, "an array length must be known at compile time")
            if !okv { return 3 }
            if lv > V_DEFER && bitcast(i64, c.vals.items[lv].bits) != n { return 1 }
        }
        return gen_match(c, g, nd.b, elem_of(c, t))
    case .call:
        fo := expr1(c, nd.a, 0)
        if fo.mode == .err { return 3 }
        if fo.mode != .generic || c.fns.items[cast(int, fo.x)].flags & F_TYPEFN == 0 { return 1 }
        ii: u32 = 0
        if cast(int, t) < c.type_inst.n { ii = c.type_inst.items[cast(int, t)] }
        if ii == 0 || c.insts.items[ii].gen != cast(int, fo.x) { return 1 }
        inn := c.insts.items[ii]
        np := ast.list_len(c.t, nd.b)
        if np != inn.nargs { return 1 }
        for k in 0..np {
            pk := ast.list_at(c.t, nd.b, k)
            bv := c.iargs.items[cast(int, inn.args) + 2 * k + 1]
            pkn := node(c, pk)
            if pkn.kind == .dollar {
                r := gen_bind_check(c, g, tok_name(c, pkn.a), bv)
                if r != 0 { return r }
                continue
            }
            if has_unbound(c, g, pk) {
                if bv <= V_DEFER || c.vals.items[bv].kind != .type_ { return 1 }
                r := gen_match(c, g, pk, cast(u32, c.vals.items[bv].bits))
                if r != 0 { return r }
                continue
            }
            o := expr(c, pk, 0)
            if o.mode == .err { return 3 }
            if o.mode == .type_ {
                if bv <= V_DEFER || c.vals.items[bv].kind != .type_ || cast(u32, c.vals.items[bv].bits) != o.x { return 1 }
                continue
            }
            v, okv := ct_value(c, o, pk, "a type-function argument must be known at compile time")
            if !okv { return 3 }
            if !same_ct_val(c, v, bv) { return 1 }
        }
        return 0
    else:
        return 1
    }
}

// The type of parameter i of the generic in the generic context (its
// element type for a variadic parameter); T_ERR after an error.
gen_param_type :: fn(c: *Checker, g: *GenCtx, pn: ast.Node) -> u32 {
    return type_expr(c, pn.a)
}

// ---- calls -------------------------------------------------------------------------------------------

generic_call :: fn(c: *Checker, n: u32, nd: ast.Node, fi: int, expected: u32) -> Opnd {
    gf := c.fns.items[fi]
    if gf.ty == 0 || gf.ty == T_ERR {
        skip_args(c, nd)
        if gf.flags & F_TYPEFN != 0 { return type_opnd(T_UNKNOWN) }
        return unknown_opnd()
    }
    g := gen_init(c, fi)
    defer gen_free(c, &g)
    if !infer(c, n, nd, &g) { return err_opnd() }
    from_expected := infer_expected(c, &g, n, expected)
    for i in 0..g.names.n {
        if g.vals.items[i] == V_DEFER {
            // an argument with an error elsewhere
            if gf.flags & F_TYPEFN != 0 { return type_opnd(T_UNKNOWN) }
            return unknown_opnd()
        }
        if g.vals.items[i] == 0 {
            m := " cannot be inferred from the arguments"
            if from_expected == 1 {
                m = " cannot be inferred from the arguments or the expected type"
            } else if from_expected == 0 {
                m = " cannot be inferred from the arguments, and the call has no expected type (write the type, e.g. 'x: T = f(…)')"
            } else if from_expected == 3 {
                m = " cannot be inferred from the arguments, and the call's results have no expected types (declare the variables with their types first, e.g. 'x: T' before 'x, err := f(…)')"
            }
            err(c, 806, first_tok(c, n), msg_name(c, "the generic name", g.names.items[i], m))
            return err_opnd()
        }
    }
    if is_supplied(gf) {
        // the compiler supplies the body (supplied.w): the signature in the
        // generic context types the call, and nothing is instantiated
        sv := gen_enter(c, &g)
        ft, _ := inst_signature(c, fi)
        gen_leave(c, &g, sv)
        if ft == T_ERR { return err_opnd() }
        if !unsafe_ok(c, n, ft) { return err_opnd() }
        return finish_call(c, n, nd, fi, ft)
    }
    ii := instantiate(c, fi, &g, n)
    if ii == 0 { return err_opnd() }
    inn := c.insts.items[ii]
    if gf.flags & F_TYPEFN != 0 {
        if inn.result == 0 { return err_opnd() }
        return type_opnd(inn.result)
    }
    nf := inn.fn_
    ft := c.fns.items[nf].ty
    c.a_ty[nd.a] = ft
    c.a_val[nd.a] = new_val(c, Val.{ kind = .fn_, ty = ft, bits = cast(u64, nf) })
    if !unsafe_ok(c, n, ft) { return err_opnd() }
    return finish_call(c, n, nd, nf, ft)
}

// generic.infer.expected: after the arguments, the names still unbound
// are bound by matching the expected type of each result's position
// against that result's pattern (all or nothing over the results: a
// mismatch, or a disagreement with a name the arguments bound, binds
// nothing).  A single result's expected type is `expected`; the positions
// of a call n with several results (or with a detail result) are
// c.exp_res when c.exp_call is n.  Returns -1 if nothing was unbound, 0
// without an expected type (3: for a call with several results), 1 if
// the match failed, 2 if it bound.
infer_expected :: fn(c: *Checker, g: *GenCtx, n: u32, expected: u32) -> int {
    unbound := false
    for i in 0..g.names.n {
        if g.vals.items[i] == 0 { unbound = true }
    }
    if !unbound { return -1 }
    gf := c.fns.items[g.fi]
    gt := &c.prog.files.items[gf.file].parsed.tree
    fe := gt.nodes.items[gf.node]
    nr := ast.list_len(gt, fe.b)
    exps: []u32
    one := [1]u32.{ expected }
    if c.exp_call == n && c.exp_file == c.file {
        exps = c.exp_res
    } else if nr == 1 {
        exps = one[0..1]
    }
    no_exp := 0
    if nr > 1 { no_exp = 3 }
    saved := vec.make(u32, c.a, g.names.n)
    defer vec.free_slice(c.a, saved)
    for i in 0..g.names.n { saved[i] = g.vals.items[i] }
    sv := gen_enter(c, g)
    matched := false
    has_exp := false
    m := 0
    unk := false
    for i in 0..nr {
        if i >= len(exps) { break }
        e := exps[i]
        // an unknown type (as a definition check's) matches every pattern (generic.def.pending)
        if e == T_UNKNOWN && has_unbound(c, g, result_pattern(gt, fe, i)) { unk = true }
        if e == 0 || absorbing(c, e) { continue }
        has_exp = true
        r := ast.list_at(gt, fe.b, i)
        if gt.nodes.items[r].kind == .result { r = gt.nodes.items[r].a }
        if !has_unbound(c, g, r) { continue }
        matched = true
        m = gen_match(c, g, r, e)
        if m != 0 { break }
    }
    gen_leave(c, g, sv)
    if unk && !matched {
        mark_unknown(g)
        return 2
    }
    if !matched {
        if has_exp { return 1 }
        return no_exp
    }
    if m == 0 { return 2 }
    for i in 0..g.names.n { gen_bind(c, g, i, saved[i]) }
    return 1
}

// The pattern of result i of fn_expr fe (tree gt).
result_pattern :: fn(gt: *ast.Ast, fe: ast.Node, i: int) -> u32 {
    r := ast.list_at(gt, fe.b, i)
    if gt.nodes.items[r].kind == .result { r = gt.nodes.items[r].a }
    return r
}

// Checks the arguments of generic call nd and binds the generic names
// (§12.2); false after an error.
infer :: fn(c: *Checker, n: u32, nd: ast.Node, g: *GenCtx) -> bool {
    gf := c.fns.items[g.fi]
    gfl := &c.prog.files.items[gf.file]
    gt := &gfl.parsed.tree
    fe := gt.nodes.items[gf.node]
    np := ast.list_len(gt, fe.a)
    variadic := np > 0 && gt.nodes.items[ast.list_at(gt, fe.a, np - 1)].flags & ast.VARIADIC != 0
    fixed := np
    if variadic { fixed = np - 1 }
    na := ast.list_len(c.t, nd.b)
    listed := 0
    for i in 0..na {
        arg := ast.list_at(c.t, nd.b, i)
        an := node(c, arg)
        if i >= np && !variadic {
            err_at(c, 460, arg, "too many arguments")
            return false
        }
        pi := i
        if pi >= np { pi = np - 1 }
        prm := ast.list_at(gt, fe.a, pi)
        pn := gt.nodes.items[prm]
        if an.kind == .spread {
            if !variadic || i != na - 1 || i != fixed {
                err(c, 481, an.tok, "a spread must be the only argument for the variadic parameter")
                return false
            }
            o := rvalue(c, expr(c, an.a, 0), an.a)
            if o.mode == .err { return false }
            if absorbing(c, o.ty) { return true }
            if tkind(c, o.ty) != .slice {
                err(c, 481, an.tok, "the operand of a spread must be a slice")
                return false
            }
            if !match_arg(c, g, pn, elem_of(c, o.ty), an.a) { return false }
            listed += 1
            continue
        }
        if i < fixed && pn.flags & ast.DOLLAR != 0 {
            c.md.ct_ctx += 1           // a compile-time position (ct.where.positions)
            okd := dollar_arg(c, g, pn, arg)
            c.md.ct_ctx -= 1
            if !okd { return false }
            continue
        }
        if i >= fixed { listed += 1 }
        sv := gen_enter(c, g)
        unbound := has_unbound(c, g, pn.a)
        pt: u32 = 0
        if !unbound { pt = gen_param_type(c, g, pn) }
        gen_leave(c, g, sv)
        if unbound {
            o := rvalue(c, expr(c, arg, 0), arg)
            if o.mode == .err { return false }
            if absorbing(c, o.ty) {
                mark_unknown(g)
                return true
            }
            if !match_arg(c, g, pn, o.ty, arg) { return false }
            continue
        }
        if pt == T_ERR { return false }
        if i >= fixed && pt == T_ANY {
            if !any_arg(c, arg) { return false }
            continue
        }
        if expr_to(c, arg, pt).mode == .err { return false }
    }
    if na < fixed {
        err(c, 461, first_tok(c, nd.a), "not enough arguments")
        return false
    }
    return true
}

// After an argument of unknown type: every unbound name is unknown.
mark_unknown :: fn(g: *GenCtx) {
    for i in 0..g.vals.n {
        if g.vals.items[i] == 0 { g.vals.items[i] = V_DEFER }
    }
}

// Matches the type t of argument arg (caller file) against parameter pn's
// pattern; reports E0804 / E0805 at the argument.
match_arg :: fn(c: *Checker, g: *GenCtx, pn: ast.Node, t: u32, arg: u32) -> bool {
    sv := gen_enter(c, g)
    r := gen_match(c, g, pn.a, t)
    gen_leave(c, g, sv)
    if r == 1 {
        err_at(c, 804, arg, msg_type(c, "an argument of type", t, " does not match the parameter's type pattern"))
        return false
    }
    if r == 2 {
        err_at(c, 805, arg, "this argument binds a generic name to a different type than an earlier one")
        return false
    }
    return r == 0
}

// The argument arg of a `$` parameter pn: a type, or a comptime-known
// value of the parameter's type (generic.arg.comptime).
dollar_arg :: fn(c: *Checker, g: *GenCtx, pn: ast.Node, arg: u32) -> bool {
    gf := c.fns.items[g.fi]
    sv := gen_enter(c, g)
    pt := gen_param_type(c, g, pn)
    name := tok_name(c, pn.tok)
    gen_leave(c, g, sv)
    if pt == T_ERR { return false }
    i := gen_index(g, name)
    if pt == T_TYPE {
        o := expr(c, arg, 0)
        if o.mode == .err { return false }
        if o.mode != .type_ {
            if absorbing(c, o.ty) || o.val == V_DEFER {
                gen_bind(c, g, i, V_DEFER)
                return true
            }
            if o.ty == T_TYPE {
                // a type value of compile-time-only code (ct.only.body)
                if known(o.val) {
                    gen_bind(c, g, i, o.val)
                    return true
                }
                if c.md.ibody && fold_needed(c, arg, false) { return false }
                if needs_ct(c, arg) {
                    // it refers to no run-time local: evaluated at compile
                    // time (generic.arg.eval)
                    v, okv := type_arg_eval(c, arg)
                    if !okv { return false }
                    gen_bind(c, g, i, v)
                    return true
                }
                err_at(c, 486, arg, "an argument for a $ parameter must be known at compile time")
                return false
            }
            err_at(c, 450, arg, "a type is expected for this $ parameter")
            return false
        }
        if absorbing(c, o.x) || types.get(&c.tt, o.x).flags & types.F_BAD != 0 {
            // an erroneous type (its error is reported where it is
            // defined): the instantiation is not made (diag.report.cascade)
            gen_bind(c, g, i, V_DEFER)
            return true
        }
        gen_bind(c, g, i, type_val(c, o.x))
        return true
    }
    if absorbing(c, pt) {
        o := expr(c, arg, 0)
        if o.mode == .err { return false }
        gen_bind(c, g, i, V_DEFER)
        return true
    }
    o := expr_to(c, arg, pt)
    if o.mode == .err { return false }
    v, okv := ct_value(c, o, arg, "an argument for a $ parameter must be known at compile time")
    if !okv { return false }
    if v > V_DEFER && c.vals.items[v].ty != pt {
        x := c.vals.items[v]
        x.ty = pt
        v = new_val(c, x)
    }
    _ = gf
    gen_bind(c, g, i, v)
    return true
}

// The compile-time evaluation of the type argument arg (generic.arg.eval):
// (the type value, true), or false after an error. A trap is E0486 at the
// argument, unless it is a dependent trap of an instantiation (ct.trap.dep).
type_arg_eval :: fn(c: *Checker, arg: u32) -> (u32, bool) {
    if dep(c, arg) {
        v, okv := ct_eval_expr(c, arg, T_TYPE, first_tok(c, arg))
        if okv { c.a_val[arg] = v }
        return v, okv
    }
    ib := cap_begin(c, false)
    v, okv := ct_eval_expr(c, arg, T_TYPE, first_tok(c, arg))
    cp := cap_end(c, ib)
    if cp.set {
        b := str.builder(c.ma)
        _ = str.append(&b, "an argument for a $ parameter must be known at compile time, and evaluating it traps:\n  ")
        r := cp.rep
        _ = str.append(&b, ir.report_kind(r.kind))
        _ = str.append(&b, ": ")
        _ = str.append(&b, r.msg)
        err_at(c, 486, arg, str.finish(&b))
        return 0, false
    }
    if okv { c.a_val[arg] = v }
    return v, okv
}

// ---- instantiation ---------------------------------------------------------------------------

// A use of an instantiation whose error is reported in its own unit: the
// enclosing body is erroneous, and is never lowered (as sym_opnd does);
// returns 0.
err_use :: fn(c: *Checker) -> u32 {
    if c.fc.fn_ >= 0 { c.fns.items[c.fc.fn_].flags |= F_ERRUSE }
    return 0
}

// The instantiation of generic fi for the bindings of g (created on first
// use), or 0 after an error (reported at call n of the current file).
instantiate :: fn(c: *Checker, fi: int, g: *GenCtx, n: u32) -> u32 {
    gf := c.fns.items[fi]
    // an erroneous generic: its calls report nothing further (generic.def.check)
    if gf.def == DEF_BAD { return err_use(c) }
    ii := gf.insts
    while ii != 0 {
        inn := c.insts.items[ii]
        same := true
        for k in 0..inn.nargs {
            if !same_ct_val(c, c.iargs.items[cast(int, inn.args) + 2 * k + 1], g.vals.items[k]) {
                same = false
                break
            }
        }
        if same {
            note_use(c, ii)
            if inn.state == IS_SIG {
                err(c, 812, first_tok(c, n), "the instantiation is needed while its own signature is evaluated")
                return 0
            }
            if inn.state == IS_BAD && !inn.sigtrap.set { return err_use(c) }
            if inn.req_bad || inn.state == IS_BAD {
                invalid_call(c, ii, n)
                return 0
            }
            inst_call(c, ii, n)
            return ii
        }
        ii = inn.next
    }
    depth := 1
    if c.cur_inst > 0 { depth = c.insts.items[c.cur_inst].depth + 1 }
    if depth > MAX_INST_DEPTH {
        err(c, 890, first_tok(c, n), "too deeply nested generic instantiations")   // limit.inst.depth
        return 0
    }
    // a new instantiation
    ii = new_inst(c, fi, g, Inst.{ state = IS_SIG, depth = depth, next = gf.insts, site_file = c.file,
        site_tok = first_tok(c, n), parent = c.cur_inst })
    nf := c.insts.items[ii].fn_
    note_use(c, ii)
    c.fns.items[fi].insts = ii
    // the signature and the compile-time requires clauses, in the generic
    // context; a trapping evaluation there makes the instantiation invalid,
    // and the calls report it (ct.trap.fail)
    // (generic.inst.order: the clauses before the result types)
    // (in the instantiation's own annotation set: another instantiation's
    // annotations of the clauses and signature are not its own)
    sv := gen_enter(c, g)
    did := inst_enter(c, ii)
    c.cur_inst = cast(int, ii)
    ib := cap_begin(c, true)
    req := ct_requires(c, fi)
    ty: u32 = T_ERR
    rty: u32 = T_ERR
    if req && !c.cap.set { ty, rty = inst_signature(c, fi) }
    cp := cap_end(c, ib)
    if did { inst_leave(c, ii) }
    gen_leave(c, g, sv)
    if cp.set {
        c.insts.items[ii].sigtrap = cp
        c.insts.items[ii].state = IS_BAD
        c.insts.items[ii].fail = 1
        invalid_call(c, ii, n)
        return 0
    }
    if !req {
        c.insts.items[ii].state = IS_READY
        c.insts.items[ii].req_bad = true
        c.insts.items[ii].fail = 1
        invalid_call(c, ii, n)
        return 0
    }
    if ty == T_ERR {
        c.insts.items[ii].state = IS_BAD
        return err_use(c)
    }
    c.fns.items[nf].ty = ty
    c.fns.items[nf].rty = rty
    c.insts.items[ii].state = IS_READY
    if gf.flags & F_TYPEFN != 0 {
        ib2 := cap_begin(c, true)
        okt := run_typefn(c, ii, n)
        cp2 := cap_end(c, ib2)
        if cp2.set {
            c.insts.items[ii].sigtrap = cp2
            c.insts.items[ii].fail = 1
            c.insts.items[ii].state = IS_BAD
            invalid_call(c, ii, n)
            return 0
        }
        if !okt {
            c.insts.items[ii].state = IS_BAD
            return err_use(c)
        }
        inst_call(c, ii, n)
        return ii
    }
    queue_body(c, nf)
    inst_call(c, ii, n)
    return ii
}

// A new instantiation of generic fi for the bindings of g, with the other
// fields of t: its function, its bindings and its annotation set (it is
// not in the generic's list yet).
new_inst :: fn(c: *Checker, fi: int, g: *GenCtx, t: Inst) -> u32 {
    gf := c.fns.items[fi]
    nf := c.fns.n
    vec.push(&c.fns, c.a, Func.{ sym = gf.sym, file = gf.file, node = gf.node, module = gf.module, outer = gf.outer,
        unit = c.unit, flags = F_INST | (gf.flags & (F_TYPEFN | F_DEFCODE)), lo = gf.lo })
    inn := t
    inn.gen = fi
    inn.fn_ = nf
    inn.args = cast(u32, c.iargs.n)
    inn.nargs = g.names.n
    inn.lo = gf.lo
    inn.hi = gf.node
    inn.file = gf.file
    for k in 0..g.names.n {
        vec.push(&c.iargs, c.a, g.names.items[k])
        vec.push(&c.iargs, c.a, g.vals.items[k])
    }
    vec.push(&c.insts, c.a, inn)
    ii := cast(u32, c.insts.n - 1)
    new_ann_set(c, ii)
    c.fns.items[nf].inst = ii
    c.fns.items[nf].ictx = ii
    return ii
}

// A call n (current file) of invalid instantiation ii: in the code of an
// instantiation, and depending on its compile-time parameters, a trap
// statement (ct.trap.dep); otherwise the error at the call (ct.trap.fail):
// E0607 for a violated clause, E0901 for a trapping evaluation.
invalid_call :: fn(c: *Checker, ii: u32, n: u32) {
    inn := c.insts.items[ii]
    dep_ := call_dep(c, inn.gen, n)
    // in the signature or compile-time clause of an instantiation, the
    // failure makes it invalid in turn (ct.trap.fail)
    sig := !dep_ && c.md.capture > 0 && c.md.gen_sig > 0
    cp := inn.sigtrap
    t := first_tok(c, n)        // a clause's report is called from the call; an evaluation's from its statement
    if !cp.set {
        cp = Captured.{ set = true, code = 607, text = "the compile-time arguments violate a requires clause of the generic",
            rep = clause_report(c, ii) }
    } else if dep_ {
        t = first_tok(c, c.fc.tstmt)
    }
    if dep_ || sig { cp.rep = called_from_stmt(c, cp.rep, t) }
    if dep_ {
        i := new_trap(c, .invalid, n, cp.code, cp.text)
        c.traps.items[cast(int, i)].callee = ii
        c.traps.items[cast(int, i)].rep = cp.rep
    } else if sig {
        c.cap = cp
    } else {
        err(c, cp.code, first_tok(c, n), cp.text)
    }
}

// A call n (current file) of valid instantiation ii: a boundary call, or a
// dependent call that may turn out doomed (ct.trap.fail).
inst_call :: fn(c: *Checker, ii: u32, n: u32) {
    if c.md.dead > 0 || c.insts.items[ii].fn_ < 0 || c.cur_inst > 0 && !c.md.ibody { return }
    if call_dep(c, c.insts.items[ii].gen, n) {
        i := new_trap(c, .call, n, 0, "")
        c.traps.items[cast(int, i)].callee = ii
        return
    }
    if c.md.gen_sig > 0 { return }
    vec.push(&c.bcalls, c.a, BCall.{ inst = ii, unit = c.unit, file = c.file, tok = first_tok(c, n), node = n, ann = cur_inst(c),
        evald = c.md.ct_ctx > 0 || c.fc.ct })
}

// trap.report.clause for a call of instantiation ii, whose clause
// bad_clause is violated.
clause_report :: fn(c: *Checker, ii: u32) -> TrapReport {
    inn := c.insts.items[ii]
    gf := c.fns.items[inn.gen]
    fl := &c.prog.files.items[gf.file]
    ft := ast.first_token(&fl.parsed.tree, inn.bad_clause)
    return TrapReport.{ kind = .requires_, msg = "precondition failed", file = gf.file,
        off = cast(int, fl.lexed.toks.items[ft].pos), func = fn_display(c, inn.fn_), cond = expr_text(c, gf.file, ft) }
}

// Records where instantiation ii is needed (every use, not only the first:
// lower.number_types numbers the types of the instantiations the program
// reaches before those only the runtime reaches).
note_use :: fn(c: *Checker, ii: u32) {
    if c.cur_inst > 0 {
        n := c.inst_uses.n
        if n > 0 && c.inst_uses.items[n - 1].from == cast(u32, c.cur_inst) && c.inst_uses.items[n - 1].to == ii { return }
        vec.push(&c.inst_uses, c.a, InstUse.{ from = cast(u32, c.cur_inst), to = ii })
    } else if !load.in_runtime(c.prog, c.prog.files.items[c.file].module) {
        c.insts.items[ii].prog = true
    }
}

// The full and the runtime (without $ parameters) signature of an
// instantiation of generic fi, in its generic context; T_ERR after an
// error.
inst_signature :: fn(c: *Checker, fi: int) -> (u32, u32) {
    fe := node(c, c.fns.items[fi].node)
    np := ast.list_len(c.t, fe.a)
    nr := ast.list_len(c.t, fe.b)
    sig := vec.make(u32, c.a, np + nr + 2)
    defer vec.free_slice(c.a, sig)
    rsig := vec.make(u32, c.a, np + nr + 2)
    defer vec.free_slice(c.a, rsig)
    sig[0] = cast(u32, np)
    sig[np + 1] = cast(u32, nr)
    variadic := false
    k := 0
    for i in 0..np {
        pn := node(c, ast.list_at(c.t, fe.a, i))
        t := type_expr(c, pn.a)
        if t == T_ERR { return T_ERR, T_ERR }
        if pn.flags & ast.VARIADIC != 0 {
            variadic = true
            if !absorbing(c, t) { t = types.slice(&c.tt, t) }
        }
        sig[1 + i] = t
        if pn.flags & ast.DOLLAR == 0 {
            rsig[1 + k] = t
            k += 1
        }
    }
    d: u32 = 0
    for i in 0..nr {
        r := ast.list_at(c.t, fe.b, i)
        if node(c, r).kind == .result { r = node(c, r).a }
        t: u32 = 0
        if i == nr - 1 {
            t, d = last_result(c, r)
        } else {
            t = type_expr(c, r)
        }
        if t == T_ERR { return T_ERR, T_ERR }
        sig[np + 2 + i] = t
    }
    rsig[0] = cast(u32, k)
    rsig[k + 1] = cast(u32, nr)
    for i in 0..nr { rsig[k + 2 + i] = sig[np + 2 + i] }
    uns := fe.flags & ast.UNSAFE != 0
    return types.func_d(&c.tt, sig, uns, variadic, d), types.func_d(&c.tt, rsig[..k + nr + 2], uns, variadic, d)
}

// fn.requires.ct_params: the requires clauses of generic fi that mention
// no runtime parameter, evaluated in the generic context; false if one is
// false.
ct_requires :: fn(c: *Checker, fi: int) -> bool {
    fe := node(c, c.fns.items[fi].node)
    for k in ast.list_items(c.t, c.t.extra.items[fe.c]) {
        kn := node(c, k)
        if !ct_clause(c, fe, kn) { continue }
        if c.cap.set { return true }    // an earlier clause trapped (the caller reports it)
        c.fc.pure_mode += 1
        c.md.ct_ctx += 1               // a compile-time position (ct.where.positions)
        o := rvalue(c, expr(c, kn.a, T_BOOL), kn.a)
        c.md.ct_ctx -= 1
        c.fc.pure_mode -= 1
        if o.mode == .err || absorbing(c, o.ty) || o.ty != T_BOOL { continue }
        v, okv := ct_value(c, o, kn.a, "a compile-time requires clause must be known at compile time")
        if !okv || v <= V_DEFER { continue }
        if c.vals.items[v].bits == 0 {
            c.insts.items[c.cur_inst].bad_clause = kn.a
            return false
        }
    }
    return true
}

// Is contract kn of generic fn_expr fe a compile-time clause: a requires
// clause, not audit (fn.requires.ct_audit), that mentions no runtime
// parameter (fn.requires.ct_params)?
ct_clause :: fn(c: *Checker, fe: ast.Node, kn: ast.Node) -> bool {
    if kn.flags & (ast.ENSURES | ast.AUDIT) != 0 { return false }
    rt: vec.Vec(u32)
    defer vec.free(&rt, c.a)
    for prm in ast.list_items(c.t, fe.a) {
        pn := node(c, prm)
        if pn.flags & ast.DOLLAR == 0 { vec.push(&rt, c.a, tok_name(c, pn.tok)) }
    }
    return !uses_names(c, kn.a, vec.view(&rt))
}

// Does expression n refer to one of the names (identifiers only)?
uses_names :: fn(c: *Checker, n: u32, names: []u32) -> bool {
    if n == 0 { return false }
    nd := node(c, n)
    switch nd.kind {
    case .ident:
        nm := tok_name(c, nd.tok)
        for x in names {
            if x == nm { return true }
        }
        return false
    case .paren, .unary, .select, .deref, .field_init, .spread, .run, .ptr_type, .opt_type, .slice_type,
         .distinct_type:
        return uses_names(c, nd.a, names)
    case .binary, .index, .array_type:
        return uses_names(c, nd.a, names) || uses_names(c, nd.b, names)
    case .slice_expr:
        return uses_names(c, nd.a, names) || uses_names(c, nd.b, names) || uses_names(c, nd.c, names)
    case .call:
        if uses_names(c, nd.a, names) { return true }
        for x in ast.list_items(c.t, nd.b) {
            if uses_names(c, x, names) { return true }
        }
        return false
    case .composite:
        if uses_names(c, nd.a, names) { return true }
        for x in ast.list_items(c.t, nd.b) {
            if uses_names(c, x, names) { return true }
        }
        return false
    else:
        return false
    }
}

// Checks the body of instantiation function fi (a job, or on demand).
check_inst_body :: fn(c: *Checker, fi: int) {
    f := c.fns.items[fi]
    if f.flags & (F_DONE | F_BUSY) != 0 { return }
    ii := f.inst
    inn := c.insts.items[ii]
    if inn.state != IS_READY { return }
    gen := inn.gen
    def := inn.def      // a definition check's pseudo-instance (defchk.w)
    if !def {
        // the code of a definition check is never run; the definition
        // check comes first (generic.def.check), and the body of an
        // erroneous generic is not checked (nor is its instantiation lowered)
        if f.flags & F_DEFCODE != 0 { return }
        def_check(c, gen)
        // (the check may have needed this body: recursion)
        if c.fns.items[gen].def == DEF_BAD || c.fns.items[fi].flags & (F_DONE | F_BUSY) != 0 { return }
    }
    c.fns.items[fi].flags |= F_BUSY
    c.fns.items[fi].ebase = c.evals.n
    sv := enter(c, f.file, new_unit(c, f.file), f.module)
    c.fns.items[fi].unit = c.unit
    c.units.items[c.unit].node = f.node
    if c.fns.items[gen].flags & F_LOCALGEN != 0 { c.encl = gen }
    c.cur_inst = cast(int, ii)
    did := inst_enter(c, ii)
    // the inferred names (the $ parameters are declared by fn_body)
    fe := node(c, f.node)
    for k in 0..inn.nargs {
        nm := c.iargs.items[cast(int, inn.args) + 2 * k]
        v := c.iargs.items[cast(int, inn.args) + 2 * k + 1]
        is_param := false
        for prm in ast.list_items(c.t, fe.a) {
            pn := node(c, prm)
            if pn.flags & ast.DOLLAR != 0 && tok_name(c, pn.tok) == nm { is_param = true }
        }
        if is_param { continue }
        t := T_TYPE
        if v > V_DEFER && c.vals.items[v].kind != .type_ { t = c.vals.items[v].ty }
        if def { t = dc_name_type(c, gen, nm) }
        s := new_sym(c, Sym.{ kind = .const_, state = 2, name = nm, file = f.file, module = f.module, ty = t, val = v,
            flags = S_LOCAL | S_DEP })
        if def { dc_set(c, s, dc_bit(c, nm)) }
        vec.push(&c.locals, c.a, Local.{ name = nm, sym = s })
    }
    // a definition check checks every statement, as in a non-generic body
    c.md.ibody = !def
    fn_body(c, fi)
    if did { inst_leave(c, ii) }
    c.fns.items[fi].flags &= ~F_BUSY
    restore(c, sv)
}

// The binding of name in instantiation ii (0: none).
inst_binding :: fn(c: *Checker, ii: u32, name: u32) -> u32 {
    inn := c.insts.items[ii]
    for k in 0..inn.nargs {
        if c.iargs.items[cast(int, inn.args) + 2 * k] == name { return c.iargs.items[cast(int, inn.args) + 2 * k + 1] }
    }
    return 0
}

// A type-function instantiation: its body is checked now and executed
// (§12.3); the resulting type, if the instantiation made it, gets the
// instantiation's canonical name (type.name.canonical).
run_typefn :: fn(c: *Checker, ii: u32, n: u32) -> bool {
    nf := c.insts.items[ii].fn_
    t0 := c.tt.types.n
    check_inst_body(c, nf)
    if c.fns.items[nf].flags & F_DONE == 0 { return false }
    v, okv := ct_call(c, nf, []u32.{}, T_TYPE, first_tok(c, n), false)
    if !okv { return false }
    t := cast(u32, c.vals.items[v].bits)
    c.insts.items[ii].result = t
    k := types.kind(&c.tt, t)
    if cast(int, t) >= t0 && (k == .struct_t || k == .enum_t || k == .union_t || k == .distinct_t) {
        while c.type_inst.n <= cast(int, t) { vec.push(&c.type_inst, c.a, 0) }
        if c.type_inst.items[cast(int, t)] == 0 {
            c.type_inst.items[cast(int, t)] = ii
            b := str.builder(c.ma)
            _ = str.append(&b, fn_display(c, c.insts.items[ii].gen))
            write_inst_args(c, ii, &b)
            types.get(&c.tt, t).name = str.finish(&b)
        }
    }
    return true
}

// ---- names (fn.name.display, type.name.canonical) -----------------------------------------------

// "(A1, A2, …)": the compile-time arguments of instantiation ii.
pub write_inst_args :: fn(c: *Checker, ii: u32, b: *str.Builder) {
    inn := c.insts.items[ii]
    _ = str.append(b, "(")
    for k in 0..inn.nargs {
        if k > 0 { _ = str.append(b, ", ") }
        write_ct_val(c, c.iargs.items[cast(int, inn.args) + 2 * k + 1], b)
    }
    _ = str.append(b, ")")
}

// A compile-time argument as in type.name.canonical: types by canonical
// name, integers in decimal, bool as true/false, strings as a quoted
// literal, enum values as Type.member (SPEC-GAPS G30 for the others).
// The canonical text of compile-time value v (type.name.ct_value).
pub ct_text :: fn(c: *Checker, v: u32) -> string {
    b := str.builder(c.ma)
    write_ct_val(c, v, &b)
    return str.finish(&b)
}

write_ct_val :: fn(c: *Checker, v: u32, b: *str.Builder) {
    if v <= V_DEFER {
        _ = str.append(b, "?")
        return
    }
    x := c.vals.items[v]
    switch x.kind {
    case .type_:
        types.write_name(&c.tt, cast(u32, x.bits), b)
    case .int_:
        t := x.ty
        switch bkind(c, t) {
        case .boolean:
            if x.bits != 0 { _ = str.append(b, "true") } else { _ = str.append(b, "false") }
        case .enum_t:
            types.write_name(&c.tt, t, b)
            bt := types.base(&c.tt, t)
            for i in 0..types.count(&c.tt, bt) {
                mb := types.member(&c.tt, bt, i)
                if mb.value == x.bits {
                    _ = str.append(b, ".")
                    _ = str.append(b, name_str(c, mb.name))
                    break
                }
            }
        case .rune:
            _ = str.append(b, "'")
            r := truncate(u32, x.bits)
            if r < 0x80 {
                syn.write_quoted_byte(b, truncate(u8, r), '\'')
            } else {
                _ = str.append_rune(b, cast(rune, r))
            }
            _ = str.append(b, "'")
        else:
            if types.is_signed(&c.tt, t) { _ = str.append_int(b, bitcast(i64, x.bits)) } else { syn.write_u64(b, x.bits) }
        }
    case .float_:
        buf: [32]u8
        bits := 64
        if bkind(c, x.ty) == .f32 { bits = 32 }
        k := flt.format(bitcast(f64, x.bits), bits, buf[..])
        s, _ := str.from_bytes(c.ma, buf[..k])
        _ = str.append(b, s)
    case .str_:
        s := ""    // (strings are valid UTF-8)
        unsafe { s, _ = str.view_bytes(val_str(c, v)) }
        syn.write_quoted(b, s, '"')
    case .fn_:
        _ = str.append(b, fn_display(c, cast(int, x.bits)))
    case .err_:
        _ = str.append(b, error_text(c, cast(u32, x.bits), true))
    case .opt_none:
        _ = str.append(b, "none")
    case .opt_some:
        write_ct_val(c, x.a, b)
    case .union_:
        types.write_name(&c.tt, x.ty, b)
        _ = str.append(b, ".")
        _ = str.append(b, name_str(c, types.variant(&c.tt, types.base(&c.tt, x.ty), cast(int, x.bits)).name))
        if x.a != 0 {
            _ = str.append(b, "(")
            write_ct_val(c, x.a, b)
            _ = str.append(b, ")")
        }
    case .agg:
        types.write_name(&c.tt, x.ty, b)
        _ = str.append(b, ".{")
        bt := types.base(&c.tt, x.ty)
        is_struct := types.kind(&c.tt, bt) == .struct_t
        n := cast(int, x.b)
        if n == 0 {
            // the aggregate zero (zero_val): every element zero
            if is_struct { n = types.count(&c.tt, bt) } else if types.kind(&c.tt, bt) == .array { n = cast(int, types.get(&c.tt, bt).len) }
        }
        for i in 0..n {
            if i > 0 { _ = str.append(b, ", ") }
            et: u32 = 0
            if is_struct {
                fd := types.field(&c.tt, bt, i)
                _ = str.append(b, name_str(c, fd.name))
                _ = str.append(b, " = ")
                et = fd.ty
            } else {
                et = types.get(&c.tt, bt).elem
            }
            if x.b == 0 { write_ct_val(c, zero_val(c, et), b) } else { write_ct_val(c, c.velems.items[cast(int, x.a) + i], b) }
        }
        _ = str.append(b, "}")
    else:
        _ = str.append(b, "?")
    }
}

// generic.body.per_inst: msg followed by the instantiation chain of the
// current context, "in NAME, instantiated at FILE:LINE:COL" per level.
inst_chain :: fn(c: *Checker, msg: string) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, msg)
    ii := c.cur_inst
    k := 0
    while ii > 0 && k < 10 {
        inn := c.insts.items[ii]
        if inn.fn_ < 0 { break }
        if inn.def {
            ii = 0      // (a definition check's errors have no chain, generic.def.check)
            break
        }
        _ = str.append(&b, "\n  in ")
        _ = str.append(&b, fn_display(c, inn.fn_))
        _ = str.append(&b, ", instantiated at ")
        write_pos(c, inn.site_file, inn.site_tok, &b)
        ii = inn.parent
        k += 1
    }
    if ii > 0 { _ = str.append(&b, "\n  ...") }
    return str.finish(&b)
}

// Is checker function fi compile-time-only (ct.only.fn, known after
// checking)?  Such functions are lowered only into the compile-time
// module (ct.only.lowered).
pub ct_only :: fn(c: *Checker, fi: int) -> bool { return c.fns.items[fi].flags & F_CTONLY != 0 }

// ---- dependence on compile-time parameters (ct.dep.param) --------------------------------------

// ct.dep.param: does expression n (current file) of the instantiation
// being checked depend on its compile-time parameters? Names decide: a
// compile-time parameter or inferred name, or a local whose declaration
// depends on them (S_DEP, set by set_dep when it is declared). Nothing in
// statically unreachable code does.
dep :: fn(c: *Checker, n: u32) -> bool {
    if !c.md.ibody || c.cur_inst <= 0 || c.md.dead > 0 { return false }
    return dep_node(c, n)
}

dep_node :: fn(c: *Checker, n: u32) -> bool {
    if n == 0 { return false }
    nd := node(c, n)
    switch nd.kind {
    case .ident:
        // every local of an instantiation's check has the flag from its
        // declaration (set_dep); other symbols do not depend
        s := c.a_sym[n]
        if s == 0 { return false }
        sy := c.syms.items[s]
        return sy.flags & S_LOCAL != 0 && sy.file == c.file && sy.flags & S_DEP != 0
    case .fn_expr, .quote: return false
    case .insert, .macro_call:
        e := expansion(c, c.file, n, cur_inst(c))
        if e == 0 { return true }
        return dep_node(c, e)
    else:
    }
    k := ast.kids(c.t, n)
    while x := ast.next_kid(c.t, &k) {
        if dep_node(c, x) { return true }
    }
    return false
}

// Records whether local s depends on the compile-time parameters, from the
// nodes its declaration takes its type and value from (0: none).
set_dep :: fn(c: *Checker, s: u32, a: u32, b: u32) {
    if s != 0 && dc_active(c) { dc_set(c, s, dc_decl_mask(c, a, b)) }
    if !c.md.ibody || c.cur_inst <= 0 || s == 0 { return }
    if dep_node(c, a) || dep_node(c, b) { c.syms.items[s].flags |= S_DEP }
}

// Does call n (current file) of generic fi depend on the caller's
// compile-time parameters: through an argument for a `$` parameter, or for
// a parameter whose type is a pattern (ct.dep.param)? A macro invocation
// depends through any argument.
call_dep :: fn(c: *Checker, fi: int, n: u32) -> bool {
    if !c.md.ibody || c.cur_inst <= 0 || c.md.dead > 0 { return false }
    nd := node(c, n)
    if nd.kind != .call { return dep_node(c, n) }
    gf := c.fns.items[fi]
    gt := &c.prog.files.items[gf.file].parsed.tree
    fe := gt.nodes.items[gf.node]
    np := ast.list_len(gt, fe.a)
    for i in 0..ast.list_len(c.t, nd.b) {
        if np == 0 { break }
        pi := i
        if pi >= np { pi = np - 1 }
        pn := gt.nodes.items[ast.list_at(gt, fe.a, pi)]
        if (pn.flags & ast.DOLLAR != 0 || pattern_in(gt, pn.a)) && dep_node(c, ast.list_at(c.t, nd.b, i)) { return true }
    }
    return false
}

// Does the type expression n of tree t contain a `$` (a pattern)?
pattern_in :: fn(t: *ast.Ast, n: u32) -> bool {
    if n == 0 { return false }
    if t.nodes.items[n].kind == .dollar { return true }
    k := ast.kids(t, n)
    while x := ast.next_kid(t, &k) {
        if pattern_in(t, x) { return true }
    }
    return false
}

// Does (type) expression n mention a generic name of the instantiation?
pub mentions_inst_names :: fn(c: *Checker, n: u32) -> bool {
    if n == 0 { return false }
    nd := node(c, n)
    if nd.kind == .ident { return inst_binding(c, cast(u32, c.cur_inst), tok_name(c, nd.tok)) != 0 }
    if nd.kind == .dollar { return true }
    k := ast.kids(c.t, n)
    while x := ast.next_kid(c.t, &k) {
        if mentions_inst_names(c, x) { return true }
    }
    return false
}
