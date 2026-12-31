// lower/lcode.w: code values (spec §24), in the compile-time module only
// (code is compile-time-only): quotes and the std/ast functions are
// ir.Intrin.code operations on the checker's code store (syn), and the
// thunks of macro invocations.

// A quote: the operation syn.QUOTE on (file, quote node, the values of
// its unquote operands in source order).
quote :: fn(l: *Lowerer, n: u32) -> u32 {
    if !l.ct { panic("lower: internal error (quote)") }
    uq: vec.Vec(u32)
    defer vec.free(&uq, l.a)
    syn.unquotes(syn.file_tree(l.c.prog, l.file), n, l.a, &uq)
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    vec.push(&regs, l.a, kint(l, T_INT, cast(u64, l.file)))
    vec.push(&regs, l.a, kint(l, T_INT, cast(u64, n)))
    i := 0
    while i < uq.n {
        vec.push(&regs, l.a, expr(l, node(l, uq.items[i]).a))
        i += 2
    }
    d := new_reg(l, types.T_CODE)
    emit(l, Ins.{ op = .intrin, dst = one(l, d), a = cast(u32, ir.Intrin.code), b = ir.list(l.m, vec.view(&regs)),
        c = syn.QUOTE, site = site(l, .call, first_tok(l, n), 0) })
    return d
}

// The operation (syn.OPS, syn.LINT_OPS) that is the body of function cfn,
// a function of std/ast or std/lint that the compiler implements, or 0.
code_op :: fn(l: *Lowerer, cfn: int) -> u32 {
    if cfn < 0 { return 0 }
    cf := l.c.fns.items[cfn]
    if cf.sym == 0 { return 0 }
    mp := modpath(l, cf.module)
    if mp == "std/ast" { return syn.op_of(sym_name(l, cf.sym)) }
    if mp == "std/lint" { return syn.lint_op_of(sym_name(l, cf.sym)) }
    return 0
}

// The body of such a function: the operation on its parameters, into its
// results.
code_body :: fn(l: *Lowerer, fu: ir.Func, op: u32) {
    if !l.ct { panic("lower: internal error (code_body)") }
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    cf := l.c.fns.items[fu.cfn]
    for i in 0..fu.nparams { vec.push(&regs, l.a, l.symreg.items[cast(int, cf.params) + i]) }
    emit(l, Ins.{ op = .intrin, dst = ir.list(l.m, vec.view(&l.res)), a = cast(u32, ir.Intrin.code),
        b = ir.list(l.m, vec.view(&regs)), c = op, site = site(l, .call, l.stmt_tok, 0) })
    to_epilogue(l)
}

// A call of the generic ast.value(v): the operation on the typed argument
// (the operation reads the argument's type from the IR).
value_call :: fn(l: *Lowerer, n: u32, nd: ast.Node) -> u32 {
    if !l.ct { panic("lower: internal error (value_call)") }
    rl := one(l, new_reg(l, types.T_CODE))
    emit(l, Ins.{ op = .intrin, dst = rl, a = cast(u32, ir.Intrin.code), b = one(l, expr(l, list_at(l, nd.b, 0))),
        c = syn.OP_VALUE, site = site(l, .call, first_tok(l, n), 0) })
    return rl
}

// A call of a tag query ast.type_tag(t, Tag), field_tag(t, i, Tag) …
// (which 0 … 3), or lint.tag(v, d, Tag) (which 4: the tag of the
// declaration d): the operation on (t or d, i, which) into a ?Tag.
tag_call :: fn(l: *Lowerer, n: u32, nd: ast.Node, which: int) -> u32 {
    if !l.ct { panic("lower: internal error (tag_call)") }
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    if which == 4 {
        _ = expr(l, list_at(l, nd.b, 0))      // the view: evaluated, not needed
        vec.push(&regs, l.a, expr(l, list_at(l, nd.b, 1)))
    } else {
        vec.push(&regs, l.a, expr(l, list_at(l, nd.b, 0)))
    }
    if which == 0 || which == 4 {
        vec.push(&regs, l.a, kint(l, T_INT, 0))
    } else {
        vec.push(&regs, l.a, expr_to(l, list_at(l, nd.b, 1), T_INT))
    }
    vec.push(&regs, l.a, kint(l, T_INT, cast(u64, which)))
    rl := one(l, new_reg(l, l.a_ty[n]))
    emit(l, Ins.{ op = .intrin, dst = rl, a = cast(u32, ir.Intrin.code), b = ir.list(l.m, vec.view(&regs)),
        c = syn.OP_TAG, site = site(l, .call, first_tok(l, n), 0) })
    return rl
}

// The slice (type st) of the elements of array value v (a `..code`
// argument of a macro).
val_slice :: fn(l: *Lowerer, v: u32, st: u32) -> u32 {
    x := l.c.vals.items[v]
    k := cast(int, x.b)
    if x.kind != .agg || k == 0 { return kzero(l, st) }
    et := elem(l, st)
    es := tsize(l, et)
    at := types.array(l.tt, et, cast(i64, k))
    bo := alloc_box(l, es * cast(i64, k), ir.align(l.tt, et))
    base := kframe(l, ptr_to(l, at), bo)
    for j in 0..k {
        r := const_to(l, l.c.velems.items[cast(int, x.a) + j], et)
        emit(l, Ins.{ op = .store, ty = et, a = base, b = cast(u32, cast(i64, j) * es), c = r })
    }
    d := new_reg(l, st)
    emit(l, Ins.{ op = .subslice, ty = st, dst = d, a = base, b = kint(l, T_INT, 0), c = kint(l, T_INT, cast(u64, k)) })
    return d
}

// After a call whose results are rl (the code, the Error and the detail
// of type d): the operation `fail` records a failure in the code store
// (macro.fail.report).
capture :: fn(l: *Lowerer, rl: u32, d: u32) {
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    vec.push(&regs, l.a, ir.list_at(l.m, rl, 1))
    vec.push(&regs, l.a, ir.list_at(l.m, rl, 2))
    is_failure: u64 = 0
    if types.get(l.tt, d).name == "std/ast.Failure" { is_failure = 1 }
    vec.push(&regs, l.a, kint(l, T_INT, is_failure))
    emit(l, Ins.{ op = .intrin, a = cast(u32, ir.Intrin.code), b = ir.list(l.m, vec.view(&regs)), c = syn.FAIL,
        site = site(l, .call, l.stmt_tok, 0) })
}

// A nullary IR function calling macro fi with the constant arguments
// args (one per parameter; a `..code` parameter's is an array) and
// returning its code, for invocation n of file file; a failure is recorded
// (capture).  The thunk is named `@P` after the invocation's path and its
// call is located at the invocation, so that a trap report's frames end
// with "called from the expansion of @P at …" (interp raise).
pub macro_thunk :: fn(l: *Lowerer, fi: int, args: []u32, file: int, n: u32) -> u32 {
    cf := l.c.fns.items[fi]
    tr := syn.file_tree(l.c.prog, file)
    b := str.builder(l.a)
    _ = str.append(&b, "@")
    path_text(l, tr, tr.t.nodes.items[n].a, &b)
    f := ir.new_func(l.m, ir.Func.{ cfn = -1, tst = -1, flags = ir.IRF_THUNK | ir.IRF_BUSY, name = str.finish(&b),
        file = file, nres = 1 })
    thunk_begin(l, f, file, types.T_CODE)
    l.stmt_tok = tr.t.nodes.items[n].tok
    ft := cf.ty
    if cf.flags & check.F_INST != 0 { ft = cf.rty }     // an instantiation: its runtime parameters
    np := types.nparams(l.tt, ft)
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    for i in 0..np {
        pt := types.param(l.tt, ft, i)
        if i == np - 1 && types.is_variadic(l.tt, ft) {
            vec.push(&regs, l.a, val_slice(l, args[i], pt))
        } else {
            vec.push(&regs, l.a, const_to(l, args[i], pt))
        }
    }
    g := func_of(l, fi)
    v := new_reg(l, types.T_CODE)
    start := l.scratch.n
    vec.push(&l.scratch, l.a, v)
    nr := types.nresults(l.tt, ft)
    fl: u8 = 0
    d: u32 = 0
    if nr == 2 {
        vec.push(&l.scratch, l.a, new_reg(l, types.T_ERROR))
        d = ldetail(l, ft)
        if has_slot(l, ft) {
            vec.push(&l.scratch, l.a, new_reg(l, d))
            fl = ir.IRI_DETAIL
        }
    }
    rl := ir.list(l.m, l.scratch.items[start..l.scratch.n])
    l.scratch.n = start
    emit(l, Ins.{ op = .call, flags = fl, ty = l.m.funcs.items[cast(int, g)].ty, dst = rl, a = g, b = ir.list(l.m, vec.view(&regs)),
        site = site(l, .call, l.stmt_tok, 0) })
    if nr == 2 {
        if fl == 0 {
            x := [3]u32.{ ir.list_at(l.m, rl, 0), ir.list_at(l.m, rl, 1), fresh_zero(l, d) }
            rl = ir.list(l.m, x[..])
        }
        capture(l, rl, d)
    }
    return thunk_end(l, f, v)
}

// Appends the text of invocation path p of tree tr (`a.b.c`) to b.
path_text :: fn(l: *Lowerer, tr: syn.Tr, p: u32, b: *str.Builder) {
    x := tr.t.nodes.items[p]
    if x.kind == .select {
        path_text(l, tr, x.a, b)
        _ = str.append(b, ".")
    }
    _ = str.append(b, intern_name(l, intern.base(l.c.names, tr.lx.toks.items[x.tok].aux)))
}

// A nullary IR function evaluating call n of file fi (an #insert operand
// with results (code, Error(D))) and returning its code; a failure is
// recorded (capture).
pub macro_expr_thunk :: fn(l: *Lowerer, fi: int, n: u32) -> u32 {
    f := ir.new_func(l.m, ir.Func.{ cfn = -1, tst = -1, flags = ir.IRF_THUNK | ir.IRF_BUSY, name = clone_str(l, "<compile time>"),
        file = fi, nres = 1 })
    thunk_begin(l, f, fi, types.T_CODE)
    l.stmt_tok = ast.first_token(l.t, n)
    k := unparen(l, n)
    rl := call_m(l, k, LC_DETAIL)
    ft := call_ftype(l, k)
    capture(l, rl, ldetail(l, ft))
    return thunk_end(l, f, ir.list_at(l.m, rl, 0))
}
