// check/macro.w: code as data in the checker (spec §24): quotes, `#insert`
// and macro invocations `@m(args)` in expression and statement position.
//
// An expansion evaluates the invocation at compile time (a code value, an
// entry of the code store, module syn), copies the result into the
// invoking file (syn.splice: new nodes and synthetic tokens appended to the
// file's arrays, whose positions are the invocation's, macro.loc.rule) and
// checks it in place.  The root of an expansion is recorded per
// (file, invocation node, instantiation): lowering follows it
// (`expansion`).  Hygiene is in the names: identifiers of a quote become
// alias names (intern.alias) when spliced, resolved by `alias_scope`.
//
// Where spliced code came from: each expansion records its parent and
// its synthetic tokens; syn.origin gives the token a quote wrote one from.
// The notes of human diagnostics (exp_notes) and of trap reports
// (tok_notes) follow them:
//
//   t.w:9:5: error[E0445]: ...           at the invocation (macro.loc.rule)
//     written by the quote at m.w:3:20   syn.origin of the token
//     in the expansion of @inner at ...  exp_of_tok, then each parent
//     in the expansion of @outer at t.w:9:5

MAX_DEPTH :: 64              // limit.macro.depth
MAX_NODES :: 1048576         // limit.macro.nodes

// An expansion: invocation `node` of `file` in instantiation `inst` (0:
// none) has the spliced root `root`; its nodes are lo..hi of the file and
// `depth` is its nesting (1: written in program text).
pub Exp :: struct {
    pub file:  int
    pub node:  u32
    pub tok:   u32      // the invocation's first token (@ or #insert)
    pub inst:  int
    pub root:  u32
    pub list:  bool     // root is a list (module scope)
    lo:    u32
    hi:    u32
    tlo:   u32          // its synthetic tokens are tlo..thi of the file
    thi:   u32
    pub parent: int     // the expansion whose code contains the invocation (-1: program text)
    pub depth: int
    ilo:   int          // module scope: its items are c.items[ilo..ihi]
    ihi:   int
}

// The instantiation whose annotations are active (0: none).
pub inst_now :: fn(c: *Checker) -> int { return cur_inst(c) }

cur_inst :: fn(c: *Checker) -> int {
    if c.cur_inst > 0 { return c.cur_inst }
    return 0
}

exp_hash :: fn(file: int, node: u32, inst: int) -> u64 {
    h := cast(u64, node) *% 0x9E3779B97F4A7C15
    h ^= cast(u64, file + 1) *% 0xC2B2AE3D27D4EB4F
    h ^= cast(u64, inst) *% 0x165667B19E3779F9
    return h ^ (h >> 29)
}

// The root of the expansion of invocation (or #insert) node of file in
// instantiation inst (0: not expanded).
pub expansion :: fn(c: *Checker, file: int, node: u32, inst: int) -> u32 {
    i := exp_find(c, file, node, inst)
    if i < 0 { return 0 }
    return c.exps.items[i].root
}

exp_find :: fn(c: *Checker, file: int, node: u32, inst: int) -> int {
    if len(c.exp_tab) == 0 { return -1 }
    mask := len(c.exp_tab) - 1
    i := cast(int, exp_hash(file, node, inst) >> 20) & mask
    while c.exp_tab[i] != 0 {
        e := c.exps.items[cast(int, c.exp_tab[i]) - 1]
        if e.file == file && e.node == node && e.inst == inst { return cast(int, c.exp_tab[i]) - 1 }
        i = (i + 1) & mask
    }
    return -1
}

exp_add :: fn(c: *Checker, e: Exp) {
    vec.push(&c.exps, c.a, e)
    vec.push(&c.fexps[e.file], c.a, cast(u32, c.exps.n - 1))
    if c.exps.n * 2 > len(c.exp_tab) {
        old := c.exp_tab
        k := 2 * len(old)
        if k < 64 { k = 64 }
        c.exp_tab = vec.make(u32, c.a, k)
        vec.free_slice(c.a, old)
        for j in 0..c.exps.n - 1 { exp_slot(c, j) }
    }
    exp_slot(c, c.exps.n - 1)
}

exp_slot :: fn(c: *Checker, j: int) {
    e := c.exps.items[j]
    mask := len(c.exp_tab) - 1
    i := cast(int, exp_hash(e.file, e.node, e.inst) >> 20) & mask
    while c.exp_tab[i] != 0 { i = (i + 1) & mask }
    c.exp_tab[i] = cast(u32, j + 1)
}

// The nesting of the expansion that node n of the current file was
// spliced by (0: program text).
depth_of :: fn(c: *Checker, n: u32) -> int {
    i := exp_of_node(c, c.file, n)
    if i < 0 { return 0 }
    return c.exps.items[i].depth
}

// The expansion that made synthetic token t of file f (-1: none).
pub exp_of_tok :: fn(c: *Checker, f: int, t: u32) -> int {
    xs := vec.view(&c.fexps[f])
    lo := 0
    hi := len(xs)
    while lo < hi {
        mid := (lo + hi) / 2
        if c.exps.items[cast(int, xs[mid])].tlo <= t { lo = mid + 1 } else { hi = mid }
    }
    if lo == 0 { return -1 }
    e := cast(int, xs[lo - 1])
    if t < c.exps.items[e].thi { return e }
    return -1
}

// The expansion that spliced node n of file f (-1: program text): the
// node ranges of a file's expansions are disjoint and increasing (an
// expansion splices all of its nodes before anything in them is
// expanded), so a binary search finds it.
pub exp_of_node :: fn(c: *Checker, f: int, n: u32) -> int {
    xs := vec.view(&c.fexps[f])
    lo := 0
    hi := len(xs)
    while lo < hi {
        mid := (lo + hi) / 2
        if c.exps.items[cast(int, xs[mid])].lo <= n { lo = mid + 1 } else { hi = mid }
    }
    if lo == 0 { return -1 }
    e := cast(int, xs[lo - 1])
    if n < c.exps.items[e].hi { return e }
    return -1
}

// ---- names (macro.hyg.resolve) -------------------------------------------------------------------

// The module-scope symbol of name (an alias or a plain name) for the
// current module, then the universe; 0 if none.  An alias is first a
// hidden declaration of the current module (macro.hyg.hidden); one with
// quote context (M, k) then falls back to M's module scope, a fresh one
// to nothing.
module_scope :: fn(c: *Checker, name: u32) -> u32 {
    if !intern.is_alias(c.names, name) { return scope_or_universe(c, c.module, name) }
    h := scope_find(c, c.module, name)
    if h != 0 { return h }
    m := syn.alias_module(store(c), c.names, name)
    if m < 0 { return 0 }
    return scope_or_universe(c, m, intern.base(c.names, name))
}

// The module module m's scope or the universe declares as name; a miss
// waits for m's pending invocations (macro.phase.lookup).
scope_or_universe :: fn(c: *Checker, m: int, name: u32) -> u32 {
    s := scope_find(c, m, name)
    if s != 0 { return s }
    s = scope_find(c, -1, name)
    if s != 0 || c.npend == 0 || c.pend[m] == 0 { return s }
    return wait(c, m, name)
}

// The declaration name of module m (a selection m.name), after waiting
// for m's pending invocations on a miss.
scope_get :: fn(c: *Checker, m: int, name: u32) -> u32 {
    s := scope_find(c, m, name)
    if s != 0 || c.npend == 0 || c.pend[m] == 0 { return s }
    return wait(c, m, name)
}

// After a miss of name in module m's scope: expands m's pending
// module-scope invocations in order and looks again (macro.phase.lookup).
// If it still misses while some are being expanded, the name cannot be
// decided: a cycle (E0907, macro.phase.cycle).
wait :: fn(c: *Checker, m: int, name: u32) -> u32 {
    md := c.prog.modules.items[m]
    r: u32 = 0
    if c.resolving.n > 0 { r = c.resolving.items[c.resolving.n - 1] }
    vec.push(&c.waits, c.a, Wait.{ name = name, sym = r })
    defer { c.waits.n -= 1 }
    for pass in 0..2 {
        for fi in md.first..md.first + md.count {
            sv := save(c)
            stop := walk_items(c, fi, 0, -1, pass)
            restore(c, sv)
            if stop { return 0 }
        }
        x := scope_find(c, m, name)
        if x != 0 || c.pend[m] == 0 { return x }
    }
    return 0
}

// A lookup of name that waits for expansions while symbol sym (0: none)
// is being resolved: the context of an E0907 (cycle_notes).
Wait :: struct {
    name: u32
    sym:  u32
}

// The notes of an E0907 reported while lookups wait for expansions: which
// names they look up, for which declarations (macro.phase.cycle).
cycle_notes :: fn(c: *Checker, b: *str.Builder) {
    i := c.waits.n - 1
    while i >= 0 {
        w := c.waits.items[i]
        _ = str.append(b, "  '")
        _ = str.append(b, name_str(c, intern.base(c.names, w.name)))
        _ = str.append(b, "' is not declared yet: ")
        decl := ""
        if w.sym == 0 {
            _ = str.append(b, "a lookup of it")
        } else {
            sy := c.syms.items[w.sym]
            if sy.kind == .expand {
                write_inv_name(c, sy.file, sy.node, b)
            } else {
                decl = name_str(c, intern.base(c.names, sy.name))
                _ = str.append(b, "the declaration of ")
                _ = str.append(b, decl)
            }
            _ = str.append(b, " (")
            write_pos(c, sy.file, sy.tok, b)
            _ = str.append(b, ") looks it up")
        }
        _ = str.append(b, ", which waits for the module's expansions (one might declare it)")
        if decl != "" {
            _ = str.append(b, ", and an expansion needs ")
            _ = str.append(b, decl)
        }
        _ = str.append(b, "\n")
        i -= 1
    }
}

// Walks the module-scope items of file fi in order, each followed by the
// items its expansion spliced (macro.phase.module): the file's list (ilo
// -1), or the spliced items c.items[ilo..ihi].  With pass -1 it resolves
// every item; with pass 0 or 1 (wait) the invocations in that state, while
// the module has pending ones; true: stop (pass 1 found a cycle).
walk_items :: fn(c: *Checker, fi: int, ilo: int, ihi: int, pass: int) -> bool {
    t := &c.prog.files.items[fi].parsed.tree
    rl := t.nodes.items[t.root].a
    n := ihi - ilo
    if ihi < 0 { n = ast.list_len(t, rl) }
    m := c.prog.files.items[fi].module
    for i in 0..n {
        if pass >= 0 && c.pend[m] == 0 { return false }
        d: u32 = 0
        if ihi < 0 { d = ast.list_at(t, rl, i) } else { d = c.items.items[ilo + i] }
        s := c.ann.items[fi].sym[d]
        if s == 0 { continue }
        sy := c.syms.items[s]
        if pass < 0 {
            resolve(c, s)
            set_file(c, fi)
        } else if sy.kind == .expand && sy.state == cast(u8, pass) {
            resolve(c, s)       // state 1: being expanded, a cycle
            set_file(c, fi)
            if pass == 1 { return true }
        }
        if c.syms.items[s].kind == .expand {
            x := exp_find(c, fi, d, 0)
            if x >= 0 && c.exps.items[x].ihi > c.exps.items[x].ilo {
                if walk_items(c, fi, c.exps.items[x].ilo, c.exps.items[x].ihi, pass) { return true }
            }
        }
    }
    return false
}

// After the declaration phase: the item list of file fi with the items
// spliced by module-scope expansions after their invocations, in order
// (made once: splicing only recorded them).
pub file_items :: fn(c: *Checker, fi: int) {
    if c.fexps[fi].n == 0 { return }
    t := &c.prog.files.items[fi].parsed.tree
    out: vec.Vec(u32)
    defer vec.free(&out, c.a)
    flat_items(c, fi, t.nodes.items[t.root].a, 0, -1, &out)
    t.nodes.items[t.root].a = syn.file_list(store(c), fi, vec.view(&out))
}

flat_items :: fn(c: *Checker, fi: int, rl: u32, ilo: int, ihi: int, out: *vec.Vec(u32)) {
    t := &c.prog.files.items[fi].parsed.tree
    n := ihi - ilo
    if ihi < 0 { n = ast.list_len(t, rl) }
    for i in 0..n {
        d: u32 = 0
        if ihi < 0 { d = ast.list_at(t, rl, i) } else { d = c.items.items[ilo + i] }
        vec.push(out, c.a, d)
        k := t.nodes.items[d].kind
        if k != .macro_call && k != .insert { continue }
        x := exp_find(c, fi, d, 0)
        if x >= 0 && c.exps.items[x].ihi > c.exps.items[x].ilo { flat_items(c, fi, rl, c.exps.items[x].ilo, c.exps.items[x].ihi, out) }
    }
}

// Is a miss in the scope of the module of name (the current one, or an
// alias's quote module) undecidable because one of its invocations failed
// or is being expanded?  Then the use reports nothing (diag.report.cascade;
// the invocation's unit has the error).
miss_silent :: fn(c: *Checker, name: u32) -> bool {
    m := c.module
    if intern.is_alias(c.names, name) {
        m = syn.alias_module(store(c), c.names, name)
        if m < 0 { return false }
    }
    return module_silent(c, m)
}

module_silent :: fn(c: *Checker, m: int) -> bool {
    return m >= 0 && (c.pbad[m] || c.pend[m] > 0)
}

// ---- the store and the file's arrays ---------------------------------------------------------------

// After a splice into the current file: the caches and the annotation
// arrays cover its new nodes.
grown :: fn(c: *Checker) {
    fl := &c.prog.files.items[c.file]
    c.nodes = vec.view(&fl.parsed.tree.nodes)
    c.toks = vec.view(&fl.lexed.toks)
    an := &c.ann.items[c.file]
    n := fl.parsed.tree.nodes.n
    if n > len(an.ty) {
        k := len(fl.parsed.tree.nodes.items)
        an.ty = regrow(c, an.ty, k)
        an.sym = regrow(c, an.sym, k)
        an.val = regrow(c, an.val, k)
    }
    c.a_ty = an.ty
    c.a_sym = an.sym
    c.a_val = an.val
}

regrow :: fn(c: *Checker, old: []u32, k: int) -> []u32 {
    nb := vec.make(u32, c.a, k)
    for i in 0..len(old) { nb[i] = old[i] }
    vec.free_slice(c.a, old)
    return nb
}

code_val :: fn(c: *Checker, h: u32) -> u32 { return new_val(c, Val.{ kind = .int_, ty = types.T_CODE, bits = cast(u64, h) }) }

// ---- quotes (code.quote.eval, code.quote.convert) ---------------------------------------------

quote :: fn(c: *Checker, n: u32, nd: ast.Node) -> Opnd {
    uq: vec.Vec(u32)
    defer vec.free(&uq, c.a)
    syn.unquotes(syn.file_tree(c.prog, c.file), n, c.a, &uq)
    ok_ := true
    i := 0
    while i < uq.n {
        if !unquote_operand(c, uq.items[i], cast(u8, uq.items[i + 1])) { ok_ = false }
        i += 2
    }
    if !ok_ { return err_opnd() }
    return value_opnd(types.T_CODE, 0)
}

// Checks the operand of unquote u in position pos (E0924).
unquote_operand :: fn(c: *Checker, u: u32, pos: u8) -> bool {
    e := node(c, u).a
    o := expr(c, e, 0)
    if o.mode == .err { return false }
    if o.mode == .type_ {
        if pos == syn.UP_OPERAND { return true }
        err_at(c, 924, e, "a type can be unquoted only in an expression or type position")
        return false
    }
    o = rvalue(c, o, e)
    if o.mode == .err { return false }
    t := o.ty
    if absorbing(c, t) { return true }
    switch pos {
    case syn.UP_SPLICE:
        if t == types.T_CODE || tkind(c, t) == .slice && elem_of(c, t) == types.T_CODE { return true }
        err_at(c, 924, e, msg_type(c, "a list splice needs a []code or a list code, not", t, ""))
    case syn.UP_NAME, syn.UP_STR:
        if t == types.T_CODE || t == T_STRING { return true }
        where := "name"
        if pos == syn.UP_STR { where = "string" }
        b := str.builder(c.ma)
        _ = str.append(&b, "an unquote in a ")
        _ = str.append(&b, where)
        _ = str.append(&b, " position needs a code or a string, not")
        err_at(c, 924, e, msg_type(c, str.finish(&b), t, ""))
    else:
        if t == types.T_CODE || t == T_STRING || t == T_TYPE || materialisable(c, t) { return true }
        err_at(c, 924, e, msg_type(c, "a value of type", t, " cannot be unquoted (it cannot be materialised)"))
    }
    return false
}

// Can values of type t be compile-time values in code (ct.materialise)?
materialisable :: fn(c: *Checker, t: u32) -> bool {
    return !has_refs(c, t) && !ct_only_type(c, t)
}

// ---- expansions ---------------------------------------------------------------------------------

// The code of invocation or #insert n (0 and false after an error).
evaluate :: fn(c: *Checker, n: u32, nd: ast.Node, stmt_pos: bool) -> (u32, bool) {
    if nd.kind == .insert { return insert_operand(c, n, nd) }
    return invoke(c, n, nd, stmt_pos)
}

// macro.insert.operand
insert_operand :: fn(c: *Checker, n: u32, nd: ast.Node) -> (u32, bool) {
    e := nd.a
    c.md.ct_ctx += 1
    o := expr(c, e, types.T_CODE)
    c.md.ct_ctx -= 1
    if o.mode == .err { return 0, false }
    if o.mode == .multi || o.mode == .value && o.flags & O_CALL != 0 && fn_detail(c, o.x) != 0 {
        // a call of a function with results (code, Error(D))
        ft := o.x
        if types.nresults(&c.tt, ft) == 2 && types.result(&c.tt, ft, 0) == types.T_CODE && types.result(&c.tt, ft, 1) == T_ERROR {
            q := CtQuery.{ kind = .macro_expr, file = c.file, node = e, ty = types.T_CODE }
            v, okv := ct_run(c, &q, first_tok(c, e), false)
            if !okv { return 0, false }
            return failed(c, v, n)
        }
    }
    if o.mode != .value && o.mode != .place || o.ty != types.T_CODE && !absorbing(c, o.ty) {
        err_at(c, 911, e, "the operand of #insert must be a code value or a call returning (code, Error(D))")
        return 0, false
    }
    if absorbing(c, o.ty) { return 0, false }
    if known(o.val) { return cast(u32, c.vals.items[o.val].bits), true }
    if ct_scan(c, e) == 2 {
        err_at(c, 486, e, "the operand of #insert must not refer to runtime values")
        return 0, false
    }
    v, okv := ct_eval_expr(c, e, types.T_CODE, first_tok(c, e))
    if !okv || v == V_DEFER { return 0, false }    // (V_DEFER: pending, generic.def.pending)
    return cast(u32, c.vals.items[v].bits), true
}

// The result of a compile-time evaluation with failure capture
// (macro.fail.report) for invocation or #insert n: the code, or E0921,
// whose message names the macro and the error: "@m failed: NAME (MSG):
// NOTE".
failed :: fn(c: *Checker, v: u32, n: u32) -> (u32, bool) {
    s := store(c)
    if !s.failed { return cast(u32, c.vals.items[v].bits), true }
    s.failed = false
    p := syn.position(s, s.fail_at)
    t := node(c, n).tok
    if p.file == c.file { t = p.tok }
    b := str.builder(c.ma)
    write_inv_name(c, c.file, n, &b)
    _ = str.append(&b, " failed: ")
    if s.fail_name != "" {
        _ = str.append(&b, s.fail_name)
        _ = str.append(&b, " (")
        _ = str.append(&b, s.fail_msg)
        _ = str.append(&b, ")")
    } else {
        _ = str.append(&b, s.fail_msg)
    }
    if s.fail_note != "" {
        _ = str.append(&b, ": ")
        _ = str.append(&b, s.fail_note)
    }
    nd0 := c.ds.list.n
    err(c, 921, t, str.finish(&b))
    if p.file >= 0 && p.file != c.file && c.ds.list.n > nd0 {
        // macro.loc.rule: a position in another file is not the location
        nb := str.builder(c.ma)
        _ = str.append(&nb, "  the failure's position is ")
        write_pos(c, p.file, p.tok, &nb)
        _ = str.append(&nb, "\n")
        n0 := c.ds.list.items[c.ds.list.n - 1].notes
        _ = str.append(&nb, n0)
        diag.set_notes(c.ds, str.finish(&nb))
    }
    return 0, false
}

// macro.call.*: the code of invocation n.
invoke :: fn(c: *Checker, n: u32, nd: ast.Node, stmt_pos: bool) -> (u32, bool) {
    c.md.ct_ctx += 1
    o := expr1(c, nd.a, 0)
    c.md.ct_ctx -= 1
    if o.mode == .err { return 0, false }
    last := callee_tok(c, nd.a)
    ft := o.ty
    fi := -1
    if o.mode == .value && o.flags & O_DIRECT != 0 { fi = cast(int, o.y) }
    ps := c.a_sym[nd.a]
    if ps != 0 && c.syms.items[ps].flags & S_LOCAL != 0 { fi = -1 }      // a local constant (macro.call.callee)
    dollar: vec.Vec(bool)
    defer vec.free(&dollar, c.a)
    if o.mode == .generic {
        // a generic macro: its instantiation for the `$` arguments
        nf, okg := generic_macro(c, n, nd, cast(int, o.x), &dollar)
        if !okg { return 0, false }
        fi = nf
        ft = c.fns.items[nf].ty
    }
    if absorbing(c, ft) { return 0, false }
    if fi < 0 || tkind(c, ft) != .func || !macro_results(c, ft) {
        err(c, 920, last, "a macro must be a module-scope function whose results are code or (code, Error(D))")
        return 0, false
    }
    np := types.nparams(&c.tt, ft)
    variadic := types.is_variadic(&c.tt, ft)
    fixed := np
    if variadic { fixed = np - 1 }
    na := ast.list_len(c.t, nd.b)
    total := na
    if nd.c != 0 { total += 1 }
    vals: vec.Vec(u32)
    defer vec.free(&vals, c.a)
    rest: vec.Vec(u32)
    defer vec.free(&rest, c.a)
    for i in 0..total {
        arg := nd.c
        if i < na { arg = ast.list_at(c.t, nd.b, i) }
        if i < na && node(c, arg).kind == .spread {
            err(c, 481, node(c, arg).tok, "a spread is not permitted in a macro invocation")
            return 0, false
        }
        if i >= fixed && !variadic {
            if i == na {
                err(c, 925, node(c, arg).tok, "the macro has no parameter for the trailing block")
            } else {
                err_at(c, 460, arg, "too many arguments")
            }
            return 0, false
        }
        if i < dollar.n && dollar.items[i] { continue }      // bound by generic_macro
        pt := types.T_CODE
        if i < fixed { pt = types.param(&c.tt, ft, i) } else { pt = elem_of(c, types.param(&c.tt, ft, np - 1)) }
        if pt == types.T_CODE {
            h := syn.view(store(c), c.file, arg)
            if i < fixed { vec.push(&vals, c.a, code_val(c, h)) } else { vec.push(&rest, c.a, h) }
            continue
        }
        if i == na {
            err(c, 925, node(c, arg).tok, "the parameter of a trailing block must have type code or ..code")
            return 0, false
        }
        if i >= fixed {
            err_at(c, 920, arg, "a variadic macro parameter must have type ..code")
            return 0, false
        }
        ao := expr_to(c, arg, pt)
        v, okv := ct_value(c, ao, arg, "a macro argument must be known at compile time")
        if !okv { return 0, false }
        vec.push(&vals, c.a, v)
    }
    if total < fixed {
        err(c, 461, last, "not enough arguments")
        return 0, false
    }
    if variadic { vec.push(&vals, c.a, code_list_val(c, types.param(&c.tt, ft, np - 1), vec.view(&rest))) }
    q := CtQuery.{ kind = .macro, file = c.file, node = n, fn_ = fi, args = vec.view(&vals), ty = types.T_CODE }
    v, okv := ct_run(c, &q, nd.tok, false)
    if !okv { return 0, false }
    return failed(c, v, n)
}

// The instantiation of generic macro gi for the `$` arguments of
// invocation n (generic.arg.comptime); dollar is set per parameter.
generic_macro :: fn(c: *Checker, n: u32, nd: ast.Node, gi: int, dollar: *vec.Vec(bool)) -> (int, bool) {
    gf := c.fns.items[gi]
    if gf.ty == 0 || gf.ty == T_ERR { return -1, false }
    g := gen_init(c, gi)
    defer gen_free(c, &g)
    gt := &c.prog.files.items[gf.file].parsed.tree
    fe := gt.nodes.items[gf.node]
    na := ast.list_len(c.t, nd.b)
    for i in 0..ast.list_len(gt, fe.a) {
        pn := gt.nodes.items[ast.list_at(gt, fe.a, i)]
        d := pn.flags & ast.DOLLAR != 0
        vec.push(dollar, c.a, d)
        if !d || i >= na { continue }
        c.md.ct_ctx += 1
        okd := dollar_arg(c, &g, pn, ast.list_at(c.t, nd.b, i))
        c.md.ct_ctx -= 1
        if !okd { return -1, false }
    }
    for i in 0..g.names.n {
        if g.vals.items[i] == V_DEFER { return -1, false }
        if g.vals.items[i] == 0 {
            err(c, 806, nd.tok, msg_name(c, "the generic name", g.names.items[i], " of the macro must be bound by a $ argument"))
            return -1, false
        }
    }
    ii := instantiate(c, gi, &g, n)
    if ii == 0 { return -1, false }
    return c.insts.items[ii].fn_, true
}

// The value of a `..code` parameter: an array of the codes (lowering makes
// the slice).
code_list_val :: fn(c: *Checker, st: u32, hs: []u32) -> u32 {
    at := types.array(&c.tt, types.T_CODE, cast(i64, len(hs)))
    elems := vec.make(u32, c.a, len(hs) + 1)
    defer vec.free_slice(c.a, elems)
    for i in 0..len(hs) { elems[i] = code_val(c, hs[i]) }
    return mk_agg(c, at, elems[..len(hs)])
}

// Are the results of function type ft code or (code, Error(D))?
macro_results :: fn(c: *Checker, ft: u32) -> bool {
    nr := types.nresults(&c.tt, ft)
    if nr == 0 || types.result(&c.tt, ft, 0) != types.T_CODE { return false }
    return nr == 1 || nr == 2 && types.result(&c.tt, ft, 1) == T_ERROR
}

// The last name of an invocation path.
callee_tok :: fn(c: *Checker, p: u32) -> u32 {
    nd := node(c, p)
    return nd.tok
}

// The first name of an invocation path (macro.hyg.nested).
path_first :: fn(c: *Checker, p: u32) -> u32 {
    q := p
    while node(c, q).kind == .select { q = node(c, q).a }
    return node(c, q).tok
}

// The positions of an invocation (macro.splice.category).
P_EXPR :: 0
P_STMT :: 1
P_DECL :: 2

// Evaluates invocation n (in the current file) in position pos and
// splices the result into the file: the spliced node or list (0: absent),
// the first new node of the file, or false after an error.
splice :: fn(c: *Checker, n: u32, pos: int) -> (syn.Spliced, Exp, bool) {
    nd := node(c, n)
    at := nd.tok
    if depth_of(c, n) + 1 > MAX_DEPTH {
        err(c, 990, at, "the macro expansions are nested too deeply")   // limit.macro.depth
        return syn.Spliced.{}, Exp.{}, false
    }
    h, ok_ := evaluate(c, n, nd, pos == P_STMT)
    if !ok_ { return syn.Spliced.{}, Exp.{}, false }
    s := store(c)
    if syn.size(s, h, MAX_NODES) > MAX_NODES {
        err(c, 991, at, "the expansion's result is too large")   // limit.macro.nodes
        return syn.Spliced.{}, Exp.{}, false
    }
    if !suits(c, h, pos) {
        switch pos {
        case P_STMT: err(c, 922, at, "the expansion in statement position must be absent, an expression, a statement or a list of statements")
        case P_DECL: err(c, 922, at, "the expansion at module scope must be absent, a declaration or a list of declarations")
        else: err(c, 922, at, "the expansion in an expression position must be an expression")
        }
        return syn.Spliced.{}, Exp.{}, false
    }
    callee: u32 = 0
    if nd.kind == .macro_call { callee = path_first(c, nd.a) }
    // the expansion's record (exp_add completes it)
    x := Exp.{ file = c.file, node = n, tok = at, inst = cur_inst(c), lo = cast(u32, c.t.nodes.n), tlo = cast(u32, c.prog.files.items[c.file].lexed.toks.n),
        parent = exp_of_node(c, c.file, n), depth = depth_of(c, n) + 1 }
    sp := syn.splice(s, h, c.file, at, callee)
    grown(c)
    x.thi = cast(u32, c.prog.files.items[c.file].lexed.toks.n)
    return sp, x, true
}

// Expands invocation n (in the current file) and splices the result:
// the root of the spliced code (0: absent), or false after an error.
expand :: fn(c: *Checker, n: u32, stmt_pos: bool) -> (u32, bool) {
    inst := cur_inst(c)
    i := exp_find(c, c.file, n, inst)
    if i >= 0 { return c.exps.items[i].root, true }
    at := node(c, n).tok
    pos := P_EXPR
    if stmt_pos { pos = P_STMT }
    sp, x, ok_ := splice(c, n, pos)
    if !ok_ {
        // a pending invocation of a definition check is not expanded: the
        // reads of its operands count (stmt.error.unread_var)
        if dc_active(c) { skip_reads(c, first_node(c, n) - 1, n) }
        return 0, false
    }
    root := sp.root
    if sp.list {
        // a list of statements: their own statements, without a scope
        root = ast.add(c.t, c.a, ast.Node.{ kind = .block, flags = ast.NOSCOPE, tok = at, a = sp.root })
        grown(c)
    } else if stmt_pos && root != 0 && syn.kind_category(node(c, root).kind) == .expr {
        root = ast.add(c.t, c.a, ast.Node.{ kind = .expr_stmt, tok = first_tok(c, root), a = root })
        grown(c)
    }
    x.root = root
    x.hi = cast(u32, c.t.nodes.n)
    exp_add(c, x)
    return root, true
}

// macro.splice.category
suits :: fn(c: *Checker, h: u32, pos: int) -> bool {
    s := store(c)
    k := syn.category(s, h)
    if pos == P_EXPR { return k == .expr }
    if pos == P_DECL {
        if k == .absent || top_item(s, h) { return true }
        if k != .list { return false }
        for i in 0..syn.count(s, h) {
            if !top_item(s, syn.at(s, h, i)) { return false }
        }
        return true
    }
    switch k {
    case .absent, .expr, .stmt: return true
    case .decl: return syn.kind_of(s, h) == .const_decl
    case .list:
        for i in 0..syn.count(s, h) {
            x := syn.at(s, h, i)
            xk := syn.category(s, x)
            if xk != .stmt && !(xk == .decl && syn.kind_of(s, x) == .const_decl) { return false }
        }
        return true
    else: return false
    }
}

// Can code h be a module-scope item: a declaration, an invocation or an
// #insert (in a quote list, an expression statement of one)?
top_item :: fn(s: *syn.Store, h: u32) -> bool {
    k := syn.kind_of(s, h)
    if k == .expr_stmt { k = syn.stmt_expr_kind(s, h) }
    return k == .const_decl || k == .test_decl || k == .macro_call || k == .insert
}

// An invocation or #insert in an expression position.
expand_expr :: fn(c: *Checker, n: u32, expected: u32) -> Opnd {
    root, ok_ := expand(c, n, false)
    if !ok_ { return err_opnd() }
    x_push(c, root)
    o := expr1(c, root, expected)
    c.xstack.n -= 1
    return o
}

// An invocation or #insert in statement position; returns whether it
// terminates.
expand_stmt :: fn(c: *Checker, n: u32) -> bool {
    root, ok_ := expand(c, n, true)
    if !ok_ || root == 0 { return false }
    x_push(c, root)
    defer { c.xstack.n -= 1 }
    nd := node(c, root)
    if nd.kind == .expr_stmt && !simple_call(c, nd.a) {
        // stmt.expr.call, located by macro.loc.rule
        err_at(c, 210, nd.a, "an expression spliced as a statement must be a call")
        return false
    }
    return stmt(c, root)
}

// ---- notes: where spliced code came from (diag notes, human format) -------------------------------

// An expansion whose code is being checked in a unit.
XNow :: struct {
    exp:  int
    unit: int
}

x_push :: fn(c: *Checker, root: u32) {
    vec.push(&c.xstack, c.a, XNow.{ exp = exp_of_node(c, c.file, root), unit = c.unit })
}

// The expansion whose code the checker is in, for a diagnostic at a token
// of program text (a macro argument): the innermost expansion checked in
// this unit, else the one that spliced the unit's declaration or body
// (-1: none).
exp_now :: fn(c: *Checker) -> int {
    if c.xstack.n > 0 && c.xstack.items[c.xstack.n - 1].unit == c.unit { return c.xstack.items[c.xstack.n - 1].exp }
    u := c.units.items[c.unit]
    if u.node == 0 || u.file < 0 { return -1 }
    return exp_of_node(c, u.file, u.node)
}

// The notes of a trap at token t of file f, in construct n
// (trap.report.expansion): as for a diagnostic ("" outside expansions).
pub tok_notes :: fn(c: *Checker, f: int, t: u32, n: u32) -> string {
    b := str.builder(c.ma)
    e := -1
    if c.prog.files.items[f].lexed.toks.items[t].flags & lex.SYNTH != 0 {
        write_origin(c, f, t, &b)
        e = exp_of_tok(c, f, t)
    } else if n != 0 {
        e = exp_of_node(c, f, n)
    }
    write_chain(c, e, "  in the expansion of ", "\n", &b)
    return str.finish(&b)
}

// "  written by the quote at Q:L:C" for synthetic token t of file f, if
// its origin is known.
write_origin :: fn(c: *Checker, f: int, t: u32, b: *str.Builder) {
    o := syn.origin(store(c), f, t)
    if o.file1 == 0 { return }
    if o.quote { _ = str.append(b, "  written by the quote at ") } else { _ = str.append(b, "  written at ") }
    write_pos(c, o.file1 - 1, o.tok, b)
    _ = str.append(b, "\n")
}

// The notes of a diagnostic at token t of file f: where the construct was
// written (a quote's position), and the chain of the invocations whose
// expansions contain it, innermost first ("" if it is not spliced code).
pub exp_notes :: fn(c: *Checker, f: int, t: u32) -> string {
    e := -1
    b := str.builder(c.ma)
    if c.prog.files.items[f].lexed.toks.items[t].flags & lex.SYNTH != 0 {
        e = exp_of_tok(c, f, t)
        write_origin(c, f, t, &b)
    } else {
        e = exp_now(c)
    }
    write_chain(c, e, "  in the expansion of ", "\n", &b)
    if c.opt.explain && e >= 0 { explain(c, e, t, &b) }
    if c.waits.n > 0 && c.ds.list.items[c.ds.list.n - 1].code == 907 { cycle_notes(c, &b) }
    return str.finish(&b)
}

// --explain-expansion: writes the code of expansion e in canonical text,
// an item per line, with carets under the construct at token t.
explain :: fn(c: *Checker, e: int, t: u32, b: *str.Builder) {
    x := c.exps.items[e]
    tr := syn.file_tree(c.prog, x.file)
    // the outermost expression that begins at t (else any construct)
    mark: u32 = 0
    for n in x.lo..x.hi {
        if ast.first_token(tr.t, n) != t { continue }
        if mark == 0 || syn.kind_category(tr.t.nodes.items[n].kind) == .expr { mark = n }
    }
    _ = str.append(b, "  the code of the expansion of ")
    write_exp(c, e, b)
    _ = str.append(b, ":\n")
    write_exp_code(c, e, 4, mark, b)
}

// Writes the code of expansion e in canonical text, an item per line (or
// "(nothing)") indented by pad spaces; with carets under node mark (0:
// none) on the line after it.
pub write_exp_code :: fn(c: *Checker, e: int, pad: int, mark: u32, b: *str.Builder) {
    x := c.exps.items[e]
    tr := syn.file_tree(c.prog, x.file)
    if x.root == 0 {
        for _ in 0..pad { _ = str.append(b, " ") }
        _ = str.append(b, "(nothing)\n")
    } else if x.list {
        for it in ast.list_items(tr.t, x.root) { write_code_item(c, tr, it, pad, mark, b) }
    } else {
        write_code_item(c, tr, x.root, pad, mark, b)
    }
}

write_code_item :: fn(c: *Checker, tr: syn.Tr, n: u32, pad: int, mark: u32, b: *str.Builder) {
    lb := str.builder(c.ma)
    lo, hi := syn.write_node_as(c.ma, c.names, &c.tt, tr, n, &lb, renamer(c), mark)
    for _ in 0..pad { _ = str.append(b, " ") }
    _ = str.append(b, str.finish(&lb))
    _ = str.append(b, "\n")
    if lo < 0 { return }
    for _ in 0..pad + lo { _ = str.append(b, " ") }
    for _ in lo..hi { _ = str.append(b, "^") }
    _ = str.append(b, "\n")
}

// The names of canonical text, a hidden declaration's as NAME@K.
pub renamer :: fn(c: *Checker) -> syn.Rename { return syn.Rename.{ ctx = to_any(c), f = rename_hidden } }

rename_hidden :: fn(ctx: any, name: u32) -> string { return hidden_name(from_any(Checker, ctx), name) }

// Writes, for expansion e and each enclosing one, PRE @m at PATH:L:C SUF.
pub write_chain :: fn(c: *Checker, e: int, pre: string, suf: string, b: *str.Builder) {
    i := e
    while i >= 0 {
        _ = str.append(b, pre)
        write_exp(c, i, b)
        _ = str.append(b, suf)
        i = c.exps.items[i].parent
    }
}

// Writes "@m at PATH:L:C" for expansion e: the position where its
// invocation was written (in a quote, for a nested one).
pub write_exp :: fn(c: *Checker, e: int, b: *str.Builder) {
    x := c.exps.items[e]
    write_inv_name(c, x.file, x.node, b)
    _ = str.append(b, " at ")
    write_exp_pos(c, x, b)
}

pub write_exp_pos :: fn(c: *Checker, x: Exp, b: *str.Builder) {
    o := syn.origin(store(c), x.file, x.tok)
    if o.file1 > 0 { write_pos(c, o.file1 - 1, o.tok, b) } else { write_pos(c, x.file, x.tok, b) }
}

// Writes "PATH:LINE:COL" of token t of file f.
pub write_pos :: fn(c: *Checker, f: int, t: u32, b: *str.Builder) {
    fl := &c.prog.files.items[f]
    source.write_pos(b, &fl.src, c.a, cast(int, fl.lexed.toks.items[t].pos))
}

// Writes the name of invocation n of file f: `@P` (its path) or `#insert`.
pub write_inv_name :: fn(c: *Checker, f: int, n: u32, b: *str.Builder) {
    t := &c.prog.files.items[f].parsed.tree
    x := t.nodes.items[n]
    if x.kind != .macro_call {
        _ = str.append(b, "#insert")
        return
    }
    _ = str.append(b, "@")
    write_path(c, f, x.a, b)
}

write_path :: fn(c: *Checker, f: int, p: u32, b: *str.Builder) {
    fl := &c.prog.files.items[f]
    x := fl.parsed.tree.nodes.items[p]
    if x.kind == .select {
        write_path(c, f, x.a, b)
        _ = str.append(b, ".")
    }
    _ = str.append(b, name_str(c, intern.base(c.names, fl.lexed.toks.items[x.tok].aux)))
}

// syn.simple.shape: an expression statement is a call (or an invocation,
// #insert).
simple_call :: fn(c: *Checker, e: u32) -> bool {
    k := node(c, e).kind
    return k == .call || k == .macro_call || k == .insert
}

// ---- module-scope invocations (macro.phase.module) ---------------------------------------------

// Expands module-scope invocation symbol s (being resolved: its file and
// unit are current).  The declarations of the result follow the
// invocation in the file's list, in order, and are declared as units of
// their own, located at the invocation.
expand_decl :: fn(c: *Checker, s: u32) {
    sy := c.syms.items[s]
    n := sy.node
    m := sy.module
    sp, x, ok_ := splice(c, n, P_DECL)
    c.pend[m] -= 1
    c.npend -= 1
    if !ok_ {
        c.pbad[m] = true
        c.syms.items[s].flags |= S_ERR
        return
    }
    // the items follow the invocation in the file (walk_items, file_items)
    ilo := c.items.n
    if sp.list {
        for it in ast.list_items(c.t, sp.root) { vec.push(&c.items, c.a, it) }
    } else if sp.root != 0 {
        vec.push(&c.items, c.a, sp.root)
    }
    for j in ilo..c.items.n {
        // an invocation written as a statement of a quote list
        if node(c, c.items.items[j]).kind == .expr_stmt { c.items.items[j] = node(c, c.items.items[j]).a }
    }
    ihi := c.items.n
    x.root = sp.root
    x.list = sp.list
    x.hi = cast(u32, c.t.nodes.n)
    x.ilo = ilo
    x.ihi = ihi
    exp_add(c, x)
    fi := c.file
    at := tok_pos(c, sy.tok)
    j := 0
    for ii in ilo..ihi {
        d := c.items.items[ii]
        nd := node(c, d)
        switch nd.kind {
        case .const_decl:
            declare_generated(c, fi, m, d, nd, s)
        case .test_decl:
            if test_selected(c, m) { test_header(c, declare_test(c, fi, m, d, nd, at)) }
        case .macro_call, .insert:
            // a nested invocation: K.J (macro.hyg.hidden)
            j += 1
            b := str.builder(c.ma)
            _ = str.append(&b, c.kpaths.items[cast(int, sy.aux) - 1])
            _ = str.append(&b, ".")
            _ = str.append_int(&b, cast(i64, j))
            declare_invocation(c, fi, m, d, nd, str.finish(&b))
        else:
        }
        set_file(c, fi)
        c.unit = sy.unit
    }
}

// Declares generated constant d of module m (decl.unique.module,
// macro.hyg.hidden), spliced by the expansion of invocation symbol xs.
declare_generated :: fn(c: *Checker, fi: int, m: int, d: u32, nd: ast.Node, xs: u32) {
    inv := c.syms.items[xs].tok
    name := tok_name(c, nd.tok)
    u := new_unit(c, fi)
    flags: u16 = 0
    if nd.flags & ast.PUB != 0 { flags |= S_PUB }
    c.units.items[u].node = d
    s := new_sym(c, Sym.{ kind = .const_, name = name, file = fi, node = d, tok = nd.tok, module = m, unit = u, flags = flags })
    c.ann.items[fi].sym[d] = s
    if name == c.n_blank { return }
    c.unit = u
    if intern.is_alias(c.names, name) {
        // a hidden declaration: its name has quote or fresh context
        if nd.flags & ast.PUB != 0 {
            err(c, 923, inv, msg_name(c, "the hidden declaration", name, " (its name comes from a quote or ast.fresh) cannot be pub"))
            c.syms.items[s].flags |= S_ERR
        }
        syn.map_put(&c.hidden, c.a, cast(u64, s), xs)
        syn.map_put(&c.hidden_names, c.a, cast(u64, name), s)
    }
    prev := scope_find(c, m, name)
    if prev == 0 {
        if scope_find(c, -1, name) != 0 {
            err(c, 303, nd.tok, msg_name(c, "", name, " is a predeclared name"))
            c.syms.items[s].flags |= S_ERR
        }
        scope_add(c, s)
        return
    }
    // E0302 at the later of the two in (display path, location) order
    p := c.syms.items[prev]
    pf := c.prog.files.items[p.file]
    later := p.file != fi && str.compare(pf.src.display, c.prog.files.items[fi].src.display) > 0 ||
        p.file == fi && cast(int, pf.lexed.toks.items[p.tok].pos) > tok_pos(c, inv)
    if !later {
        err(c, 302, nd.tok, msg_name(c, "", name, " is already declared in this module"))
        c.syms.items[s].flags |= S_ERR
        return
    }
    sv := save(c)
    set_file(c, p.file)
    c.unit = p.unit
    err(c, 302, p.tok, msg_name(c, "", name, " is already declared in this module"))
    restore(c, sv)
    c.syms.items[prev].flags |= S_ERR
    scope_replace(c, prev, s)
}

// The K of hidden declaration s (macro.hyg.hidden), "" if it is not one.
pub hidden_k :: fn(c: *Checker, s: u32) -> string {
    xs := syn.map_get(&c.hidden, cast(u64, s))
    if xs == 0 { return "" }
    return c.kpaths.items[cast(int, c.syms.items[xs].aux) - 1]
}

// The K of module-scope expansion e (macro.hyg.hidden), else "".
pub exp_k :: fn(c: *Checker, e: int) -> string {
    x := c.exps.items[e]
    s := c.ann.items[x.file].sym[x.node]
    if s == 0 || c.syms.items[s].kind != .expand { return "" }
    return c.kpaths.items[cast(int, c.syms.items[s].aux) - 1]
}

// The display name of function f.
pub fn_name :: fn(c: *Checker, f: int) -> string { return fn_display(c, f) }

// NAME@K if name is the name of a hidden declaration, else "".
pub hidden_name :: fn(c: *Checker, name: u32) -> string {
    s := syn.map_get(&c.hidden_names, cast(u64, name))
    if s == 0 { return "" }
    return sym_display(c, s)
}

// The name of module-scope symbol s for display and canonical names:
// NAME@K for a hidden declaration.
pub sym_display :: fn(c: *Checker, s: u32) -> string {
    sy := c.syms.items[s]
    nm := name_str(c, sy.name)
    if !intern.is_alias(c.names, sy.name) || sy.flags & S_LOCAL != 0 { return nm }
    k := hidden_k(c, s)
    if k == "" { return nm }
    b := str.builder(c.ma)
    _ = str.append(&b, nm)
    _ = str.append(&b, "@")
    _ = str.append(&b, k)
    return str.finish(&b)
}

// E0907 for a cycle (from c.resolving[start]) through a module-scope
// invocation (macro.phase.cycle), at its first invocation in
// (display path, position) order; true if there is one.
expand_cycle :: fn(c: *Checker, start: int) -> bool {
    best: u32 = 0
    for i in start..c.resolving.n {
        x := c.resolving.items[i]
        if c.syms.items[x].kind != .expand { continue }
        if best == 0 || before(c, x, best) { best = x }
    }
    if best == 0 { return false }
    for i in start..c.resolving.n { c.syms.items[c.resolving.items[i]].flags |= S_ERR }
    for e in 0..c.evals.n {
        if c.evals.items[e].rdepth > start { c.evals.items[e].failed = true }
    }
    b := c.syms.items[best]
    sv := save(c)
    set_file(c, b.file)
    c.unit = b.unit
    err(c, 907, b.tok, "the expansion needs a declaration that depends on it, or a name that only an expansion not yet done can declare")
    restore(c, sv)
    return true
}

// ---- tags (decl.tag.value) and declarations (ast.decl_of) ----------------------------------------

// Evaluates the tags of list l, of the item `which`/idx of key (a
// declaration's symbol for which 0; the nominal type for a field, member
// or variant, 1 … 3; the file for a case clause, 4, with idx its node).
eval_tags :: fn(c: *Checker, l: u32, key: u32, which: u8, idx: int) {
    for i in 0..ast.list_len(c.t, l) {
        e := ast.list_at(c.t, l, i)
        c.md.ct_ctx += 1
        o := expr(c, e, 0)
        c.md.ct_ctx -= 1
        if o.mode == .err { continue }
        if o.mode == .type_ {
            err_at(c, 912, e, "a tag's value cannot be a type (it is compile-time-only)")
            continue
        }
        o = rvalue(c, o, e)
        if o.mode == .err || absorbing(c, o.ty) { continue }
        if !materialisable(c, o.ty) {
            err_at(c, 912, e, msg_type(c, "a tag's value must be materialisable and not compile-time-only, not of type", o.ty, ""))
            continue
        }
        v, okv := ct_value(c, o, e, "a tag's value must be known at compile time")
        if !okv || v <= V_DEFER { continue }
        tag_add(c, Tag.{ ty = key, which = which, idx = idx, val = v })
    }
}

// The tags of the case clauses of switch statement nd (decl.tag.value: in
// the unit of the enclosing body, in the scope of the switch), once per
// clause (a generic's body is checked per instantiation).
pub clause_tags :: fn(c: *Checker, nd: ast.Node) {
    for cl in ast.list_items(c.t, nd.b) {
        tl := node(c, cl).c
        if node(c, cl).kind != .case_clause || tl == 0 { continue }
        if syn.map_get(&c.tag_first, tag_key(cast(u32, c.file), 4, cast(int, cl))) != 0 || dc_list_pending(c, tl) { continue }
        eval_tags(c, tl, cast(u32, c.file), 4, cast(int, cl))
    }
}

// The declaring symbol of nominal type t: its constant's, or for a type
// made by a type function, the type function's (0: none).
decl_sym :: fn(c: *Checker, t: u32) -> u32 {
    if t == 0 || absorbing(c, t) { return 0 }
    s := types.get(&c.tt, t).decl
    if s != 0 { return s }
    if cast(int, t) < c.type_inst.n {
        ii := c.type_inst.items[cast(int, t)]
        if ii != 0 { return c.fns.items[c.insts.items[cast(int, ii)].gen].sym }
    }
    return 0
}

// ast.decl_of(t): the file and the const_decl node (0: none).
pub decl_of :: fn(c: *Checker, t: u32) -> (int, u32) {
    s := decl_sym(c, t)
    if s == 0 || c.syms.items[s].file < 0 { return -1, 0 }
    return c.syms.items[s].file, c.syms.items[s].node
}

// The number of fields (which 1), members (2) or variants (3) of t, -1
// if t has none of that kind.
pub item_count :: fn(c: *Checker, t: u32, which: int) -> int {
    if t == 0 || absorbing(c, t) { return -1 }
    k := tkind(c, t)
    if which == 1 && k == .struct_t || which == 2 && k == .enum_t || which == 3 && k == .union_t { return types.count(&c.tt, t) }
    return -1
}

// The value of the first tag of the item (decl.tag.inert) whose value has
// type tt, or 0; false if the declaration's tags are being evaluated
// (decl.tag.value).
pub tag_value :: fn(c: *Checker, t: u32, which: int, i: int, tt: u32) -> (u32, bool) {
    key := t
    if which == 0 {
        key = decl_sym(c, t)
        if key != 0 && c.syms.items[key].flags & S_TAGS != 0 { return 0, false }
    }
    if key == 0 { return 0, true }
    return tag_find(c, key, cast(u8, which), i, tt), true
}

// The key of the tags of item which/idx of key (Tag.ty) in c.tag_first.
tag_key :: fn(key: u32, which: u8, idx: int) -> u64 {
    return cast(u64, key) << 32 | cast(u64, which) << 28 | cast(u64, idx) & 0xFFF_FFFF
}

tag_add :: fn(c: *Checker, x: Tag) {
    vec.push(&c.tags, c.a, x)
    k := tag_key(x.ty, x.which, x.idx)
    j := syn.map_get(&c.tag_first, k)
    if j == 0 {
        syn.map_put(&c.tag_first, c.a, k, cast(u32, c.tags.n))
        return
    }
    while c.tags.items[cast(int, j) - 1].next != 0 { j = c.tags.items[cast(int, j) - 1].next }
    c.tags.items[cast(int, j) - 1].next = cast(u32, c.tags.n)
}

// The value of the first tag of item which/idx of key whose value has
// type tt, or 0.
pub tag_find :: fn(c: *Checker, key: u32, which: u8, idx: int, tt: u32) -> u32 {
    j := syn.map_get(&c.tag_first, tag_key(key, which, idx))
    while j != 0 {
        x := c.tags.items[cast(int, j) - 1]
        if x.ty == key && x.which == which && x.idx == idx && c.vals.items[x.val].ty == tt { return x.val }
        j = x.next
    }
    return 0
}

// ---- compile-time evaluations, for observers (w1 --trace-ct, w1 expand) -------------------------

// Writes what evaluation q is: "@m F:L:C", "#insert F:L:C", "call f F:L:C"
// or "expr F:L:C" (a #run, a constant, an array length, a clause...).
pub write_ct_query :: fn(c: *Checker, q: *CtQuery, b: *str.Builder) {
    switch q.kind {
    case .macro: write_inv_name(c, q.file, q.node, b)
    case .macro_expr: _ = str.append(b, "#insert")
    case .call:
        _ = str.append(b, "call ")
        _ = str.append(b, fn_display(c, q.fn_))
    else:
        _ = str.append(b, "expr")
    }
    _ = str.append(b, " ")
    write_pos(c, q.at_file, q.at, b)
}
