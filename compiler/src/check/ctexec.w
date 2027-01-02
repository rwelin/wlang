// check/ctexec.w: compile-time execution from the checker's side (spec
// §13): which expressions are executed, the evaluation loop with
// on-demand checking of the functions an evaluation needs, and the
// diagnostics E0901–E0907.  The execution itself (lowering a thunk and
// interpreting it) is behind Options.ct, implemented by module ct.

DEFAULT_CT_STEPS : i64 : 1000000000     // limit.ct.steps
CLAUSE_STEPS     : i64 : 100000         // limit.ct.clause

// Does expression n need compile-time execution to be evaluated, and can
// it be: it contains a call of a function (not a builtin) or a `#run`, and
// it refers to no runtime local (a variable, parameter or binding of the
// enclosing function)?
needs_ct :: fn(c: *Checker, n: u32) -> bool {
    r := ct_scan(c, n)
    return r == 1
}

// 0: nothing to execute; 1: a call or #run, only constants; 2: refers to
// a runtime local.
ct_scan :: fn(c: *Checker, n: u32) -> int {
    if n == 0 { return 0 }
    // in a definition check, a subexpression already comptime-known (len
    // of an array, say) reads no run-time local (generic.def.rtdep)
    if dc_active(c) && known(c.a_val[n]) { return 0 }
    nd := node(c, n)
    switch nd.kind {
    case .call:
        r := 0
        cal := c.a_sym[nd.a]
        if cal == 0 || c.syms.items[cal].kind != .builtin { r = 1 }
        if cal != 0 && c.syms.items[cal].kind == .builtin {
            // static_id and static_key are not comptime-known but may be evaluated (ct.registry.ct)
            b := cast(B, c.syms.items[cal].aux)
            if b == .static_id || b == .static_key { r = 1 }
            // in a definition check, type_of, and len of a value of unknown
            // type, are comptime-known from a type for every binding
            // (generic.def.rtdep)
            if dc_active(c) && (b == .type_of || b == .len && ast.list_len(c.t, nd.b) == 1 &&
                c.a_ty[ast.list_at(c.t, nd.b, 0)] == T_UNKNOWN) { return 0 }
        }
        if nd.a != 0 && node(c, nd.a).kind != .ident {
            k := ct_scan(c, nd.a)
            if k == 2 { return 2 }
            if k > r { r = k }
        }
        for x in ast.list_items(c.t, nd.b) {
            k := ct_scan(c, x)
            if k == 2 { return 2 }
            if k > r { r = k }
        }
        return r
    case .run:
        if ct_scan(c, nd.a) == 2 { return 2 }
        return 1
    case .quote:
        // evaluated by code; its operands may refer to runtime locals
        uq: vec.Vec(u32)
        defer vec.free(&uq, c.a)
        syn.unquotes(syn.file_tree(c.prog, c.file), n, c.a, &uq)
        i := 0
        while i < uq.n {
            if ct_scan(c, node(c, uq.items[i]).a) == 2 { return 2 }
            i += 2
        }
        return 1
    case .insert, .macro_call:
        return ct_scan(c, expansion(c, c.file, n, cur_inst(c)))
    case .paren, .unary, .select, .deref, .field_init, .spread:
        return ct_scan(c, nd.a)
    case .binary, .index:
        a := ct_scan(c, nd.a)
        if a == 2 { return 2 }
        b := ct_scan(c, nd.b)
        if b == 2 { return 2 }
        if b > a { return b }
        return a
    case .slice_expr:
        r := 0
        for x in [3]u32.{ nd.a, nd.b, nd.c } {
            k := ct_scan(c, x)
            if k == 2 { return 2 }
            if k > r { r = k }
        }
        return r
    case .composite:
        r := 0
        for x in ast.list_items(c.t, nd.b) {
            k := ct_scan(c, x)
            if k == 2 { return 2 }
            if k > r { r = k }
        }
        return r
    case .ident:
        s := c.a_sym[n]
        if s == 0 { return 0 }
        switch c.syms.items[s].kind {
        case .var_, .param, .binding, .result_: return 2
        else: return 0
        }
    else:
        return 0
    }
}

// The value of expression n (current file) of type t, computed by
// executing it at compile time; errors are located at token at (the first
// token of the compile-time expression, ct.trap.error).
ct_eval_expr :: fn(c: *Checker, n: u32, t: u32, at: u32) -> (u32, bool) {
    q := CtQuery.{ kind = .expr, file = c.file, node = n, ty = t }
    if dep(c, n) {
        // a dependent trap of the instantiation (ct.trap.dep): the
        // statement is a trap statement with the evaluation's report
        ib := cap_begin(c, false)
        v, okv := ct_run(c, &q, at, false)
        cp := cap_end(c, ib)
        if !okv && cp.set {
            i := new_trap(c, .eval, n, cp.code, cp.text)
            c.traps.items[cast(int, i)].rep = called_from_stmt(c, cp.rep, first_tok(c, c.fc.tstmt))
        }
        return v, okv
    }
    return ct_run(c, &q, at, false)
}

// The first result (of type t) of calling function fi with the constant
// arguments args (one value per parameter of its full signature); with
// clause set, any failure is silent (fn.requires.const_limit).
ct_call :: fn(c: *Checker, fi: int, args: []u32, t: u32, at: u32, clause: bool) -> (u32, bool) {
    q := CtQuery.{ kind = .call, fn_ = fi, args = args, ty = t, file = c.file }
    return ct_run(c, &q, at, clause)
}

ct_run :: fn(c: *Checker, q: *CtQuery, at: u32, clause: bool) -> (u32, bool) {
    if dc_pending(c, q) {
        // a pending expression is not evaluated (generic.def.pending)
        if q.kind == .expr { return V_DEFER, true }
        return 0, false
    }
    if c.opt.ct == none {
        if !clause { err(c, 901, at, "compile-time execution is not available") }
        return 0, false
    }
    h := unwrap(c.opt.ct)
    q.steps = DEFAULT_CT_STEPS
    if c.opt.ct_steps > 0 { q.steps = c.opt.ct_steps }
    if clause { q.steps = CLAUSE_STEPS }
    vec.push(&c.evals, c.a, EvalFrame.{ rdepth = c.resolving.n, file = c.file, tok = at, unit = c.unit })
    fr := c.evals.n - 1
    defer { c.evals.n = fr }
    rounds := 0
    q.at_file = c.file
    q.at = at
    while true {
        q.round = rounds
        st := h.eval(h.ctx, c, q)
        if c.evals.items[fr].failed { return 0, false }
        switch st {
        case .ok:
            return q.val, true
        case .need:
            f := q.need
            fl := c.fns.items[f].flags
            if fl & F_BUSY != 0 && !clause {
                // ct.cycle: every evaluation started since f's checking
                // began is on the cycle
                report_cycle(c, c.fns.items[f].ebase, "the compile-time evaluation needs a function whose checking depends on its result")
                return 0, false
            }
            if fl & F_BUSY != 0 || fl & F_DONE != 0 || rounds > 1000000 {
                if !clause { err(c, 907, at, "the compile-time evaluation needs a function whose checking depends on its result") }
                return 0, false
            }
            rounds += 1
            check_body(c, f)
            if c.evals.items[fr].failed { return 0, false }
            if c.fns.items[f].flags & F_DONE == 0 { return 0, false }
            continue
        case .trap:
            if c.md.capture > 0 && !clause {
                capture_trap(c, q)
            } else if !clause {
                if err_added(c, 901, at, ct_msg(c, "compile-time trap: ", q.report)) {
                    nq: u32 = 0
                    if q.kind == .expr { nq = q.node }
                    vec.push(&c.e901, c.a, BCall.{ file = c.file, tok = at, node = nq, ann = cur_inst(c) })
                }
            }
        case .steps:
            if !clause { err(c, 902, at, ct_msg(c, "the compile-time step limit was exceeded (--ct-steps):\n", q.report)) }
        case .whole:
            if !clause { err_pos(c, 905, q.efile, q.eoff, "type ids and static registries are complete only after checking: this cannot be evaluated at compile time") }
        case .foreign:
            if !clause { err_pos(c, 904, q.efile, q.eoff, "a #foreign function cannot be called at compile time") }
        case .refs:
            if !clause { err(c, 906, at, "a compile-time value containing references or static ids cannot be used at run time") }
        case .incomplete:
            // ct.typeinfo.complete
            if !clause { err(c, 907, at, "the compile-time evaluation needs a type whose definition depends on its result") }
        else:
            // the interpreter could not run a function the evaluation
            // calls: a w1 bug (or after an error already reported)
            if !clause && diag.count(c.ds) == 0 {
                err(c, 901, at, "w1 cannot execute this expression at compile time (internal error)")
            }
        }
        return 0, false
    }
    return 0, false
}

ct_msg :: fn(c: *Checker, prefix: string, report: []u8) -> string {
    b := str.builder(c.ma)
    _ = str.append(&b, prefix)
    s := report
    if len(s) >= 6 && s[0] == 't' && s[1] == 'r' && s[2] == 'a' && s[3] == 'p' && s[4] == ':' && s[5] == ' ' { s = s[6..] }
    if len(s) > 0 && s[len(s) - 1] == '\n' { s = s[..len(s) - 1] }
    rs, e := str.from_bytes(c.ma, s)
    if e == ok { _ = str.append(&b, rs) }
    return str.finish(&b)
}

// Records error `code` at byte offset off of file f (in the current unit).
err_pos :: fn(c: *Checker, code: int, f: int, off: int, msg: string) {
    u := &c.units.items[c.unit]
    if u.err { return }
    u.err = true
    if f < 0 {
        diag.add(c.ds, c.a, c.file, 0, code, msg)
        return
    }
    diag.add(c.ds, c.a, f, off, code, msg)
}

// ct.cycle: symbol s, being resolved, is needed again; if a compile-time
// evaluation started while s was being resolved, the evaluation depends on
// its own result (E0907) and true is returned.
ct_cycle :: fn(c: *Checker, start: int) -> bool {
    for e in 0..c.evals.n {
        fr := c.evals.items[e]
        if fr.rdepth <= start || fr.failed { continue }
        for i in start..c.resolving.n { c.syms.items[c.resolving.items[i]].flags |= S_ERR }
        report_cycle(c, e, "the compile-time evaluation depends on its own result")
        return true
    }
    return false
}

// E0907 for a cycle through the evaluations from..c.evals.n (ct.cycle): at
// the first of them in source order, in its unit; all of them fail.
report_cycle :: fn(c: *Checker, from: int, msg: string) {
    best := -1
    for e in from..c.evals.n {
        fr := c.evals.items[e]
        if fr.failed { continue }
        if best < 0 {
            best = e
        } else {
            b := c.evals.items[best]
            if fr.file < b.file || (fr.file == b.file && fr.tok < b.tok) { best = e }
        }
    }
    if best < 0 { return }
    fr := c.evals.items[best]
    for e in from..c.evals.n { c.evals.items[e].failed = true }
    sv := save(c)
    set_file(c, fr.file)
    c.unit = fr.unit
    err(c, 907, fr.tok, msg)
    restore(c, sv)
}
