// lower/ltrace.w: which record each error return and handler of a
// function uses (spec §10.4 err.trace.source, err.trace.handler,
// err.trace.push; docs/ir.md §4.10).
//
// Before a function body is lowered, `trace_plan` walks it as lowering
// will: the same statements in the same order, the same defer copies at
// the same exits, the same reachability, with loops iterated to a fixed
// point first.  It carries a forward must-analysis over the paths after
// stmt.if.static: per tracked `Error` local, whether a read of it now is
// a direct read (its last assignment stored an error call's result and
// nothing trace-relevant happened since), and which locals are the
// handled error of an open handler (and of which).  It records one
// decision per error `return` (the case of its push) and per guarded
// block (whether it holds), in the order lowering asks for them
// (`trace_take`, which checks the node).
//
//   n, err := read(f, buf)      dir = {err}
//   if err == core.End { … }    a handler (direct); event-free: holds nothing, err stays direct
//   if err != ok { return err } a handler that does work: holds; `return err` is the handled error
//   log.debug(…)                a call: dir = {}
//
// Tracked locals are block-scope variables and bindings of type Error
// that are never the operand of `&` (S_BOXED); at most 64 per function
// (further ones are never direct).  At most 8 handled errors are tracked
// at once (further ones start new traces).

TS :: struct {
    bot: bool           // unreachable
    dir: u64            // bit i: tracked local i is a direct read
    nh:  int
    hv:  [8]u8          // the handled errors: tracked local …
    hn:  [8]u32         //   … and its handler (block or clause node)
}

BOT_TS :: TS.{ bot = true }

// A decision, in the order lowering asks for it.
TDec :: struct {
    node: u32           // the return, or the guarded block or clause
    ctx:  u64           // which copy of the defer bodies it is in (trace_copy; 0: none)
    v:    u32           // a return: ir.TR_* or TR_NONE; a guarded block: 1 if it holds
    h:    u32           // a return of the handled case: the handler's node
}

TR_NONE : u32 : 3        // a return of a comptime-known ok: no push

TLoop :: struct {
    label:  u32
    scopes: int
    brk:    TS
    cont:   TS
}

TScope :: struct {
    first: int          // first entry in Tracer.defers
    hkey:  u32          // the handler whose block this is (0: none)
}

// A loop already walked without recording (tr_loop): from state entry,
// at loop depth depth, it ends in out and adds jumps[j0 .. j0+nj] to the
// enclosing loops' breaks and continues.
TMemo :: struct {
    node:  u32
    depth: int
    entry: TS
    out:   TS
    j0:    int
    nj:    int
}

TJump :: struct {
    li:   int
    brk:  TS
    cont: TS
}

pub Tracer :: struct {
    vars:   vec.Vec(u32)        // the tracked locals (symbols)
    memo:   vec.Vec(TMemo)      // loops walked without recording (nested loops: linear, not 2^depth)
    jumps:  vec.Vec(TJump)
    decs:   vec.Vec(TDec)
    next:   int                 // the next decision lowering takes
    rec:    bool                // recording (off while a loop iterates)
    ctx:    u64                 // the defer copy being walked or lowered (trace_copy)
    reach:  bool                // as Lowerer.reach
    scopes: vec.Vec(TScope)
    defers: vec.Vec(u32)
    loops:  vec.Vec(TLoop)
}

tracer_release :: fn(t: *Tracer, a: *Allocator) {
    vec.free(&t.vars, a)
    vec.free(&t.decs, a)
    vec.free(&t.scopes, a)
    vec.free(&t.defers, a)
    vec.free(&t.loops, a)
    vec.free(&t.memo, a)
    vec.free(&t.jumps, a)
}

// ---- the plan --------------------------------------------------------------------------------

// Plans the body (a block) of the function being lowered.
trace_plan :: fn(l: *Lowerer, body: u32) {
    t := &l.tr
    vec.clear(&t.vars)
    vec.clear(&t.decs)
    vec.clear(&t.scopes)
    vec.clear(&t.defers)
    vec.clear(&t.loops)
    vec.clear(&t.memo)
    vec.clear(&t.jumps)
    t.next = 0
    t.rec = true
    t.reach = true
    t.ctx = 0
    _ = tr_block(l, body, TS.{}, 0)
    t.ctx = 0
}

// Enters the copy of the defer bodies that the exit at token exit runs
// (the block's or clause's end, or the statement that leaves); the
// previous copy, to restore. Plan and lowering both key each decision by
// its node and copy, so a copy that lowering finds unreachable cannot
// lend its decisions to the next copy of the same bodies.
trace_copy :: fn(l: *Lowerer, exit: u32) -> u64 {
    saved := l.tr.ctx
    l.tr.ctx = saved * 0x100_0000_01B3 ^ (cast(u64, exit) + 1)
    return saved
}

// The decision for node n in the current defer copy, which lowering asks
// for now (lowering skips the decisions of code it finds unreachable
// that the plan walked).
trace_take :: fn(l: *Lowerer, n: u32) -> TDec {
    t := &l.tr
    while t.next < t.decs.n && (t.decs.items[t.next].node != n || t.decs.items[t.next].ctx != t.ctx) { t.next += 1 }
    if t.next >= t.decs.n { panic("lower: internal error (trace plan)") }
    d := t.decs.items[t.next]
    t.next += 1
    return d
}

record :: fn(l: *Lowerer, d: TDec) {
    if !l.tr.rec { return }
    x := d
    x.ctx = l.tr.ctx
    vec.push(&l.tr.decs, l.a, x)
}

// ---- the state -----------------------------------------------------------------------------------

// The index of tracked local s, or -1.
tvar :: fn(l: *Lowerer, s: u32) -> int {
    if s == 0 { return -1 }
    t := &l.tr
    for i in 0..t.vars.n {
        if t.vars.items[i] == s { return i }
    }
    sy := l.c.syms.items[s]
    if sy.ty != T_ERROR || sy.flags & check.S_BOXED != 0 { return -1 }
    if !(sy.kind == .var_ && sy.flags & check.S_LOCAL != 0 || sy.kind == .binding) { return -1 }
    if t.vars.n >= 64 { return -1 }
    vec.push(&t.vars, l.a, s)
    return t.vars.n - 1
}

bit :: fn(i: int) -> u64 { return cast(u64, 1) << cast(u64, i) }

is_dir :: fn(st: TS, i: int) -> bool { return i >= 0 && !st.bot && st.dir & bit(i) != 0 }

kill :: fn(st: TS) -> TS {
    s := st
    s.dir = 0
    return s
}

// The handler of which tracked local i is the handled error (0: none).
handled :: fn(st: TS, i: int) -> u32 {
    if i < 0 || st.bot { return 0 }
    for k in 0..st.nh {
        if cast(int, st.hv[k]) == i { return st.hn[k] }
    }
    return 0
}

drop_var :: fn(st: TS, i: int) -> TS {
    s := st
    j := 0
    for k in 0..st.nh {
        if cast(int, st.hv[k]) != i {
            s.hv[j] = st.hv[k]
            s.hn[j] = st.hn[k]
            j += 1
        }
    }
    s.nh = j
    return s
}

drop_h :: fn(st: TS, key: u32) -> TS {
    if key == 0 || st.bot { return st }
    s := st
    j := 0
    for k in 0..st.nh {
        if st.hn[k] != key {
            s.hv[j] = st.hv[k]
            s.hn[j] = st.hn[k]
            j += 1
        }
    }
    s.nh = j
    return s
}

drop_all_h :: fn(st: TS) -> TS {
    s := st
    s.nh = 0
    return s
}

set_h :: fn(st: TS, i: int, key: u32) -> TS {
    if i < 0 || st.bot { return st }
    s := drop_var(st, i)
    if s.nh < 8 {
        s.hv[s.nh] = cast(u8, i)
        s.hn[s.nh] = key
        s.nh += 1
    }
    return s
}

// An assignment to tracked local i; direct: it stores an error call's result.
assign_t :: fn(st: TS, i: int, direct: bool) -> TS {
    if i < 0 || st.bot { return st }
    s := drop_var(st, i)
    if direct { s.dir |= bit(i) } else { s.dir &= ~bit(i) }
    return s
}

join :: fn(a: TS, b: TS) -> TS {
    if a.bot { return b }
    if b.bot { return a }
    s := a
    s.dir = a.dir & b.dir
    j := 0
    for k in 0..a.nh {
        for m in 0..b.nh {
            if b.hv[m] == a.hv[k] && b.hn[m] == a.hn[k] {
                s.hv[j] = a.hv[k]
                s.hn[j] = a.hn[k]
                j += 1
                break
            }
        }
    }
    s.nh = j
    return s
}

same :: fn(a: TS, b: TS) -> bool {
    if a.bot || b.bot { return a.bot == b.bot }
    if a.dir != b.dir || a.nh != b.nh { return false }
    for k in 0..a.nh {
        found := false
        for m in 0..b.nh {
            if b.hv[m] == a.hv[k] && b.hn[m] == a.hn[k] { found = true }
        }
        if !found { return false }
    }
    return true
}

// ---- what is trace-relevant ------------------------------------------------------------------

// Is call node n (after expansion) a trace-relevant call (err.trace.source):
// not a builtin other than panic, not a variant constructor, not prof.now
// or prof.record?
event_call :: fn(l: *Lowerer, n: u32) -> bool {
    nd := node(l, n)
    cn := node(l, nd.a)
    if cn.kind == .implicit_sel { return false }
    ct := l.a_ty[nd.a]
    if ct != 0 && !types.is_absorbing(l.tt, ct) && bkind(l, ct) == .union_t { return false }
    cs := l.a_sym[nd.a]
    if cs != 0 && l.c.syms.items[cs].kind == .builtin {
        return cast(check.B, l.c.syms.items[cs].aux) == .panic
    }
    cv := l.a_val[nd.a]
    if known(cv) && l.c.vals.items[cv].kind == .fn_ {
        k := l.c.fns.items[cast(int, l.c.vals.items[cv].bits)].intrin
        if k == .prof_now || k == .prof_record { return false }
    }
    return true
}

is_panic :: fn(l: *Lowerer, n: u32) -> bool {
    cs := l.a_sym[node(l, n).a]
    return cs != 0 && l.c.syms.items[cs].kind == .builtin && cast(check.B, l.c.syms.items[cs].aux) == .panic
}

// Is n (after parentheses and expansion) a call of an error function
// whose error result is its value (err.trace.source 1)?
err_call :: fn(l: *Lowerer, n: u32) -> bool {
    u := unparen(l, n)
    if node(l, u).kind != .call || !event_call(l, u) || is_panic(l, u) { return false }
    ft := call_ftype(l, u)
    if ft == 0 { return false }
    nr := types.nresults(l.tt, ft)
    return nr > 0 && types.result(l.tt, ft, nr - 1) == T_ERROR
}

// Does expression n contain a trace-relevant call (or a panic)?
has_event :: fn(l: *Lowerer, n: u32) -> bool {
    if n == 0 || known(l.a_val[n]) { return false }
    nd := node(l, n)
    switch nd.kind {
    case .paren, .unary, .deref, .select, .cond_bind, .spread, .field_init:
        return has_event(l, nd.a)
    case .insert, .macro_call:
        return has_event(l, expansion(l, n))
    case .binary, .index:
        return has_event(l, nd.a) || has_event(l, nd.b)
    case .slice_expr:
        return has_event(l, nd.a) || has_event(l, nd.b) || has_event(l, nd.c)
    case .composite:
        for e in list_items(l, nd.b) {
            if has_event(l, e) { return true }
        }
        return false
    case .call:
        if event_call(l, n) { return true }
        if has_event(l, nd.a) { return true }
        for e in list_items(l, nd.b) {
            if has_event(l, e) { return true }
        }
        return false
    else:
        return false
    }
}

// The trace-relevant calls of expression n in evaluation order: their
// number added to *count, the first one found stored in *first if 0.
calls_in :: fn(l: *Lowerer, n: u32, count: *int, first: *u32) {
    if n == 0 || known(l.a_val[n]) { return }
    nd := node(l, n)
    switch nd.kind {
    case .paren, .unary, .deref, .select, .cond_bind, .spread, .field_init:
        calls_in(l, nd.a, count, first)
    case .insert, .macro_call:
        calls_in(l, expansion(l, n), count, first)
    case .binary, .index:
        calls_in(l, nd.a, count, first)
        calls_in(l, nd.b, count, first)
    case .slice_expr:
        calls_in(l, nd.a, count, first)
        calls_in(l, nd.b, count, first)
        calls_in(l, nd.c, count, first)
    case .composite:
        for e in list_items(l, nd.b) { calls_in(l, e, count, first) }
    case .call:
        calls_in(l, nd.a, count, first)
        for e in list_items(l, nd.b) { calls_in(l, e, count, first) }
        if event_call(l, n) {
            count.* += 1
            if first.* == 0 { first.* = n }
        }
    else:
    }
}

// Is the block (statement list owner) b event-free (err.trace.source)?
event_free :: fn(l: *Lowerer, b: u32) -> bool { return !ev_stmt(l, b) }

ev_list :: fn(l: *Lowerer, li: u32) -> bool {
    for s in list_items(l, li) {
        if ev_stmt(l, s) { return true }
    }
    return false
}

// Does statement s contain a trace-relevant call or an error return?
ev_stmt :: fn(l: *Lowerer, s: u32) -> bool {
    if s == 0 { return false }
    nd := node(l, s)
    switch nd.kind {
    case .block: return ev_list(l, nd.a)
    case .var_decl: return has_event(l, nd.b)
    case .define, .assign:
        for e in list_items(l, nd.a) {
            if has_event(l, e) { return true }
        }
        for e in list_items(l, nd.b) {
            if has_event(l, e) { return true }
        }
        return false
    case .or_else:
        if nd.flags & ast.RETURN != 0 { return true }
        return ev_stmt(l, nd.a) || ev_stmt(l, nd.b)
    case .op_assign: return has_event(l, nd.a) || has_event(l, nd.b)
    case .expr_stmt:
        en := node(l, nd.a)
        if en.kind == .macro_call || en.kind == .insert {
            r := check.expansion(l.c, l.file, nd.a, l.inst)
            return r != 0 && ev_stmt(l, r)
        }
        return has_event(l, nd.a)
    case .if_stmt:
        cv := l.a_val[nd.a]
        if node(l, nd.a).kind != .cond_bind && known(cv) {
            if l.c.vals.items[cv].bits != 0 { return ev_stmt(l, nd.b) }
            return ev_stmt(l, nd.c)
        }
        return has_event(l, nd.a) || ev_stmt(l, nd.b) || ev_stmt(l, nd.c)
    case .while_stmt: return has_event(l, nd.a) || ev_stmt(l, nd.b)
    case .for_stmt:
        hd := node(l, nd.a)
        return has_event(l, hd.b) || has_event(l, hd.c) || ev_stmt(l, nd.b)
    case .labeled: return ev_stmt(l, nd.a)
    case .switch_stmt:
        if has_event(l, nd.a) { return true }
        for cl in list_items(l, nd.b) {
            if ev_list(l, node(l, cl).b) { return true }
        }
        return false
    case .return_stmt:
        if !l.err_last { return has_list_event(l, nd.a) }
        nv := list_len(l, nd.a)
        if nv == 0 { return false }
        if nv == 1 && (l.nres > 1 || forwards(l, list_at(l, nd.a, 0))) { return true }
        e := list_at(l, nd.a, l.nres - 1)
        ev := l.a_val[e]
        if known(ev) && l.c.vals.items[ev].bits == 0 { return has_list_event(l, nd.a) }
        return true
    case .defer_stmt: return ev_stmt(l, nd.a)
    case .unsafe_block: return ev_stmt(l, nd.a)
    else:
        // const_decl, break, continue, assert (contract conditions)
        return false
    }
}

has_list_event :: fn(l: *Lowerer, li: u32) -> bool {
    for e in list_items(l, li) {
        if has_event(l, e) { return true }
    }
    return false
}

// ---- error tests (err.trace.handler) -------------------------------------------------------------

// A subject of an error test: a tracked local (i >= 0) or a call (node).
Subj :: struct {
    i:    int
    call: u32
}

Subjs :: struct {
    n: int
    s: [4]Subj
}

is_known_err :: fn(l: *Lowerer, n: u32, want_ok: bool) -> bool {
    v := l.a_val[n]
    if !known(v) { return false }
    x := l.c.vals.items[v]
    if x.kind != .err_ { return false }
    return (x.bits == 0) == want_ok
}

strip :: fn(l: *Lowerer, n: u32) -> u32 {
    k := n
    while node(l, k).kind == .paren { k = node(l, k).a }
    return k
}

// The subject of operand s of an error test (none: n = 0).
subj_of :: fn(l: *Lowerer, s: u32) -> Subjs {
    r := Subjs.{}
    u := unparen(l, s)
    if types.base(l.tt, l.a_ty[u]) != T_ERROR || known(l.a_val[u]) { return r }
    un := node(l, u)
    if un.kind == .ident {
        i := tvar(l, l.a_sym[u])
        if i >= 0 {
            r.n = 1
            r.s[0] = Subj.{ i = i }
        }
    } else if err_call(l, u) {
        r.n = 1
        r.s[0] = Subj.{ i = -1, call = u }
    }
    return r
}

// The subjects that condition n is an error test of.
test_subjects :: fn(l: *Lowerer, n: u32) -> Subjs {
    k := strip(l, n)
    nd := node(l, k)
    if nd.kind != .binary { return Subjs.{} }
    if nd.op == .andand || nd.op == .oror {
        a := test_subjects(l, nd.a)
        b := test_subjects(l, nd.b)
        r := Subjs.{}
        if nd.op == .andand {
            r = a
            for j in 0..b.n {
                if r.n < 4 && !has_subj(r, b.s[j]) {
                    r.s[r.n] = b.s[j]
                    r.n += 1
                }
            }
        } else {
            for j in 0..a.n {
                if has_subj(b, a.s[j]) {
                    r.s[r.n] = a.s[j]
                    r.n += 1
                }
            }
        }
        return r
    }
    if nd.op != .eq && nd.op != .ne { return Subjs.{} }
    want_ok := nd.op == .ne
    if is_known_err(l, strip(l, nd.b), want_ok) { return subj_of(l, nd.a) }
    if is_known_err(l, strip(l, nd.a), want_ok) { return subj_of(l, nd.b) }
    return Subjs.{}
}

has_subj :: fn(r: Subjs, x: Subj) -> bool {
    for j in 0..r.n {
        if r.s[j].i == x.i && r.s[j].call == x.call { return true }
    }
    return false
}

// Is the guarded block after condition n an error test (err.trace.handler)?
is_guard :: fn(l: *Lowerer, n: u32) -> bool {
    if node(l, n).kind == .cond_bind { return false }
    return test_subjects(l, n).n > 0 || is_err_test(l, n)
}

// Is condition n an error test, whatever its subject (a field, an
// untracked local)?  Such a guarded block is never a handler.
is_err_test :: fn(l: *Lowerer, n: u32) -> bool {
    k := strip(l, n)
    nd := node(l, k)
    if nd.kind != .binary { return false }
    if nd.op == .andand { return is_err_test(l, nd.a) || is_err_test(l, nd.b) }
    if nd.op == .oror { return is_err_test(l, nd.a) && is_err_test(l, nd.b) }
    if nd.op != .eq && nd.op != .ne { return false }
    want_ok := nd.op == .ne
    if is_known_err(l, strip(l, nd.b), want_ok) { return err_operand(l, nd.a) }
    if is_known_err(l, strip(l, nd.a), want_ok) { return err_operand(l, nd.b) }
    return false
}

err_operand :: fn(l: *Lowerer, n: u32) -> bool {
    return types.base(l.tt, l.a_ty[n]) == T_ERROR && !known(l.a_val[n])
}

// The subject of an if chain's final else when its first condition is
// `s == K` with K ok (n = 0: the final else is not guarded).
else_subject :: fn(l: *Lowerer, first: u32) -> (bool, Subjs) {
    if node(l, first).kind == .cond_bind { return false, Subjs.{} }
    k := strip(l, first)
    nd := node(l, k)
    if nd.kind != .binary || nd.op != .eq { return false, Subjs.{} }
    if is_known_err(l, strip(l, nd.b), true) && err_operand(l, nd.a) { return true, subj_of(l, nd.a) }
    if is_known_err(l, strip(l, nd.a), true) && err_operand(l, nd.b) { return true, subj_of(l, nd.b) }
    return false, Subjs.{}
}

// The state of an if chain up to a block (err.trace.handler 2).
Chain :: struct {
    first:  u32         // the first condition
    st0:    TS          // the state before it
    ncalls: int         // trace-relevant calls in the conditions so far
    call1:  u32         // the first of them
}

// The source of a guarded block with subjects ss (-1: none; the index of
// the subject).
pick :: fn(l: *Lowerer, ss: Subjs, ch: Chain) -> int {
    for j in 0..ss.n {
        x := ss.s[j]
        if x.call != 0 {
            if ch.ncalls == 1 && ch.call1 == x.call { return j }
        } else if ch.ncalls == 0 && is_dir(ch.st0, x.i) {
            return j
        }
    }
    return -1
}

// Entering guarded block b (key: its node) tested by subjects ss, whose
// source is ss.s[src] (-1: not a handler): the entry event (A′), the
// handled error, and the decision.
enter_guarded :: fn(l: *Lowerer, st: TS, b: u32, key: u32, ss: Subjs, src: int) -> TS {
    s := st
    ef := event_free(l, b)
    if !ef {
        for j in 0..ss.n {
            if ss.s[j].i >= 0 && !s.bot { s.dir &= ~bit(ss.s[j].i) }
        }
    }
    hold: u32 = 0
    if src >= 0 {
        if ss.s[src].i >= 0 { s = set_h(s, ss.s[src].i, key) }
        if !ef { hold = 1 }
    }
    record(l, TDec.{ node = key, v = hold })
    return s
}

// ---- the walk ----------------------------------------------------------------------------------------

tr_push :: fn(l: *Lowerer, hkey: u32) { vec.push(&l.tr.scopes, l.a, TScope.{ first = l.tr.defers.n, hkey = hkey }) }

// Closes the innermost scope at its end (token exit), as pop_scope.
tr_pop :: fn(l: *Lowerer, st: TS, exit: u32) -> TS {
    t := &l.tr
    sc := t.scopes.items[t.scopes.n - 1]
    s := st
    if t.reach {
        saved := trace_copy(l, exit)
        i := t.defers.n - 1
        while i >= sc.first {
            s = tr_stmt(l, t.defers.items[i], s)
            i -= 1
        }
        t.ctx = saved
    }
    t.defers.n = sc.first
    t.scopes.n -= 1
    return drop_h(s, sc.hkey)
}

tr_defers_to :: fn(l: *Lowerer, depth: int, st: TS, exit: u32) -> TS {
    t := &l.tr
    saved := trace_copy(l, exit)
    defer t.ctx = saved
    s := st
    si := t.scopes.n - 1
    while si >= depth {
        first := t.scopes.items[si].first
        end := t.defers.n
        if si + 1 < t.scopes.n { end = t.scopes.items[si + 1].first }
        i := end - 1
        while i >= first {
            s = tr_stmt(l, t.defers.items[i], s)
            i -= 1
        }
        s = drop_h(s, t.scopes.items[si].hkey)
        si -= 1
    }
    return s
}

tr_block :: fn(l: *Lowerer, b: u32, st: TS, hkey: u32) -> TS {
    if b == 0 { return st }
    tr_push(l, hkey)
    s := tr_stmts(l, node(l, b).a, st)
    return tr_pop(l, s, node(l, b).tok)
}

tr_stmts :: fn(l: *Lowerer, li: u32, st: TS) -> TS {
    s := st
    for x in list_items(l, li) {
        if !l.tr.reach { return s }
        s = tr_stmt(l, x, s)
    }
    return s
}

// The state after evaluating expression n (a panic ends the path).
tr_expr :: fn(l: *Lowerer, n: u32, st: TS) -> TS {
    if n == 0 || st.bot { return st }
    if ends(l, n) {
        l.tr.reach = false
        return BOT_TS
    }
    if !has_event(l, n) { return st }
    return kill(st)
}

// Does evaluating n end the path, as lowering finds: a panic, or at
// compile time a builtin that lowers to a trap there (type_id,
// static_count, static_at: ct.type_id, ct.registry.ct)?
ends :: fn(l: *Lowerer, n: u32) -> bool {
    if n == 0 || known(l.a_val[n]) { return false }
    nd := node(l, n)
    switch nd.kind {
    case .paren, .unary, .deref, .select, .cond_bind, .spread, .field_init:
        return ends(l, nd.a)
    case .insert, .macro_call:
        return ends(l, expansion(l, n))
    case .binary:
        if nd.op == .andand || nd.op == .oror { return ends(l, nd.a) }
        return ends(l, nd.a) || ends(l, nd.b)
    case .index:
        return ends(l, nd.a) || ends(l, nd.b)
    case .call:
        if is_panic(l, n) || l.ct && ct_trap(l, n) { return true }
        if ends(l, nd.a) { return true }
        for e in list_items(l, nd.b) {
            if ends(l, e) { return true }
        }
        return false
    else:
        return false
    }
}

ct_trap :: fn(l: *Lowerer, n: u32) -> bool {
    cs := l.a_sym[node(l, n).a]
    if cs == 0 || l.c.syms.items[cs].kind != .builtin { return false }
    b := cast(check.B, l.c.syms.items[cs].aux)
    return b == .type_id || b == .static_count || b == .static_at
}

tr_stmt :: fn(l: *Lowerer, s: u32, st: TS) -> TS {
    nd := node(l, s)
    switch nd.kind {
    case .const_decl:
        return st
    case .var_decl:
        x := tr_expr(l, nd.b, st)
        return assign_t(x, tvar(l, l.a_sym[s]), nd.b != 0 && err_call(l, nd.b) && single_err(l, nd.b))
    case .define, .assign:
        return tr_assign(l, nd, st)
    case .or_else:
        return tr_else(l, s, nd, st)
    case .op_assign:
        x := tr_expr(l, nd.a, st)
        x = tr_expr(l, nd.b, x)
        return assign_t(x, lhs_var(l, nd.a), false)
    case .expr_stmt:
        en := node(l, nd.a)
        if en.kind == .macro_call || en.kind == .insert {
            r := check.expansion(l.c, l.file, nd.a, l.inst)
            if r != 0 { return tr_stmt(l, r, st) }
            return st
        }
        return tr_expr(l, nd.a, st)
    case .block:
        if nd.flags & ast.NOSCOPE != 0 { return tr_stmts(l, nd.a, st) }
        return tr_block(l, s, st, 0)
    case .if_stmt:
        return tr_if(l, nd, st, Chain.{ first = nd.a, st0 = st })
    case .while_stmt, .for_stmt:
        return tr_loop(l, s, nd, 0, st)
    case .labeled:
        return tr_loop(l, nd.a, node(l, nd.a), l.toks[nd.tok].aux, st)
    case .switch_stmt:
        return tr_switch(l, nd, st)
    case .return_stmt:
        return tr_return(l, s, nd, st)
    case .break_stmt, .continue_stmt:
        return tr_jump(l, nd, st)
    case .defer_stmt:
        vec.push(&l.tr.defers, l.a, nd.a)
        return st
    case .unsafe_block:
        return tr_block(l, nd.a, st, 0)
    else:
        // assert, audit: contract conditions, no events (err.trace.cond)
        return st
    }
}

// Does call n have exactly one result (its error)?
single_err :: fn(l: *Lowerer, n: u32) -> bool {
    ft := call_ftype(l, unparen(l, n))
    return ft != 0 && types.nresults(l.tt, ft) == 1
}

// The tracked local that place n is (-1: none).
lhs_var :: fn(l: *Lowerer, n: u32) -> int {
    u := strip(l, n)
    if node(l, u).kind != .ident { return -1 }
    return tvar(l, l.a_sym[u])
}

// `:=` and `=` without an else clause (places, then values, then stores).
tr_assign :: fn(l: *Lowerer, nd: ast.Node, st: TS) -> TS {
    s := st
    nl := list_len(l, nd.a)
    if nd.kind == .assign {
        for e in list_items(l, nd.a) {
            if node(l, e).kind != .ident { s = tr_expr(l, e, s) }
        }
    }
    nv := list_len(l, nd.b)
    if nv == 1 && nl > 1 {
        v := list_at(l, nd.b, 0)
        s = tr_expr(l, v, s)
        ei := -1        // the left element receiving the call's error
        ft := call_ftype(l, unparen(l, v))
        if ft != 0 && err_call(l, v) { ei = types.nresults(l.tt, ft) - 1 }
        for i in 0..nl { s = assign_t(s, lhs_var(l, list_at(l, nd.a, i)), i == ei) }
        return s
    }
    // one value per element: the value's call is the last one evaluated
    direct := vec.make(bool, l.a, nv)
    defer vec.free_slice(l.a, direct)
    later := false
    i := nv - 1
    while i >= 0 {
        v := list_at(l, nd.b, i)
        direct[i] = !later && err_call(l, v) && single_err(l, v)
        if has_event(l, v) { later = true }
        i -= 1
    }
    for v in list_items(l, nd.b) { s = tr_expr(l, v, s) }
    for k in 0..nl {
        if k < nv { s = assign_t(s, lhs_var(l, list_at(l, nd.a, k)), direct[k]) }
    }
    return s
}

// A statement with an else clause (stmt.else.*): H1, a handler of its call.
tr_else :: fn(l: *Lowerer, s: u32, on: ast.Node, st: TS) -> TS {
    inner := node(l, on.a)
    x := st
    v: u32 = 0
    if inner.kind == .define || inner.kind == .assign {
        if inner.kind == .assign {
            for e in list_items(l, inner.a) {
                if node(l, e).kind != .ident { x = tr_expr(l, e, x) }
            }
        }
        v = list_at(l, inner.b, 0)
    } else {
        v = inner.a
    }
    x = tr_expr(l, v, x)
    fail := x
    if l.a_ty[s] == T_ERROR {
        if on.flags & ast.RETURN != 0 {
            // the implied return: pushes, then the defers run
            fail = tr_defers_to(l, 0, drop_all_h(kill(fail)), on.tok)
            l.tr.reach = true
            fail = BOT_TS
        } else {
            names := on.c
            if list_len(l, names) > 0 {
                e := tvar(l, l.a_sym[list_at(l, names, 0)])
                fail = assign_t(fail, e, false)
                fail = set_h(fail, e, on.b)
                for i in 1..list_len(l, names) { fail = assign_t(fail, tvar(l, l.a_sym[list_at(l, names, i)]), false) }
            }
            fail = tr_block(l, on.b, fail, on.b)
            l.tr.reach = true
        }
    } else {
        fail = tr_block(l, on.b, fail, 0)
        l.tr.reach = true
    }
    out := join(x, fail)
    if inner.kind == .define || inner.kind == .assign {
        for e in list_items(l, inner.a) { out = assign_t(out, lhs_var(l, e), false) }
    }
    return out
}

tr_if :: fn(l: *Lowerer, nd: ast.Node, st: TS, ch0: Chain) -> TS {
    cv := l.a_val[nd.a]
    if node(l, nd.a).kind != .cond_bind && known(cv) {
        // stmt.if.static: only the selected branch
        if l.c.vals.items[cv].bits != 0 { return tr_block(l, nd.b, st, 0) }
        if nd.c != 0 {
            en := node(l, nd.c)
            if en.kind == .if_stmt { return tr_if(l, en, st, ch0) }
            return tr_block(l, nd.c, st, 0)
        }
        return st
    }
    ch := ch0
    calls_in(l, nd.a, &ch.ncalls, &ch.call1)
    sc := tr_expr(l, nd.a, st)
    l.tr.reach = true
    o := BOT_TS
    if is_guard(l, nd.a) {
        ss := test_subjects(l, nd.a)
        bst := enter_guarded(l, sc, nd.b, nd.b, ss, pick(l, ss, ch))
        o = tr_block(l, nd.b, bst, nd.b)
    } else {
        o = tr_block(l, nd.b, sc, 0)
    }
    out := o
    if nd.c == 0 {
        out = join(o, sc)
    } else {
        l.tr.reach = true
        en := node(l, nd.c)
        e := BOT_TS
        if en.kind == .if_stmt {
            e = tr_if(l, en, sc, ch)
        } else {
            g, ss := else_subject(l, ch.first)
            if g {
                bst := enter_guarded(l, sc, nd.c, nd.c, ss, pick(l, ss, ch))
                e = tr_block(l, nd.c, bst, nd.c)
            } else {
                e = tr_block(l, nd.c, sc, 0)
            }
        }
        out = join(o, e)
    }
    l.tr.reach = true
    return out
}

// Does some clause of switch nd list a value equal to ok?
lists_ok :: fn(l: *Lowerer, nd: ast.Node) -> bool {
    for cl in list_items(l, nd.b) {
        for v in list_items(l, node(l, cl).a) {
            if is_known_err(l, v, true) { return true }
        }
    }
    return false
}

// Is clause cl of switch nd (on an Error) guarded?
clause_guarded :: fn(l: *Lowerer, nd: ast.Node, cl: u32) -> bool {
    cn := node(l, cl)
    if cn.flags & ast.ELSE != 0 { return lists_ok(l, nd) }
    for v in list_items(l, cn.a) {
        if is_known_err(l, v, true) { return false }
    }
    return true
}

is_err_switch :: fn(l: *Lowerer, nd: ast.Node) -> bool {
    t := l.a_ty[nd.a]
    return t != 0 && !types.is_absorbing(l.tt, t) && types.base(l.tt, t) == T_ERROR
}

tr_switch :: fn(l: *Lowerer, nd: ast.Node, st: TS) -> TS {
    ss := Subjs.{}
    direct := false
    if is_err_switch(l, nd) {
        ss = subj_of(l, nd.a)
        if ss.n > 0 { direct = ss.s[0].call != 0 || is_dir(st, ss.s[0].i) }
    }
    s1 := tr_expr(l, nd.a, st)
    out := BOT_TS
    for cl in list_items(l, nd.b) {
        cn := node(l, cl)
        l.tr.reach = true
        bst := s1
        key: u32 = 0
        if is_err_switch(l, nd) && clause_guarded(l, nd, cl) {
            src := -1
            if direct { src = 0 }
            bst = enter_clause(l, s1, cl, cn.b, ss, src)
            key = cl
        }
        tr_push(l, key)
        o := tr_stmts(l, cn.b, bst)
        o = tr_pop(l, o, cn.tok)
        out = join(out, o)
    }
    l.tr.reach = true
    return out
}

// enter_guarded for a switch clause, whose statements are list li.
enter_clause :: fn(l: *Lowerer, st: TS, key: u32, li: u32, ss: Subjs, src: int) -> TS {
    s := st
    ef := !ev_list(l, li)
    if !ef {
        for j in 0..ss.n {
            if ss.s[j].i >= 0 && !s.bot { s.dir &= ~bit(ss.s[j].i) }
        }
    }
    hold: u32 = 0
    if src >= 0 {
        if ss.s[src].i >= 0 { s = set_h(s, ss.s[src].i, key) }
        if !ef { hold = 1 }
    }
    record(l, TDec.{ node = key, v = hold })
    return s
}

tr_loop :: fn(l: *Lowerer, s: u32, nd: ast.Node, label: u32, st: TS) -> TS {
    if nd.kind != .while_stmt && nd.kind != .for_stmt { return tr_stmt(l, s, st) }
    t := &l.tr
    if t.rec { return tr_loop_walk(l, nd, label, st) }
    // without recording the walk is a function of the entry state: walk
    // each (loop, entry) once, with the jumps it adds to enclosing loops
    depth := t.loops.n
    for m in vec.view(&t.memo) {
        if m.node == s && m.depth == depth && same(m.entry, st) {
            for j in 0..m.nj {
                x := t.jumps.items[m.j0 + j]
                t.loops.items[x.li].brk = join(t.loops.items[x.li].brk, x.brk)
                t.loops.items[x.li].cont = join(t.loops.items[x.li].cont, x.cont)
            }
            t.reach = true
            return m.out
        }
    }
    saved := vec.make(TJump, l.a, depth)
    defer vec.free_slice(l.a, saved)
    for li in 0..depth {
        saved[li] = TJump.{ li = li, brk = t.loops.items[li].brk, cont = t.loops.items[li].cont }
        t.loops.items[li].brk = BOT_TS
        t.loops.items[li].cont = BOT_TS
    }
    out := tr_loop_walk(l, nd, label, st)
    j0 := t.jumps.n
    for li in 0..depth {
        x := TJump.{ li = li, brk = t.loops.items[li].brk, cont = t.loops.items[li].cont }
        if !x.brk.bot || !x.cont.bot { vec.push(&t.jumps, l.a, x) }
        t.loops.items[li].brk = join(saved[li].brk, x.brk)
        t.loops.items[li].cont = join(saved[li].cont, x.cont)
    }
    vec.push(&t.memo, l.a, TMemo.{ node = s, depth = depth, entry = st, out = out, j0 = j0, nj = t.jumps.n - j0 })
    return out
}

// A loop from state st: iterated to its fixed point without recording,
// then, when recording, once more to record its decisions.
tr_loop_walk :: fn(l: *Lowerer, nd: ast.Node, label: u32, st: TS) -> TS {
    entry := st
    if nd.kind == .for_stmt {
        hd := node(l, nd.a)
        entry = tr_expr(l, hd.b, entry)
        entry = tr_expr(l, hd.c, entry)
    }
    head := entry
    rec := l.tr.rec
    l.tr.rec = false
    brk := BOT_TS
    for it in 0..80 {
        o, b, cont := tr_pass(l, nd, label, head)
        nh := join(head, join(o, cont))
        brk = b
        if same(nh, head) { break }
        head = nh
    }
    l.tr.rec = rec
    if rec {
        // the recording pass, from the fixed point: the same breaks
        _, _, _ = tr_pass(l, nd, label, head)
    }
    exit := head
    if nd.kind == .while_stmt { exit = tr_expr(l, nd.a, head) }
    l.tr.reach = true
    return join(exit, brk)
}

// One pass over a loop's body from head state head: the state at the
// end of the body, and those of its breaks and continues.
tr_pass :: fn(l: *Lowerer, nd: ast.Node, label: u32, head: TS) -> (TS, TS, TS) {
    t := &l.tr
    vec.push(&t.loops, l.a, TLoop.{ label = label, scopes = t.scopes.n, brk = BOT_TS, cont = BOT_TS })
    o := BOT_TS
    if nd.kind == .while_stmt {
        tr_push(l, 0)      // the binding of `while x := e`
        c := tr_expr(l, nd.a, head)
        l.tr.reach = true
        o = tr_block(l, nd.b, c, 0)
        t.scopes.n -= 1
    } else {
        l.tr.reach = true
        o = tr_block(l, nd.b, head, 0)
    }
    lp := t.loops.items[t.loops.n - 1]
    t.loops.n -= 1
    return o, lp.brk, lp.cont
}

tr_jump :: fn(l: *Lowerer, nd: ast.Node, st: TS) -> TS {
    t := &l.tr
    li := t.loops.n - 1
    if nd.a != 0 {
        name := l.toks[nd.a].aux
        while li >= 0 && t.loops.items[li].label != name { li -= 1 }
    }
    if li < 0 { panic("lower: internal error (trace jump)") }
    s := tr_defers_to(l, t.loops.items[li].scopes, st, nd.tok)
    if nd.kind == .break_stmt {
        t.loops.items[li].brk = join(t.loops.items[li].brk, s)
    } else {
        t.loops.items[li].cont = join(t.loops.items[li].cont, s)
    }
    t.reach = false
    return BOT_TS
}

tr_return :: fn(l: *Lowerer, s: u32, nd: ast.Node, st: TS) -> TS {
    x := st
    nv := list_len(l, nd.a)
    cs := TR_NONE
    h: u32 = 0
    if nv == 0 {
    } else if nv == 1 && (l.nres > 1 || forwards(l, list_at(l, nd.a, 0))) {
        x = tr_expr(l, list_at(l, nd.a, 0), x)
        cs = ir.TR_TOP
    } else if l.err_last {
        for i in 0..l.nres - 1 { x = tr_expr(l, list_at(l, nd.a, i), x) }
        e := list_at(l, nd.a, l.nres - 1)
        ev := l.a_val[e]
        if known(ev) {
            if l.c.vals.items[ev].bits != 0 { cs = ir.TR_NEW }
        } else if err_call(l, e) {
            x = tr_expr(l, e, x)
            cs = ir.TR_TOP
        } else {
            u := unparen(l, e)
            i := -1
            if node(l, u).kind == .ident { i = tvar(l, l.a_sym[u]) }
            hk := handled(x, i)
            if hk != 0 {
                cs = ir.TR_HANDLED
                h = hk
            } else if is_dir(x, i) {
                cs = ir.TR_TOP
            } else {
                cs = ir.TR_NEW
            }
            x = tr_expr(l, e, x)
        }
    } else {
        for v in list_items(l, nd.a) { x = tr_expr(l, v, x) }
    }
    if !l.err_last { cs = TR_NONE }
    if l.err_last { record(l, TDec.{ node = s, v = cs, h = h }) }
    if cs != TR_NONE { x = drop_all_h(kill(x)) }
    if nv == l.nres + 1 && l.err_last { x = tr_expr(l, list_at(l, nd.a, l.nres), x) }
    _ = tr_defers_to(l, 0, x, nd.tok)
    l.tr.reach = false
    return BOT_TS
}

// ---- the mode of a function ---------------------------------------------------------------------

// Sets l.trm (and l.rt_site) for IR function fu.
trace_mode :: fn(l: *Lowerer, fu: ir.Func) {
    l.trm = TRM_OFF
    l.rt_site = 0
    if fu.flags & ir.IRF_NOTRACE != 0 || !l.ct && !l.trace { return }
    if fu.file >= 0 && is_runtime_module(l, l.c.prog.files.items[fu.file].module) {
        l.trm = TRM_RUNTIME
        if fu.cfn >= 0 && l.err_last { l.rt_site = member_site(l, l.c.fns.items[fu.cfn].sym) }
        return
    }
    l.trm = TRM_ON
}

// Is module m one of the runtime's (std.src.runtime: std/rt, std/rt/report)?
is_runtime_module :: fn(l: *Lowerer, m: int) -> bool {
    p := modpath(l, m)
    return p == "std/rt" || p == "std/rt/report"
}

// The module with path p (-1: not loaded).
module_at :: fn(l: *Lowerer, p: string) -> int {
    for i in 0..l.c.prog.modules.n {
        if l.c.prog.modules.items[i].path == p { return i }
    }
    return -1
}

// The site of the capability member that function symbol s implements
// (`#tag rt.implements("Fs.open")`, err.trace.runtime; 0: untagged).
member_site :: fn(l: *Lowerer, s: u32) -> u32 {
    if s == 0 { return 0 }
    it := check.module_type(l.c, module_at(l, "std/rt/report"), "Implements")
    if it == 0 { return 0 }
    v := check.tag_find(l.c, s, 0, 0, it)
    if v == 0 { return 0 }
    x := l.c.vals.items[v]
    if x.kind != .agg || x.b < 1 { return 0 }
    name := ""
    unsafe { name, _ = str.view_bytes(check.val_str(l.c, l.c.velems.items[cast(int, x.a)])) }
    return site_of_member(l, name)
}

// The site of capability member name ("Fs.open") of std/core: a record
// of case new is pushed there (0: no such member).
site_of_member :: fn(l: *Lowerer, name: string) -> u32 {
    dot := -1
    for i in 0..len(name) {
        if name[i] == '.' { dot = i }
    }
    if dot < 0 { return 0 }
    ct := check.module_type(l.c, l.c.prog.core, name[..dot])
    if ct == 0 { return 0 }
    fi := types.find_field(l.tt, types.base(l.tt, ct), intern.intern_string(l.c.names, name[dot + 1..]))
    ds := types.get(l.tt, ct).decl
    if fi < 0 || ds == 0 { return 0 }
    file := l.c.syms.items[ds].file
    tok := types.field(l.tt, types.base(l.tt, ct), fi).tok
    off := cast(int, l.c.prog.files.items[file].lexed.toks.items[tok].pos)
    st := ir.add_site(l.m, ir.Site.{ kind = .trace_, file = file, off = off, func = l.f })
    b := str.builder(l.a)
    _ = str.append(&b, "std/core.")
    _ = str.append(&b, name)
    dn := str.finish(&b)
    set_fmt(l, st, dn)
    str.free(l.a, dn)
    return st
}
