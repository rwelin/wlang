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
    mset:  vec.Vec(bool)    //   whether it was set (an unset constant is pending on every name)
    nf0:   int              // the first function of the check (its pseudo-instance's)
    nrep0: int              // the reports before it (an evaluation that fails after one reports nothing)
    want:  vec.Vec(u32)     // (node, expected type) of the expressions being checked
    rnode: u32              // the node err_at reports at (0: none)
    cnode: u32              // the last conversion: its node
    cty:   u32              //   and target type
}

// Is the code being checked that of the pseudo-instance?
dc_active :: fn(c: *Checker) -> bool { return c.dc.inst != 0 && c.cur_inst == cast(int, c.dc.inst) }

// The same, or the generic context of a call in it (inference and
// binding, c.md.dc_gen): where unknown bindings are pending.
dc_here :: fn(c: *Checker) -> bool { return dc_active(c) || c.md.dc_gen && c.dc.inst != 0 }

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

// The pending set of symbol s: a symbol from before the check has none; a
// constant of the check whose declaration set none (a local type, say) is
// taken to be pending on every name, so that nothing evaluates it.
dc_mask :: fn(c: *Checker, s: u32) -> u64 {
    i := cast(int, s) - c.dc.sbase
    if i < 0 { return 0 }
    if i < c.dc.masks.n && c.dc.mset.items[i] { return c.dc.masks.items[i] }
    if c.syms.items[s].kind == .const_ || c.syms.items[s].kind == .type_ { return dc_all(c) }
    return 0
}

dc_set :: fn(c: *Checker, s: u32, m: u64) {
    i := cast(int, s) - c.dc.sbase
    if i < 0 { return }
    while c.dc.masks.n <= i {
        vec.push(&c.dc.masks, c.a, 0)
        vec.push(&c.dc.mset, c.a, false)
    }
    c.dc.masks.items[i] = m
    c.dc.mset.items[i] = true
}

// Is v a function of the check (the pseudo-instance's code, which is
// never executed)?
dc_local_fn :: fn(c: *Checker, v: u32) -> bool {
    return v > V_DEFER && c.vals.items[v].kind == .fn_ && cast(int, c.vals.items[v].bits) >= c.dc.nf0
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
    case .quote: return 0
    case .fn_expr: return dc_all(c)     // its body may use any name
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
    if q.kind == .call || q.kind == .macro {
        if q.fn_ >= c.dc.nf0 { return true }
        for v in q.args {
            if v == V_DEFER || dc_local_fn(c, v) { return true }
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

// Is n, the condition of an if or the operand of a switch, a pending
// selection of a definition check: it uses a pending name and does not
// depend on a run-time value (ct_scan). That every binding makes it
// comptime-known, or selects each branch, is not checked. Then the checks that depend on the branch taken
// assume the one most favourable to the program (the M2a rule
// adjustment, generic.def.select): a statement terminates if some branch
// does (and then may end its block, FnCtx.pterm), and a break under it
// does not make its loop complete.
dc_pend_sel :: fn(c: *Checker, n: u32) -> bool {
    return dc_active(c) && pend_mask(c, n) != 0 && ct_scan(c, n) != 2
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
    c.dc.cnode = 0
    c.dc.cty = 0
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
    // the innermost expression being checked that is located there
    k := c.dc.want.n - 2
    while k >= 0 {
        w := c.dc.want.items[k]
        if cast(int, w) < len(c.nodes) && (c.nodes[w].tok == t || first_tok(c, w) == t) { return w }
        k -= 2
    }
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
    snap := dc_snap(c)
    nf := c.fns.n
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
    dc_rollback(c, snap)
    vec.free(&c.dc.names, c.a)
    vec.free(&c.dc.masks, c.a)
    vec.free(&c.dc.mset, c.a)
    vec.free(&c.dc.want, c.a)
    c.dc.on = false
    c.def_ns = now(c) - t0
}

// The side-effect channels of definition checks (I15), as they were before
// them. dc_rollback truncates the records to these lengths. Instantiations
// and functions are not truncated: those made by the checks are detached
// from their generics and retired, so that their ids, which key the
// expansions (Exp.inst), the marks and the constant-call cache, are never
// reused. Not rolled back: the types the checks created (c.tt, ctonly,
// type_inst only detached), symbols, values, expansions and their
// spliced nodes, marks, tags and the compile-time module.
DcSnap :: struct {
    fns:     int
    insts:   int
    types:   int
    jobs:    int
    edges:   int
    preqs:   int
    ctuses:  int
    matuses: int
    ccalls:  int
    cargs:   int
    uses:    int
    traps:   int
    bcalls:  int
    e901:    int
    statics: int
    units:   int
    bodies:  int
}

dc_snap :: fn(c: *Checker) -> DcSnap {
    return DcSnap.{ fns = c.fns.n, insts = c.insts.n, types = c.tt.types.n, jobs = c.jobs.n, edges = c.edges.n,
        preqs = c.preqs.n, ctuses = c.ctuses.n, matuses = c.matuses.n, ccalls = c.ccalls.n, cargs = c.cargs.n,
        uses = c.inst_uses.n, traps = c.traps.n, bcalls = c.bcalls.n, e901 = c.e901.n, statics = c.statics.n,
        units = c.n_units, bodies = c.n_bodies }
}

dc_rollback :: fn(c: *Checker, s: DcSnap) {
    ni := s.insts
    for fi in 0..s.fns {
        h := c.fns.items[fi].insts
        while h != 0 && cast(int, h) >= ni { h = c.insts.items[h].next }
        c.fns.items[fi].insts = h
        if cast(int, c.fns.items[fi].scratch) >= ni { c.fns.items[fi].scratch = 0 }
    }
    for t in s.types..c.type_inst.n { c.type_inst.items[t] = 0 }
    for i in ni..c.insts.n {
        inn := &c.insts.items[i]
        if len(inn.ty) > 0 && !inn.on {
            vec.free_slice(c.a, inn.ty)
            vec.free_slice(c.a, inn.sym)
            vec.free_slice(c.a, inn.val)
            inn.ty = []u32.{}
            inn.sym = []u32.{}
            inn.val = []u32.{}
        }
        inn.fn_ = -1            // retired (not counted, never lowered)
        inn.next = 0
    }
    c.jobs.n = s.jobs
    c.edges.n = s.edges
    c.preqs.n = s.preqs
    c.ctuses.n = s.ctuses
    c.matuses.n = s.matuses
    c.ccalls.n = s.ccalls
    c.cargs.n = s.cargs
    c.inst_uses.n = s.uses
    c.traps.n = s.traps
    c.bcalls.n = s.bcalls
    c.e901.n = s.e901
    c.statics.n = s.statics
    c.n_units = s.units
    c.n_bodies = s.bodies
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
    c.dc.mset.n = 0
    c.dc.names.n = 0
    c.dc.nf0 = c.fns.n
    c.dc.cnode = 0
    c.dc.cty = 0
    c.dc.nrep0 = c.defreps.n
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
    ii := new_inst(c, fi, &g, Inst.{ state = IS_READY, depth = 1, site_file = gf.file, parent = -1 })
    nf := c.insts.items[ii].fn_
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
        check_inst_body(c, nf)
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
