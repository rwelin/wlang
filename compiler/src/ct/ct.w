// ct: compile-time execution for the checker (spec §13, docs/ir.md §8).
//
// The checker cannot import `lower` (lower imports check), so it calls
// compile-time execution through check.CtHooks; this module implements
// them.  On the first evaluation it creates the *compile-time module*: an
// IR module of its own with a lowerer in compile-time mode (audits on, no
// instrumentation, a type's id is its type index, `type_id` traps) and an
// interpreter with compile-time reports.  Every evaluation lowers a thunk
// (`lower.thunk` for an expression, `lower.call_thunk` for a call with
// constant arguments) from the checker's annotations as they are at that
// moment, runs it with a step budget and converts the result bytes into a
// checker value (spec §13.3: numbers, bool, rune, enums, Error, strings,
// function values, types, and arrays/structs/optionals/unions of these).
// Functions are lowered when first called; one whose body is not checked
// yet stops the evaluation with status `need` and the checker checks it
// and evaluates again.  The module lives only while checking: the program
// is lowered afresh afterwards, so nothing of compile-time execution
// reaches it except the values the checker stored.
vec    :: import "vec"
types  :: import "types"
ir     :: import "ir"
check  :: import "check"
lower  :: import "lower"
interp :: import "interp"

mem    :: import "std/mem"
str    :: import "std/str"
syn    :: import "syn"

pub Ct :: struct {
    a:      *Allocator
    sys:    *System
    m:      ?*ir.Module         // created on the first evaluation
    lw:     ?*lower.Lowerer
    it:     ?*interp.Interp
    pub evals: int              // evaluations (for --stats)
    chk:    ?*check.Checker     // the checker of the current evaluation (for value_cb)
    pub events: ?Events         // observers of the evaluations (none: no cost)
    used:   i64                 // the steps the last evaluation took
}

// The compile-time event hook (docs/plans/debugger.md §4.1): begin fires
// before each evaluation, end after it with its status and the steps it
// took.  A begin with q.round > 0 is a restart: the evaluation runs again
// after checking the body of the function it needed (status need).
pub Events :: struct {
    pub ctx:   any
    pub begin: fn(ctx: any, c: *check.Checker, q: *check.CtQuery)
    pub end:   fn(ctx: any, c: *check.Checker, q: *check.CtQuery, st: check.CtStatus, steps: i64)
}

pub init :: fn(a: *Allocator, sys: *System) -> Ct {
    return Ct.{ a = a, sys = sys }
}

pub hooks :: fn(x: *Ct) -> check.CtHooks {
    return check.CtHooks.{ ctx = to_any(x), eval = eval_cb }
}

pub release :: fn(x: *Ct) {
    if it := x.it {
        interp.release(it)
        mem.free(x.a, it)
    }
    if lw := x.lw {
        lower.release(lw)
        mem.free(x.a, lw)
    }
    if m := x.m {
        ir.release(m)
        mem.free(x.a, m)
    }
    x.it = none
    x.lw = none
    x.m = none
}

start :: fn(x: *Ct, c: *check.Checker) {
    m, e1 := mem.new(x.a, ir.init(x.a, &c.tt))
    if e1 != ok { panic("out of memory") }
    lw, e2 := mem.new(x.a, lower.init_ct(c, m, x.a))
    if e2 != ok { panic("out of memory") }
    it, e3 := mem.new(x.a, interp.init(x.a, m, c.prog, c.names, x.sys, to_any(lw), lower.lower_cb))
    if e3 != ok { panic("out of memory") }
    it.ct = true
    it.nodetail = check.nodetail_type(c)
    it.value = interp.ValueHook.{ ctx = to_any(x), f = value_cb, decl = decl_cb, tag = tag_cb, lint = lint_cb }
    x.m = m
    x.lw = lw
    x.it = it
}

eval_cb :: fn(ctx: any, c: *check.Checker, q: *check.CtQuery) -> check.CtStatus {
    x := from_any(Ct, ctx)
    if ev := x.events {
        ev.begin(ev.ctx, c, q)
        x.used = 0
        st := eval(x, c, q)
        ev.end(ev.ctx, c, q, st, x.used)
        return st
    }
    return eval(x, c, q)
}

eval :: fn(x: *Ct, c: *check.Checker, q: *check.CtQuery) -> check.CtStatus {
    if x.it == none { start(x, c) }
    x.evals += 1
    lw := unwrap(x.lw)
    it := unwrap(x.it)
    m := unwrap(x.m)
    x.chk = c
    it.store = check.store(c)
    g: u32 = 0
    switch q.kind {
    case .expr: g = lower.thunk(lw, q.file, q.node, q.ty)
    case .call: g = lower.call_thunk(lw, q.fn_, q.args, q.ty)
    case .macro: g = lower.macro_thunk(lw, q.fn_, q.args, q.file, q.node)
    else: g = lower.macro_expr_thunk(lw, q.file, q.node)
    }
    it.steps = q.steps
    st := interp.call_func(it, g, []u8.{})
    x.used = q.steps - it.steps
    if st == .ok {
        v, ok_ := to_val(x, c, interp.result(it), 0, q.ty)
        if !ok_ { return .refs }
        q.val = v
        return .ok
    }
    q.report = interp.trap_report(it)
    if it.incomplete != 0 {
        // a type query needs a type whose definition depends on this evaluation
        it.incomplete = 0
        interp.reset(it)
        return .incomplete
    }
    if st == .step_limit {
        interp.reset(it)
        return .steps
    }
    if st == .unsupported {
        interp.reset(it)
        return .failed
    }
    // the location of the trap, for E0904 / E0905
    site := m.sites.items[cast(int, it.trap_site)]
    q.efile = site.file
    q.eoff = site.off
    need := it.need
    interp.reset(it)
    if need != 0 && cast(int, need) < m.funcs.n {
        fu := m.funcs.items[cast(int, need)]
        if fu.flags & ir.IRF_FOREIGN != 0 { return .foreign }
        if fu.cfn >= 0 && c.fns.items[fu.cfn].flags & check.F_DONE == 0 {
            q.need = fu.cfn
            return .need
        }
        return .failed
    }
    if site.kind == .ct_whole { return .whole }
    return .trap
}

// ---- results → checker values (spec §13.3) ---------------------------------------------------

get :: fn(b: []u8, at: int, n: int) -> u64 {
    x: u64 = 0
    if at + n > len(b) { return 0 }
    for i in 0..n { x |= cast(u64, b[at + i]) << cast(u64, 8 * i) }
    return x
}

// The value of type t whose bytes start at b[at] (the target layout);
// false if it cannot be a compile-time value of the program (it contains
// references, or a function value that is not a checker function).
to_val :: fn(x: *Ct, c: *check.Checker, b: []u8, at: int, t: u32) -> (u32, bool) {
    tt := &c.tt
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .boolean, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .rune, .enum_t, .code_val:
        n := ir.int_bits(tt, t)
        v := get(b, at, n / 8)
        if ir.int_signed(tt, t) && n < 64 && (v >> cast(u64, n - 1)) & 1 == 1 { v |= ~((cast(u64, 1) << cast(u64, n)) - 1) }
        return check.mk_val(c, check.Val.{ kind = .int_, ty = t, bits = v }), true
    case .f32:
        f := cast(f64, bitcast(f32, truncate(u32, get(b, at, 4))))
        return check.mk_val(c, check.Val.{ kind = .float_, ty = t, bits = bitcast(u64, f) }), true
    case .f64:
        return check.mk_val(c, check.Val.{ kind = .float_, ty = t, bits = get(b, at, 8) }), true
    case .error_val:
        e := cast(int, get(b, at, 4))
        lw := unwrap(x.lw)
        if e >= lw.err_sym.n { return 0, false }
        return check.mk_val(c, check.Val.{ kind = .err_, ty = t, bits = cast(u64, lw.err_sym.items[e]) }), true
    case .type_val:
        return check.mk_val(c, check.Val.{ kind = .type_, ty = types.T_TYPE, bits = get(b, at, 4) }), true
    case .func:
        fi := code_func(x, get(b, at, 8))
        if fi < 0 { return 0, false }
        return check.mk_val(c, check.Val.{ kind = .fn_, ty = t, bits = cast(u64, fi) }), true
    case .string:
        addr := get(b, at, 8)
        n := get(b, at + 16, 8)
        bytes, ok_ := interp.view(unwrap(x.it), addr, n)
        if !ok_ { return 0, false }
        return check.mk_str(c, t, bytes), true
    case .opt:
        et := types.get(tt, bt).elem
        switch ir.opt_niche(tt, bt) {
        case 1:
            if get(b, at, 8) == 0 { return check.mk_val(c, check.Val.{ kind = .opt_none, ty = t }), true }
        case 2:
            if get(b, at + 16, 8) == 0xFFFF_FFFF_FFFF_FFFF { return check.mk_val(c, check.Val.{ kind = .opt_none, ty = t }), true }
        else:
            if get(b, at + cast(int, ir.size(tt, et)), 1) == 0 { return check.mk_val(c, check.Val.{ kind = .opt_none, ty = t }), true }
        }
        v, ok_ := to_val(x, c, b, at, et)
        if !ok_ { return 0, false }
        return check.mk_val(c, check.Val.{ kind = .opt_some, ty = t, a = v }), true
    case .array:
        et := types.get(tt, bt).elem
        es := cast(int, ir.size(tt, et))
        n := cast(int, types.get(tt, bt).len)
        elems := vec.make(u32, x.a, n + 1)
        defer vec.free_slice(x.a, elems)
        for i in 0..n {
            v, ok_ := to_val(x, c, b, at + i * es, et)
            if !ok_ { return 0, false }
            elems[i] = v
        }
        return check.mk_agg(c, t, elems[..n]), true
    case .struct_t:
        if bt == check.staticid_type(c) { return 0, false }     // ct.registry.ct: E0906
        n := types.count(tt, bt)
        elems := vec.make(u32, x.a, n + 1)
        defer vec.free_slice(x.a, elems)
        for i in 0..n {
            fd := types.field(tt, bt, i).*
            v, ok_ := to_val(x, c, b, at + cast(int, fd.off), fd.ty)
            if !ok_ { return 0, false }
            elems[i] = v
        }
        return check.mk_agg(c, t, elems[..n]), true
    case .union_t:
        vi := get(b, at, ir.union_tag_size(tt, bt))
        if vi >= cast(u64, types.count(tt, bt)) { return 0, false }
        vt := types.variant(tt, bt, cast(int, vi)).ty
        p: u32 = 0
        if vt != 0 {
            v, ok_ := to_val(x, c, b, at + cast(int, ir.union_payload_off(tt, bt)), vt)
            if !ok_ { return 0, false }
            p = v
        }
        return check.mk_val(c, check.Val.{ kind = .union_, ty = t, bits = vi, a = p }), true
    else:
        return 0, false
    }
}

// The checker function of code address v (-1: none).
code_func :: fn(x: *Ct, v: u64) -> int {
    if v >> 32 != 1 { return -1 }
    f := v & 0xFFFF_FFFF
    m := unwrap(x.m)
    if f >= cast(u64, m.funcs.n) { return -1 }     // also host functions (HOSTBIT)
    return m.funcs.items[cast(int, f)].cfn
}

// The checker value of the bytes b of type t and its canonical text, for
// the value nodes of code (ast.value, code.quote.convert); 0 if the value
// cannot be one.
value_cb :: fn(ctx: any, b: []u8, t: u32) -> (u32, string) {
    x := from_any(Ct, ctx)
    c := unwrap(x.chk)
    v, ok_ := to_val(x, c, b, 0, t)
    if !ok_ { return 0, "" }
    return v, check.ct_text(c, v)
}

// ---- declarations and tags (ast.decl_of, ast.type_tag …) ------------------------------------------

decl_cb :: fn(ctx: any, t: u32) -> u32 {
    x := from_any(Ct, ctx)
    c := unwrap(x.chk)
    f, n := check.decl_of(c, t)
    if n == 0 { return 0 }
    return syn.view(check.store(c), f, n)
}

tag_cb :: fn(ctx: any, t: u32, which: int, i: i64, ot: u32, out: []u8) -> bool {
    x := from_any(Ct, ctx)
    c := unwrap(x.chk)
    tt := &c.tt
    if which > 0 && which < 4 {
        n := check.item_count(c, t, which)
        if i < 0 || i >= cast(i64, n) { return false }
    }
    et := types.get(tt, ot).elem
    v: u32 = 0
    if which == 4 {
        v = check.lint_tag(c, t, et)       // lint.tag: t is the declaration's code
        if check.lint_tracing(c) {
            ans := "none"
            if v != 0 { ans = check.ct_value_text(c, v) }
            check.lint_trace(c, syn.LINT_OP, t, check.trace_type(c, et), ans)
        }
    } else {
        v = check.tag_value(c, t, which, cast(int, i), et)
    }
    if v == 0 { return true }       // none: zero bytes (the niches of ?T are zero too)
    put_val(x, c, v, et, out, 0)
    if ir.opt_niche(tt, ot) == 0 { out[cast(int, ir.size(tt, et))] = 1 }
    return true
}

// ---- the view of lints (std/lint) ----------------------------------------------------------------

lint_cb :: fn(ctx: any, q: *interp.LintQ) {
    x := from_any(Ct, ctx)
    c := unwrap(x.chk)
    switch q.op {
    case syn.L_ITEMS: q.ri = cast(i64, check.lint_items(c, cast(int, q.i)))
    case syn.L_ITEM: q.rh = check.lint_item(c, cast(int, q.i), cast(int, q.j))
    case syn.L_PATH:
        if q.i >= 0 && q.i < cast(i64, c.prog.modules.n) { q.rs = c.prog.modules.items[cast(int, q.i)].path }
    case syn.L_EXPANSION: q.rh = check.lint_expansion(c, q.h)
    case syn.L_EXPR_TYPE: q.rt = check.lint_expr_type(c, q.h)
    case syn.L_DENOTED: q.rt = check.lint_denoted(c, q.h)
    case syn.L_TARGET: q.ri, q.rh, q.rs = check.lint_target(c, q.h)
    case syn.L_CALLEE: q.rh = check.lint_callee(c, q.h)
    case syn.L_BUILTIN: q.rb = check.lint_builtin_call(c, q.h)
    case syn.L_MODULE_OF: q.rs = check.lint_module_of(c, q.h)
    case syn.L_PURE: q.rb = check.lint_is_pure(c, q.h)
    case syn.L_POSITION: q.rs, q.ri, q.rj = check.lint_position(c, q.h)
    case syn.L_EMIT: check.lint_emit(c, q.s[0], q.s[1], q.i, q.j, q.s[2])
    else:
    }
    if check.lint_tracing(c) { trace_lint(c, q, x.a) }
}

// --lint-trace: the query and its answer.
trace_lint :: fn(c: *check.Checker, q: *interp.LintQ, al: *Allocator) {
    b := mem.arena(al, 256)
    defer mem.arena_release(&b)
    a := mem.arena_allocator(&b)
    s := str.builder(&a)
    arg := ""
    h := q.h
    switch q.op {
    case syn.L_ITEMS:
        h = 0
        arg = module_path(c, q.i)
        _ = str.append_int(&s, q.ri)
    case syn.L_ITEM:
        h = 0
        arg = module_path(c, q.i)
        ab := str.builder(&a)
        _ = str.append(&ab, arg)
        _ = str.append(&ab, ", ")
        _ = str.append_int(&ab, q.j)
        arg = str.finish(&ab)
        check.write_code(c, q.rh, &s)
    case syn.L_PATH:
        h = 0
        _ = str.append_int(&s, q.i)
        arg = str.finish(&s)
        s = str.builder(&a)
        _ = str.append(&s, q.rs)
    case syn.L_EXPANSION, syn.L_CALLEE: check.write_code(c, q.rh, &s)
    case syn.L_EXPR_TYPE, syn.L_DENOTED: _ = str.append(&s, check.trace_type(c, q.rt))
    case syn.L_TARGET:
        _ = str.append_int(&s, q.ri)
        _ = str.append(&s, ", ")
        check.write_code(c, q.rh, &s)
        _ = str.append(&s, ", \"")
        _ = str.append(&s, q.rs)
        _ = str.append(&s, "\"")
    case syn.L_BUILTIN, syn.L_PURE:
        if q.rb { _ = str.append(&s, "true") } else { _ = str.append(&s, "false") }
    case syn.L_MODULE_OF: _ = str.append(&s, q.rs)
    case syn.L_POSITION:
        _ = str.append(&s, q.rs)
        _ = str.append(&s, ":")
        _ = str.append_int(&s, q.ri)
        _ = str.append(&s, ":")
        _ = str.append_int(&s, q.rj)
    case syn.L_EMIT:
        h = 0
        ab := str.builder(&a)
        _ = str.append(&ab, q.s[0])
        _ = str.append(&ab, " at ")
        _ = str.append(&ab, q.s[1])
        _ = str.append(&ab, ":")
        _ = str.append_int(&ab, q.i)
        _ = str.append(&ab, ":")
        _ = str.append_int(&ab, q.j)
        _ = str.append(&ab, ": ")
        _ = str.append(&ab, q.s[2])
        arg = str.finish(&ab)
    else:
    }
    check.lint_trace(c, q.op, h, arg, str.finish(&s))
}

module_path :: fn(c: *check.Checker, m: i64) -> string {
    if m >= 0 && m < cast(i64, c.prog.modules.n) { return c.prog.modules.items[cast(int, m)].path }
    return "?"
}

put :: fn(b: []u8, at: int, v: u64, n: int) {
    for i in 0..n { b[at + i] = truncate(u8, v >> cast(u64, 8 * i)) }
}

// Writes checker value v of type t at b[at] in the layout of the
// compile-time module (the inverse of to_val).
put_val :: fn(x: *Ct, c: *check.Checker, v: u32, t: u32, b: []u8, at: int) {
    if v == 0 { return }
    tt := &c.tt
    m := unwrap(x.m)
    val := c.vals.items[v]
    bt := types.base(tt, t)
    switch val.kind {
    case .int_:
        put(b, at, val.bits, ir.int_bits(tt, t) / 8)
    case .float_:
        if types.kind(tt, bt) == .f32 {
            put(b, at, cast(u64, bitcast(u32, cast(f32, bitcast(f64, val.bits)))), 4)
        } else {
            put(b, at, val.bits, 8)
        }
    case .err_:
        lw := unwrap(x.lw)
        e: u64 = 0
        if cast(int, val.bits) < lw.err_id.n { e = cast(u64, lw.err_id.items[cast(int, val.bits)]) }
        put(b, at, e, 4)
    case .str_:
        bs := c.vbytes.items[cast(int, val.a)..cast(int, val.a + val.b)]
        interp.str_ref(ir.data_str(m, bs), cast(u32, len(bs)), b[at..at + 24])
    case .fn_:
        put(b, at, cast(u64, 1) << 32 | cast(u64, lower.func_of(unwrap(x.lw), cast(int, val.bits))), 8)
    case .type_:
        put(b, at, val.bits, 4)
    case .opt_some:
        et := types.get(tt, bt).elem
        put_val(x, c, val.a, et, b, at)
        if ir.opt_niche(tt, bt) == 0 { b[at + cast(int, ir.size(tt, et))] = 1 }
    case .agg:
        if val.b == 0 { return }
        if types.kind(tt, bt) == .struct_t {
            for i in 0..types.count(tt, bt) {
                fd := types.field(tt, bt, i).*
                put_val(x, c, c.velems.items[cast(int, val.a) + i], fd.ty, b, at + cast(int, fd.off))
            }
        } else if types.kind(tt, bt) == .array {
            et := types.get(tt, bt).elem
            es := cast(int, ir.size(tt, et))
            for i in 0..cast(int, types.get(tt, bt).len) { put_val(x, c, c.velems.items[cast(int, val.a) + i], et, b, at + i * es) }
        }
    case .union_:
        put(b, at, val.bits, ir.union_tag_size(tt, bt))
        vt := types.variant(tt, bt, cast(int, val.bits)).ty
        if vt != 0 { put_val(x, c, val.a, vt, b, at + cast(int, ir.union_payload_off(tt, bt))) }
    else:
    }
}
