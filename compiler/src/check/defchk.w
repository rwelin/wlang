// check/defchk.w: the definition check of every generic, in report-only
// mode (spec §12.5 generic.def.check, generic.def.pending,
// generic.def.rtdep; `w1 check --def-check=report`).
//
// After checking, each generic function and type function is checked once
// more as a *pseudo-instance*: an instantiation whose compile-time names
// are all bound to V_DEFER, so that they are pending.
//
//   generic  ──gen_init──▶  names T, N … bound to V_DEFER (T: type, N: its type)
//            ──signature──▶ types that mention them are T_UNKNOWN (absorbing)
//            ──fn_body────▶ every statement checked, as in a non-generic
//                           body (no static reachability of instantiations)
//
// - Pending sets: each local of the check has a bit set over the generic's
//   names (dc_set, from the nodes its declaration takes its type and value
//   from); an expression's set is the union over the names it uses
//   (pend_mask).
// - A pending expression is never evaluated: ct_run gives V_DEFER for it
//   (dc_pending), and the sites that need a value handle V_DEFER as unknown.
// - Errors become reports (dc_report), not diagnostics: one line each, with
//   the reported node's pending set and its expected type's.
// - Side effects are discarded (I15): the channels that record uses for the
//   later phases are truncated, and the instantiations and functions the
//   checks made are dropped.
//
// The check is off by default: c.opt.def_check.

pub DefRep :: struct {
    pub file: int
    pub off:  int
    pub code: int
    pub text: string        // "generic: pending={…}: expected-pending={…}: message"
}

// The state of the definition checks (Checker.dc).
DefChk :: struct {
    on:    bool             // the checks run: errors are reports
    inst:  u32              // the pseudo-instance being checked (0: none)
    gen:   int              // its generic
    names: vec.Vec(u32)     // its compile-time names (bit i: names[i])
    sbase: int              // the first symbol of the check (masks[s - sbase])
    masks: vec.Vec(u64)     // the pending set of each symbol of the check
    want:  vec.Vec(u32)     // (node, expected type) of the expressions being checked
    rnode: u32              // the node err_at reports at (0: none)
    cnode: u32              // the last conversion: its node
    cty:   u32              //   and target type
}

// Is the code being checked that of the pseudo-instance?
dc_active :: fn(c: *Checker) -> bool { return c.dc.inst != 0 && c.cur_inst == cast(int, c.dc.inst) }

dc_bit :: fn(c: *Checker, name: u32) -> u64 {
    for i in 0..c.dc.names.n {
        if c.dc.names.items[i] == name && i < 64 { return cast(u64, 1) << cast(u64, i) }
    }
    return 0
}

dc_all :: fn(c: *Checker) -> u64 {
    if c.dc.names.n >= 64 { return ~cast(u64, 0) }
    return (cast(u64, 1) << cast(u64, c.dc.names.n)) - 1
}

dc_mask :: fn(c: *Checker, s: u32) -> u64 {
    i := cast(int, s) - c.dc.sbase
    if i < 0 || i >= c.dc.masks.n { return 0 }
    return c.dc.masks.items[i]
}

dc_set :: fn(c: *Checker, s: u32, m: u64) {
    i := cast(int, s) - c.dc.sbase
    if i < 0 { return }
    while c.dc.masks.n <= i { vec.push(&c.dc.masks, c.a, 0) }
    c.dc.masks.items[i] = m
}

// The pending set of expression n (current file): the names it uses,
// directly or through the locals of the check (generic.def.pending).
pend_mask :: fn(c: *Checker, n: u32) -> u64 {
    if n == 0 { return 0 }
    nd := node(c, n)
    switch nd.kind {
    case .ident:
        s := c.a_sym[n]
        if s == 0 { return 0 }
        return dc_mask(c, s)
    case .dollar: return dc_bit(c, tok_name(c, nd.a))
    case .fn_expr, .quote: return 0
    case .insert, .macro_call:
        e := expansion(c, c.file, n, cur_inst(c))
        if e == 0 { return dc_all(c) }
        return pend_mask(c, e)
    else:
    }
    m: u64 = 0
    k := ast.kids(c.t, n)
    while x := ast.next_kid(c.t, &k) { m |= pend_mask(c, x) }
    return m
}

// Is compile-time query q pending (it is then not evaluated)?
dc_pending :: fn(c: *Checker, q: *CtQuery) -> bool {
    if !dc_active(c) { return false }
    if q.kind == .expr || q.kind == .macro_expr { return q.file == c.file && pend_mask(c, q.node) != 0 }
    if q.kind == .call {
        for v in q.args {
            if v == V_DEFER { return true }
        }
    }
    return false
}

// The pending set of a parameter or named result (node pn of function f)
// of the check: a $ parameter of the pseudo-instance is its own name.
dc_param :: fn(c: *Checker, f: Func, s: u32, pn: ast.Node) {
    if f.flags & F_INST != 0 && pn.flags & ast.DOLLAR != 0 {
        dc_set(c, s, dc_bit(c, tok_name(c, pn.tok)))
        return
    }
    dc_set(c, s, pend_mask(c, pn.a))
}

// In a definition check, the bindings of case cn of a switch on a pending
// operand are pending constants (D8, stmt.switch.static).
dc_const_case :: fn(c: *Checker, cn: ast.Node) {
    for item in ast.list_items(c.t, cn.a) {
        s := c.a_sym[item]
        if node(c, item).kind != .call || s == 0 || c.syms.items[s].kind != .binding { continue }
        c.syms.items[s].kind = .const_
        c.syms.items[s].val = V_DEFER
    }
}

// ---- reports -----------------------------------------------------------------------------------

// Error `code` at offset off of file f (token t of the current file, or 0)
// becomes a report.
dc_report :: fn(c: *Checker, code: int, f: int, off: int, t: u32, msg: string) {
    b := str.builder(c.ma)
    if c.dc.gen >= 0 { _ = str.append(&b, fn_display(c, c.dc.gen)) }
    _ = str.append(&b, ": pending=")
    n: u32 = 0
    if f == c.file && t != 0 { n = dc_node_at(c, t) }
    if n != 0 && dc_active(c) {
        dc_write_set(c, pend_mask(c, n), &b)
    } else {
        _ = str.append(&b, "{?}")
    }
    _ = str.append(&b, ": expected-pending=")
    e := dc_expected(c, n)
    if e == T_UNKNOWN {
        _ = str.append(&b, "{?}")
    } else {
        _ = str.append(&b, "{}")
    }
    _ = str.append(&b, ": ")
    _ = str.append(&b, msg)
    vec.push(&c.defreps, c.a, DefRep.{ file = f, off = off, code = code, text = str.finish(&b) })
}

dc_write_set :: fn(c: *Checker, m: u64, b: *str.Builder) {
    _ = str.append(b, "{")
    sep := ""
    for i in 0..c.dc.names.n {
        if i >= 64 { break }
        if m & (cast(u64, 1) << cast(u64, i)) == 0 { continue }
        _ = str.append(b, sep)
        _ = str.append(b, name_str(c, c.dc.names.items[i]))
        sep = ","
    }
    _ = str.append(b, "}")
}

// The node reported at token t: the one err_at named, else the first of
// the nodes located at t (its own token, else its first token).
dc_node_at :: fn(c: *Checker, t: u32) -> u32 {
    r := c.dc.rnode
    if r != 0 && cast(int, r) < len(c.nodes) && first_tok(c, r) == t { return r }
    for i in 1..len(c.nodes) {
        if c.nodes[i].tok == t { return cast(u32, i) }
    }
    return 0
}

// The expected type of node n's check (0: none known).
dc_expected :: fn(c: *Checker, n: u32) -> u32 {
    if n == 0 { return 0 }
    if c.dc.cnode == n { return c.dc.cty }
    i := c.dc.want.n - 2
    while i >= 0 {
        if c.dc.want.items[i] == n { return c.dc.want.items[i + 1] }
        i -= 2
    }
    return 0
}

// ---- the checks --------------------------------------------------------------------------------

// Runs the definition check of every generic (after checking), if enabled.
pub def_checks :: fn(c: *Checker) {
    if !c.opt.def_check { return }
    t0 := now(c)
    c.dc.on = true
    // the side-effect channels (I15): truncated afterwards
    nf := c.fns.n
    ni := c.insts.n
    nt := c.tt.types.n
    n_jobs := c.jobs.n
    n_edges := c.edges.n
    n_preqs := c.preqs.n
    n_ctuses := c.ctuses.n
    n_matuses := c.matuses.n
    n_ccalls := c.ccalls.n
    n_cargs := c.cargs.n
    n_uses := c.inst_uses.n
    n_traps := c.traps.n
    n_bcalls := c.bcalls.n
    n_e901 := c.e901.n
    n_statics := c.statics.n
    n_units := c.n_units
    n_bodies := c.n_bodies
    seen := syn.map_init(c.a)
    defer syn.map_release(&seen, c.a)
    for fi in 0..nf {
        f := c.fns.items[fi]
        if f.flags & F_GENERIC == 0 || f.flags & F_INST != 0 || f.lo == 0 || f.ty == 0 || f.ty == T_ERR { continue }
        if is_supplied(f) || f.sym != 0 && c.syms.items[f.sym].flags & S_ERR != 0 { continue }
        // a local generic is declared once per enclosing instantiation: checked once
        k := cast(u64, f.file) << 32 | cast(u64, f.node)
        if syn.map_get(&seen, k) != 0 { continue }
        syn.map_put(&seen, c.a, k, 1)
        def_check(c, fi)
        c.n_defs += 1
    }
    // discard what the checks recorded and made
    for fi in 0..nf {
        h := c.fns.items[fi].insts
        while h != 0 && cast(int, h) >= ni { h = c.insts.items[h].next }
        c.fns.items[fi].insts = h
        if cast(int, c.fns.items[fi].scratch) >= ni { c.fns.items[fi].scratch = 0 }
    }
    for t in nt..c.type_inst.n { c.type_inst.items[t] = 0 }
    for i in ni..c.insts.n {
        if len(c.insts.items[i].ty) > 0 && !c.insts.items[i].on {
            vec.free_slice(c.a, c.insts.items[i].ty)
            vec.free_slice(c.a, c.insts.items[i].sym)
            vec.free_slice(c.a, c.insts.items[i].val)
        }
    }
    c.insts.n = ni
    c.fns.n = nf
    c.jobs.n = n_jobs
    c.edges.n = n_edges
    c.preqs.n = n_preqs
    c.ctuses.n = n_ctuses
    c.matuses.n = n_matuses
    c.ccalls.n = n_ccalls
    c.cargs.n = n_cargs
    c.inst_uses.n = n_uses
    c.traps.n = n_traps
    c.bcalls.n = n_bcalls
    c.e901.n = n_e901
    c.statics.n = n_statics
    c.n_units = n_units
    c.n_bodies = n_bodies
    vec.free(&c.dc.names, c.a)
    vec.free(&c.dc.masks, c.a)
    vec.free(&c.dc.want, c.a)
    c.dc.on = false
    c.def_ns = now(c) - t0
}

// The definition check of generic fi: its signature and body, as the
// pseudo-instance.
def_check :: fn(c: *Checker, fi: int) {
    gf := c.fns.items[fi]
    sv0 := enter(c, gf.file, new_unit(c, gf.file), gf.module)
    u := c.unit
    c.units.items[u].node = gf.node
    c.dc.sbase = c.syms.n
    c.dc.masks.n = 0
    c.dc.names.n = 0
    c.dc.gen = fi
    g := gen_init(c, fi)
    defer gen_free(c, &g)
    for i in 0..g.names.n {
        vec.push(&c.dc.names, c.a, g.names.items[i])
        g.vals.items[i] = V_DEFER
        p := &c.syms.items[g.syms.items[i]]
        p.val = V_DEFER
        p.ty = dc_name_type(c, fi, g.names.items[i])
        dc_set(c, g.syms.items[i], dc_bit(c, g.names.items[i]))
    }
    // the pseudo-instance: not in the generic's list of instantiations
    nf := c.fns.n
    vec.push(&c.fns, c.a, Func.{ sym = gf.sym, file = gf.file, node = gf.node, module = gf.module, outer = gf.outer,
        unit = u, flags = F_INST | (gf.flags & F_TYPEFN), lo = gf.lo })
    args := cast(u32, c.iargs.n)
    for k in 0..g.names.n {
        vec.push(&c.iargs, c.a, g.names.items[k])
        vec.push(&c.iargs, c.a, V_DEFER)
    }
    vec.push(&c.insts, c.a, Inst.{ gen = fi, fn_ = nf, args = args, nargs = g.names.n, state = IS_READY, depth = 1,
        lo = gf.lo, hi = gf.node, file = gf.file, site_file = gf.file, parent = -1 })
    ii := cast(u32, c.insts.n - 1)
    new_ann_set(c, ii)
    c.fns.items[nf].inst = ii
    c.fns.items[nf].ictx = ii
    c.dc.inst = ii
    // the signature, in the generic context: the types of the $ parameters
    // that are not `type`, then the whole signature
    sv := gen_enter(c, &g)
    did := inst_enter(c, ii)
    c.cur_inst = cast(int, ii)
    fe := node(c, gf.node)
    for prm in ast.list_items(c.t, fe.a) {
        pn := node(c, prm)
        if pn.flags & ast.DOLLAR == 0 { continue }
        i := gen_index(&g, tok_name(c, pn.tok))
        if i < 0 { continue }
        t := type_expr(c, pn.a)
        if t != T_TYPE && t != T_ERR { c.syms.items[g.syms.items[i]].ty = t }
    }
    ty, rty := inst_signature(c, fi)
    if did { inst_leave(c, ii) }
    gen_leave(c, &g, sv)
    if ty != T_ERR {
        c.fns.items[nf].ty = ty
        c.fns.items[nf].rty = rty
        dc_body(c, nf, u)
    }
    c.dc.inst = 0
    restore(c, sv0)
}

// The type of generic name nm of generic fi in its pseudo-instance: an
// array length `[$N]` is an int, an argument `F($x)` of a type function
// is unknown (a type or a value), a `$` parameter has its declared type
// (set once the signature is entered), anything else is a type.
dc_name_type :: fn(c: *Checker, fi: int, nm: u32) -> u32 {
    gf := c.fns.items[fi]
    fl := &c.prog.files.items[gf.file]
    gt := &fl.parsed.tree
    tk := vec.view(&fl.lexed.toks)
    fe := gt.nodes.items[gf.node]
    r := T_TYPE
    for prm in ast.list_items(gt, fe.a) { r = name_use(gt, tk, gt.nodes.items[prm].a, nm, r) }
    for x in ast.list_items(gt, fe.b) { r = name_use(gt, tk, x, nm, r) }
    return r
}

// The type of nm after its uses in type expression n of tree t (r so far).
name_use :: fn(t: *ast.Ast, tk: []lex.Token, n: u32, nm: u32, r: u32) -> u32 {
    if n == 0 || r == T_INT { return r }
    nd := t.nodes.items[n]
    rr := r
    if nd.kind == .array_type {
        ln := t.nodes.items[nd.a]
        if ln.kind == .dollar && tk[ln.a].aux == nm { return T_INT }
    }
    if nd.kind == .call {
        for x in ast.list_items(t, nd.b) {
            xn := t.nodes.items[x]
            if xn.kind == .dollar && tk[xn.a].aux == nm { rr = T_UNKNOWN }
        }
    }
    k := ast.kids(t, n)
    while x := ast.next_kid(t, &k) { rr = name_use(t, tk, x, nm, rr) }
    return rr
}

// Checks the body of pseudo-instance function fi, in unit u: as
// check_inst_body does, but every statement, as in a non-generic body.
dc_body :: fn(c: *Checker, fi: int, u: int) {
    f := c.fns.items[fi]
    ii := f.inst
    inn := c.insts.items[ii]
    gen := inn.gen
    c.fns.items[fi].flags |= F_BUSY
    c.fns.items[fi].ebase = c.evals.n
    sv := enter(c, f.file, u, f.module)
    if c.fns.items[gen].flags & F_LOCALGEN != 0 { c.encl = gen }
    c.cur_inst = cast(int, ii)
    did := inst_enter(c, ii)
    fe := node(c, f.node)
    for k in 0..inn.nargs {
        nm := c.iargs.items[cast(int, inn.args) + 2 * k]
        is_param := false
        for prm in ast.list_items(c.t, fe.a) {
            pn := node(c, prm)
            if pn.flags & ast.DOLLAR != 0 && tok_name(c, pn.tok) == nm { is_param = true }
        }
        if is_param { continue }
        s := new_sym(c, Sym.{ kind = .const_, state = 2, name = nm, file = f.file, module = f.module,
            ty = dc_name_type(c, gen, nm), val = V_DEFER, flags = S_LOCAL | S_DEP })
        dc_set(c, s, dc_bit(c, nm))
        vec.push(&c.locals, c.a, Local.{ name = nm, sym = s })
    }
    fn_body(c, fi)
    if did { inst_leave(c, ii) }
    c.fns.items[fi].flags &= ~F_BUSY
    restore(c, sv)
}
