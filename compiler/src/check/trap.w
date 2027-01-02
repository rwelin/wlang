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
    pub file:   int
    pub node:   u32         // the trapping expression, or the call
    pub tok:    u32         // its location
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
    node:  u32              // the call
    ann:   int              // the annotation set it was checked in (cur_inst)
    evald: bool             // in an evaluated position
}

// A trap captured by an evaluation of the current context (c.md.capture > 0).
pub Captured :: struct {
    set:   bool
    code:  int              // 901 (a trapping evaluation) or 607 (a violated clause)
    rep:   TrapReport
    text:  string           // the message of the error
}

// Captures trapping evaluations into c.cap until cap_end (with c.md.ibody
// false if noib); returns the state to restore, the enclosing capture's
// trap included.
cap_begin :: fn(c: *Checker, noib: bool) -> CapSave {
    sv := CapSave.{ md = c.md, cap = c.cap }
    if noib { c.md.ibody = false }
    c.md.capture += 1
    c.cap.set = false
    return sv
}

CapSave :: struct {
    md:  CkMode
    cap: Captured
}

// Ends the capture: what it captured (set: whether anything).
cap_end :: fn(c: *Checker, sv: CapSave) -> Captured {
    r := c.cap
    c.md = sv.md
    c.cap = sv.cap
    return r
}

// ---- the context of a site ---------------------------------------------------------------------
//
// The state a site's treatment depends on, and what each nesting boundary
// does with it (s: saved and restored, r: reset, =: carried in unchanged,
// +: incremented for the nested part, p: propagated outwards, -: untouched):
//
//   state            enter/  instan- fn_body nested   block  clause  excl.   capture
//                    restore tiate           stmt     stmts          operand
//   CkMode c.md:
//     ibody          s r     s r     s =     -        -      -       -       s (r)
//     ct_ctx         s r     s r     s r     -        -      + ct    -       s
//     capture        s r     s r     s r     -        -      -       -       s +
//     gen_sig        s r     s =1    s r     -        -      -       -       s
//     tpos           s r     s r     s r     -        -      -       -       s
//     dead           s r     s r     s =     -        -      -       -       s
//     dc_gen         s r     s r     s r     -        -      -       -       s
//     psel           s r     s r     s =     + pend.  -      -       -       s
//   c.cap            -       -       -       -        -      -       -       s r
//   c.cur_inst       s r     s set   -       -        -      -       -       -
//   c.unit           s set   s set   -       -        -      -       -       -
//   FnCtx c.fc:      s r     s r     s r
//     cond                           =1 lit. -        -      + aud.  +
//     exited                                 s, set   s      -       -
//     jumped                                 s r p    -      -       -
//     ret_must                               set      -      -       -
//     tstmt tpend                            s r      -      s r     s r
//     unf                                    s r      -      s r     s r p
//     unf_rt unf_call                        -        -      -       -
//     sdead                                  set      used   -       -
//     ord                                    +1       -      -       -
//
// - `enter` starts a fresh CkMode and FnCtx, and `restore` puts back both,
//   so a field added to either is handled at every boundary that enters a
//   new context: instantiate (gen_enter), the checking of a body or
//   declaration, and compile-time evaluations (which check what they need
//   through it). `enter` leaves c.cap alone: capture is 0 after it, so
//   nothing reads or writes c.cap until a cap_begin, which resets it.
// - instantiate evaluates the clauses and signature under cap_begin(c,
//   true), which clears ibody, with cur_inst the new instantiation: their
//   failures make it invalid, and are not traps of the caller's body.
//   check_body sets cur_inst (and ibody) for an instantiation's body and
//   the functions nested in it; report_witness sets it to -1.
// - fn_body saves and restores the whole CkMode, and carries only ibody,
//   dead and psel into the body (= above): a body is run-time code, in no
//   type position or capture. (FnCtx.pend, the pending selections of the
//   function's own statements, is per body, as termination and loops are.) It sets cond = 1 for a function literal or local
//   function in an instantiation's code, which the instantiation does not
//   execute.
// - A nested statement sets exited only by its own outcome (it terminates,
//   or jumped); a block restores exited, so what leaves inside it does not
//   count after it. ret_must records a return that must execute (its
//   function's ensures clauses then must).
// - unf_rt and unf_call are reset by fn_body and enter only; they are
//   keyed by trap index, so a stale value never matches.
// - Outside both structs: the Inst fields fail, step, witness and quiet
//   (set by doomed after checking), sigtrap and bad_clause (set by
//   instantiate); c.traps, c.bcalls, c.e901 and c.marks, which only grow.
//   The lowerer's l.tpath and l.tpath_t are saved by trap_stmt, and
//   l.cnode by stmt.
// - The definition checks (defchk.w) add no field to FnCtx: whether code
//   is a definition check's is c.cur_inst == c.dc.inst (dc_active), so
//   every boundary that saves, resets or sets cur_inst enters or leaves
//   it. c.dc is the check in progress; def_check saves and restores it
//   around a nested check (an instantiation the check needs checks its
//   own generic first). c.md.dc_gen carries the check into the generic
//   context of its calls (inference and binding, dc_here).

// The checking mode (saved by save, reset by enter).
pub CkMode :: struct {
    pub ibody:   bool       // checking the body of an instantiation (generic.body.reach)
    pub ct_ctx:  int        // > 0 while checking an expression evaluated at compile time
    pub capture: int        // > 0: a trapping evaluation is captured into c.cap, not reported
    pub gen_sig: int        // > 0 in a generic context: `$T` in parameter types names the binding
    pub tpos:    int        // > 0: in a type position (its traps are compile-time operands)
    pub dead:    int        // > 0 in statically unreachable code of a non-generic body (stmt.reach.static)
    pub dc_gen:  bool       // in the generic context of a call in a definition check's code (defchk.w)
    pub psel:    int        // > 0 under a pending selection of a definition check, also in the
                            // functions declared there (generic.def.select: traps are silent)
}

// Is the site being checked one that must execute (ct.must.exec)?
must_exec :: fn(c: *Checker) -> bool { return c.md.ibody && c.fc.cond == 0 && !c.fc.exited }


// A statement begins: its own evaluation (stmt.eval.own) is collected.
pub StmtCtx :: struct {
    tstmt: u32
    tpend: u32
    unf:   u32
}

// The kinds of own evaluations (ct.trap.stmt): a statement; an excluded
// operand (the right operand of && and ||, the message arguments of
// assert, the detail operand of return), which does not must execute; a
// contract clause, where a trap takes the place of the clause's check; an
// audit clause, which does not must execute either (ct.must.exec).
Own :: enum { stmt; excl; clause; audit_clause }

// The own evaluation of x (of kind k) begins.
own_begin :: fn(c: *Checker, x: u32, k: Own) -> StmtCtx {
    sv := StmtCtx.{ tstmt = c.fc.tstmt, tpend = c.fc.tpend, unf = c.fc.unf }
    c.fc.tstmt = x
    c.fc.tpend = 0
    c.fc.unf = 0
    if k == .stmt { c.fc.ord += 1 }
    if k == .excl || k == .audit_clause { c.fc.cond += 1 }
    return sv
}

// It ends: a trap in it marks x; returns whether there was one. A
// trapping excluded operand has no value, and one with an unfolded fold
// is not known: to its statement either is an unfolded fold, which a
// comptime-required position or a static selection makes a trap
// statement (fold_needed).
own_end :: fn(c: *Checker, x: u32, sv: StmtCtx, k: Own) -> bool {
    t := c.fc.tpend
    u := c.fc.unf
    if t != 0 { add_mark(c, x, t) }
    if k == .excl || k == .audit_clause { c.fc.cond -= 1 }
    c.fc.tstmt = sv.tstmt
    c.fc.tpend = sv.tpend
    c.fc.unf = sv.unf
    if k == .excl && t != 0 { c.fc.unf = t }
    if k == .excl && t == 0 && u != 0 { c.fc.unf = u }
    return t != 0
}

// The statement s ends: if a trap was recorded in its own evaluation it is
// a trap statement, which terminates (stmt.term.def) and ends the
// reachable code (stmt.reach.static).
stmt_end :: fn(c: *Checker, s: u32, sv: StmtCtx, term: bool) -> bool {
    if !own_end(c, s, sv, .stmt) { return term }
    // an audit may be disabled (assert.audit): its trap does not end the block
    nd := node(c, s)
    if nd.kind == .assert_stmt && nd.flags & ast.AUDIT != 0 { return term }
    c.fc.sdead = true
    return true
}

// ---- recording ---------------------------------------------------------------------------------

// Records a dependent trap of kind k at expression n (current file), with
// its error as a witness (code, msg), if n is in the code of the
// instantiation being checked and depends on its compile-time parameters;
// returns its index, or 0 otherwise (the caller reports the error as usual).
dep_trap :: fn(c: *Checker, k: TK, n: u32, code: int, msg: string) -> u32 {
    if !dep(c, n) { return 0 }
    return new_trap(c, k, n, code, msg)
}

new_trap :: fn(c: *Checker, k: TK, n: u32, code: int, msg: string) -> u32 {
    t := first_tok(c, n)
    vec.push(&c.traps, c.a, TrapRec.{ kind = k, inst = cast(u32, c.cur_inst), file = c.file, node = n,
        tok = t, must = must_exec(c), sno = c.fc.ord, ctop = c.md.ct_ctx > 0 || c.md.tpos > 0 || k == .eval, off = tok_pos(c, t),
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
contains :: fn(c: *Checker, n: u32, x: u32) -> bool { return contains_in(c, c.t, c.file, cur_inst(c), n, x, none) }

// The same in tree t of file f, with the expansions of instantiation ii
// (the parser numbers a subtree's nodes before its root; an expansion's
// nodes come later); with path, the nodes from x up to n are added to it.
pub contains_in :: fn(c: *Checker, t: *ast.Ast, f: int, ii: int, n: u32, x: u32, path: ?*vec.Vec(u32)) -> bool {
    if n == 0 { return false }
    found := n == x
    nd := t.nodes.items[n]
    if !found && (nd.kind == .insert || nd.kind == .macro_call) {
        found = contains_in(c, t, f, ii, expansion(c, f, n, ii), x, path)
    } else if !found && x < n {
        k := ast.kids(t, n)
        while y := ast.next_kid(t, &k) {
            if contains_in(c, t, f, ii, y, x, path) {
                found = true
                break
            }
        }
    }
    if found { if p := path { vec.push(p, c.a, n) } }
    return found
}

// E0486 at n would be reported because an unfolded dependent fold in it has
// no value, and n refers to no run-time local: the statement is a trap
// statement instead (ct.trap.dep, I10). For static selection (sel), only an
// expression with nothing to execute at run time would be comptime-known (a
// call is run-time there).
fold_needed :: fn(c: *Checker, n: u32, sel: bool) -> bool {
    // an expression around the fold already executes at run time: so does
    // any expression around that one (checked later), so the walks are not
    // repeated (a long && chain)
    u0 := c.fc.unf
    if u0 != 0 && (u0 == c.fc.unf_rt || sel && u0 == c.fc.unf_call) { return false }
    u := unfolded_in(c, n)
    if u == 0 { return false }
    k := ct_scan(c, n)
    if k == 2 { c.fc.unf_rt = u }
    if k == 1 { c.fc.unf_call = u }
    if k == 2 || sel && k != 0 { return false }
    stmt_trap(c, u)
    return true
}

// The header n of a statement (a condition, a `for` head, a `switch`
// operand, the left operand of && or ||) has no value because of a
// dependent trap: the statement is a trap statement, and its branches,
// body, clauses or right operand are statically unreachable
// (stmt.reach.static). The caller skips them.
header_trap :: fn(c: *Checker, n: u32) -> bool {
    if !c.md.ibody { return false }
    return c.fc.tpend != 0 || fold_needed(c, n, true)
}

// ---- captured evaluation traps (trap.report.eval) ------------------------------------------------

// Fills c.cap from the failed query q (status trap): the report of the
// compile-time trap, as a trap statement reports it (trap.report.eval).
capture_trap :: fn(c: *Checker, q: *CtQuery) {
    r := q.erep
    r.msg = double_pct(c, r.msg)
    r.func = clone(c, r.func)
    r.cond = clone(c, r.cond)
    r.notes = clone(c, r.notes)
    c.cap = Captured.{ set = true, code = 901, rep = r, text = ct_msg(c, "compile-time trap: ", q.report) }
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
    // an evaluated boundary call's report stands for its instantiation's:
    // an evaluation containing it reported E0901
    for bc in vec.view(&c.bcalls) {
        if !bc.evald || c.insts.items[bc.inst].fail != 2 { continue }
        for e in vec.view(&c.e901) {
            t := &c.prog.files.items[e.file].parsed.tree
            if e.file == bc.file && (e.tok == bc.tok || e.node != 0 && e.ann == bc.ann && contains_in(c, t, e.file, e.ann, e.node, bc.node, none)) {
                c.insts.items[bc.inst].quiet = true
            }
        }
    }
    // the other boundary calls of doomed instantiations, in (display path,
    // position) order: each root witness is reported at the first
    order: vec.Vec(BKey)
    defer vec.free(&order, c.a)
    for bc in vec.view(&c.bcalls) {
        inn := c.insts.items[bc.inst]
        if inn.fail != 2 || bc.evald || inn.quiet { continue }
        fl := &c.prog.files.items[bc.file]
        vec.push(&order, c.a, BKey.{ path = fl.src.display, pos = fl.lexed.toks.items[bc.tok].pos, bc = bc })
    }
    sort.sort_stable(vec.view(&order), bkey_less)
    sv := save(c)
    chain: vec.Vec(u32)
    defer vec.free(&chain, c.a)
    for o in vec.view(&order) {
        chain.n = 0
        root := witness_chain(c, o.bc.inst, &chain)
        if c.traps.items[cast(int, root)].reported { continue }
        c.traps.items[cast(int, root)].reported = true
        report_witness(c, o.bc, root, vec.view(&chain))
    }
    restore(c, sv)
}

// A boundary call with its sort key.
BKey :: struct {
    path: string
    pos:  u32
    bc:   BCall
}

bkey_less :: fn(x: BKey, y: BKey) -> bool {
    d := str.compare(x.path, y.path)
    if d != 0 { return d < 0 }
    return x.pos < y.pos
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

// The chain of witnesses of doomed instantiation ii: the instantiations
// from ii to the one with the root witness, which it returns (the trap
// where the chain ends).
witness_chain :: fn(c: *Checker, i0: u32, chain: *vec.Vec(u32)) -> u32 {
    ii := i0
    while true {
        vec.push(chain, c.a, ii)
        w := c.insts.items[ii].witness
        r := c.traps.items[cast(int, w)]
        if r.kind != .call || c.insts.items[r.callee].fail != 2 { return w }
        ii = r.callee
    }
    return 0
}

CHAIN_LINES :: 100

// Reports root witness w of the doomed instantiation of boundary call bc,
// in a unit of its own, with the chain of causes from the call (chain:
// witness_chain's, at most CHAIN_LINES lines: the root's first).
report_witness :: fn(c: *Checker, bc: BCall, w: u32, chain: []u32) {
    r := c.traps.items[cast(int, w)]
    b := str.builder(c.ma)
    _ = str.append(&b, r.msg)
    j := len(chain) - 1
    while j >= 0 {
        inn := c.insts.items[chain[j]]
        _ = str.append(&b, "\n  in ")
        _ = str.append(&b, fn_display(c, inn.fn_))
        _ = str.append(&b, ", called at ")
        if j > 0 {
            x := c.traps.items[cast(int, c.insts.items[chain[j - 1]].witness)]
            write_pos(c, x.file, x.tok, &b)
        } else {
            write_pos(c, bc.file, bc.tok, &b)
        }
        if j == len(chain) - 1 && len(chain) > CHAIN_LINES + 1 {     // (the marker saves lines)
            _ = str.append(&b, "\n  ... ")
            _ = str.append_int(&b, cast(i64, len(chain) - CHAIN_LINES))
            _ = str.append(&b, " more")
            j = CHAIN_LINES - 1
        }
        j -= 1
    }
    set_file(c, r.file)
    c.unit = new_unit(c, r.file)
    c.cur_inst = -1
    err(c, r.code, r.tok, str.finish(&b))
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
