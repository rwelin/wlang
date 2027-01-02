// check/trap.w: traps that depend on the compile-time parameters of an
// instantiation (spec §12.4: ct.dep.param, stmt.eval.own, ct.must.exec,
// ct.trap.dep, ct.trap.fail, ct.trap.stmt).
//
// While an instantiation's body is checked, a fold, query, evaluation or
// call that would be an error for its compile-time arguments, in an
// expression that depends on them (`dep`), is recorded instead (a TrapRec):
//
//   fold       left unfolded: a run-time operation with constant operands
//   query      a type builtin whose requirement fails
//   eval       a compile-time evaluation that traps
//   invalid    a call of an invalid instantiation (clause or signature)
//   call       a call of an instantiation that may turn out doomed
//   constarg   a call whose constant-argument clause fails (fn.requires.const_args)
//
// Queries, evaluations and calls of invalid instantiations make their
// statement (or excluded operand) a trap statement: the checker marks it
// (add_mark) and the lowerer evaluates it in source order up to the trap.
// After all bodies are checked, `doomed` decides which instantiations have a
// must-execute dependent trap (a least fixed point over the calls) and
// reports, at their boundary calls, each root witness once.
//
//    main ──boundary──▶ helper(i64) ──must──▶ first_name(i64) ──must──▶ field_info(i64, 0)
//                         doomed (step 2)        doomed (step 1)          the root witness:
//                                                                         E0444, with the chain

pub TK :: enum u8 { fold; query; eval; invalid; call; constarg }

pub TrapRec :: struct {
    pub kind:   TK
    pub inst:   u32         // the instantiation whose code contains it
    pub unit:   int         // the unit of that check
    pub file:   int
    pub node:   u32         // the trapping expression, or the call
    pub tok:    u32         // its location
    pub stmt:   u32         // its trap statement or excluded operand (0: lowered in place)
    pub must:   bool        // ct.must.exec
    pub sno:    int         // the order key (ct.trap.fail): the statement ordinal,
    pub ctop:   bool        //   compile-time operands first (also: it traps before the statement's run-time operands),
    pub off:    int         //   the token offset
    pub code:   int         // its error as a witness (E0441–E0444, E0607, E0608, E0901)
    pub msg:    string
    pub callee: u32         // invalid, call: the instantiation called
    pub rep:    TrapReport  // a trap statement's report (trap.report.*)
    pub active: bool        // constarg: the clause is violated (decided after checking)
    reported:   bool        // a root witness that was reported
}

// The report of a trap statement, fixed at check time (§17: trap.report.query,
// trap.report.clause, trap.report.eval).  A fold has none: its operation is
// lowered and traps itself.
pub TrapReport :: struct {
    pub kind:  ir.SiteKind
    pub msg:   string       // the message, as a trap format ('%' written "%%")
    pub file:  int          // the location (-1: none)
    pub off:   int
    pub func:  string       // the display name shown ("": the containing function)
    pub cond:  string       // the condition line ("": none)
    pub notes: string       // the "called from" lines
}

// A statically reachable call of an instantiation that does not depend on
// the caller's compile-time parameters (a boundary call, ct.trap.fail).
pub BCall :: struct {
    inst:  u32
    unit:  int
    file:  int
    tok:   u32
    evald: bool             // in an evaluated position
}

// A trap captured by an evaluation of the current context (c.capture > 0).
pub Captured :: struct {
    set:   bool
    rep:   TrapReport
    text:  string           // the compile-time report, for an E0901 message
}

// ---- the context of a site ---------------------------------------------------------------------

// Is the site being checked one that must execute (ct.must.exec)?
must_exec :: fn(c: *Checker) -> bool { return c.ibody && c.fc.cond == 0 && !c.fc.exited }


// A statement begins: its own evaluation (stmt.eval.own) is collected.
pub StmtCtx :: struct {
    tstmt: u32
    tpend: u32
    unf:   u32
}

stmt_begin :: fn(c: *Checker, s: u32) -> StmtCtx {
    sv := StmtCtx.{ tstmt = c.fc.tstmt, tpend = c.fc.tpend, unf = c.fc.unf }
    c.fc.tstmt = s
    c.fc.tpend = 0
    c.fc.unf = 0
    c.fc.ord += 1
    return sv
}

// The statement s ends: if a trap was recorded in its own evaluation it is
// a trap statement, which terminates (stmt.term.def) and ends the
// reachable code (stmt.reach.static).
stmt_end :: fn(c: *Checker, s: u32, sv: StmtCtx, term: bool) -> bool {
    t := term
    if c.fc.tpend != 0 {
        add_mark(c, s, c.fc.tpend)
        c.fc.sdead = true
        t = true
    }
    c.fc.tstmt = sv.tstmt
    c.fc.tpend = sv.tpend
    c.fc.unf = sv.unf
    return t
}

// An excluded operand x begins (the right operand of && and ||, the
// message arguments of assert, the detail operand of return): it has its
// own evaluation, which does not must execute.
excl_begin :: fn(c: *Checker, x: u32) -> StmtCtx { return own_begin(c, x, 1) }

excl_end :: fn(c: *Checker, x: u32, sv: StmtCtx) -> bool {
    t := own_end(c, x, sv, 1)
    // a trapping excluded operand has no value: to its statement it is as
    // an unfolded fold, which a comptime-required position or a static
    // selection makes a trap statement (fold_needed)
    if t != 0 { c.fc.unf = t }
    return t != 0
}

// A contract clause x (its expression) has its own evaluation: a trap in it
// takes the place of the clause's check (ct.trap.stmt). It must execute,
// except an audit clause (ct.must.exec).
clause_begin :: fn(c: *Checker, x: u32, aud: bool) -> StmtCtx {
    k := 0
    if aud { k = 1 }
    return own_begin(c, x, k)
}

clause_end :: fn(c: *Checker, x: u32, sv: StmtCtx, aud: bool) {
    k := 0
    if aud { k = 1 }
    _ = own_end(c, x, sv, k)
}

// The own evaluation of x begins, conditional if cond is 1.
own_begin :: fn(c: *Checker, x: u32, cond: int) -> StmtCtx {
    sv := StmtCtx.{ tstmt = c.fc.tstmt, tpend = c.fc.tpend, unf = c.fc.unf }
    c.fc.tstmt = x
    c.fc.tpend = 0
    c.fc.unf = 0
    c.fc.cond += cond
    return sv
}

// It ends: a trap in it marks x; returns the trap (0: none).
own_end :: fn(c: *Checker, x: u32, sv: StmtCtx, cond: int) -> u32 {
    t := c.fc.tpend
    if t != 0 { add_mark(c, x, t) }
    c.fc.cond -= cond
    c.fc.tstmt = sv.tstmt
    c.fc.tpend = sv.tpend
    c.fc.unf = sv.unf
    return t
}

// ---- recording ---------------------------------------------------------------------------------

// Records a dependent trap of kind k at expression n (current file), with
// its error as a witness (code, msg), if n is in the code of the
// instantiation being checked and depends on its compile-time parameters;
// false otherwise (the caller reports the error as usual).
dep_trap :: fn(c: *Checker, k: TK, n: u32, code: int, msg: string) -> bool {
    if !c.ibody || c.cur_inst <= 0 || c.dead > 0 || !dep(c, n) { return false }
    _ = new_trap(c, k, n, code, msg)
    return true
}

new_trap :: fn(c: *Checker, k: TK, n: u32, code: int, msg: string) -> u32 {
    t := first_tok(c, n)
    vec.push(&c.traps, c.a, TrapRec.{ kind = k, inst = cast(u32, c.cur_inst), unit = c.unit, file = c.file, node = n,
        tok = t, must = must_exec(c), sno = c.fc.ord, ctop = c.ct_ctx > 0 || c.tpos > 0 || k == .eval, off = tok_pos(c, t),
        code = code, msg = msg, active = k != .constarg })
    i := cast(u32, c.traps.n - 1)
    if k == .fold {
        c.fc.unf = i
    } else if k == .query || k == .eval || k == .invalid {
        stmt_trap(c, i)
    }
    return i
}

// Trap i makes the current statement (or excluded operand) a trap
// statement; the first one in source order, compile-time operands first,
// is the one that traps (ct.trap.stmt).
stmt_trap :: fn(c: *Checker, i: u32) {
    c.traps.items[cast(int, i)].stmt = c.fc.tstmt
    p := c.fc.tpend
    if p == 0 || c.traps.items[cast(int, i)].ctop && !c.traps.items[cast(int, p)].ctop { c.fc.tpend = i + 0 }
}

// An unfolded fold of the current statement within node n (current file),
// 0 if none: a comptime-required position or a static selection needs its
// value, so the statement is a trap statement (ct.trap.dep).
unfolded_in :: fn(c: *Checker, n: u32) -> u32 {
    u := c.fc.unf
    if u == 0 || c.traps.items[cast(int, u)].file != c.file { return 0 }
    if !contains(c, n, c.traps.items[cast(int, u)].node) { return 0 }
    return u
}

// Is node x in the subtree of node n (current file)?
contains :: fn(c: *Checker, n: u32, x: u32) -> bool { return contains_in(c, c.t, c.file, cur_inst(c), n, x) }

// The same in tree t of file f, with the expansions of instantiation ii
// (the parser numbers a subtree's nodes before its root; an expansion's
// nodes come later).
pub contains_in :: fn(c: *Checker, t: *ast.Ast, f: int, ii: int, n: u32, x: u32) -> bool {
    if n == 0 { return false }
    if n == x { return true }
    nd := t.nodes.items[n]
    if nd.kind == .insert || nd.kind == .macro_call {
        e := expansion(c, f, n, ii)
        return e != 0 && contains_in(c, t, f, ii, e, x)
    }
    if x > n { return false }
    k := ast.kids(t, n)
    while y := ast.next_kid(t, &k) {
        if contains_in(c, t, f, ii, y, x) { return true }
    }
    return false
}

// E0486 at n would be reported because an unfolded dependent fold in it has
// no value, and n refers to no run-time local: the statement is a trap
// statement instead (ct.trap.dep, I10).
fold_needed :: fn(c: *Checker, n: u32) -> bool {
    u := unfolded_in(c, n)
    if u == 0 || ct_scan(c, n) == 2 { return false }
    stmt_trap(c, u)
    return true
}

// The header n of a statement (a condition, a `for` head, a `switch`
// operand, the left operand of && or ||) has no value because of a
// dependent trap: the statement is a trap statement, and its branches,
// body, clauses or right operand are statically unreachable
// (stmt.reach.static). The caller skips them.
header_trap :: fn(c: *Checker, n: u32) -> bool {
    if !c.ibody { return false }
    return c.fc.tpend != 0 || fold_needed(c, n)
}

// ---- captured evaluation traps (trap.report.eval) ------------------------------------------------

// Fills c.cap from the failed query q (status trap): the report of the
// compile-time trap, as a trap statement reports it (trap.report.eval).
capture_trap :: fn(c: *Checker, q: *CtQuery) {
    r := TrapReport.{ kind = q.ekind, file = q.efile, off = q.eoff }
    r.msg = double_pct(c, bytes_str(c, q.emsg))
    r.func = clone(c, q.efunc)
    r.cond = clone(c, q.econd)
    r.notes = bytes_str(c, q.eframes)
    c.cap = Captured.{ set = true, rep = r, text = ct_msg(c, "compile-time trap: ", q.report) }
}

bytes_str :: fn(c: *Checker, b: []u8) -> string {
    r, e := str.from_bytes(c.ma, b)
    if e != ok { panic("out of memory") }
    return r
}

// The report rep, with a last line "called from" the statement at token t.
called_from_stmt :: fn(c: *Checker, rep: TrapReport, t: u32) -> TrapReport {
    r := rep
    b := str.builder(c.ma)
    _ = str.append(&b, rep.notes)
    _ = str.append(&b, "  called from ")
    write_pos(c, c.file, t, &b)
    _ = str.append(&b, "\n")
    r.notes = str.finish(&b)
    return r
}

clone :: fn(c: *Checker, s: string) -> string {
    r, e := str.clone(c.ma, s)
    if e != ok { panic("out of memory") }
    return r
}

double_pct :: fn(c: *Checker, s: string) -> string {
    b := str.builder(c.ma)
    from := 0
    for i in 0..len(s) {
        if s[i] == '%' {
            _ = str.append(&b, s[from..i + 1])
            _ = str.append(&b, "%")
            from = i + 1
        }
    }
    _ = str.append(&b, s[from..])
    return str.finish(&b)
}

// Trap i (for lowering its trap statement).
pub trap_rec :: fn(c: *Checker, i: u32) -> TrapRec { return c.traps.items[cast(int, i)] }

// ---- failing instantiations (ct.trap.fail) ------------------------------------------------------

// After all bodies are checked: the doomed instantiations (the least fixed
// point: step 1 those with a must-execute dependent trap that is not a call
// of a failing instantiation, then those with a must-execute call of one
// that failed at an earlier step; invalid ones fail at step 0), then the
// report of each root witness at its first boundary call.
doomed :: fn(c: *Checker) {
    if c.traps.n <= 1 { return }
    step := 1
    changed := true
    while changed {
        changed = false
        for i in 1..c.traps.n {
            r := c.traps.items[i]
            if !r.must || !r.active { continue }
            inn := &c.insts.items[r.inst]
            if inn.fail != 0 && inn.step < step { continue }
            cand := false
            if r.kind == .call || r.kind == .invalid {
                cal := c.insts.items[r.callee]
                cand = cal.fail != 0 && cal.step < step
            } else {
                cand = true
            }
            if !cand { continue }
            if inn.fail == 0 {
                inn.fail = 2
                inn.step = step
                inn.witness = cast(u32, i)
                changed = true
            } else if better(c, r, c.traps.items[cast(int, inn.witness)]) {
                inn.witness = cast(u32, i)
            }
        }
        step += 1
    }
    // an evaluated boundary call's report stands for its instantiation's
    for bc in vec.view(&c.bcalls) {
        if bc.evald && c.insts.items[bc.inst].fail == 2 && c.units.items[bc.unit].err { c.insts.items[bc.inst].quiet = true }
    }
    // the other boundary calls of doomed instantiations, in (display path,
    // position) order: each root witness is reported at the first
    order: vec.Vec(int)
    defer vec.free(&order, c.a)
    for bi in 0..c.bcalls.n {
        bc := c.bcalls.items[bi]
        inn := c.insts.items[bc.inst]
        if inn.fail != 2 || bc.evald || inn.quiet { continue }
        vec.push(&order, c.a, bi)
        k := order.n - 1
        while k > 0 && bcall_before(c, bi, order.items[k - 1]) {
            order.items[k] = order.items[k - 1]
            k -= 1
        }
        order.items[k] = bi
    }
    sv := save(c)
    for bi in vec.view(&order) {
        bc := c.bcalls.items[bi]
        root := root_witness(c, bc.inst)
        if c.traps.items[cast(int, root)].reported { continue }
        c.traps.items[cast(int, root)].reported = true
        report_witness(c, bc, root)
    }
    restore(c, sv)
}

// Is boundary call i before boundary call j in (display path, position)
// order?
bcall_before :: fn(c: *Checker, i: int, j: int) -> bool {
    x := c.bcalls.items[i]
    y := c.bcalls.items[j]
    if x.file != y.file {
        return str.compare(c.prog.files.items[x.file].src.display, c.prog.files.items[y.file].src.display) < 0
    }
    toks := c.prog.files.items[x.file].lexed.toks.items
    return toks[x.tok].pos < toks[y.tok].pos
}

// Is trap a a better witness than trap b (ct.trap.fail's order)?
better :: fn(c: *Checker, a: TrapRec, b: TrapRec) -> bool {
    ca := a.kind == .call || a.kind == .invalid
    cb := b.kind == .call || b.kind == .invalid
    if ca != cb { return !ca }
    if a.sno != b.sno { return a.sno < b.sno }
    if a.ctop != b.ctop { return a.ctop }
    return a.off < b.off
}

// The root witness of doomed instantiation ii: the trap where its chain of
// witnesses ends.
root_witness :: fn(c: *Checker, ii: u32) -> u32 {
    w := c.insts.items[ii].witness
    k := 0
    while k < 1000 {
        r := c.traps.items[cast(int, w)]
        if r.kind != .call || c.insts.items[r.callee].fail != 2 { return w }
        w = c.insts.items[r.callee].witness
        k += 1
    }
    return w
}

// Reports root witness w of the doomed instantiation of boundary call bc,
// in a unit of its own, with the chain of causes from the call.
report_witness :: fn(c: *Checker, bc: BCall, w: u32) {
    r := c.traps.items[cast(int, w)]
    code := r.code
    msg := r.msg
    if r.kind == .invalid {
        code = 607
        msg = "the compile-time arguments violate a requires clause of the generic"
        if c.insts.items[r.callee].sigtrap.set {
            code = 901
            msg = c.insts.items[r.callee].sigtrap.text
        }
    }
    b := str.builder(c.ma)
    _ = str.append(&b, msg)
    // the chain, from the root up to the boundary call
    chain: vec.Vec(u32)
    defer vec.free(&chain, c.a)
    ii := bc.inst
    k := 0
    while k < 100 {
        vec.push(&chain, c.a, ii)
        x := c.traps.items[cast(int, c.insts.items[ii].witness)]
        if x.kind != .call || c.insts.items[x.callee].fail != 2 || c.insts.items[ii].witness == w { break }
        ii = x.callee
        k += 1
    }
    j := chain.n - 1
    while j >= 0 {
        inn := c.insts.items[chain.items[j]]
        _ = str.append(&b, "\n  in ")
        _ = str.append(&b, fn_display(c, inn.fn_))
        _ = str.append(&b, ", called at ")
        if j > 0 {
            x := c.traps.items[cast(int, c.insts.items[chain.items[j - 1]].witness)]
            write_pos(c, x.file, x.tok, &b)
        } else {
            write_pos(c, bc.file, bc.tok, &b)
        }
        j -= 1
    }
    set_file(c, r.file)
    c.unit = new_unit(c, r.file)
    c.cur_inst = -1
    err(c, code, r.tok, str.finish(&b))
}

// The source text of the expression starting at token ft of file f (to the
// first token at nesting depth 0 that cannot continue it), for a condition
// line.
expr_text :: fn(c: *Checker, f: int, ft: u32) -> string {
    fl := &c.prog.files.items[f]
    toks := vec.view(&fl.lexed.toks)
    src := fl.src.bytes
    e := lex.token_end(src, toks[cast(int, lex.expr_last(toks, ft))])
    r, err_ := str.from_bytes(c.ma, src[cast(int, toks[cast(int, ft)].pos)..e])
    if err_ != ok { return "" }
    return r
}
