// check/stmt.w: function bodies and statements (spec §8, §9, §16, §23).

// Checks the body of function fi (in the current file and unit): its
// parameters, contracts and statements.
// The dependence flags (ct.dep.param) of a parameter or named result of
// function f with declared type ty: in an instantiation, it depends if its
// type mentions a generic name; in a function literal or local function of
// an instantiation's code, if its type depends on the instantiation.
param_dep :: fn(c: *Checker, f: Func, ty: u32) -> u16 {
    if !c.md.ibody { return 0 }
    if f.flags & F_INST != 0 && mentions_inst_names(c, ty) || f.flags & F_INST == 0 && dep(c, ty) { return S_DEP }
    return 0
}

fn_body :: fn(c: *Checker, fi: int) {
    f := c.fns.items[fi]
    fe := node(c, f.node)
    if f.ty == T_ERR || f.ty == 0 { return }
    outer := c.fc
    // a body is run-time code (or compile-time-only code, c.fc.ct), in no
    // type position or capture; it is in an instantiation's code, dead
    // code, or under a pending selection, if its declaration is
    md := c.md
    c.md = CkMode.{ ibody = md.ibody, dead = md.dead, psel = md.psel }
    c.fc = FnCtx.{ fn_ = fi, ty = f.ty, locals = c.locals.n, loops = c.loops.n, module = c.module }
    // a function literal in an instantiation's code is not executed by it
    // (ct.must.exec)
    if c.md.ibody && f.flags & F_INST == 0 { c.fc.cond = 1 }
    c.n_bodies += 1
    rty := f.ty
    if f.flags & F_INST != 0 { rty = f.rty }
    if f.flags & F_TYPEFN != 0 || sig_ct_only(c, rty) {
        c.fc.ct = true
        c.fns.items[fi].flags |= F_CTSIG
    }
    if fe.flags & ast.UNSAFE != 0 {
        c.fc.unsafe_lvl = 1
        c.fns.items[fi].flags |= F_IMPURE_L
    }
    known_sig := !absorbing(c, f.ty)
    if known_sig {
        c.fc.nres = types.nresults(&c.tt, f.ty)
        if c.fc.nres > 0 { c.fc.err_last = types.result(&c.tt, f.ty, c.fc.nres - 1) == T_ERROR }
    } else {
        c.fc.nres = -1
    }
    push_block(c)
    np := ast.list_len(c.t, fe.a)
    c.fns.items[fi].params = cast(u32, c.syms.n)
    for i in 0..np {
        prm := ast.list_at(c.t, fe.a, i)
        pn := node(c, prm)
        t := T_UNKNOWN
        if known_sig { t = types.param(&c.tt, f.ty, i) }
        s: u32 = 0
        if f.flags & F_INST != 0 && pn.flags & ast.DOLLAR != 0 {
            // a $ parameter of an instantiation is a constant: its binding
            v := inst_binding(c, f.inst, tok_name(c, pn.tok))
            if v > V_DEFER && c.vals.items[v].kind != .type_ { t = c.vals.items[v].ty }
            s = new_sym(c, Sym.{ kind = .const_, state = 2, name = tok_name(c, pn.tok), file = c.file, node = prm,
                tok = pn.tok, ty = t, val = v, module = c.module, flags = S_LOCAL | S_DEP })
        } else {
            s = new_sym(c, Sym.{ kind = .param, state = 2, name = tok_name(c, pn.tok), file = c.file, node = prm,
                tok = pn.tok, ty = t, module = c.module, flags = S_LOCAL | param_dep(c, f, pn.a) })
        }
        c.a_sym[prm] = s
        if dc_active(c) { dc_param(c, f, s, pn) }
        if in_this_block(c, tok_name(c, pn.tok)) != 0 { continue }
        _ = declare_local(c, s)
    }
    // named results (visible in ensures only)
    nr := ast.list_len(c.t, fe.b)
    rstart := c.syms.n
    if fe.flags & ast.RESULTS_NAMED != 0 {
        for i in 0..nr {
            r := ast.list_at(c.t, fe.b, i)
            rn := node(c, r)
            t := T_UNKNOWN
            if known_sig { t = types.result(&c.tt, f.ty, i) }
            rs := new_sym(c, Sym.{ kind = .result_, state = 2, name = tok_name(c, rn.tok), file = c.file, node = r,
                tok = rn.tok, ty = t, module = c.module, flags = S_LOCAL | param_dep(c, f, rn.a) })
            if dc_active(c) { dc_set(c, rs, pend_mask(c, rn.a)) }
        }
    }
    rend := c.syms.n
    contracts := c.t.extra.items[fe.c]
    body := c.t.extra.items[fe.c + 1]
    if body != 0 { c.fc.body = node(c, body).a }
    ens_traps: vec.Vec(int)     // the traps of ensures clauses: from, to
    defer vec.free(&ens_traps, c.a)
    for k in ast.list_items(c.t, contracts) {
        kn := node(c, k)
        ens := kn.flags & ast.ENSURES != 0
        mark := c.locals.n
        if ens {
            for s in rstart..rend { vec.push(&c.locals, c.a, Local.{ name = c.syms.items[s].name, sym = cast(u32, s) }) }
        }
        // the compile-time clauses of an instantiation held when it was
        // made (fn.requires.ct_params): compile-time positions, true
        ctc := f.flags & F_INST != 0 && ct_clause(c, fe, kn)
        if ctc { c.md.ct_ctx += 1 }
        c.fc.pure_mode += 1
        c.fc.in_ensures = ens
        au := kn.flags & ast.AUDIT != 0
        ok_k := Own.clause
        if au { ok_k = .audit_clause }
        cs := own_begin(c, kn.a, ok_k)
        t0 := c.traps.n
        o := rvalue(c, expr(c, kn.a, T_BOOL), kn.a)
        _ = own_end(c, kn.a, cs, ok_k)
        if ens {
            vec.push(&ens_traps, c.a, t0)
            vec.push(&ens_traps, c.a, c.traps.n)
        }
        c.fc.in_ensures = false
        c.fc.pure_mode -= 1
        if ctc {
            c.md.ct_ctx -= 1
            if o.mode != .err && o.val == 0 { c.a_val[kn.a] = c.v_true }
        }
        c.locals.n = mark
        if o.mode != .err && !absorbing(c, o.ty) && o.ty != T_BOOL {
            err_at(c, 601, kn.a, "a contract must be a bool")
        }
    }
    if body != 0 {
        term := check_block(c, body)
        if !term && c.fc.nres > 0 {
            err(c, 513, node(c, body).b, "the function can reach the end of its body without returning")
        }
    }
    // an ensures clause must execute only if a return does (ct.must.exec)
    if !c.fc.ret_must {
        i := 0
        while i < ens_traps.n {
            for t in ens_traps.items[i]..ens_traps.items[i + 1] {
                // (not the traps of instantiations checked during the clause)
                if c.traps.items[t].inst == cast(u32, c.cur_inst) { c.traps.items[t].must = false }
            }
            i += 2
        }
    }
    pop_block(c)
    c.fns.items[fi].flags |= F_DONE
    c.fc = outer
    c.md = md
}

// A block statement; returns whether it terminates (stmt.term.def).
check_block :: fn(c: *Checker, b: u32) -> bool {
    push_block(c)
    t := stmts(c, node(c, b).a)
    pop_block(c)
    return t
}

stmts :: fn(c: *Checker, l: u32) -> bool {
    // ct.must.exec: a statement that leaves counts for the rest of its block
    // and, through the statement containing the block, the blocks around it
    ex := c.fc.exited
    defer c.fc.exited = ex
    term := false
    pt := false
    dead := false
    prev: u32 = 0
    for s in ast.list_items(c.t, l) {
        if !dead && c.fc.sdead {
            // the rest of the block is statically unreachable (stmt.reach.static)
            dead = true
            add_mark(c, s, 0)
            if c.md.ibody {
                if prev == 0 { prev = first_node(c, s) - 1 }
                skip_reads(c, prev, ast.list_at(c.t, l, ast.list_len(c.t, l) - 1))
                break
            }
            c.md.dead += 1
            c.fc.sdead = false
        }
        c.fc.pterm = false
        term = stmt(c, s)
        if c.fc.pterm { pt = true }
        c.fc.pterm = false
        prev = s
    }
    // in a definition check, a statement that terminates for some binding
    // of a pending selection may end the block (dc_pend_sel)
    if pt { term = true }
    if dead {
        if !c.md.ibody { c.md.dead -= 1 }
        c.fc.sdead = true
    }
    // the end of the body returns
    if l == c.fc.body && !term && !c.fc.sdead && must_exec(c) { c.fc.ret_must = true }
    // in an instantiation, a block whose end is statically unreachable
    // cannot complete normally (no E0513 whatever follows)
    if c.md.ibody { return term || c.fc.sdead }
    return term
}

stmt :: fn(c: *Checker, s: u32) -> bool {
    sv := own_begin(c, s, .stmt)
    j := c.fc.jumped
    ex := c.fc.exited
    c.fc.jumped = false
    term := stmt_(c, s)
    term = stmt_end(c, s, sv, term)
    // ct.must.exec: after a statement that terminates, or contains return,
    // break, continue or else return, no site must execute; what nested
    // statements (else if, defer, a labelled loop) set does not count
    nd := node(c, s)
    if nd.kind == .return_stmt || nd.kind == .break_stmt || nd.kind == .continue_stmt ||
        nd.kind == .or_else && nd.flags & ast.RETURN != 0 {
        c.fc.jumped = true
    }
    c.fc.exited = ex || term || c.fc.jumped
    c.fc.jumped = j || c.fc.jumped
    return term
}

stmt_ :: fn(c: *Checker, s: u32) -> bool {
    nd := node(c, s)
    switch nd.kind {
    case .const_decl:
        local_const(c, s, nd)
        return false
    case .var_decl:
        var_decl(c, s, nd)
        return false
    case .define:
        define(c, s, nd, 0)
        return false
    case .assign:
        assign(c, s, nd, 0)
        return false
    case .or_else:
        inner := node(c, nd.a)
        if inner.kind == .define {
            define(c, nd.a, inner, s)
        } else if inner.kind == .assign {
            assign(c, nd.a, inner, s)
        } else {
            _ = else_values(c, inner.a, 0, c.scratch.items[..0], first_tok(c, inner.a), s)
        }
        return false
    case .op_assign:
        op_assign(c, s, nd)
        return false
    case .expr_stmt:
        return expr_stmt(c, nd)
    case .block:
        if nd.flags & ast.NOSCOPE != 0 { return stmts(c, nd.a) }
        return check_block(c, s)
    case .if_stmt:
        return if_stmt(c, nd)
    case .while_stmt:
        return loop_stmt(c, s, nd, 0, 0)
    case .for_stmt:
        return loop_stmt(c, s, nd, 0, 0)
    case .labeled:
        return labeled(c, nd)
    case .switch_stmt:
        return switch_stmt(c, s, nd)
    case .return_stmt:
        if must_exec(c) { c.fc.ret_must = true }
        return_stmt(c, nd)
        return true
    case .break_stmt, .continue_stmt:
        jump(c, nd)
        return false
    case .defer_stmt:
        c.fc.defers += 1
        c.fc.cond += 1
        _ = stmt(c, nd.a)
        c.fc.pterm = false
        c.fc.cond -= 1
        c.fc.defers -= 1
        c.fc.sdead = false
        return false
    case .unsafe_block:
        c.fc.unsafe_lvl += 1
        impure(c)
        t := check_block(c, nd.a)
        c.fc.unsafe_lvl -= 1
        return t
    case .assert_stmt:
        // an audit statement does not must execute
        if nd.flags & ast.AUDIT != 0 { c.fc.cond += 1 }
        assert_stmt(c, nd)
        if nd.flags & ast.AUDIT != 0 { c.fc.cond -= 1 }
        return false
    else:
        // parallel, #unchecked, #insert: [later], rejected before checking
        return false
    }
}

// ---- declarations -----------------------------------------------------------------

local_const :: fn(c: *Checker, s: u32, nd: ast.Node) {
    sy := new_sym(c, Sym.{ kind = .const_, state = 1, name = tok_name(c, nd.tok), file = c.file, node = s,
        tok = nd.tok, module = c.module, unit = c.unit, flags = S_LOCAL })
    c.a_sym[s] = sy
    if !declare_local(c, sy) {
        set_err(c, sy)
        c.syms.items[sy].state = 2
        return
    }
    vec.push(&c.resolving, c.a, sy)
    const_decl(c, sy, true)
    c.resolving.n -= 1
    set_dep(c, sy, nd.a, nd.b)      // (its nodes are checked now)
    c.syms.items[sy].state = 2
}

// A new block-scope variable of type t declared at name token tok.
new_var :: fn(c: *Checker, n: u32, tok: u32, t: u32) -> u32 {
    s := new_sym(c, Sym.{ kind = .var_, state = 2, name = tok_name(c, tok), file = c.file, node = n,
        tok = tok, ty = t, module = c.module, flags = S_LOCAL })
    if t == T_ERR { c.syms.items[s].flags |= S_ERR }
    return s
}

var_decl :: fn(c: *Checker, s: u32, nd: ast.Node) {
    t := type_expr(c, nd.a)
    if t != T_ERR && !runtime_ok(c, t, nd.a, false) { t = T_ERR }    // at the written type
    if t != T_ERR {
        if nd.b != 0 {
            o := expr_to(c, nd.b, t)
            if o.mode == .err { t = T_ERR }
        } else if !absorbing(c, t) && !lit_zeroable(c, t) {
            err_at(c, 330, nd.a, msg_type(c, "a variable without initialiser needs a zeroable type;", t, " is not"))
            t = T_ERR
        }
    }
    v := new_var(c, s, nd.tok, t)
    set_dep(c, v, nd.a, nd.b)
    c.a_sym[s] = v
    _ = declare_local(c, v)
}

// The values of a right-hand side list: one per value, or the results of
// a single multi-result call.  `want` is the number of left elements;
// `exp` gives the expected type of each (0: none).  Returns the types
// (in c.scratch from `start`), or false after an error.
rhs_values :: fn(c: *Checker, rl: u32, want: int, exp: []u32, first_left: u32) -> bool {
    nv := ast.list_len(c.t, rl)
    if nv == 1 && want > 1 {
        v := ast.list_at(c.t, rl, 0)
        o := expr_results(c, v, exp)
        if o.mode == .err { return false }
        if o.mode == .value && absorbing(c, o.ty) {
            for i in 0..want { vec.push(&c.scratch, c.a, T_UNKNOWN) }
            return true
        }
        // err.detail.bind: an error function's call supplies its results
        // and, with one more left element, its detail result
        d: u32 = 0
        if o.flags & O_CALL != 0 && (o.mode == .value || o.mode == .multi) { d = fn_detail(c, o.x) }
        if o.mode == .value && d != 0 && want == 2 {
            ts := [2]u32.{ o.ty, d }
            for i in 0..2 {
                if exp[i] != 0 && !absorbing(c, exp[i]) && !absorbing(c, ts[i]) && ts[i] != exp[i] {
                    err(c, 450, first_tok(c, v), msg_types(c, "a value of type", ts[i], " is not assignable to ", exp[i]))
                    return false
                }
                vec.push(&c.scratch, c.a, ts[i])
            }
            return true
        }
        if o.mode != .multi {
            if o.mode == .novalue {
                err(c, 463, first_tok(c, v), "the call has no result")
                return false
            }
            err(c, 526, first_left, "the number of values differs from the number of left elements")
            return false
        }
        nr := types.nresults(&c.tt, o.x)
        if nr != want && !(d != 0 && nr + 1 == want) {
            err(c, 526, first_left, "the number of values differs from the number of left elements")
            return false
        }
        for i in 0..want {
            rt := d
            if i < nr { rt = types.result(&c.tt, o.x, i) }
            if exp[i] != 0 && !absorbing(c, exp[i]) && !absorbing(c, rt) && rt != exp[i] {
                err(c, 450, first_tok(c, v), msg_types(c, "a value of type", rt, " is not assignable to ", exp[i]))
                return false
            }
            vec.push(&c.scratch, c.a, rt)
        }
        return true
    }
    if nv != want {
        err(c, 526, first_left, "the number of values differs from the number of left elements")
        return false
    }
    for i in 0..nv {
        v := ast.list_at(c.t, rl, i)
        o := expr(c, v, exp[i])
        if o.mode == .err { return false }
        if exp[i] != 0 {
            o = convert(c, o, v, exp[i])
            if o.mode == .err { return false }
            vec.push(&c.scratch, c.a, exp[i])
            continue
        }
        if o.mode == .type_ && !ct_ok(c) {
            err_at(c, 485, v, "a type cannot be the value of a variable")
            return false
        }
        o = rvalue(c, o, v)
        if o.mode != .err && !absorbing(c, o.ty) && !runtime_ok(c, o.ty, v, false) { return false }
        if o.mode == .err { return false }
        vec.push(&c.scratch, c.a, o.ty)
    }
    return true
}

// The call v whose results are stored in positions that expect the types
// exp (0: none), checked with those expected types for inference
// (generic.infer.expected).
expr_results :: fn(c: *Checker, v: u32, exp: []u32) -> Opnd {
    sn := c.exp_call
    sf := c.exp_file
    sr := c.exp_res
    c.exp_call = v
    c.exp_file = c.file
    c.exp_res = exp
    o := expr(c, v, 0)
    c.exp_call = sn
    c.exp_file = sf
    c.exp_res = sr
    return o
}

// `:=`; oe is its else clause (0: none).
define :: fn(c: *Checker, s: u32, nd: ast.Node, oe: u32) {
    nl := ast.list_len(c.t, nd.a)
    first_left := first_tok(c, ast.list_at(c.t, nd.a, 0))
    exp := vec.make(u32, c.a, nl)
    defer vec.free_slice(c.a, exp)
    existing := vec.make(u32, c.a, nl)
    defer vec.free_slice(c.a, existing)
    any_new := false
    for i in 0..nl {
        ln := node(c, ast.list_at(c.t, nd.a, i))
        name := tok_name(c, ln.tok)
        if name == c.n_blank { continue }
        dup := false
        for j in 0..i {
            if tok_name(c, node(c, ast.list_at(c.t, nd.a, j)).tok) == name { dup = true }
        }
        if dup {
            err(c, 304, ln.tok, msg_name(c, "", name, " appears twice on the left of ':='"))
            return
        }
        e := in_this_block(c, name)
        if e != 0 {
            sy := c.syms.items[e]
            if sy.kind != .var_ {
                err(c, 477, ln.tok, msg_name(c, "", name, " is not a variable"))
                return
            }
            existing[i] = e
            c.a_sym[ast.list_at(c.t, nd.a, i)] = e
            exp[i] = sy.ty
            if absorbing(c, sy.ty) { exp[i] = T_UNKNOWN }
            continue
        }
        // a name of an enclosing block of this function (stmt.define.enclosing)
        k := c.locals.n - 1
        while k >= c.fc.locals {
            if c.locals.items[k].name == name {
                err(c, 304, ln.tok, msg_name(c, "", name, " is already declared in this function"))
                return
            }
            k -= 1
        }
        any_new = true
    }
    if !any_new {
        err(c, 525, first_left, "':=' must declare at least one new variable")
        return
    }
    start := c.scratch.n
    ok_ := false
    if oe != 0 {
        ok_ = else_values(c, ast.list_at(c.t, nd.b, 0), nl, exp, first_left, oe)
    } else {
        ok_ = rhs_values(c, nd.b, nl, exp, first_left)
    }
    for i in 0..nl {
        ln := node(c, ast.list_at(c.t, nd.a, i))
        name := tok_name(c, ln.tok)
        if name == c.n_blank || existing[i] != 0 { continue }
        t := T_ERR
        if ok_ { t = c.scratch.items[start + i] }
        if t != T_ERR && !runtime_ok(c, t, ln.tok, true) { t = T_ERR }
        v := new_var(c, ast.list_at(c.t, nd.a, i), ln.tok, t)
        rv := ast.list_at(c.t, nd.b, 0)
        if ast.list_len(c.t, nd.b) == nl { rv = ast.list_at(c.t, nd.b, i) }
        set_dep(c, v, rv, 0)
        c.a_sym[ast.list_at(c.t, nd.a, i)] = v
        vec.push(&c.locals, c.a, Local.{ name = name, sym = v })
    }
    c.scratch.n = start
}

// The place at target node n of an assignment (E0477), not counted as a read.
target :: fn(c: *Checker, n: u32) -> Opnd {
    nd := node(c, n)
    o := Opnd.{}
    if nd.kind == .ident {
        if tok_name(c, nd.tok) == c.n_blank { return Opnd.{ mode = .value, ty = 0, flags = O_BLANK } }
        s := lookup(c, nd.tok)
        if s == 0 { return err_opnd() }
        c.a_sym[n] = s
        o = sym_opnd(c, s, nd.tok, false)
    } else {
        o = expr(c, n, 0)
    }
    if o.mode == .err { return o }
    if o.mode != .place {
        err_at(c, 477, n, "the target of an assignment must be a place")
        return err_opnd()
    }
    if o.flags & O_LOCAL == 0 { impure(c) }
    return o
}

// `=`; oe is its else clause (0: none).
assign :: fn(c: *Checker, s: u32, nd: ast.Node, oe: u32) {
    nl := ast.list_len(c.t, nd.a)
    first_left := first_tok(c, ast.list_at(c.t, nd.a, 0))
    exp := vec.make(u32, c.a, nl)
    defer vec.free_slice(c.a, exp)
    for i in 0..nl {
        o := target(c, ast.list_at(c.t, nd.a, i))
        if o.mode == .err { return }
        exp[i] = o.ty
        if o.flags & O_BLANK == 0 && (o.ty == 0 || absorbing(c, o.ty)) { exp[i] = T_UNKNOWN }
    }
    start := c.scratch.n
    if oe != 0 {
        _ = else_values(c, ast.list_at(c.t, nd.b, 0), nl, exp, first_left, oe)
    } else {
        _ = rhs_values(c, nd.b, nl, exp, first_left)
    }
    c.scratch.n = start
}

// The right side v of a statement with else clause oe, and the clause
// (stmt.else.error, stmt.else.optional): pushes the types of the nl
// values on c.scratch, or returns false after an error.  The clause is
// checked before the statement declares its new variables, which it does
// not see.  The right side's kind is put on the clause for lowering:
// T_ERROR (a call of an error function) or the optional type.
else_values :: fn(c: *Checker, v: u32, nl: int, exp: []u32, first_left: u32, oe: u32) -> bool {
    on := node(c, oe)
    o := expr_results(c, v, exp)
    ok_ := o.mode != .err
    et := T_ERR     // the types of the bindings
    dt := T_ERR
    start := c.scratch.n
    d: u32 = 0
    if o.flags & O_CALL != 0 && (o.mode == .value || o.mode == .multi) { d = fn_detail(c, o.x) }
    if !ok_ {
    } else if o.mode == .value && absorbing(c, o.ty) {
        for i in 0..nl { vec.push(&c.scratch, c.a, T_UNKNOWN) }
        et = T_UNKNOWN
        dt = T_UNKNOWN
    } else if d != 0 {
        // stmt.else.error: N results, N - 1 left elements
        nr := types.nresults(&c.tt, o.x)
        et = T_ERROR
        dt = d
        c.a_ty[oe] = T_ERROR
        if nr - 1 != nl {
            if nl == 0 {
                err(c, 526, first_left, "the call's results before its Error must be assigned ('_ = f() else …' discards them)")
            } else {
                err(c, 526, first_left, "with an else clause, the left side has one element per result before the Error")
            }
            ok_ = false
        }
        for i in 0..nl {
            if !ok_ { break }
            rt := types.result(&c.tt, o.x, i)
            if exp[i] != 0 && !absorbing(c, exp[i]) && !absorbing(c, rt) && rt != exp[i] {
                err(c, 450, first_tok(c, v), msg_types(c, "a value of type", rt, " is not assignable to ", exp[i]))
                ok_ = false
                break
            }
            vec.push(&c.scratch, c.a, rt)
        }
    } else {
        // stmt.else.optional
        if on.flags & ast.RETURN != 0 {
            err_at(c, 504, v, "'else return' needs a call of an error function (an optional has no error to return)")
            ok_ = false
        } else if o.mode == .novalue || o.mode == .multi {
            err_at(c, 504, v, "an else clause needs a call of an error function or an optional")
            ok_ = false
        } else {
            o = rvalue(c, o, v)
            ok_ = o.mode != .err
        }
        if !ok_ {
        } else if absorbing(c, o.ty) {
            for i in 0..nl { vec.push(&c.scratch, c.a, T_UNKNOWN) }
        } else if tkind(c, o.ty) != .opt {
            err_at(c, 504, v, msg_type(c, "an else clause needs a call of an error function or an optional, not a value of type", o.ty, ""))
            ok_ = false
        } else if nl != 1 {
            err(c, 526, first_left, "an optional supplies one value")
            ok_ = false
        } else if ast.list_len(c.t, on.c) > 0 {
            err_at(c, 528, ast.list_at(c.t, on.c, 0), "the else clause of an optional binds nothing: there is no error (write 'else {')")
            ok_ = false
        } else {
            t := elem_of(c, o.ty)
            if exp[0] != 0 && !absorbing(c, exp[0]) && t != exp[0] {
                err(c, 450, first_tok(c, v), msg_types(c, "a value of type", t, " is not assignable to ", exp[0]))
                ok_ = false
            } else {
                vec.push(&c.scratch, c.a, t)
                c.a_ty[oe] = o.ty
            }
        }
    }
    if on.flags & ast.RETURN != 0 {
        if !else_return(c, on, v, d) { ok_ = false }
        if !ok_ { c.scratch.n = start }
        return ok_
    }
    // the clause: its bindings are declarations of its block (stmt.else.scope)
    saved := c.scratch.n
    push_block(c)
    for i in 0..ast.list_len(c.t, on.c) {
        n := ast.list_at(c.t, on.c, i)
        t := et
        if i == 1 { t = dt }
        b := new_var(c, n, node(c, n).tok, t)
        set_dep(c, b, v, 0)
        c.a_sym[n] = b
        _ = declare_local(c, b)
    }
    c.fc.cond += 1
    if !check_block(c, on.b) && !list_jumps(c, node(c, on.b).a) {
        err(c, 527, on.tok, "the else block must leave: end it with return, break, continue or a call of panic")
    }
    c.fc.cond -= 1
    c.fc.sdead = false
    pop_block(c)
    c.scratch.n = saved
    if !ok_ { c.scratch.n = start }
    return ok_
}

// The clause `else return [.v]` on, whose right side v is a call of an
// error function with detail type d (0: not one, already reported):
// stmt.else.return, stmt.else.return_variant.
else_return :: fn(c: *Checker, on: ast.Node, v: u32, d: u32) -> bool {
    if !return_ok(c, on.tok) { return false }
    if in_test_body(c) || c.fc.nres >= 0 && !c.fc.err_last {
        err(c, 613, on.tok, "'else return' returns '_' for the other results: it needs a function whose last result is Error")
        return false
    }
    mine := fn_detail(c, c.fc.ty)
    if d == 0 || mine == 0 || absorbing(c, d) || absorbing(c, mine) { return true }
    if ast.list_len(c.t, on.c) == 0 { return detail_forward_ok(c, d, v) }
    nd := nodetail_type(c)
    vn := ast.list_at(c.t, on.c, 0)
    vt := node(c, vn).tok
    name := intern.base(c.names, tok_name(c, vt))
    ub := types.base(&c.tt, mine)
    if tkind(c, ub) != .union_t {
        err(c, 532, vt, msg_type(c, "'else return .v' needs a union detail type, not", mine, ""))
        return false
    }
    if types.get(&c.tt, ub).flags & types.F_BAD != 0 { return false }
    i := types.find_variant(&c.tt, ub, name)
    if i < 0 {
        err(c, 532, vt, msg_name(c, "the detail type has no variant", name, ""))
        return false
    }
    pt := types.variant(&c.tt, ub, i).ty
    if pt == d || pt == 0 && d == nd || pt != 0 && absorbing(c, pt) { return true }
    hint := ""
    if mine == d { hint = " (the detail types are the same: write 'else return')" }
    if pt == 0 {
        err(c, 533, vt, msg_type(c, "the variant has no payload, but the call's detail type is", d, hint))
    } else {
        err(c, 533, vt, msg_types(c, "the variant's payload type", pt, " differs from the call's detail type ", d))
    }
    return false
}

// Is the last statement of list l (a block's: node(c, b).a) a break or
// continue (stmt.else.leaves)?
list_jumps :: fn(c: *Checker, l: u32) -> bool {
    n := ast.list_len(c.t, l)
    if n == 0 { return false }
    k := node(c, ast.list_at(c.t, l, n - 1)).kind
    return k == .break_stmt || k == .continue_stmt
}

op_assign :: fn(c: *Checker, s: u32, nd: ast.Node) {
    o := target(c, nd.a)
    if o.mode == .err { return }
    if o.flags & O_BLANK != 0 {
        err_at(c, 477, nd.a, "the target of an assignment must be a place")
        return
    }
    op := nd.op
    shift := op == .shl_assign || op == .shr_assign
    exp := o.ty
    if absorbing(c, o.ty) { exp = T_UNKNOWN }
    v := rvalue(c, expr(c, nd.b, exp), nd.b)
    if v.mode == .err || absorbing(c, o.ty) || absorbing(c, v.ty) { return }
    if shift {
        if !types.is_integer(&c.tt, o.ty) || !types.is_integer(&c.tt, v.ty) {
            if bkind(c, o.ty) == .rawptr && c.fc.unsafe_lvl == 0 {
                _ = rawptr_err(c, first_tok(c, s))
                return
            }
            err(c, 446, first_tok(c, s), "shifts are defined on integers only")
        }
        return
    }
    if v.ty != o.ty {
        err(c, 445, first_tok(c, s), msg_types(c, "the operands have different types", o.ty, " and ", v.ty))
        return
    }
    if !arith_defined(c, op, o.ty) {
        if bkind(c, o.ty) == .rawptr && c.fc.unsafe_lvl == 0 {
            _ = rawptr_err(c, first_tok(c, s))
            return
        }
        hint := ""
        if bkind(c, o.ty) == .rune { hint = "; runes are not numbers: cast to an integer type first" }   // type.rune.ops
        err(c, 446, first_tok(c, s), msg_type(c, "the operator is not defined on", o.ty, hint))
    }
}

// An expression statement (a call); returns whether it is a call of
// panic (a terminating statement).
expr_stmt :: fn(c: *Checker, nd: ast.Node) -> bool {
    e := nd.a
    if node(c, e).kind == .macro_call || node(c, e).kind == .insert { return expand_stmt(c, e) }
    o := expr1(c, e, 0)
    en := node(c, e)
    if en.kind == .call {
        cs := c.a_sym[en.a]
        if cs != 0 && c.syms.items[cs].kind == .builtin && c.syms.items[cs].aux == cast(u32, B.panic) { return true }
    }
    switch o.mode {
    case .err, .novalue: return false
    case .multi:
        for i in 0..types.nresults(&c.tt, o.x) {
            if types.result(&c.tt, o.x, i) == T_ERROR {
                err(c, 501, first_tok(c, e), "the call's Error result is ignored (assign it to '_' to discard it)")
                return false
            }
        }
    case .value:
        if o.ty == T_ERROR {
            err(c, 501, first_tok(c, e), "the call's Error result is ignored (assign it to '_' to discard it)")
        }
    else:
        _ = expr_mode_err(c, o, e)
    }
    return false
}

// ---- control flow ------------------------------------------------------------------------

// The condition of if/while: a bool, or `v := e` with e optional.  Pushes
// a block holding the binding (the caller pops it); static_: the binding of
// a comptime-known e is a constant (an if's, not a while's: D8).
condition :: fn(c: *Checker, n: u32, static_: bool) {
    push_block(c)
    nd := node(c, n)
    if nd.kind == .cond_bind {
        o := rvalue(c, expr(c, nd.a, 0), nd.a)
        t := T_ERR
        if o.mode != .err {
            if absorbing(c, o.ty) {
                t = T_UNKNOWN
            } else if tkind(c, o.ty) != .opt {
                err_at(c, 504, nd.a, msg_type(c, "'x := e' needs an optional; e has type", o.ty, ""))
            } else {
                t = elem_of(c, o.ty)
            }
        }
        s := new_sym(c, Sym.{ kind = .binding, state = 2, name = tok_name(c, nd.tok), file = c.file, node = n,
            tok = nd.tok, ty = t, module = c.module, flags = S_LOCAL })
        if t == T_ERR { c.syms.items[s].flags |= S_ERR }
        set_dep(c, s, nd.a, 0)
        if static_ && known(o.val) && c.vals.items[o.val].kind == .opt_some && dep(c, nd.a) {
            // a constant binding (stmt.if.static; a while's binding is a variable)
            c.syms.items[s].kind = .const_
            c.syms.items[s].val = c.vals.items[o.val].a
        }
        if static_ && o.val == V_DEFER && dc_active(c) && pend_mask(c, nd.a) != 0 {
            // in a definition check, the binding of a pending optional is a
            // pending constant (D8, generic.def.pending)
            c.syms.items[s].kind = .const_
            c.syms.items[s].val = V_DEFER
        }
        c.a_sym[n] = s
        _ = declare_local(c, s)
        return
    }
    o := rvalue(c, expr(c, n, T_BOOL), n)
    if o.mode != .err && !absorbing(c, o.ty) && o.ty != T_BOOL {
        err_at(c, 503, n, msg_type(c, "the condition must be a bool, not", o.ty, ""))
    }
}

if_stmt :: fn(c: *Checker, nd: ast.Node) -> bool {
    condition(c, nd.a, true)
    // stmt.if.static: with a comptime-known condition the other branch is
    // statically unreachable, and so is what follows if the selected branch
    // cannot complete normally
    sel := static_sel(c, c.a_val, nd.a, node(c, nd.a))
    if sel == 0 && header_trap(c, nd.a) {
        skip_reads(c, nd.a, if_last(nd))
        pop_block(c)
        return false
    }
    cn := nd.a
    if node(c, cn).kind == .cond_bind { cn = node(c, cn).a }
    pend := sel == 0 && dc_pend_sel(c, cn)
    if pend {
        c.fc.pend += 1
        c.md.psel += 1
    }
    t1 := if_branch(c, nd.b, sel, 1, nd.a)
    pop_block(c)
    // pterm (definition checks, dc_pend_sel): whether the statement
    // terminates for some binding. A block folds it into its own result;
    // an `else if` is a statement, so it is read here and set anew.
    t2 := false
    p2 := false
    if nd.c != 0 {
        c.fc.pterm = false
        t2 = if_branch(c, nd.c, sel, 2, nd.b)
        p2 = t2 || c.fc.pterm
    }
    c.fc.pterm = false
    if pend {
        c.fc.pend -= 1
        c.md.psel -= 1
        c.fc.pterm = t1 || p2
    } else if nd.c != 0 {
        c.fc.pterm = t1 && p2
    }
    if nd.c == 0 { return false }
    // stmt.term.def: both branches; an instance does not check the one
    // its condition excludes, so the selected one decides
    if c.md.ibody && sel == 1 { return t1 }
    if c.md.ibody && sel == 2 { return t2 }
    return t1 && t2
}

// Branch k (1 or 2; lo: the node before it) of an if whose condition
// selects branch sel (0: not comptime-known). An `else if` is a statement
// of its own (ct.trap.stmt).
if_branch :: fn(c: *Checker, b: u32, sel: int, k: int, lo: u32) -> bool {
    if sel != 0 && sel != k {
        sd := c.fc.sdead
        t := dead_block(c, lo, b)
        c.fc.sdead = sd
        return t
    }
    elif := node(c, b).kind == .if_stmt
    if sel == 0 { c.fc.cond += 1 }
    t := false
    if elif { t = stmt(c, b) } else { t = check_block(c, b) }
    if sel == 0 {
        c.fc.cond -= 1
        c.fc.sdead = false
    } else if !elif {
        c.fc.sdead = c.fc.sdead || t || list_jumps(c, node(c, b).a)
    }
    return t
}

labeled :: fn(c: *Checker, nd: ast.Node) -> bool {
    name := tok_name(c, nd.tok)
    for i in c.fc.loops..c.loops.n {
        if c.loops.items[i].label == name {
            err(c, 507, nd.tok, msg_name(c, "the label", name, " repeats the label of an enclosing loop"))
            break
        }
    }
    ln := node(c, nd.a)
    return loop_stmt(c, nd.a, ln, name, nd.tok)
}

is_true_lit :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    if nd.kind == .paren { return is_true_lit(c, nd.a) }
    return nd.kind == .true_lit
}

loop_stmt :: fn(c: *Checker, s: u32, nd: ast.Node, label: u32, label_tok: u32) -> bool {
    if nd.kind != .while_stmt && nd.kind != .for_stmt {
        _ = stmt(c, s)
        c.fc.pterm = false
        return false
    }
    infinite := nd.kind == .while_stmt && is_true_lit(c, nd.a)
    li := c.loops.n
    vec.push(&c.loops, c.a, Loop.{ label = label, label_tok = label_tok, node = s, infinite = infinite, defer_lvl = c.fc.defers,
        pend = c.fc.pend })
    // every loop body counts as conditional (ct.must.exec)
    if nd.kind == .while_stmt {
        condition(c, nd.a, false)
    } else {
        push_block(c)
        for_head(c, nd.a)
    }
    if header_trap(c, nd.a) {
        skip_reads(c, nd.a, nd.b)
    } else {
        c.fc.cond += 1
        _ = check_block(c, nd.b)
        c.fc.cond -= 1
    }
    pop_block(c)
    broken := c.loops.items[li].broken
    c.loops.n = li
    c.fc.sdead = false
    return infinite && !broken
}

// Declares a for binding at token t (`_` declares nothing).
for_binding :: fn(c: *Checker, h: u32, t: u32, ty: u32) {
    s := new_sym(c, Sym.{ kind = .binding, state = 2, name = tok_name(c, t), file = c.file, node = h,
        tok = t, ty = ty, module = c.module, flags = S_LOCAL })
    if ty == T_ERR { c.syms.items[s].flags |= S_ERR }
    set_dep(c, s, node(c, h).b, node(c, h).c)
    _ = declare_local(c, s)
}

for_head :: fn(c: *Checker, h: u32) {
    hd := node(c, h)
    is_ref := hd.flags & ast.REF != 0
    if hd.c != 0 {
        // a range
        x, y := operands(c, hd.b, hd.c)
        t := T_ERR
        if x.mode != .err && y.mode != .err {
            if x.mode == .type_ || !absorbing(c, x.ty) && !types.is_integer(&c.tt, x.ty) {
                err_at(c, 524, hd.b, "range bounds must be integers")
            } else if y.mode == .type_ || !absorbing(c, y.ty) && !types.is_integer(&c.tt, y.ty) {
                err_at(c, 524, hd.c, "range bounds must be integers")
            } else if !absorbing(c, x.ty) && !absorbing(c, y.ty) && x.ty != y.ty {
                err_at(c, 524, hd.c, "range bounds must have the same type")
            } else {
                t = x.ty
                if absorbing(c, t) { t = y.ty }
            }
        }
        if hd.a != 0 {
            err(c, 523, hd.a, "a range loop has only one binding")
            t = T_ERR
        } else if is_ref && t != T_ERR {
            err_at(c, 522, hd.b, "'for &x' is not permitted on a range")
            t = T_ERR
        }
        c.a_sym[h] = cast(u32, c.syms.n)
        for_binding(c, h, hd.tok, t)
        return
    }
    o := rvalue(c, expr(c, hd.b, 0), hd.b)
    et := T_ERR
    it := T_INT
    if o.mode != .err {
        if absorbing(c, o.ty) {
            et = T_UNKNOWN
        } else {
            bt := types.base(&c.tt, o.ty)
            switch tkind(c, bt) {
            case .array:
                et = elem_of(c, bt)
                if is_ref {
                    if o.mode != .place {
                        err_at(c, 522, hd.b, "'for &x' needs a slice, *[N]T or an array place")
                        et = T_ERR
                    } else if o.flags & O_LOCAL != 0 && o.sym != 0 {
                        c.syms.items[o.sym].flags |= S_BOXED
                    }
                }
            case .slice:
                et = elem_of(c, bt)
            case .ptr:
                pt := types.base(&c.tt, elem_of(c, bt))
                if tkind(c, pt) == .array {
                    et = elem_of(c, pt)
                } else if absorbing(c, pt) {
                    et = T_UNKNOWN
                } else {
                    err_at(c, 521, hd.b, msg_type(c, "a value of type", o.ty, " cannot be iterated"))
                }
            case .string:
                et = types.T_RUNE
                if types.base(&c.tt, bt) == types.T_BYTES { et = types.T_U8 }   // type.bytes.iter
                if is_ref {
                    err_at(c, 522, hd.b, "'for &x' is not permitted on a string or bytes")
                    et = T_ERR
                }
            else:
                err_at(c, 521, hd.b, msg_type(c, "a value of type", o.ty, " cannot be iterated"))
            }
        }
    }
    if is_ref && et != T_ERR && !absorbing(c, et) { et = types.ptr(&c.tt, et) }
    c.a_sym[h] = cast(u32, c.syms.n)   // the first binding (a second one is the next symbol)
    for_binding(c, h, hd.tok, et)
    if hd.a != 0 { for_binding(c, h, hd.a, it) }
}

jump :: fn(c: *Checker, nd: ast.Node) {
    target := -1
    if nd.a != 0 {
        name := tok_name(c, nd.a)
        i := c.loops.n - 1
        while i >= c.fc.loops {
            if c.loops.items[i].label == name {
                target = i
                break
            }
            i -= 1
        }
        if target < 0 {
            err(c, 506, nd.a, msg_name(c, "no enclosing loop has the label", name, ""))
            return
        }
    } else {
        if c.loops.n > c.fc.loops { target = c.loops.n - 1 }
        if target < 0 {
            err(c, 505, nd.tok, "'break' and 'continue' must be inside a loop")
            return
        }
    }
    if c.loops.items[target].defer_lvl < c.fc.defers {
        err(c, 508, nd.tok, "'break' and 'continue' cannot leave a defer body")
        return
    }
    // (in a definition check, a break under a pending selection inside the
    // loop may not be taken: the loop may still terminate, dc_pend_sel)
    if nd.kind == .break_stmt && c.loops.items[target].pend == c.fc.pend { c.loops.items[target].broken = true }
}

// Whether a return at token tok is permitted: not in a defer body (E0510).
return_ok :: fn(c: *Checker, tok: u32) -> bool {
    if c.fc.defers == 0 { return true }
    err(c, 510, tok, "'return' is not permitted in a defer body")
    return false
}

in_test_body :: fn(c: *Checker) -> bool { return c.fc.fn_ < 0 && c.fc.ty == 0 }

return_stmt :: fn(c: *Checker, nd: ast.Node) {
    if !return_ok(c, nd.tok) { return }
    nv := ast.list_len(c.t, nd.a)
    nres := c.fc.nres
    if in_test_body(c) { nres = 0 }
    if nres < 0 {
        // unknown signature
        for v in ast.list_items(c.t, nd.a) {
            if is_blank(c, v) { continue }
            if expr(c, v, T_UNKNOWN).mode == .err { return }
        }
        return
    }
    ft := c.fc.ty
    if nv == 0 {
        if nres != 0 { err(c, 511, nd.tok, "wrong number of return values") }
        return
    }
    if nres == 0 {
        err(c, 511, nd.tok, "the function has no results")
        return
    }
    if nv == 1 && nres > 1 && !is_blank(c, ast.list_at(c.t, nd.a, 0)) {
        v := ast.list_at(c.t, nd.a, 0)
        exp := vec.make(u32, c.a, nres)
        defer vec.free_slice(c.a, exp)
        for i in 0..nres { exp[i] = types.result(&c.tt, ft, i) }
        o := expr_results(c, v, exp)
        if o.mode == .err { return }
        if o.mode == .multi {
            same := types.nresults(&c.tt, o.x) == nres
            if same {
                for i in 0..nres {
                    a := types.result(&c.tt, o.x, i)
                    b := types.result(&c.tt, ft, i)
                    if a != b && !absorbing(c, a) && !absorbing(c, b) { same = false }
                }
            }
            if !same { err(c, 512, first_tok(c, v), "the call's result types differ from the function's") }
            if same && c.fc.err_last { _ = detail_forward_ok(c, fn_detail(c, o.x), v) }
            return
        }
        if o.mode == .value && absorbing(c, o.ty) { return }
        err(c, 511, nd.tok, "wrong number of return values")
        return
    }
    if nv != nres && !(c.fc.err_last && nv == nres + 1) {
        err(c, 511, nd.tok, "wrong number of return values")
        return
    }
    has_blank := false
    for i in 0..nres {
        v := ast.list_at(c.t, nd.a, i)
        if is_blank(c, v) {
            if !c.fc.err_last || i == nres - 1 {
                err(c, 613, node(c, v).tok, "'_' is permitted only for results before a last Error result")
                return
            }
            has_blank = true
            continue
        }
        o := expr_to(c, v, types.result(&c.tt, ft, i))
        if o.mode == .err { return }
        if nres == 1 && nv == 1 && c.fc.err_last && o.flags & O_CALL != 0 { _ = detail_forward_ok(c, fn_detail(c, o.x), v) }
    }
    last := ast.list_at(c.t, nd.a, nres - 1)
    if has_blank && is_ok_lit(c, last) {
        err(c, 614, node(c, last).tok, "a return with '_' cannot return the literal 'ok'")
    }
    if nv == nres + 1 {
        // err.detail.return: the detail operand
        dv := ast.list_at(c.t, nd.a, nres)
        if is_ok_lit(c, last) {
            err(c, 617, node(c, last).tok, "a return with a detail cannot return the literal 'ok' (the detail describes a failure)")
            return
        }
        if is_blank(c, dv) {
            err(c, 613, node(c, dv).tok, "'_' cannot be returned as the detail (leave the detail out instead)")
            return
        }
        d := fn_detail(c, ft)
        if d != 0 {
            sv := own_begin(c, dv, .excl)   // an excluded operand (err.detail.eval)
            _ = expr_to(c, dv, d)
            _ = own_end(c, dv, sv, .excl)
        }
    }
}

is_ok_lit :: fn(c: *Checker, n: u32) -> bool {
    ln := node(c, n)
    return ln.kind == .ident && c.a_sym[n] != 0 && c.syms.items[c.a_sym[n]].kind == .ok_
}

// err.detail.forward: `return f(...)` and `else return` pass the call's
// detail (of type theirs) on when the detail types are identical; either
// may be NoDetail (E0512 at the call v otherwise).
detail_forward_ok :: fn(c: *Checker, theirs: u32, v: u32) -> bool {
    mine := fn_detail(c, c.fc.ty)
    if mine == 0 || theirs == 0 || mine == theirs || absorbing(c, mine) || absorbing(c, theirs) { return true }
    nd := nodetail_type(c)
    if mine == nd || theirs == nd { return true }
    err(c, 512, first_tok(c, v), msg_types(c, "the call's detail type", theirs, " differs from the function's detail type ", mine))
    return false
}

is_blank :: fn(c: *Checker, n: u32) -> bool {
    nd := node(c, n)
    return nd.kind == .ident && tok_name(c, nd.tok) == c.n_blank
}

assert_stmt :: fn(c: *Checker, nd: ast.Node) {
    c.fc.pure_mode += 1
    o := rvalue(c, expr(c, nd.a, T_BOOL), nd.a)
    if o.mode != .err && !absorbing(c, o.ty) && o.ty != T_BOOL {
        err_at(c, 609, nd.a, msg_type(c, "the assert condition must be a bool, not", o.ty, ""))
    } else if o.mode != .err && nd.b != 0 {
        // the message arguments are excluded operands (stmt.eval.own)
        x: u32 = 0
        if ast.list_len(c.t, nd.c) > 0 { x = ast.list_at(c.t, nd.c, 0) }
        sv := own_begin(c, x, .excl)
        _ = format_args(c, nd.b, nd.c, 0)
        _ = own_end(c, x, sv, .excl)
    }
    c.fc.pure_mode -= 1
}

// ---- switch (§8.7) -----------------------------------------------------------------------------

switch_stmt :: fn(c: *Checker, s: u32, nd: ast.Node) -> bool {
    clause_tags(c, nd)      // the tags of its clauses (decl.tag.form), read by lints
    o := rvalue(c, expr(c, nd.a, 0), nd.a)
    t := T_ERR
    if o.mode != .err { t = o.ty }
    if t != T_ERR && !absorbing(c, t) && !runtime_ok(c, t, nd.a, false) { t = T_ERR }    // a run-time use
    if t != T_ERR && !absorbing(c, t) && tkind(c, t) == .ptr && bkind(c, elem_of(c, t)) == .union_t { t = elem_of(c, t) }
    k := types.Kind.err
    if t != T_ERR { k = bkind(c, t) }
    if t != T_ERR && !absorbing(c, t) {
        switch k {
        case .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .rune, .boolean, .enum_t, .error_val, .union_t, .any:
        case .string:
            err(c, 1, nd.tok, "switch on strings is not supported yet (a [later] feature)")
            t = T_ERR
        else:
            err_at(c, 514, nd.a, msg_type(c, "a value of type", t, " cannot be switched on"))
            t = T_ERR
        }
    }
    if o.val == 0 && header_trap(c, nd.a) {
        nc := ast.list_len(c.t, nd.b)
        if nc > 0 { skip_reads(c, nd.a, ast.list_at(c.t, nd.b, nc - 1)) }
        return false
    }
    if t == T_ERR || absorbing(c, t) {
        // check the clause bodies only (an unknown operand type is assumed
        // to be covered, for the terminating-statement analysis)
        all := true
        pend := dc_pend_sel(c, nd.a)
        anyt := false
        if pend {
            c.fc.pend += 1
            c.md.psel += 1
        }
        for cl in ast.list_items(c.t, nd.b) {
            push_block(c)
            if absorbing(c, t) && node(c, cl).flags & ast.ELSE == 0 {
                for v in ast.list_items(c.t, node(c, cl).a) { unknown_case(c, v) }
            }
            c.fc.cond += 1
            if stmts(c, node(c, cl).b) { anyt = true } else { all = false }
            c.fc.cond -= 1
            c.fc.sdead = false
            pop_block(c)
        }
        if pend {
            c.fc.pend -= 1
            c.md.psel -= 1
            c.fc.pterm = anyt
        }
        return all && t != T_ERR
    }
    bt := types.base(&c.tt, t)
    if types.get(&c.tt, bt).flags & types.F_BAD != 0 { return false }
    seen: vec.Vec(u64)
    defer vec.free(&seen, c.a)
    npend := 0          // the pending case values (definition checks)
    has_else := false
    all_term := true
    bad := false
    // stmt.switch.static: with a comptime-known operand only the selected
    // clause is part of the program (an else clause only as the last one)
    static := known(o.val) && k != .any
    nc := ast.list_len(c.t, nd.b)
    if static && nc > 0 && node(c, ast.list_at(c.t, nd.b, nc - 1)).flags & ast.ELSE == 0 {
        for i in 0..nc - 1 {
            if node(c, ast.list_at(c.t, nd.b, i)).flags & ast.ELSE != 0 { static = false }
        }
    }
    matched := false
    sdead := false
    prev := nd.a
    pend := !static && dc_pend_sel(c, nd.a)
    anyt := false
    if pend {
        c.fc.pend += 1
        c.md.psel += 1
    }
    for cl in ast.list_items(c.t, nd.b) {
        cn := node(c, cl)
        push_block(c)
        if cn.flags & ast.ELSE != 0 {
            if has_else {
                err(c, 517, cn.tok, "a switch has at most one else clause")
                bad = true
            }
            has_else = true
        } else if !bad {
            ok_ := true
            if k == .union_t {
                ok_ = union_case(c, cn, bt, &seen, nd.a)
            } else if k == .any {
                ok_ = any_case(c, cn, &seen, nd.a)
            } else {
                ok_ = value_case(c, cn, t, &seen, &npend)
            }
            if !ok_ { bad = true }
            if !bad && o.val == V_DEFER && dc_active(c) && pend_mask(c, nd.a) != 0 { dc_const_case(c, cn) }
        }
        if static && !bad {
            sel := false
            if cn.flags & ast.ELSE != 0 {
                sel = !matched
            } else {
                sel = clause_selects(c, cn, k, bt, o.val)
            }
            if sel && !matched {
                matched = true
                add_mark(c, cl, SEL_MARK)       // the lowerer lowers this clause only
                if k == .union_t && cn.flags & ast.ELSE == 0 && dep(c, nd.a) { const_payload(c, cn, o.val) }
                ts := stmts(c, cn.b)
                if !ts { all_term = false }
                sdead = c.fc.sdead || ts || list_jumps(c, cn.b)
            } else if c.md.ibody {
                skip_reads(c, prev, cl)
            } else {
                c.md.dead += 1
                if !stmts(c, cn.b) { all_term = false }
                c.md.dead -= 1
            }
            c.fc.sdead = false
            pop_block(c)
            prev = cl
            continue
        }
        c.fc.cond += 1
        if stmts(c, cn.b) { anyt = true } else { all_term = false }
        c.fc.cond -= 1
        c.fc.sdead = false
        pop_block(c)
        prev = cl
    }
    if pend {
        c.fc.pend -= 1
        c.md.psel -= 1
        c.fc.pterm = anyt
    }
    if bad { return false }
    c.fc.sdead = static && matched && sdead
    // a pending case value may be any member (generic.def.pending): the
    // switch is exhaustive if the members left are as few as they are
    exhaustive := has_else
    if !exhaustive {
        switch k {
        case .enum_t: exhaustive = seen.n + npend >= types.count(&c.tt, bt)
        case .union_t: exhaustive = seen.n + npend >= types.count(&c.tt, bt)
        case .boolean: exhaustive = seen.n + npend >= 2
        else:
        }
        if !exhaustive {
            err(c, 516, nd.tok, missing_cases(c, k, bt, &seen))
            return all_term     // as if exhaustive: no E0513 follows from it (soft_code)
        }
    }
    return all_term
}

// Does non-else clause cn select the comptime-known operand value v (of
// base kind k, base type bt; its case values are checked)?
clause_selects :: fn(c: *Checker, cn: ast.Node, k: types.Kind, bt: u32, v: u32) -> bool {
    x := c.vals.items[v]
    for item in ast.list_items(c.t, cn.a) {
        if k == .union_t {
            it := item
            if node(c, it).kind == .call { it = node(c, it).a }
            nt := variant_tok(c, it)
            if nt != 0 && x.kind == .union_ && cast(u64, types.find_variant(&c.tt, bt, tok_name(c, nt))) == x.bits { return true }
            continue
        }
        cv := c.a_val[item]
        if known(cv) && c.vals.items[cv].bits == x.bits && c.vals.items[cv].kind == x.kind { return true }
    }
    return false
}

// The binding of the selected union clause cn of an operand that depends
// on a compile-time parameter is a constant: its payload (stmt.switch.static).
const_payload :: fn(c: *Checker, cn: ast.Node, v: u32) {
    if ast.list_len(c.t, cn.a) != 1 { return }
    item := ast.list_at(c.t, cn.a, 0)
    s := c.a_sym[item]
    if node(c, item).kind != .call || s == 0 || c.vals.items[v].a == 0 { return }
    c.syms.items[s].kind = .const_
    c.syms.items[s].val = c.vals.items[v].a
}

// The E0516 message: up to three missing members, variants or values.
missing_cases :: fn(c: *Checker, k: types.Kind, bt: u32, seen: *vec.Vec(u64)) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, "the switch is not exhaustive and has no else clause")
    if k != .enum_t && k != .union_t && k != .boolean { return str.finish(&b) }
    n := 2
    if k != .boolean { n = types.count(&c.tt, bt) }
    shown := 0
    more := 0
    for i in 0..n {
        x := cast(u64, i)
        if k == .enum_t { x = types.member(&c.tt, bt, i).value }
        found := false
        for y in seen.items[..seen.n] {
            if y == x { found = true }
        }
        if found { continue }
        if shown == 3 {
            more += 1
            continue
        }
        if shown == 0 { _ = str.append(&b, ": missing ") } else { _ = str.append(&b, ", ") }
        if k == .boolean {
            if i == 0 { _ = str.append(&b, "false") } else { _ = str.append(&b, "true") }
        } else {
            nm: u32 = 0
            if k == .enum_t { nm = types.member(&c.tt, bt, i).name } else { nm = types.variant(&c.tt, bt, i).name }
            _ = str.append(&b, ".")
            _ = str.append(&b, name_str(c, nm))
        }
        shown += 1
    }
    if more > 0 {
        _ = str.append(&b, " and ")
        _ = str.append_int(&b, more)
        _ = str.append(&b, " more")
    }
    return str.finish(&b)
}

// A case item of a switch on an unknown type: values are checked, `.v(x)`
// and `T(x)` bindings get the unknown type.
unknown_case :: fn(c: *Checker, v: u32) {
    vn := node(c, v)
    if vn.kind == .call && ast.list_len(c.t, vn.b) == 1 && node(c, ast.list_at(c.t, vn.b, 0)).kind == .ident {
        cn := node(c, vn.a)
        if cn.kind != .implicit_sel { _ = expr(c, vn.a, T_UNKNOWN) }
        bt := node(c, ast.list_at(c.t, vn.b, 0)).tok
        s := new_sym(c, Sym.{ kind = .binding, state = 2, name = tok_name(c, bt), file = c.file, node = v,
            tok = bt, ty = T_UNKNOWN, module = c.module, flags = S_LOCAL })
        _ = declare_local(c, s)
        return
    }
    _ = expr(c, v, T_UNKNOWN)
}

seen_add :: fn(c: *Checker, seen: *vec.Vec(u64), x: u64) -> bool {
    for i in 0..seen.n {
        if seen.items[i] == x { return false }
    }
    vec.push(seen, c.a, x)
    return true
}

value_case :: fn(c: *Checker, cn: ast.Node, t: u32, seen: *vec.Vec(u64), npend: *int) -> bool {
    for v in ast.list_items(c.t, cn.a) {
        o := expr_to(c, v, t)
        if o.mode == .err { return false }
        val, ok_ := ct_value(c, o, v, "a case value must be known at compile time")
        if !ok_ { return false }
        if !known(val) {
            if val == V_DEFER && dc_active(c) { npend.* += 1 }
            continue
        }
        if !seen_add(c, seen, c.vals.items[val].bits) {
            err_at(c, 515, v, "duplicate case value")
            return false
        }
    }
    return true
}

// The name token of a union case item `.v` / `U.v`, or 0.
variant_tok :: fn(c: *Checker, n: u32) -> u32 {
    nd := node(c, n)
    if nd.kind == .implicit_sel { return nd.a }
    if nd.kind == .select { return nd.tok }
    return 0
}

union_case :: fn(c: *Checker, cn: ast.Node, ut: u32, seen: *vec.Vec(u64), op: u32) -> bool {
    nv := ast.list_len(c.t, cn.a)
    for v in ast.list_items(c.t, cn.a) {
        vn := node(c, v)
        item := v
        bind: u32 = 0
        if vn.kind == .call {
            item = vn.a
            if ast.list_len(c.t, vn.b) != 1 || node(c, ast.list_at(c.t, vn.b, 0)).kind != .ident || nv > 1 {
                err_at(c, 519, v, "a union case is '.v', '.v(name)' or a list of variants without bindings")
                return false
            }
            bind = node(c, ast.list_at(c.t, vn.b, 0)).tok
        }
        nt := variant_tok(c, item)
        if nt == 0 {
            err_at(c, 519, v, "a union case is '.v', '.v(name)' or a list of variants without bindings")
            return false
        }
        if node(c, item).kind == .select {
            b := expr(c, node(c, item).a, 0)
            if b.mode == .err { return false }
            if b.mode != .type_ || b.x != ut {
                err_at(c, 519, v, "a union case is '.v', '.v(name)' or a list of variants without bindings")
                return false
            }
        }
        i := types.find_variant(&c.tt, ut, tok_name(c, nt))
        if i < 0 {
            err(c, 453, nt, msg_name(c, "the union has no variant", tok_name(c, nt), ""))
            return false
        }
        pt := types.variant(&c.tt, ut, i).ty
        if bind != 0 && pt == 0 {
            err_at(c, 519, v, "a payloadless variant has no payload to bind")
            return false
        }
        if !seen_add(c, seen, cast(u64, i)) {
            err_at(c, 515, v, "duplicate case variant")
            return false
        }
        if bind != 0 {
            s := new_sym(c, Sym.{ kind = .binding, state = 2, name = tok_name(c, bind), file = c.file, node = v,
                tok = bind, ty = pt, module = c.module, flags = S_LOCAL })
            set_dep(c, s, op, 0)
            c.a_sym[v] = s
            _ = declare_local(c, s)
        }
    }
    return true
}

any_case :: fn(c: *Checker, cn: ast.Node, seen: *vec.Vec(u64), op: u32) -> bool {
    nv := ast.list_len(c.t, cn.a)
    for v in ast.list_items(c.t, cn.a) {
        vn := node(c, v)
        tn := v
        bind: u32 = 0
        if vn.kind == .call {
            tn = vn.a
            if ast.list_len(c.t, vn.b) != 1 || node(c, ast.list_at(c.t, vn.b, 0)).kind != .ident || nv > 1 {
                err_at(c, 520, v, "a type-switch case is 'T(name)', 'T' or a list of types")
                return false
            }
            bind = node(c, ast.list_at(c.t, vn.b, 0)).tok
        }
        o := expr(c, tn, 0)
        if o.mode == .err { return false }
        if o.mode != .type_ {
            if absorbing(c, o.ty) { continue }
            err_at(c, 520, v, "a type-switch case is 'T(name)', 'T' or a list of types")
            return false
        }
        if absorbing(c, o.x) { continue }
        if !seen_add(c, seen, cast(u64, o.x)) {
            err_at(c, 515, v, "duplicate case type")
            return false
        }
        if bind != 0 {
            s := new_sym(c, Sym.{ kind = .binding, state = 2, name = tok_name(c, bind), file = c.file, node = v,
                tok = bind, ty = o.x, module = c.module, flags = S_LOCAL })
            set_dep(c, s, op, 0)
            c.a_sym[v] = s
            _ = declare_local(c, s)
        }
    }
    return true
}

// ---- static reachability (stmt.reach.static) --------------------------------------------

// A mark on a statement of a function body, for lowering, per
// instantiation: the rest of the block is statically unreachable (trap 0),
// the statement is a trap statement (trap: its index in Checker.traps), or
// the clause is the one a static switch selects (SEL_MARK).
pub SEL_MARK : u32 : 0xFFFFFFFE

mark_key :: fn(f: int, s: u32, ii: u32) -> u64 {
    if f >= 1 << 16 || ii >= 1 << 20 || s >= 1 << 28 { panic("w1: too many files, instantiations or nodes for a mark") }
    return cast(u64, f) << 48 | cast(u64, ii) << 28 | cast(u64, s)
}

// Marks statement s of the current file for lowering.
add_mark :: fn(c: *Checker, s: u32, trap: u32) {
    syn.map_set(&c.marks, c.a, mark_key(c.file, s, cast(u32, cur_inst(c))), trap + 1)
}

// The mark of statement s of file f in instantiation ii: (marked, trap).
pub mark_at :: fn(c: *Checker, f: int, s: u32, ii: u32) -> (bool, u32) {
    v := syn.map_get(&c.marks, mark_key(f, s, ii))
    if v == 0 { return false, 0 }
    return true, v - 1
}

// The nodes lo + 1 ..= hi (a subtree or a run of sibling subtrees, which
// the parser numbers consecutively) are not checked: their mentions of the
// Error variables in scope count as reads (stmt.error.unread_var).
skip_reads :: fn(c: *Checker, lo: u32, hi: u32) {
    k := lo + 1
    while k <= hi {
        nd := node(c, k)
        if nd.kind == .ident {
            nm := tok_name(c, nd.tok)
            i := c.locals.n - 1
            while i >= c.fc.locals {
                if c.locals.items[i].name == nm {
                    s := c.locals.items[i].sym
                    if c.syms.items[s].kind == .var_ { c.syms.items[s].flags |= S_READ }
                    break
                }
                i -= 1
            }
        }
        k += 1
    }
}

// The first node of the subtree of n (the parser numbers a subtree's
// nodes before its root, in order).
first_node :: fn(c: *Checker, n: u32) -> u32 {
    x := n
    k := ast.kids(c.t, x)
    while y := ast.next_kid(c.t, &k) {
        x = y
        k = ast.kids(c.t, x)
    }
    return x
}

// The last node of the subtree of if statement nd (its children come first).
if_last :: fn(nd: ast.Node) -> u32 {
    if nd.c != 0 { return nd.c }
    return nd.b
}

// Block b (a node after node lo) is statically unreachable: in an
// instantiation it is not checked; elsewhere it is checked without
// reporting traps (c.md.dead). Returns whether it terminates (false when
// not checked).
dead_block :: fn(c: *Checker, lo: u32, b: u32) -> bool {
    if c.md.ibody {
        skip_reads(c, lo, b)
        return false
    }
    c.md.dead += 1
    t := false
    if node(c, b).kind == .if_stmt { t = if_stmt(c, node(c, b)) } else { t = check_block(c, b) }
    c.md.dead -= 1
    c.fc.sdead = false
    return t
}

// The branch a comptime-known condition n (node nd) of an if selects, with
// the annotations a_val (stmt.if.static, and for `v := e` whether e holds a
// value): 1 the first, 2 the other, 0 when it is not comptime-known.
pub static_sel :: fn(c: *Checker, a_val: []u32, n: u32, nd: ast.Node) -> int {
    v := a_val[n]
    if nd.kind == .cond_bind { v = a_val[nd.a] }
    if !known(v) { return 0 }
    x := c.vals.items[v]
    if nd.kind == .cond_bind {
        if x.kind == .opt_some { return 1 }
        if x.kind == .opt_none { return 2 }
        return 0
    }
    if x.kind != .int_ { return 0 }
    if x.bits != 0 { return 1 }
    return 2
}
