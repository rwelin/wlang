// check/lint.w: lints (spec §24.8): the `#lint` items and `--lint-add`,
// the lint runs after checking, and the queries of std/lint's view
// (§18.11) over the checker's annotations.
//
// A `#lint e` item is a unit of the declaration phase whose operand is a
// comptime-known `lint.Lint`.  If the program checked without errors and
// --lint is not off, every distinct (module, lint) pair is one compile-time
// evaluation of std/lint's `run_lint(l, module)`, which builds the view
// and calls the lint; the std/lint functions that the compiler implements
// (supplied.w) are answered here from the annotations, which stay in
// place after checking.  A program without `#lint` items runs nothing of
// this.

// --lint (build.driver.flags).
pub LintMode :: enum u8 { on; off; deny }

// An enabled lint: the `#lint` item `node` of `file` (module, unit) and
// its value.
LintUse :: struct {
    file:   int
    node:   u32
    module: int
    unit:   int
    val:    u32
}

// The lint run in progress: whether its reports are errors and where a
// report without a position is located (the `#lint` operand).
LintRun :: struct {
    deny: bool
    file: int
    tok:  u32
    trace: bool         // --lint-trace names this lint (lint_trace)
}

// A `#lint` item of module m: a unit (resolved with the declarations).
declare_lint :: fn(c: *Checker, fi: int, m: int, d: u32, nd: ast.Node) {
    u := new_unit(c, fi)
    s := new_sym(c, Sym.{ kind = .lint_, file = fi, node = d, tok = nd.tok, module = m, unit = u })
    c.ann.items[fi].sym[d] = s
}

// lint.enable: checks the operand of `#lint` item symbol s (its file and
// unit are current) and records the lint.
check_lint :: fn(c: *Checker, s: u32) {
    sy := c.syms.items[s]
    e := node(c, sy.node).a
    lt := lint_type(c)
    c.md.ct_ctx += 1
    o := expr(c, e, lt)
    c.md.ct_ctx -= 1
    if o.mode == .err { return }
    o = rvalue(c, o, e)
    if o.mode == .err || absorbing(c, o.ty) { return }
    added := c.file == c.prog.lint_add
    if lt == 0 || o.ty != lt {
        what := "the operand of #lint must be a lint.Lint, not"
        if added { what = "the value of --lint-add must be a lint.Lint, not" }
        err_at(c, 450, e, msg_type(c, what, o.ty, ""))
        return
    }
    what := "the operand of #lint must be known at compile time"
    if added { what = "the value of --lint-add must be known at compile time" }
    v, okv := ct_value(c, o, e, what)
    if !okv || v <= V_DEFER { return }
    if c.file != c.prog.lint_add {
        vec.push(&c.lints, c.a, LintUse.{ file = c.file, node = sy.node, module = sy.module, unit = c.unit, val = v })
        return
    }
    // lint.add: --lint-add=EXPR enables the lint for every module of the
    // project package (mod.package), in module order
    for m in 0..c.prog.modules.n {
        if c.prog.modules.items[m].std || load.in_runtime(c.prog, m) { continue }
        vec.push(&c.lints, c.a, LintUse.{ file = c.file, node = sy.node, module = m, unit = c.unit, val = v })
    }
}

// lint.add.scope: in the expression of --lint-add, a name N that neither
// the root module nor the universe declares denotes the module std/N if
// the loader found it (load.lint_add_modules); a module symbol made for
// the name token t (0: none).
lint_add_module :: fn(c: *Checker, name: u32, t: u32) -> u32 {
    nm := name_str(c, name)
    for m in 0..c.prog.modules.n {
        p := c.prog.modules.items[m].path
        rt := c.prog.rt_first >= 0 && m >= c.prog.rt_first && (c.prog.lint_first < 0 || m < c.prog.lint_first)
        if len(p) == len(nm) + 4 && p[..4] == "std/" && p[4..] == nm && !rt {
            return new_sym(c, Sym.{ kind = .module_, state = 2, name = name, file = c.file, tok = t, module = c.module,
                unit = c.unit, aux = cast(u32, m) })
        }
    }
    return 0
}

// The symbol named name of module std/lint (0: not loaded or none).
lint_sym :: fn(c: *Checker, name: string) -> u32 {
    for m in 0..c.prog.modules.n {
        if c.prog.modules.items[m].path != "std/lint" { continue }
        s := scope_find(c, m, intern.intern_string(c.names, name))
        if s != 0 { resolve(c, s) }
        return s
    }
    return 0
}

// The type std/lint.Lint (0: std/lint is not loaded).
lint_type :: fn(c: *Checker) -> u32 {
    s := lint_sym(c, "Lint")
    if s == 0 { return 0 }
    v := c.syms.items[s].val
    if v <= V_DEFER || c.vals.items[v].kind != .type_ { return 0 }
    return cast(u32, c.vals.items[v].bits)
}

// lint.when: the lint runs, after a program checked without errors.
run_lints :: fn(c: *Checker) {
    if c.lints.n == 0 || c.opt.lint == .off || diag.count(c.ds) > 0 { return }
    ds := lint_sym(c, "run_lint")
    if ds == 0 { return }
    dv := c.syms.items[ds].val
    if dv <= V_DEFER || c.vals.items[dv].kind != .fn_ { return }
    driver := cast(int, c.vals.items[dv].bits)
    for i in 0..c.lints.n {
        u := c.lints.items[i]
        if lint_seen(c, i) { continue }
        sv := enter(c, u.file, u.unit, u.module)
        c.module = u.module
        lv := c.vals.items[u.val]
        deny := c.opt.lint == .deny || lv.kind == .agg && lv.b > 1 && c.vals.items[c.velems.items[cast(int, lv.a) + 1]].bits != 0
        at := first_tok(c, node(c, u.node).a)
        c.lrun = LintRun.{ deny = deny, file = u.file, tok = at, trace = traced(c, node(c, u.node).a) }
        if c.lrun.trace {
            b := str.builder(c.ma)
            _ = str.append(&b, "lint: run #lint ")
            write_lint_operand(c, node(c, u.node).a, &b)
            _ = str.append(&b, " (")
            write_pos(c, u.file, node(c, u.node).tok, &b)
            _ = str.append(&b, ") on module ")
            _ = str.append(&b, c.prog.modules.items[u.module].path)
            _ = str.append(&b, "\n")
            trace_out(c, str.finish(&b))
        }
        args := [2]u32.{ u.val, new_val(c, Val.{ kind = .int_, ty = T_INT, bits = cast(u64, u.module) }) }
        _, _ = ct_call(c, driver, args[..], types.T_CODE, at, false)
        restore(c, sv)
    }
}

// Is lint i enabled earlier in the same module with the same value (it
// runs once, lint.enable)?
lint_seen :: fn(c: *Checker, i: int) -> bool {
    u := c.lints.items[i]
    t := ct_text(c, u.val)
    for j in 0..i {
        p := c.lints.items[j]
        if p.module == u.module && ct_text(c, p.val) == t { return true }
    }
    return false
}

// ---- the view (std/lint) ----------------------------------------------------------------------

// The items of module m (lint.decls): the declarations, tests,
// invocations and `#insert`s written in its files, in file order (spliced
// declarations are reached through lint.expansion); (file, node) pairs.
lint_module_items :: fn(c: *Checker, m: int) {
    if c.litems_m == m { return }
    c.litems_m = m
    c.litems.n = 0
    md := c.prog.modules.items[m]
    for fi in md.first..md.first + md.count {
        t := &c.prog.files.items[fi].parsed.tree
        for d in ast.list_items(t, t.nodes.items[t.root].a) {
            if d >= c.orig_nodes[fi] { continue }
            switch t.nodes.items[d].kind {
            case .const_decl, .test_decl, .macro_call, .insert:
                vec.push(&c.litems, c.a, cast(u32, fi))
                vec.push(&c.litems, c.a, d)
            else:
            }
        }
    }
}

pub lint_items :: fn(c: *Checker, m: int) -> int {
    if m < 0 || m >= c.prog.modules.n { return 0 }
    lint_module_items(c, m)
    return c.litems.n / 2
}

pub lint_item :: fn(c: *Checker, m: int, i: int) -> u32 {
    if lint_items(c, m) <= i || i < 0 { return 0 }
    return syn.view(store(c), cast(int, c.litems.items[2 * i]), c.litems.items[2 * i + 1])
}

// The (file, node) of code h if it is a node of program text (file -1:
// not one).
view_of :: fn(c: *Checker, h: u32) -> (int, u32) {
    if h == 0 { return -1, 0 }
    e := syn.ent(store(c), h)
    if e.list || e.tree < 0 || cast(int, e.idx) >= len(c.ann.items[e.tree].ty) { return -1, 0 }
    return e.tree, e.idx
}

fnode :: fn(c: *Checker, f: int, n: u32) -> ast.Node { return c.prog.files.items[f].parsed.tree.nodes.items[n] }

// lint.expansion: the spliced result of invocation (or #insert) h.
pub lint_expansion :: fn(c: *Checker, h: u32) -> u32 {
    f, n := view_of(c, h)
    if f < 0 { return 0 }
    i := exp_find(c, f, n, 0)
    if i < 0 { return 0 }
    x := c.exps.items[i]
    if x.root == 0 { return 0 }
    if x.list { return syn.view_list(store(c), f, x.root) }
    return syn.view(store(c), f, x.root)
}

// lint.expr_type: the checked type of expression h (0: none).
pub lint_expr_type :: fn(c: *Checker, h: u32) -> u32 {
    f, n := view_of(c, h)
    if f < 0 { return 0 }
    k := syn.kind_category(fnode(c, f, n).kind)
    if k != .expr { return 0 }
    t := c.ann.items[f].ty[n]
    switch t {
    case 0, T_ERR, T_UNKNOWN, types.T_NONE: return 0
    case types.T_UNTYPED_INT: return T_INT
    case types.T_UNTYPED_FLOAT: return types.T_F64
    case types.T_UNTYPED_CHAR: return types.T_RUNE
    else: return t
    }
}

// lint.value: the compile-time value of expression h as a value node
// (0: none, or not materialisable).
pub lint_value :: fn(c: *Checker, h: u32) -> u32 {
    f, n := view_of(c, h)
    if f < 0 || syn.kind_category(fnode(c, f, n).kind) != .expr { return 0 }
    v := c.ann.items[f].val[n]
    if v <= V_DEFER { return 0 }
    t := c.vals.items[v].ty
    if t == 0 || absorbing(c, t) || !materialisable(c, t) { return 0 }
    return syn.value_code(store(c), syn.UVal.{ kind = syn.U_VALUE, h = v, ty = t, s = ct_text(c, v) })
}

// lint.denoted: the type that type expression h denotes (0: none).
pub lint_denoted :: fn(c: *Checker, h: u32) -> u32 {
    f, n := view_of(c, h)
    if f < 0 { return 0 }
    v := c.ann.items[f].val[n]
    if v <= V_DEFER || c.vals.items[v].kind != .type_ { return 0 }
    t := cast(u32, c.vals.items[v].bits)
    if absorbing(c, t) { return 0 }
    return t
}

// lint.target: what identifier or selection h denotes (a call: its
// callee's): the variant
// (0 none, 1 local, 2 param, 3 decl, 4 builtin, 5 module), its code and
// its string.
pub lint_target :: fn(c: *Checker, h: u32) -> (i64, u32, string) {
    f, n := view_of(c, h)
    if f < 0 { return 0, 0, "" }
    if fnode(c, f, n).kind == .call { n = fnode(c, f, n).a }
    k := fnode(c, f, n).kind
    if k != .ident && k != .select { return 0, 0, "" }
    s := c.ann.items[f].sym[n]
    if s == 0 { return 0, 0, "" }
    sy := c.syms.items[s]
    switch sy.kind {
    case .builtin, .type_, .ok_:
        return 4, 0, name_str(c, sy.name)
    case .module_:
        return 5, 0, c.prog.modules.items[cast(int, sy.aux)].path
    else:
    }
    if sy.file < 0 { return 4, 0, name_str(c, sy.name) }
    v := syn.view(store(c), sy.file, sy.node)
    switch sy.kind {
    case .param: return 2, v, ""
    case .var_, .binding, .result_: return 1, v, ""
    case .const_:
        if sy.flags & S_LOCAL != 0 { return 1, v, "" }
        return 3, v, ""
    else: return 0, 0, ""
    }
}

// The function that call h calls directly (-1: none).
direct_callee :: fn(c: *Checker, h: u32) -> int {
    f, n := view_of(c, h)
    if f < 0 || fnode(c, f, n).kind != .call { return -1 }
    v := c.ann.items[f].val[fnode(c, f, n).a]
    if v <= V_DEFER || c.vals.items[v].kind != .fn_ { return -1 }
    fi := cast(int, c.vals.items[v].bits)
    if c.fns.items[fi].flags & F_INST != 0 { fi = c.insts.items[cast(int, c.fns.items[fi].inst)].gen }
    return fi
}

// lint.callee: the constant declaration of the function call h calls
// directly (absent: none, or through a function value).
pub lint_callee :: fn(c: *Checker, h: u32) -> u32 {
    fi := direct_callee(c, h)
    if fi < 0 { return 0 }
    s := c.fns.items[fi].sym
    if s == 0 || c.syms.items[s].file < 0 { return 0 }
    return syn.view(store(c), c.syms.items[s].file, c.syms.items[s].node)
}

// lint.is_builtin_call: is call h a call of a builtin function?
pub lint_builtin_call :: fn(c: *Checker, h: u32) -> bool {
    f, n := view_of(c, h)
    if f < 0 || fnode(c, f, n).kind != .call { return false }
    s := c.ann.items[f].sym[fnode(c, f, n).a]
    return s != 0 && c.syms.items[s].kind == .builtin
}

// lint.module_of: the canonical path of the module whose text h is ("":
// synthetic code).
pub lint_module_of :: fn(c: *Checker, h: u32) -> string {
    if h == 0 { return "" }
    e := syn.ent(store(c), h)
    if e.tree < 0 { return "" }
    return c.prog.modules.items[c.prog.files.items[e.tree].module].path
}

// The symbol declared by constant declaration h (0: none).
decl_symbol :: fn(c: *Checker, h: u32) -> u32 {
    f, n := view_of(c, h)
    if f < 0 || fnode(c, f, n).kind != .const_decl { return 0 }
    return c.ann.items[f].sym[n]
}

// lint.is_pure: is h the declaration of a pure (non-generic) function
// (fn.pure.transitive)?
pub lint_is_pure :: fn(c: *Checker, h: u32) -> bool {
    s := decl_symbol(c, h)
    if s == 0 { return false }
    v := c.syms.items[s].val
    if v <= V_DEFER || c.vals.items[v].kind != .fn_ { return false }
    return c.fns.items[cast(int, c.vals.items[v].bits)].flags & (F_IMPURE | F_GENERIC) == 0
}

// lint.tag: the value of the first tag of declaration or case clause h
// of type tt (0: none).
pub lint_tag :: fn(c: *Checker, h: u32, tt: u32) -> u32 {
    f, n := view_of(c, h)
    if f >= 0 && fnode(c, f, n).kind == .case_clause { return tag_find(c, cast(u32, f), 4, cast(int, n), tt) }
    s := decl_symbol(c, h)
    if s == 0 { return 0 }
    return tag_find(c, s, 0, 0, tt)
}

// lint.loc: the display path, line and column of h (macro.loc.rule); code
// without a position has the location of the `#lint` operand.
pub lint_position :: fn(c: *Checker, h: u32) -> (string, i64, i64) {
    p := syn.position(store(c), h)
    f := p.file
    t := p.tok
    if f < 0 {
        f = c.lrun.file
        t = c.lrun.tok
    }
    fl := &c.prog.files.items[f]
    l, k := source.line_col(&fl.src, c.a, cast(int, fl.lexed.toks.items[t].pos))
    return fl.src.display, cast(i64, l), cast(i64, k)
}

// lint.report: a lint diagnostic named name at file:line:col.
pub lint_emit :: fn(c: *Checker, name: string, file: string, line: i64, col: i64, msg: string) {
    fi := c.lrun.file      // most reports are about the linted module's files
    if fi < 0 || c.prog.files.items[fi].src.display != file {
        fi = -1
        for i in 0..c.prog.files.n {
            if c.prog.files.items[i].src.display == file {
                fi = i
                break
            }
        }
    }
    diag.add_lint(c.ds, c.a, fi, copy(c, file), cast(int, line), cast(int, col), copy(c, name), copy(c, msg), c.lrun.deny)
}

// ---- --lint-trace=NAME -------------------------------------------------------------------------

// Whether --lint-trace names the #lint with operand e: NAME is the
// operand's text (`lints.unused`), its last name (`unused`), or `*`.
traced :: fn(c: *Checker, e: u32) -> bool {
    nm := c.opt.lint_trace
    if nm == "" { return false }
    if nm == "*" { return true }
    b := str.builder(c.ma)
    write_lint_operand(c, e, &b)
    t := str.finish(&b)
    if t == nm { return true }
    return len(t) > len(nm) && t[len(t) - len(nm)..] == nm && t[len(t) - len(nm) - 1] == '.'
}

write_lint_operand :: fn(c: *Checker, e: u32, b: *str.Builder) {
    syn.write_node(c.ma, c.names, &c.tt, syn.file_tree(c.prog, c.file), e, b)
}

trace_out :: fn(c: *Checker, x: string) {
    if w := c.opt.lint_out { _ = io.write_str(w, x) }
}

// Whether the running lint is traced (--lint-trace).
pub lint_tracing :: fn(c: *Checker) -> bool { return c.lrun.trace }

// With --lint-trace: writes query op of the running lint, with operand
// code h (0: none) or text arg, and its answer.
pub lint_trace :: fn(c: *Checker, op: syn.Op, h: u32, arg: string, answer: string) {
    if !c.lrun.trace { return }
    b := str.builder(c.ma)
    _ = str.append(&b, "lint:   ")
    _ = str.append(&b, code_name(op))
    _ = str.append(&b, "(")
    if h != 0 { write_code(c, h, &b) }
    if h != 0 && arg != "" { _ = str.append(&b, ", ") }
    _ = str.append(&b, arg)
    _ = str.append(&b, ")")
    if answer != "" {
        _ = str.append(&b, " = ")
        _ = str.append(&b, answer)
    }
    _ = str.append(&b, "\n")
    trace_out(c, str.finish(&b))
}

// Writes code h as `TEXT` (its canonical text, shortened past 60 bytes)
// and its location.
pub write_code :: fn(c: *Checker, h: u32, b: *str.Builder) {
    if h == 0 {
        _ = str.append(b, "absent")
        return
    }
    t := syn.format(store(c), h)
    _ = str.append(b, "`")
    if len(t) > 60 {
        _ = str.append(b, t[..57])
        _ = str.append(b, "...")
    } else {
        _ = str.append(b, t)
    }
    _ = str.append(b, "` at ")
    f, l, k := lint_position(c, h)
    source.write_at(b, f, l, k)
}

// The text of type t for a trace ("none" for 0).
pub trace_type :: fn(c: *Checker, t: u32) -> string {
    if t == 0 { return "none" }
    return types.name(&c.tt, t, c.ma)
}

copy :: fn(c: *Checker, s: string) -> string {
    x, err := str.clone(c.ma, s)
    if err != ok { return "" }
    return x
}
