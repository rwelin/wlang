// lower/lstmt.w: statements, control flow, defers and asserts (ir.md §5).

// ---- blocks and defers ---------------------------------------------------------------------------

lower_block :: fn(l: *Lowerer, b: u32) {
    if b == 0 { return }
    push_scope(l)
    stmts(l, node(l, b).a)
    pop_scope(l, node(l, b).tok)
}

// The block b of a handler (node key) that holds when hold
// (err.trace.handler).
lower_hblock :: fn(l: *Lowerer, b: u32, key: u32, hold: bool) {
    push_hscope(l, key, hold)
    stmts(l, node(l, b).a)
    pop_scope(l, node(l, b).tok)
}

push_scope :: fn(l: *Lowerer) { vec.push(&l.scopes, l.a, Scope.{ first = l.defers.n }) }

// Opens the scope of the block of handler key; with hold (the block does
// work) the handler holds its source's record (trace_enter) until the
// scope is left, after its defers.
push_hscope :: fn(l: *Lowerer, key: u32, hold: bool) {
    push_scope(l)
    if !hold { return }
    l.scopes.items[l.scopes.n - 1].hold = true
    vec.push(&l.hstack, l.a, key)
    emit(l, Ins.{ op = .trace_enter })
}

// Closes the innermost scope; falling off its end (the token `exit`
// of the block or clause) runs its defers.
pop_scope :: fn(l: *Lowerer, exit: u32) {
    sc := l.scopes.items[l.scopes.n - 1]
    if l.reach {
        saved := trace_copy(l, exit)
        i := l.defers.n - 1
        while i >= sc.first {
            run_deferred(l, l.defers.items[i])
            i -= 1
        }
        l.tr.ctx = saved
    }
    if sc.hold {
        if l.reach { emit(l, Ins.{ op = .trace_release }) }
        l.hstack.n -= 1
    }
    l.defers.n = sc.first
    l.scopes.n -= 1
}

REL_NONE : u32 : 0xFFFF_FFFF

// Emits the defers of the scopes from the innermost down to scope `depth`
// (for break, continue and return), and after those of a handler's
// block the end of its hold: unconditional for rel = 0, none for
// REL_NONE (a return's push ended them), else if register rel is ok (a
// return's push did not happen). exit is the token of the statement
// that leaves.
defers_to :: fn(l: *Lowerer, depth: int, rel: u32, exit: u32) {
    saved := trace_copy(l, exit)
    defer l.tr.ctx = saved
    si := l.scopes.n - 1
    while si >= depth {
        first := l.scopes.items[si].first
        end := l.defers.n
        if si + 1 < l.scopes.n { end = l.scopes.items[si + 1].first }
        i := end - 1
        while i >= first {
            run_deferred(l, l.defers.items[i])
            i -= 1
        }
        if l.scopes.items[si].hold && rel != REL_NONE {
            if rel == 0 { emit(l, Ins.{ op = .trace_release }) } else { emit(l, Ins.{ op = .trace_release_ok, a = rel }) }
        }
        si -= 1
    }
}

tested :: fn(t: bool) -> u8 {
    if t { return ir.IRI_TESTED }
    return 0
}

run_deferred :: fn(l: *Lowerer, d: Deferred) {
    saved := l.stmt_tok
    stmt(l, d.node)
    l.stmt_tok = saved
}

stmts :: fn(l: *Lowerer, li: u32) {
    for s in list_items(l, li) {
        if !l.reach { return }
        marked, trap := stmt_mark(l, s)
        if marked && trap == 0 {
            // the rest of the block is statically unreachable (stmt.reach.static)
            emit(l, Ins.{ op = .unreachable })
            return
        }
        l.stmt_tok = first_tok(l, s)
        stmt(l, s)
    }
}

// The checker's mark of statement s (check.add_mark): (marked, trap).
stmt_mark :: fn(l: *Lowerer, s: u32) -> (bool, u32) {
    ii: u32 = 0
    if l.inst > 0 { ii = cast(u32, l.inst) }
    return check.mark_at(l.c, l.file, s, ii)
}

// The trap of x when it is a trap statement, excluded operand or
// contract clause (ct.trap.stmt), else 0.
trap_of :: fn(l: *Lowerer, x: u32) -> u32 {
    m, t := stmt_mark(l, x)
    if !m || t == check.SEL_MARK { return 0 }
    return t
}

// Is statement s left out: a disabled audit, even a trap statement? The
// trace plan (tr_stmt) asks the same.
skipped :: fn(l: *Lowerer, s: u32) -> bool {
    nd := node(l, s)
    return nd.kind == .assert_stmt && nd.flags & ast.AUDIT != 0 && !l.audits
}

// A statement, excluded operand or contract clause x whose own
// evaluation traps (a trap statement, ct.trap.stmt): lowered as its trap;
// true if so.
trapped :: fn(l: *Lowerer, x: u32) -> bool {
    t := trap_of(l, x)
    if t == 0 { return false }
    sv := l.cnode
    l.cnode = x
    trap_stmt(l, x, t)
    l.cnode = sv
    return true
}

// ---- statements ------------------------------------------------------------------------------------

stmt :: fn(l: *Lowerer, s: u32) {
    if skipped(l, s) || trapped(l, s) { return }
    sv := l.cnode
    l.cnode = s
    stmt_(l, s)
    l.cnode = sv
}

// An else-if s as stmt lowers it (a statement of its own), in the chain
// whose first condition not known at compile time is first.
else_if :: fn(l: *Lowerer, s: u32, first: u32) {
    if trapped(l, s) { return }
    sv := l.cnode
    l.cnode = s
    if_stmt(l, node(l, s), first)
    l.cnode = sv
}

stmt_ :: fn(l: *Lowerer, s: u32) {
    nd := node(l, s)
    switch nd.kind {
    case .const_decl:
        // local constants are folded; local functions are lowered on demand
    case .var_decl:
        var_decl(l, s, nd)
    case .define:
        define(l, nd, 0)
    case .assign:
        assign(l, nd, 0)
    case .or_else:
        inner := node(l, nd.a)
        if inner.kind == .define {
            define(l, inner, s)
        } else if inner.kind == .assign {
            assign(l, inner, s)
        } else {
            else_rhs(l, inner.a, l.scratch.items[..0], s)
        }
    case .op_assign:
        op_assign(l, s, nd)
    case .expr_stmt:
        en := node(l, nd.a)
        if en.kind == .macro_call || en.kind == .insert {
            r := check.expansion(l.c, l.file, nd.a, l.inst)
            if r != 0 { stmt(l, r) }
        } else if en.kind == .call {
            _ = call(l, nd.a)
        } else {
            _ = expr(l, nd.a)
        }
    case .block:
        if nd.flags & ast.NOSCOPE != 0 { stmts(l, nd.a) } else { lower_block(l, s) }
    case .if_stmt:
        if_stmt(l, nd, 0)
    case .while_stmt, .for_stmt:
        loop(l, s, nd, 0)
    case .labeled:
        loop(l, nd.a, node(l, nd.a), l.toks[nd.tok].aux)
    case .switch_stmt:
        switch_stmt(l, nd)
    case .return_stmt:
        return_stmt(l, s, nd)
    case .break_stmt, .continue_stmt:
        jump(l, nd)
    case .defer_stmt:
        vec.push(&l.defers, l.a, Deferred.{ node = nd.a })
    case .unsafe_block:
        lower_block(l, nd.a)
    case .assert_stmt:
        assert_stmt(l, nd)
    else:
        panic("lower: internal error (stmt)")
    }
}

// Does a local of type t live in memory (it contains an array by value)?
has_array :: fn(l: *Lowerer, t: u32) -> bool {
    bt := types.base(l.tt, t)
    switch types.kind(l.tt, bt) {
    case .array: return true
    case .opt: return has_array(l, types.get(l.tt, bt).elem)
    case .struct_t:
        for i in 0..types.count(l.tt, bt) {
            if has_array(l, types.field(l.tt, bt, i).ty) { return true }
        }
        return false
    case .union_t:
        for i in 0..types.count(l.tt, bt) {
            vt := types.variant(l.tt, bt, i).ty
            if vt != 0 && has_array(l, vt) { return true }
        }
        return false
    else: return false
    }
}

is_memory :: fn(l: *Lowerer, s: u32) -> bool {
    sy := l.c.syms.items[s]
    return sy.flags & check.S_BOXED != 0 || has_array(l, sy.ty)
}

// Declares local variable s with initial value v (0: the zero value).
declare_var :: fn(l: *Lowerer, s: u32, v: u32) {
    sy := l.c.syms.items[s]
    t := sy.ty
    if t == 0 || types.is_absorbing(l.tt, t) { panic("lower: internal error (declare_var)") }
    if is_memory(l, s) {
        bo := l.symbox.items[cast(int, s)]
        if bo == 0 {
            bo = alloc_box(l, tsize(l, t), ir.align(l.tt, t)) + 1
            l.symbox.items[cast(int, s)] = bo
        }
        fr := kframe(l, ptr_to(l, t), bo - 1)
        val := v
        if val == 0 && ir.needs_fill(l.tt, t) { val = kzero(l, t) }
        emit(l, Ins.{ op = .store, ty = t, a = fr, b = 0, c = val })
        return
    }
    if v != 0 && is_temp(l, v) && reg_ty(l, v) == t {
        mark_var(l, v)
        l.symreg.items[cast(int, s)] = v
        return
    }
    r := new_reg(l, t)
    mark_var(l, r)
    l.symreg.items[cast(int, s)] = r
    if v == 0 {
        emit(l, Ins.{ op = .zero, ty = t, dst = r })
    } else {
        mov(l, r, v)
    }
}

var_decl :: fn(l: *Lowerer, s: u32, nd: ast.Node) {
    sym := l.a_sym[s]
    if sym == 0 { panic("lower: internal error (var_decl)") }
    v: u32 = 0
    if nd.b != 0 { v = expr_to(l, nd.b, l.c.syms.items[sym].ty) }
    declare_var(l, sym, v)
}

// The values of a right-hand side for nl targets: one per value, or the
// results of one multi-result call.  want[i] is the type of target i (0:
// keep the value's own type).
rhs :: fn(l: *Lowerer, rl: u32, want: []u32, out: []u32) {
    nv := list_len(l, rl)
    nl := len(want)
    if nv == 1 && nl > 1 {
        cn := unparen(l, list_at(l, rl, 0))
        mode := LC_PLAIN
        ft := call_ftype(l, cn)
        if ft != 0 && types.nresults(l.tt, ft) + 1 == nl { mode = LC_DETAIL }
        res := call_m(l, cn, mode)
        if res == 0 { panic("lower: internal error (rhs)") }
        for i in 0..nl { out[i] = ir.list_at(l.m, res, i) }
        return
    }
    for i in 0..nv {
        v := list_at(l, rl, i)
        if want[i] != 0 { out[i] = expr_to(l, v, want[i]) } else { out[i] = expr(l, v) }
    }
}

is_blank :: fn(l: *Lowerer, n: u32) -> bool {
    nd := node(l, n)
    return nd.kind == .ident && intern_name(l, l.toks[nd.tok].aux) == "_"
}

// `:=`; oe is its else clause (0: none).
define :: fn(l: *Lowerer, nd: ast.Node, oe: u32) {
    nl := list_len(l, nd.a)
    want := vec.make(u32, l.a, nl)
    defer vec.free_slice(l.a, want)
    vals := vec.make(u32, l.a, nl)
    defer vec.free_slice(l.a, vals)
    for i in 0..nl {
        left := list_at(l, nd.a, i)
        s := l.a_sym[left]
        if s != 0 { want[i] = l.c.syms.items[s].ty }
    }
    if oe != 0 { else_rhs(l, list_at(l, nd.b, 0), vals, oe) } else { rhs(l, nd.b, want, vals) }
    if nl > 1 { copy_vars(l, vals) }
    for i in 0..nl {
        left := list_at(l, nd.a, i)
        s := l.a_sym[left]
        if s == 0 { continue }   // `_`
        sy := l.c.syms.items[s]
        if sy.node == left {
            declare_var(l, s, vals[i])
        } else {
            store_place(l, place(l, left), vals[i])
        }
    }
}

// Copies values that are variable registers (multiple assignment: values
// are taken before any store, stmt.assign.order).
copy_vars :: fn(l: *Lowerer, vals: []u32) {
    for i in 0..len(vals) {
        if l.rflag.items[cast(int, vals[i]) - 1] == 1 {
            d := new_reg(l, reg_ty(l, vals[i]))
            mov(l, d, vals[i])
            vals[i] = d
        }
    }
}

// `=`; oe is its else clause (0: none).
assign :: fn(l: *Lowerer, nd: ast.Node, oe: u32) {
    nl := list_len(l, nd.a)
    places := vec.make(Place, l.a, nl)
    defer vec.free_slice(l.a, places)
    want := vec.make(u32, l.a, nl)
    defer vec.free_slice(l.a, want)
    vals := vec.make(u32, l.a, nl)
    defer vec.free_slice(l.a, vals)
    for i in 0..nl {
        left := list_at(l, nd.a, i)
        if is_blank(l, left) {
            places[i] = Place.{ kind = P_BLANK }
            continue
        }
        places[i] = place(l, left)
        want[i] = places[i].ty
        if nl > 1 && places[i].kind == P_MEM { freeze_place(l, &places[i]) }
    }
    if oe != 0 { else_rhs(l, list_at(l, nd.b, 0), vals, oe) } else { rhs(l, nd.b, want, vals) }
    if nl > 1 { copy_vars(l, vals) }
    for i in 0..nl { store_place(l, places[i], vals[i]) }
}

// The right side v of a statement with else clause oe (stmt.else.*):
// evaluates it, runs the clause's block (which leaves) if the error is
// not ok or the optional is none, and otherwise continues with the values
// for the stores in out.  The checker put T_ERROR (a call of an error
// function) or the optional type on the clause.
else_rhs :: fn(l: *Lowerer, v: u32, out: []u32, oe: u32) {
    on := node(l, oe)
    ot := l.a_ty[oe]
    fail := new_block(l)
    cont := new_block(l)
    x: u32 = 0
    ret := on.flags & ast.RETURN != 0
    if ot == T_ERROR {
        nl := len(out)
        mode := LC_PLAIN
        names := on.c
        if ret {
            if list_len(l, names) > 0 { mode = LC_DETAIL } else if forwards(l, v) { mode = LC_FORWARD }
        } else if list_len(l, names) > 1 && !is_blank(l, list_at(l, names, 1)) {
            mode = LC_DETAIL
        }
        res := call_m(l, unparen(l, v), mode)
        for i in 0..nl { out[i] = ir.list_at(l.m, res, i) }
        e := ir.list_at(l.m, res, nl)
        br(l, op2(l, .ne, T_BOOL, T_ERROR, e, kint(l, T_ERROR, 0), 0), fail, cont)
        set_block(l, fail)
        if ret {
            else_return(l, on, e, res, nl)
            set_block(l, cont)
            return
        }
        for i in 0..list_len(l, names) {
            n := list_at(l, names, i)
            if !is_blank(l, n) { declare_var(l, l.a_sym[n], ir.list_at(l.m, res, nl + i)) }
        }
        // a handler whose source is the call (err.trace.handler 1)
        lower_hblock(l, on.b, on.b, l.trm == TRM_ON && !event_free(l, on.b))
    } else {
        x = expr(l, v)
        br(l, opt_present(l, x, ot), cont, fail)
        set_block(l, fail)
        lower_block(l, on.b)
    }
    if l.reach { jmp(l, cont) }
    set_block(l, cont)
    if ot != T_ERROR { out[0] = opt_payload(l, x, ot) }
}

// The return of `else return [.v]` on (stmt.else.return,
// stmt.else.return_variant) after a call with results res, whose error
// e (at index nl) is not ok: `_` for the other results, e, and with .v
// the detail .v(d) (.v for a payloadless variant).  Without .v the
// detail was forwarded by the call (LC_FORWARD) or is the zero value.
else_return :: fn(l: *Lowerer, on: ast.Node, e: u32, res: u32, nl: int) {
    if list_len(l, on.c) > 0 && has_slot(l, l.ftype) {
        ut := ldetail(l, l.ftype)
        ub := types.base(l.tt, ut)
        vt := node(l, list_at(l, on.c, 0)).tok
        vi := types.find_variant(l.tt, ub, intern.base(l.c.names, l.toks[vt].aux))
        pv: u32 = 0
        if types.variant(l.tt, ub, vi).ty != 0 { pv = ir.list_at(l.m, res, nl + 1) }
        emit(l, Ins.{ op = .dstore, ty = ut, a = union_value(l, ut, vi, pv) })
    }
    for i in 0..l.nres - 1 { assign_reg(l, l.res.items[i], poison_reg(l, types.result(l.tt, l.ftype, i))) }
    assign_reg(l, l.res.items[l.nres - 1], e)
    // err.trace.push: the handled error, still on top (stmt.else.return);
    // the ops read the result register, as a return's do, so that e's
    // interval ends at the assignment
    r := l.res.items[l.nres - 1]
    rel: u32 = 0
    hold := l.defers.n > 0
    if l.trm == TRM_ON {
        emit(l, Ins.{ op = .trace_ret, a = r, b = ir.tr_pack(l.hstack.n, ir.TR_TOP, 0, hold), site = site(l, .trace_, on.tok, 0) })
        rel = REL_NONE
    } else if l.trm == TRM_RUNTIME && l.rt_site != 0 {
        emit(l, Ins.{ op = .trace_ret, a = r, b = ir.tr_pack(0, ir.TR_NEW, 0, hold), site = l.rt_site })
    }
    pushed := l.trm == TRM_ON || l.trm == TRM_RUNTIME && l.rt_site != 0
    defers_to(l, 0, rel, on.tok)
    if hold && pushed { emit(l, Ins.{ op = .trace_exit, a = r }) }
    to_epilogue(l)
}

// Copies the variable registers a memory place depends on (multiple
// assignment: every place is evaluated before any store, stmt.assign.order).
freeze_place :: fn(l: *Lowerer, p: *Place) {
    old := p.reg
    if l.rflag.items[cast(int, old) - 1] == 1 {
        d := new_reg(l, reg_ty(l, old))
        mov(l, d, old)
        p.reg = d
    }
    for k in 0..p.n {
        if p.st[k].lenreg == old { p.st[k].lenreg = p.reg }
        x := p.st[k].idx
        if l.rflag.items[cast(int, x) - 1] == 1 {
            d := new_reg(l, reg_ty(l, x))
            mov(l, d, x)
            p.st[k].idx = d
        }
    }
}

op_assign :: fn(l: *Lowerer, s: u32, nd: ast.Node) {
    tok := first_tok(l, s)
    p := place(l, nd.a)
    p.tok = tok
    for i in 0..p.n { p.st[i].tok = tok }
    if p.kind == P_MEM && p.n > 0 { _ = resolve(l, &p) }
    old := load_place(l, p)
    shift := nd.op == .shl_assign || nd.op == .shr_assign
    v: u32 = 0
    if shift { v = expr(l, nd.b) } else { v = expr_to(l, nd.b, p.ty) }
    r := arith(l, nd.op, p.ty, old, v, tok)
    store_place(l, p, r)
}

// ---- control flow -------------------------------------------------------------------------------------

// Branches on an if/while condition (a bool, or `x := e` binding x to the
// payload of optional e in the true branch).
condition :: fn(l: *Lowerer, n: u32, tb: u32, fb: u32) {
    nd := node(l, n)
    if nd.kind == .cond_bind {
        ot := l.a_ty[nd.a]
        x := expr(l, nd.a)
        pr := opt_present(l, x, ot)
        br(l, pr, tb, fb)
        set_block(l, tb)
        pv := opt_payload(l, x, ot)
        if !is_temp(l, pv) {
            d := new_reg(l, reg_ty(l, pv))
            mov(l, d, pv)
            pv = d
        }
        mark_var(l, pv)
        l.symreg.items[cast(int, l.a_sym[n])] = pv
        return
    }
    cond(l, n, tb, fb)
    set_block(l, tb)
}

// An if statement of a chain whose first condition that is not
// comptime-known is first (0: none yet).
if_stmt :: fn(l: *Lowerer, nd: ast.Node, first0: u32) {
    // stmt.if.static: with a comptime-known condition only the selected
    // branch is part of the program, and ends the chain as its final else
    sel := check.static_sel(l.c, l.a_val, nd.a, node(l, nd.a))
    if sel != 0 {
        if sel == 1 {
            cn := node(l, nd.a)
            if cn.kind == .cond_bind && l.c.syms.items[cast(int, l.a_sym[nd.a])].kind != .const_ {
                // the binding of a comptime-known `v := e`, as a variable
                ot := l.a_ty[cn.a]
                pv := opt_payload(l, expr(l, cn.a), ot)
                if !is_temp(l, pv) {
                    d := new_reg(l, reg_ty(l, pv))
                    mov(l, d, pv)
                    pv = d
                }
                mark_var(l, pv)
                l.symreg.items[cast(int, l.a_sym[nd.a])] = pv
            }
            final_else(l, nd.b, first0)
        } else if nd.c != 0 {
            en := node(l, nd.c)
            if en.kind == .if_stmt { else_if(l, nd.c, first0) } else { final_else(l, nd.c, first0) }
        }
        return
    }
    first := first0
    if first == 0 { first = nd.a }
    tb := new_block(l)
    fb := new_block(l)
    join := new_block(l)
    if nd.c == 0 { fb = join }
    condition(l, nd.a, tb, fb)
    // err.trace.handler: a guarded block holds as the plan says
    hold := false
    if l.trm == TRM_ON && is_guard(l, nd.a) { hold = trace_take(l, nd.b).v != 0 }
    lower_hblock(l, nd.b, nd.b, hold)
    if l.reach { jmp(l, join) }
    if nd.c != 0 {
        set_block(l, fb)
        en := node(l, nd.c)
        if en.kind == .if_stmt { else_if(l, nd.c, first) } else { final_else(l, nd.c, first) }
        if l.reach { jmp(l, join) }
    }
    set_block(l, join)
}

// The final else block b of an if chain (after stmt.if.static): a
// handler that holds as the plan says when the chain's first condition
// is `s == ok` (err.trace.handler).
final_else :: fn(l: *Lowerer, b: u32, first: u32) {
    hold := false
    if l.trm == TRM_ON && first != 0 {
        g, _ := else_subject(l, first)
        if g { hold = trace_take(l, b).v != 0 }
    }
    lower_hblock(l, b, b, hold)
}

loop :: fn(l: *Lowerer, s: u32, nd: ast.Node, label: u32) {
    if nd.kind == .while_stmt {
        head := new_block(l)
        body := new_block(l)
        exit := new_block(l)
        jmp(l, head)
        set_block(l, head)
        vec.push(&l.loops, l.a, LoopCtx.{ label = label, brk = exit, cont = head, scopes = l.scopes.n })
        push_scope(l)   // the binding of `while x := e`
        condition(l, nd.a, body, exit)
        lower_block(l, nd.b)
        if l.reach { jmp(l, head) }
        l.scopes.n -= 1
        l.loops.n -= 1
        set_block(l, exit)
        return
    }
    if nd.kind != .for_stmt {
        stmt(l, s)
        return
    }
    for_stmt(l, nd, label)
}

for_stmt :: fn(l: *Lowerer, nd: ast.Node, label: u32) {
    h := nd.a
    hd := node(l, h)
    bsym := l.a_sym[h]
    head := new_block(l)
    body := new_block(l)
    cont := new_block(l)
    exit := new_block(l)
    tok := first_tok(l, hd.b)
    if hd.c != 0 {
        // a range
        t := l.a_ty[hd.b]
        lo := expr(l, hd.b)
        hi := expr_to(l, hd.c, t)
        if !is_temp(l, hi) && l.rflag.items[cast(int, hi) - 1] != 2 {
            d := new_reg(l, t)
            mov(l, d, hi)
            hi = d
        }
        i := new_reg(l, t)
        mark_var(l, i)
        mov(l, i, lo)
        if bsym != 0 { l.symreg.items[cast(int, bsym)] = i }
        jmp(l, head)
        set_block(l, head)
        c := op2(l, .lt, T_BOOL, t, i, hi, 0)
        br(l, c, body, exit)
        set_block(l, body)
        loop_body(l, nd, label, exit, cont)
        set_block(l, cont)
        emit(l, Ins.{ op = .addw, ty = t, dst = i, a = i, b = kint(l, t, 1) })
        jmp(l, head)
        set_block(l, exit)
        return
    }
    st := l.a_ty[hd.b]
    k := bkind(l, st)
    is_bytes := types.base(l.tt, st) == types.T_BYTES   // iterated like a []u8 (type.bytes.iter)
    if is_bytes { k = .slice }
    is_ref := hd.flags & ast.REF != 0
    idx := new_reg(l, T_INT)
    mark_var(l, idx)
    seq: u32 = 0         // the sequence (slice, string, array value) or a reference to the array
    frame := false
    et: u32 = 0
    ln: u32 = 0
    arr_val := false
    if k == .slice || k == .string {
        seq = expr(l, hd.b)
        if !is_temp(l, seq) {
            d := new_reg(l, st)
            mov(l, d, seq)
            seq = d
        }
        ln = extract(l, seq, 16, T_INT)
        et = elem(l, st)
        if k == .string { et = T_RUNE }
        if is_bytes { et = types.T_U8 }
    } else if k == .ptr {
        seq = expr(l, hd.b)
        at := types.base(l.tt, elem(l, st))
        et = types.get(l.tt, at).elem
        ln = kint(l, T_INT, cast(u64, types.get(l.tt, at).len))
    } else {
        // an array place or value
        bt := types.base(l.tt, st)
        et = types.get(l.tt, bt).elem
        ln = kint(l, T_INT, cast(u64, types.get(l.tt, bt).len))
        p := place(l, hd.b)
        if p.kind == P_MEM {
            seq = addr_place(l, p)
            frame = p.frame
        } else {
            seq = load_place(l, p)
            if !is_temp(l, seq) {
                d := new_reg(l, st)
                mov(l, d, seq)
                seq = d
            }
            arr_val = true
        }
    }
    step: u32 = 0
    if k == .string {
        step = new_reg(l, T_INT)
        mark_var(l, step)
    }
    mov(l, idx, kint(l, T_INT, 0))
    jmp(l, head)
    set_block(l, head)
    c := op2(l, .lt, T_BOOL, T_INT, idx, ln, 0)
    br(l, c, body, exit)
    set_block(l, body)
    // the element
    ev: u32 = 0
    if k == .string {
        ev = new_reg(l, T_RUNE)
        two := [2]u32.{ ev, step }
        args := [2]u32.{ seq, idx }
        emit(l, Ins.{ op = .intrin, dst = ir.list(l.m, two[..]), a = cast(u32, ir.Intrin.utf8_decode),
            b = ir.list(l.m, args[..]), site = site(l, .stale, tok, 0) })
    } else if arr_val {
        ev = new_reg(l, et)
        emit(l, Ins.{ op = .extracti, ty = et, dst = ev, a = seq, b = idx })
    } else {
        ref := new_reg(l, ptr_to(l, et))
        emit(l, Ins.{ op = .refidx, ty = reg_ty(l, ref), dst = ref, a = seq, b = idx })
        if is_ref {
            ev = ref
        } else {
            if !frame { emit(l, Ins.{ op = .chkgen, ty = reg_ty(l, ref), a = ref, site = site(l, .stale, tok, 0) }) }
            ev = new_reg(l, et)
            emit(l, Ins.{ op = .load, ty = et, dst = ev, a = ref, b = 0 })
        }
    }
    mark_var(l, ev)
    if bsym != 0 { l.symreg.items[cast(int, bsym)] = ev }
    if hd.a != 0 && bsym != 0 { l.symreg.items[cast(int, bsym) + 1] = idx }
    loop_body(l, nd, label, exit, cont)
    set_block(l, cont)
    if k == .string {
        emit(l, Ins.{ op = .addw, ty = T_INT, dst = idx, a = idx, b = step })
    } else {
        emit(l, Ins.{ op = .addw, ty = T_INT, dst = idx, a = idx, b = kint(l, T_INT, 1) })
    }
    jmp(l, head)
    set_block(l, exit)
}

loop_body :: fn(l: *Lowerer, nd: ast.Node, label: u32, exit: u32, cont: u32) {
    vec.push(&l.loops, l.a, LoopCtx.{ label = label, brk = exit, cont = cont, scopes = l.scopes.n })
    lower_block(l, nd.b)
    if l.reach { jmp(l, cont) }
    l.loops.n -= 1
}

jump :: fn(l: *Lowerer, nd: ast.Node) {
    li := l.loops.n - 1
    if nd.a != 0 {
        name := l.toks[nd.a].aux
        while li >= 0 && l.loops.items[li].label != name { li -= 1 }
    }
    if li < 0 { panic("lower: internal error (jump)") }
    lp := l.loops.items[li]
    defers_to(l, lp.scopes, 0, nd.tok)
    if nd.kind == .break_stmt { jmp(l, lp.brk) } else { jmp(l, lp.cont) }
}

return_stmt :: fn(l: *Lowerer, s: u32, nd: ast.Node) {
    tr := trace_case(l, s, nd)
    nv := list_len(l, nd.a)
    vals := vec.make(u32, l.a, l.nres + 1)
    defer vec.free_slice(l.a, vals)
    has_blank := false
    if nv == 1 && (l.nres > 1 || forwards(l, list_at(l, nd.a, 0))) {
        v := unparen(l, list_at(l, nd.a, 0))
        mode := LC_PLAIN
        if forwards(l, v) { mode = LC_FORWARD }
        rl := call_m(l, v, mode)
        if rl == 0 { panic("lower: internal error (return_stmt)") }
        for i in 0..l.nres { vals[i] = ir.list_at(l.m, rl, i) }
    } else {
        for i in 0..l.nres {
            v := list_at(l, nd.a, i)
            rt := types.result(l.tt, l.ftype, i)
            if is_blank(l, v) {
                vals[i] = poison_reg(l, rt)
                has_blank = true
            } else {
                vals[i] = expr_to(l, v, rt)
            }
        }
    }
    if has_blank {
        e := vals[l.nres - 1]
        isnt := op2(l, .ne, T_BOOL, T_ERROR, e, kint(l, T_ERROR, 0), 0)
        emit(l, Ins.{ op = .chk, ty = T_BOOL, a = isnt, site = site(l, .placeholder, nd.tok, 0) })
    }
    // err.trace.push: the record, held while the detail operand and the
    // defers run (docs/ir.md §4.10)
    detail := nv == l.nres + 1
    hold := tr.push && (detail || l.defers.n > 0)
    if tr.push { tr.b = tr.b | ir.tr_pack(0, 0, 0, hold) }
    if detail {
        // err.detail.eval: the detail operand, only when the error is not ok
        e := vals[l.nres - 1]
        isnt := op2(l, .ne, T_BOOL, T_ERROR, e, kint(l, T_ERROR, 0), 0)
        bd := new_block(l)
        bj := new_block(l)
        br(l, isnt, bd, bj)
        set_block(l, bd)
        if tr.push { emit(l, Ins.{ op = .trace_ret, a = e, b = tr.b, site = tr.site }) }
        d := ldetail(l, l.ftype)
        dn := list_at(l, nd.a, l.nres)
        if !trapped(l, dn) {
            dv := expr_to(l, dn, d)
            if has_slot(l, l.ftype) { emit(l, Ins.{ op = .dstore, ty = d, a = dv }) }
            if tr.push && l.defers.n == 0 { emit(l, Ins.{ op = .trace_exit, a = e }) }
            jmp(l, bj)
        }
        set_block(l, bj)
    }
    for i in 0..l.nres { assign_reg(l, l.res.items[i], vals[i]) }
    rel: u32 = 0
    if tr.push {
        r := l.res.items[l.nres - 1]
        if !detail { emit(l, Ins.{ op = .trace_ret, flags = tested(tr.tested), a = r, b = tr.b, site = tr.site }) }
        rel = REL_NONE
        if tr.tested { rel = r }
        // with a detail, the push happened in its branch: the holds end there if the error is not ok
    }
    defers_to(l, 0, rel, nd.tok)
    if tr.push && l.defers.n > 0 {
        r := l.res.items[l.nres - 1]
        emit(l, Ins.{ op = .trace_exit, flags = tested(tr.tested), a = r })
    }
    to_epilogue(l)
}

// How a return pushes (err.trace.push, err.trace.runtime).
TrRet :: struct {
    push: bool          // it may push
    tested: bool        // whether it pushes depends on its error result (not known not ok)
    b:    u32           // the operand of trace_ret(_if)
    site: u32
}

trace_case :: fn(l: *Lowerer, s: u32, nd: ast.Node) -> TrRet {
    r := TrRet.{}
    if !l.err_last || l.trm == TRM_OFF { return r }
    nv := list_len(l, nd.a)
    e: u32 = 0           // the error operand (0: a forwarded call)
    if nv == 0 { return r }
    if !(nv == 1 && (l.nres > 1 || forwards(l, list_at(l, nd.a, 0)))) { e = list_at(l, nd.a, l.nres - 1) }
    known_bad := false
    if e != 0 {
        ev := l.a_val[e]
        if known(ev) {
            if l.c.vals.items[ev].bits == 0 {
                if l.trm == TRM_ON { _ = trace_take(l, s) }
                return r
            }
            known_bad = true
        }
    }
    if l.trm == TRM_RUNTIME {
        if l.rt_site == 0 { return r }
        r.push = true
        r.tested = !known_bad
        r.b = ir.tr_pack(0, ir.TR_NEW, 0, false)
        r.site = l.rt_site
        return r
    }
    d := trace_take(l, s)
    if d.v == TR_NONE { return r }
    r.push = true
    r.tested = !known_bad && d.v != ir.TR_HANDLED
    i := 0
    if d.v == ir.TR_HANDLED {
        j := l.hstack.n - 1
        while j >= 0 && l.hstack.items[j] != d.h { j -= 1 }
        if j < 0 { panic("lower: internal error (trace handler)") }
        i = l.hstack.n - 1 - j
    }
    r.b = ir.tr_pack(l.hstack.n, d.v, i, false)
    r.site = site(l, .trace_, nd.tok, 0)
    return r
}

// err.detail.forward: is the single return operand v a call whose detail
// type is identical to this function's (not NoDetail)?
forwards :: fn(l: *Lowerer, v: u32) -> bool {
    ft := call_ftype(l, unparen(l, v))
    if ft == 0 || l.ftype == 0 { return false }
    d := types.detail(l.tt, ft)
    nr := types.nresults(l.tt, ft)
    return d != 0 && d == types.detail(l.tt, l.ftype) && types.result(l.tt, ft, nr - 1) == T_ERROR
}

// ---- switch (§8.7) -------------------------------------------------------------------------------------

switch_stmt :: fn(l: *Lowerer, nd: ast.Node) {
    ot := l.a_ty[nd.a]
    x := expr(l, nd.a)
    ut := ot
    if bkind(l, ot) == .ptr {
        ut = elem(l, ot)
        x = load_place(l, Place.{ kind = P_MEM, reg = x, ty = ut, tok = first_tok(l, nd.a) })
    }
    k := bkind(l, ut)
    key := x
    keyt := ut
    ub := types.base(l.tt, ut)
    if k == .union_t {
        keyt = T_U8
        if ir.union_tag_size(l.tt, ub) == 2 { keyt = types.T_U16 }
        key = extract(l, x, 0, keyt)
    } else if k == .any {
        keyt = T_U32
        key = extract(l, x, 16, T_U32)
    }
    join := new_block(l)
    deflt: u32 = 0
    pairs: vec.Vec(u32)
    defer vec.free(&pairs, l.a)
    nc := list_len(l, nd.b)
    blocks := vec.make(u32, l.a, nc)
    defer vec.free_slice(l.a, blocks)
    // stmt.switch.static: the checker marks the clause that a comptime-known
    // operand selects, the only one lowered
    for ci in 0..nc {
        cl := list_at(l, nd.b, ci)
        m, mk := stmt_mark(l, cl)
        if m && mk == check.SEL_MARK {
            bk := new_block(l)
            jmp(l, bk)
            lower_clause(l, nd, cl, x, k, ub, bk)
            if l.reach { jmp(l, join) }
            set_block(l, join)
            return
        }
    }
    for ci in 0..nc {
        cl := list_at(l, nd.b, ci)
        cn := node(l, cl)
        bk := new_block(l)
        blocks[ci] = bk
        if cn.flags & ast.ELSE != 0 {
            deflt = bk
            continue
        }
        for v in list_items(l, cn.a) {
            bits: u64 = 0
            if k == .union_t {
                item := v
                if node(l, v).kind == .call { item = node(l, v).a }
                inn := node(l, item)
                nt := inn.tok
                if inn.kind == .implicit_sel { nt = inn.a }
                bits = cast(u64, types.find_variant(l.tt, ub, l.toks[nt].aux))
            } else if k == .any {
                tn := v
                if node(l, v).kind == .call { tn = node(l, v).a }
                tv := l.a_val[tn]
                if known(tv) && l.c.vals.items[tv].kind == .type_ { bits = cast(u64, tid_of(l, cast(u32, l.c.vals.items[tv].bits))) }
            } else {
                vv := l.a_val[v]
                if !known(vv) { panic("lower: internal error (switch_stmt)") }
                xv := l.c.vals.items[vv]
                bits = xv.bits
                if xv.kind == .err_ { bits = err_of(l, xv.bits) }
            }
            vec.push(&pairs, l.a, ir.add_const(l.m, bits))
            vec.push(&pairs, l.a, bk)
        }
    }
    if deflt == 0 {
        deflt = new_block(l)
        emit_in(l, deflt, Ins.{ op = .unreachable })
    }
    emit(l, Ins.{ op = .switch_, ty = keyt, a = key, b = ir.list(l.m, vec.view(&pairs)), c = deflt })
    for ci in 0..nc {
        lower_clause(l, nd, list_at(l, nd.b, ci), x, k, ub, blocks[ci])
        if l.reach { jmp(l, join) }
    }
    set_block(l, join)
}

// Lowers clause cl of switch nd (operand x, of base kind k and base type
// ub) in block bk.
lower_clause :: fn(l: *Lowerer, nd: ast.Node, cl: u32, x: u32, k: types.Kind, ub: u32, bk: u32) {
    cn := node(l, cl)
    set_block(l, bk)
    hold := false
    if l.trm == TRM_ON && is_err_switch(l, nd) && clause_guarded(l, nd, cl) { hold = trace_take(l, cl).v != 0 }
    push_hscope(l, cl, hold)
    if cn.flags & ast.ELSE == 0 && list_len(l, cn.a) == 1 {
        v := list_at(l, cn.a, 0)
        bs := l.a_sym[v]
        if node(l, v).kind == .call && bs != 0 && l.c.syms.items[cast(int, bs)].kind != .const_ {
            bt := l.c.syms.items[bs].ty
            pv: u32 = 0
            if k == .union_t {
                pv = extract(l, x, ir.union_payload_off(l.tt, ub), bt)
            } else {
                ref := extract(l, x, 0, ptr_to(l, bt))
                pv = load_place(l, Place.{ kind = P_MEM, reg = ref, ty = bt, tok = first_tok(l, nd.a) })
            }
            if !is_temp(l, pv) {
                d := new_reg(l, bt)
                mov(l, d, pv)
                pv = d
            }
            mark_var(l, pv)
            l.symreg.items[cast(int, bs)] = pv
        }
    }
    stmts(l, cn.b)
    pop_scope(l, cn.tok)
}

// ---- assert ----------------------------------------------------------------------------

assert_stmt :: fn(l: *Lowerer, nd: ast.Node) {
    is_audit := nd.flags & ast.AUDIT != 0
    if is_audit && !l.audits { return }
    kind := ir.SiteKind.assert_
    if is_audit { kind = .audit_ }
    if nd.b == 0 {
        cv := cond_expr(l, nd.a)
        emit(l, Ins.{ op = .chk, ty = T_BOOL, a = cv, site = cond_site(l, kind, nd.tok, nd.a) })
        return
    }
    okb := new_block(l)
    fail := new_block(l)
    sc := l.cond
    l.cond = true       // err.trace.cond: the condition and the message arguments
    cond(l, nd.a, okb, fail)
    set_block(l, fail)
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    if list_len(l, nd.c) > 0 {
        mm, mt := stmt_mark(l, list_at(l, nd.c, 0))
        if mm && mt != 0 {
            // a trapping message argument (an excluded operand, ct.trap.stmt)
            r := check.trap_rec(l.c, mt)
            if !r.ctop { _ = prefix_list(l, nd.c, r.node) }
            if l.reach { trap_at(l, r) }
            if l.reach { emit(l, Ins.{ op = .unreachable }) }
            set_block(l, okb)
            return
        }
    }
    for x in list_items(l, nd.c) { vec.push(&regs, l.a, expr(l, x)) }
    l.cond = sc
    s := cond_site(l, kind, nd.tok, nd.a)
    set_fmt(l, s, lex.string_value(l.lx, nd.b))
    emit(l, Ins.{ op = .trap, a = ir.list(l.m, vec.view(&regs)), site = s })
    set_block(l, okb)
}

// ---- trap statements (ct.trap.stmt) -------------------------------------------------------

// Trap statement s (or excluded operand s) with the checker's trap ti:
// what source order evaluates before the trapping operation, then the
// trap (ir.md §5).
trap_stmt :: fn(l: *Lowerer, s: u32, ti: u32) {
    r := check.trap_rec(l.c, ti)
    if !r.ctop {
        // the path from s to the trap, once: prefix asks of each node on it
        // (and of their siblings) whether it contains the trap
        sp := l.tpath
        st := l.tpath_t
        l.tpath = vec.Vec(u32).{}
        _ = check.contains_in(l.c, l.t, l.file, l.inst, s, r.node, &l.tpath)
        l.tpath_t = r.node
        _ = prefix_stmt(l, s, r.node)
        vec.free(&l.tpath, l.c.a)
        l.tpath = sp
        l.tpath_t = st
    }
    if l.reach { trap_at(l, r) }
    if l.reach { emit(l, Ins.{ op = .unreachable }) }
}

// The parts of statement (or excluded operand) s evaluated before node t.
prefix_stmt :: fn(l: *Lowerer, s: u32, t: u32) -> bool {
    nd := node(l, s)
    switch nd.kind {
    case .expr_stmt: return prefix(l, nd.a, t)
    case .var_decl: return prefix(l, nd.b, t)
    case .define: return prefix_list(l, nd.b, t)
    case .assign:
        // the left places, without their checks (expr.order.checks), then the values
        for p in list_items(l, nd.a) {
            if contains(l, p, t) { return prefix(l, p, t) }
            if !is_blank(l, p) { _ = place(l, p) }
        }
        return prefix_list(l, nd.b, t)
    case .op_assign:
        // `p op= e` loads p first
        if contains(l, nd.a, t) { return prefix(l, nd.a, t) }
        p := place(l, nd.a)
        if p.kind == P_MEM && p.n > 0 { _ = resolve(l, &p) }
        _ = load_place(l, p)
        return prefix(l, nd.b, t)
    case .or_else: return prefix_stmt(l, nd.a, t)
    case .return_stmt: return prefix_list(l, nd.a, t)
    case .if_stmt, .while_stmt, .assert_stmt:
        cn := node(l, nd.a)
        if cn.kind == .cond_bind { return prefix(l, cn.a, t) }
        return prefix(l, nd.a, t)
    case .switch_stmt: return prefix(l, nd.a, t)
    case .for_stmt:
        h := node(l, nd.a)
        if prefix(l, h.b, t) { return true }
        return prefix(l, h.c, t)
    else:
        // an excluded operand, or a statement whose trap is a compile-time operand
        if contains(l, s, t) { return prefix(l, s, t) }
        return false
    }
}

prefix_list :: fn(l: *Lowerer, li: u32, t: u32) -> bool {
    for x in list_items(l, li) {
        if prefix(l, x, t) { return true }
    }
    return false
}

// Lowers, in evaluation order, the parts of expression n that are
// evaluated before node t; true if t is in n (then nothing after it is
// lowered).  Without t, n is lowered for its effects.
prefix :: fn(l: *Lowerer, n: u32, t: u32) -> bool {
    if n == 0 { return false }
    if n == t { return true }
    if !contains(l, n, t) {
        effects(l, n)
        return false
    }
    nd := node(l, n)
    if nd.kind == .insert || nd.kind == .macro_call { return prefix(l, check.expansion(l.c, l.file, n, l.inst), t) }
    k := ast.kids(l.t, n)
    while x := ast.next_kid(l.t, &k) {
        if prefix(l, x, t) { return true }
    }
    return true
}

// Lowers expression n for its effects, where it has any.
effects :: fn(l: *Lowerer, n: u32) {
    if n == 0 || known(l.a_val[n]) { return }
    t := l.a_ty[n]
    nd := node(l, n)
    if nd.kind == .fn_expr || nd.kind == .quote || nd.kind == .ident { return }
    if t != 0 && !types.is_absorbing(l.tt, t) && t != types.T_TYPE && !check.ct_only_type(l.c, t) {
        if nd.kind == .call { _ = call(l, n) } else { _ = expr(l, n) }
        return
    }
    k := ast.kids(l.t, n)
    while x := ast.next_kid(l.t, &k) { effects(l, x) }
}

// Is node x in the subtree of node n (the current file)?
contains :: fn(l: *Lowerer, n: u32, x: u32) -> bool {
    if x != l.tpath_t || x == 0 { return check.contains_in(l.c, l.t, l.file, l.inst, n, x, none) }
    for y in vec.view(&l.tpath) {
        if y == n { return true }
    }
    return false
}

// The trapping operation of trap r: an unfolded fold traps by itself; a
// call of an invalid instantiation evaluates its arguments first; then the
// trap with the report fixed at check time (trap.report.*).
trap_at :: fn(l: *Lowerer, r: check.TrapRec) {
    if r.kind == .fold {
        effects(l, r.node)
        return
    }
    if r.kind == .invalid {
        nd := node(l, r.node)
        if nd.kind == .call {
            for x in list_items(l, nd.b) { effects(l, x) }
        }
    }
    p := r.rep
    st := ir.Site.{ kind = p.kind, file = p.file, off = p.off, func = l.f }
    if p.file < 0 { st.file = l.file; st.off = tok_pos(l, r.tok) }
    if len(p.cond) > 0 {
        off := ir.data_string(l.m, p.cond)
        st.cond = cast(int, off)
        st.cond_end = cast(int, off) + len(p.cond)
        st.cond_data = true
    }
    if len(p.notes) > 0 { st.notes = ir.Span.{ off = ir.data_string(l.m, p.notes), len = cast(u32, len(p.notes)) } }
    if len(p.func) > 0 { st.name = ir.Span.{ off = ir.data_string(l.m, p.func), len = cast(u32, len(p.func)) } }
    s := ir.add_site(l.m, st)
    set_fmt(l, s, p.msg)
    emit(l, Ins.{ op = .trap, a = ir.list(l.m, []u32.{}), site = s })
}
