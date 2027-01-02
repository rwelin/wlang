// lower: checked syntax trees → IR (docs/ir.md §5).
//
// One pass over a checked function body, reading the checker's per-file
// annotations (`Ann`: the type, symbol and comptime value of each node;
// types are those before implicit conversions, which lowering applies from
// the destination type).  Functions are lowered on demand (`lower`), in any
// order: `func_of` only creates the IR function of a checker function, so
// that calls can refer to it; the interpreter lowers a function on its
// first call, `w dump-ir` lowers the root module's functions in order.
//
// Files:
// - lower.w (this file): the lowering context, error and type ids,
//   functions and their display names, registers, blocks, constants,
//   sites, and the cleanups that finish a function.
// - lexpr.w: expressions, places, calls and builtins.
// - lstmt.w: statements, control flow, defers, contracts.
// - ltrace.w: the error trace's plan of a function (§4.10).
//
// Lowering reads only checked, error-free code: a construct it cannot
// lower is a w1 bug and panics ("lower: internal error").
sort   :: import "std/sort"
str    :: import "std/str"
vec    :: import "vec"
ast    :: import "ast"
lex    :: import "lex"
intern :: import "intern"
types  :: import "types"
check  :: import "check"
load   :: import "load"
ir     :: import "ir"
source :: import "source"
syn    :: import "syn"

Op   :: ir.Op
Ins  :: ir.Ins
Kind :: ast.Kind

T_BOOL   :: types.T_BOOL
T_INT    :: types.T_INT
T_U8     :: types.T_U8
T_U32    :: types.T_U32
T_U64    :: types.T_U64
T_STRING :: types.T_STRING
T_ERROR  :: types.T_ERROR
T_ANY    :: types.T_ANY
T_RAWPTR :: types.T_RAWPTR
T_RUNE   :: types.T_RUNE
T_F64    :: types.T_F64

// ---- the lowering context ----------------------------------------------------------

// A cached prologue value (constants, frame references).
Cached :: struct {
    k:   u8
    ty:  u32
    x:   u64
    y:   u64
    reg: u32
}

InsVec :: vec.Vec(Ins)

// A defer scope: the deferred statements of an open block.
Scope :: struct {
    first: int      // first entry in `defers`
    hold:  bool     // the block of a handler that holds (err.trace.handler)
}

// A deferred statement.
Deferred :: struct {
    node: u32
}

LoopCtx :: struct {
    label:  u32     // label name (0: none)
    brk:    u32     // block of `break`
    cont:   u32     // block of `continue`
    scopes: int     // open scopes when the loop body was entered
}

pub Lowerer :: struct {
    pub m:  *ir.Module
    pub c:  *check.Checker
    a:      *Allocator
    tt:     *types.Table
    pub audits: bool
    pub instrument: bool
    pub ct:     bool                // the compile-time module (ir.md §8): type ids are type indices
    pub platform: bool              // for a code generator: the platform intrinsics (ir.md §4.7)
    fn_ir:   vec.Vec(u32)       // checker function -> IR function (0: not yet)
    test_ir: vec.Vec(u32)       // test index -> IR function
    pub err_id: vec.Vec(u32)    // error symbol -> error id
    pub err_sym: vec.Vec(u32)   // error id -> error symbol
    tids:    vec.Vec(u32)       // type -> type id (0: none)
    pub main_site: u32          // the exit-code site (at main's name)
    // the function being lowered
    f:      u32
    file:   int
    cnode:  u32         // the expression or statement being lowered (site_notes)
    tpath:  vec.Vec(u32)    // trap_stmt: the nodes from its statement down to its trap
    tpath_t: u32            //   the trap's node (0: none)
    t:      *ast.Ast
    lx:     *lex.Lexed
    nodes:  []ast.Node
    toks:   []lex.Token
    a_ty:   []u32
    a_sym:  []u32
    a_val:  []u32
    bins:   vec.Vec(InsVec)         // per block
    cur:    u32
    reach:  bool                    // the current block can be reached (not just after a terminator)
    regs:   vec.Vec(u32)
    rflag:  vec.Vec(u8)             // 0 temporary, 1 variable, 2 cached
    symreg: vec.Vec(u32)            // symbol -> register (current function)
    symbox: vec.Vec(i64)            // symbol -> box offset + 1 of a memory local (0: register)
    box_size: i64
    cache:  vec.Vec(Cached)
    scopes: vec.Vec(Scope)
    defers: vec.Vec(Deferred)
    loops:  vec.Vec(LoopCtx)
    olds:   vec.Vec(u32)            // pairs (node, register) of old(e) values
    res:    vec.Vec(u32)            // result registers
    epi:    u32                     // epilogue block (0: none yet)
    ftype:  u32
    nres:   int
    err_last: bool
    cfn:    int
    stmt_tok: u32                   // first token of the statement being lowered
    inst:   int                     // the instantiation being lowered (0: none), for expansions
    scratch: vec.Vec(u32)
    // the error trace (§4.10)
    pub trace: bool                 // traces on in run-time code (err.trace.off; the compile-time module always traces)
    trm:    u8                      // the function being lowered: TRM_*
    rt_site: u32                    // TRM_RUNTIME: the site of the member it implements (0: none)
    hstack: vec.Vec(u32)            // the open handlers that hold (their nodes)
    tr:     Tracer
    cond:   bool                    // lowering a contract condition, or a trace-free variant: calls go to trace-free variants
    fn_nt:  vec.Vec(u32)            // checker function -> its trace-free variant (0: not yet; err.trace.cond)
}

TRM_OFF     : u8 : 0    // no trace operations
TRM_ON      : u8 : 1
TRM_RUNTIME : u8 : 2    // a function of the runtime's modules (err.trace.runtime)

pub init :: fn(c: *check.Checker, m: *ir.Module, audits: bool, instrument: bool, a: *Allocator) -> Lowerer {
    l := Lowerer.{ m = m, c = c, a = a, tt = &c.tt, audits = audits, instrument = instrument,
        t = &c.prog.files.items[0].parsed.tree, lx = &c.prog.files.items[0].lexed, trace = !c.opt.trace_off }
    m.audits = audits
    m.instrument = instrument
    for i in 0..c.fns.n { vec.push(&l.fn_ir, a, 0) }
    for i in 0..c.tests.n { vec.push(&l.test_ir, a, 0) }
    number_errors(&l)
    number_types(&l)
    number_statics(&l)
    return l
}

// The ids of the static registries' keys and the key table (spec §13.11,
// ct.registry.order): keys[id] is the key of id.
number_statics :: fn(l: *Lowerer) {
    check.assign_static_ids(l.c)
    n := l.c.statics.n
    for i in 0..n { vec.push(&l.m.keys, l.a, ir.Span.{}) }
    for i in 0..n {
        b := check.static_key_text(l.c, i)
        l.m.keys.items[cast(int, l.c.statics.items[i].id)] = ir.Span.{ off = ir.data_str(l.m, b), len = cast(u32, len(b)) }
    }
}

// The lowerer of the compile-time module (ir.md §8), used while checking:
// audits on, no instrumentation, a type's id is its type index (type ids
// proper are assigned after checking, generic.any.ids), `type_id` traps.
pub init_ct :: fn(c: *check.Checker, m: *ir.Module, a: *Allocator) -> Lowerer {
    l := Lowerer.{ m = m, c = c, a = a, tt = &c.tt, audits = true, instrument = false, ct = true,
        t = &c.prog.files.items[0].parsed.tree, lx = &c.prog.files.items[0].lexed }
    m.audits = true
    m.instrument = false
    for i in 0..c.fns.n { vec.push(&l.fn_ir, a, 0) }
    for i in 0..c.tests.n { vec.push(&l.test_ir, a, 0) }
    number_errors(&l)
    return l
}

pub release :: fn(l: *Lowerer) {
    a := l.a
    vec.free(&l.fn_ir, a)
    vec.free(&l.test_ir, a)
    vec.free(&l.err_id, a)
    vec.free(&l.err_sym, a)
    vec.free(&l.tids, a)
    for i in 0..len(l.bins.items) { vec.free(&l.bins.items[i], a) }
    vec.free(&l.bins, a)
    vec.free(&l.regs, a)
    vec.free(&l.rflag, a)
    vec.free(&l.symreg, a)
    vec.free(&l.symbox, a)
    vec.free(&l.cache, a)
    vec.free(&l.scopes, a)
    vec.free(&l.defers, a)
    vec.free(&l.loops, a)
    vec.free(&l.olds, a)
    vec.free(&l.res, a)
    vec.free(&l.scratch, a)
    vec.free(&l.hstack, a)
    vec.free(&l.fn_nt, a)
    tracer_release(&l.tr, a)
}

// ---- error ids (err.id) and type ids (generic.any.ids) ---------------------------------

modpath :: fn(l: *Lowerer, m: int) -> string { return l.c.prog.modules.items[m].path }


intern_name :: fn(l: *Lowerer, id: u32) -> string { return intern.name(l.c.names, id) }

// The canonical name `module.Name` of the error declared by symbol s.
err_canonical :: fn(l: *Lowerer, s: u32) -> string {
    sy := l.c.syms.items[s]
    b := str.builder(l.a)
    _ = str.append(&b, modpath(l, sy.module))
    _ = str.append(&b, ".")
    _ = str.append(&b, check.sym_display(l.c, s))
    return str.finish(&b)
}

// Is file fi in a module loaded only for the runtime (load.in_runtime)?
// The runtime is not part of the program: its errors and types are
// numbered after the program's, so the program's ids are the same on
// every backend (err.id.order, generic.any.ids).
file_in_runtime :: fn(l: *Lowerer, fi: int) -> bool {
    return load.in_runtime(l.c.prog, l.c.prog.files.items[fi].module)
}

// Per instantiation: does the program reach it (check.Inst.prog, and
// everything an instantiation it reaches needs)? The others are needed
// only by the runtime's code.
program_insts :: fn(l: *Lowerer) -> []bool {
    c := l.c
    r := vec.make(bool, l.a, c.insts.n)
    for ii in 1..c.insts.n { r[ii] = c.insts.items[ii].prog }
    more := true
    while more {
        more = false
        for u in vec.view(&c.inst_uses) {
            if r[cast(int, u.from)] && !r[cast(int, u.to)] {
                r[cast(int, u.to)] = true
                more = true
            }
        }
    }
    return r
}

// Error ids: the program's error declarations sorted by canonical name,
// from 1, then the runtime's the same way. Error declarations are
// syntactic (a module-scope `X :: error "…"`), so the compile-time module
// numbers them while checking, with the same ids as the program (ir.md §8).
number_errors :: fn(l: *Lowerer) {
    c := l.c
    for i in 0..c.syms.n { vec.push(&l.err_id, l.a, 0) }
    es: vec.Vec(Named)
    defer free_named(l, &es)
    nprog := -1     // es[..nprog] are the program's (the runtime's files come last)
    for fi in 0..c.prog.files.n {
        fl := &c.prog.files.items[fi]
        t := &fl.parsed.tree
        if nprog < 0 && file_in_runtime(l, fi) { nprog = es.n }
        for d in ast.list_items(t, t.nodes.items[t.root].a) {
            dn := t.nodes.items[d]
            if dn.kind != .const_decl || dn.a != 0 || t.nodes.items[dn.b].kind != .error_expr { continue }
            s := c.ann.items[fi].sym[cast(int, d)]
            if s == 0 { continue }
            vec.push(&es, l.a, Named.{ name = err_canonical(l, s), id = s })
        }
    }
    sort_named(&es, nprog)
    vec.push(&l.err_sym, l.a, 0)
    for k in 0..es.n {
        s := es.items[k].id
        l.err_id.items[cast(int, s)] = cast(u32, k + 1)
        vec.push(&l.err_sym, l.a, s)
        nm := es.items[k].name
        vec.push(&l.m.err_name, l.a, ir.Span.{ off = ir.data_string(l.m, nm), len = cast(u32, len(nm)) })
        msg := check.error_text(c, s, false)
        vec.push(&l.m.err_msg, l.a, ir.Span.{ off = ir.data_string(l.m, msg), len = cast(u32, len(msg)) })
    }
}

// An error or type by its canonical name, for numbering (the name is owned).
Named :: struct {
    name: string
    id:   u32
}

// Sorts es[..nprog] and es[nprog..] (nprog < 0: all of es) by name, each
// apart.
sort_named :: fn(es: *vec.Vec(Named), nprog: int) {
    xs := vec.view(es)
    n := nprog
    if n < 0 { n = len(xs) }
    sort.sort_stable(xs[..n], name_less)
    sort.sort_stable(xs[n..], name_less)
}

name_less :: fn(x: Named, y: Named) -> bool { return str.compare(x.name, y.name) < 0 }

free_named :: fn(l: *Lowerer, es: *vec.Vec(Named)) {
    for e in vec.view(es) { str.free(l.a, e.name) }
    vec.free(es, l.a)
}

// The error id of an Error value whose checker bits are the declaring
// symbol (0: ok).
err_of :: fn(l: *Lowerer, bits: u64) -> u64 {
    if bits == 0 { return 0 }
    return cast(u64, l.err_id.items[cast(int, bits)])
}

// Type ids: the types reaching type_id, to_any, ..any arguments, type
// switches, from_any and any_is (SPEC-GAPS G26) in the program, sorted by
// canonical name, numbered from 1; then those that only the runtime's code
// reaches (file_in_runtime), the same way.
number_types :: fn(l: *Lowerer) {
    c := l.c
    found: vec.Vec(u32)
    defer vec.free(&found, l.a)
    // every file (the nodes of generics hold no annotations after
    // checking), then every instantiation's own annotation set: first the
    // program's, then the runtime's
    nprog := 0
    reach := program_insts(l)
    defer vec.free_slice(l.a, reach)
    for pass in 0..2 {
        for fi in 0..c.prog.files.n {
            if file_in_runtime(l, fi) != (pass == 1) { continue }
            scan_nodes(l, fi, 1, cast(u32, c.prog.files.items[fi].parsed.tree.nodes.n - 1), &found)
        }
        for ii in 1..c.insts.n {
            inn := c.insts.items[ii]
            if inn.fn_ < 0 || c.fns.items[inn.fn_].flags & check.F_DONE == 0 { continue }
            if reach[ii] == (pass == 1) { continue }
            did := check.inst_enter(c, cast(u32, ii))
            scan_nodes(l, inn.file, inn.lo, inn.hi, &found)
            if did { check.inst_leave(c, cast(u32, ii)) }
        }
        if pass == 0 { nprog = found.n }
    }
    // sort by canonical name, found[..nprog] and found[nprog..] apart
    ts: vec.Vec(Named)
    defer free_named(l, &ts)
    for t in vec.view(&found) { vec.push(&ts, l.a, Named.{ name = types.name(l.tt, t, l.a), id = t }) }
    sort_named(&ts, nprog)
    for i in 0..l.tt.types.n { vec.push(&l.tids, l.a, 0) }
    for i in 0..ts.n {
        t := ts.items[i]
        l.tids.items[cast(int, t.id)] = cast(u32, i + 1)
        vec.push(&l.m.tname, l.a, ir.Span.{ off = ir.data_string(l.m, t.name), len = cast(u32, len(t.name)) })
        vec.push(&l.m.tid_type, l.a, t.id)
    }
}

// The types reaching type ids in nodes lo ..= hi of file fi.
scan_nodes :: fn(l: *Lowerer, fi: int, lo: u32, hi: u32, found: *vec.Vec(u32)) {
    c := l.c
    fl := &c.prog.files.items[fi]
    t := &fl.parsed.tree
    an := c.ann.items[fi]
    n := lo
    while n <= hi {
        nd := t.nodes.items[n]
        if nd.kind == .call {
            scan_call(l, t, an, nd, found)
        } else if nd.kind == .switch_stmt {
            ot := an.ty[cast(int, nd.a)]
            if ot != 0 && !types.is_absorbing(l.tt, ot) && types.kind(l.tt, types.base(l.tt, ot)) == .any {
                for cl in ast.list_items(t, nd.b) {
                    for v in ast.list_items(t, t.nodes.items[cl].a) {
                        tn := v
                        if t.nodes.items[v].kind == .call { tn = t.nodes.items[v].a }
                        add_type(l, found, type_of_val(l, an.val[cast(int, tn)]))
                    }
                }
            }
        }
        n += 1
    }
}

type_of_val :: fn(l: *Lowerer, v: u32) -> u32 {
    if v <= check.V_DEFER { return 0 }
    x := l.c.vals.items[v]
    if x.kind != .type_ { return 0 }
    return cast(u32, x.bits)
}

add_type :: fn(l: *Lowerer, found: *vec.Vec(u32), t: u32) {
    if t == 0 || types.is_absorbing(l.tt, t) { return }
    for i in 0..found.n {
        if found.items[i] == t { return }
    }
    vec.push(found, l.a, t)
}

scan_call :: fn(l: *Lowerer, t: *ast.Ast, an: check.Ann, nd: ast.Node, found: *vec.Vec(u32)) {
    c := l.c
    cs := an.sym[cast(int, nd.a)]
    na := ast.list_len(t, nd.b)
    if cs != 0 && c.syms.items[cs].kind == .builtin {
        b := cast(check.B, c.syms.items[cs].aux)
        if b == .to_any && na == 1 {
            pt := an.ty[cast(int, ast.list_at(t, nd.b, 0))]
            if pt != 0 && types.kind(l.tt, pt) == .ptr { add_type(l, found, types.get(l.tt, pt).elem) }
        } else if (b == .type_id || b == .from_any) && na >= 1 {
            add_type(l, found, type_of_val(l, an.val[cast(int, ast.list_at(t, nd.b, 0))]))
        } else if b == .any_is && na == 2 {
            add_type(l, found, type_of_val(l, an.val[cast(int, ast.list_at(t, nd.b, 1))]))
        }
        return
    }
    ft := an.ty[cast(int, nd.a)]
    if ft == 0 || types.is_absorbing(l.tt, ft) || types.kind(l.tt, ft) != .func || !types.is_variadic(l.tt, ft) { return }
    np := types.nparams(l.tt, ft)
    if types.param(l.tt, ft, np - 1) != types.slice(l.tt, T_ANY) { return }
    for i in np - 1..na {
        arg := ast.list_at(t, nd.b, i)
        if t.nodes.items[arg].kind == .spread { continue }
        at := an.ty[cast(int, arg)]
        if at != T_ANY { add_type(l, found, at) }
    }
}

// The type id of t (0 if t reaches none of the id-producing operations).
pub tid_of :: fn(l: *Lowerer, t: u32) -> u32 {
    if l.ct {
        // the compile-time module: the type index, named on first use
        while l.m.tname.n <= cast(int, t) {
            vec.push(&l.m.tname, l.a, ir.Span.{})
            vec.push(&l.m.tid_type, l.a, 0)
        }
        if l.m.tid_type.items[cast(int, t)] == 0 {
            nm := types.name(l.tt, t, l.a)
            l.m.tname.items[cast(int, t)] = ir.Span.{ off = ir.data_string(l.m, nm), len = cast(u32, len(nm)) }
            l.m.tid_type.items[cast(int, t)] = t
            str.free(l.a, nm)
        }
        return t
    }
    if cast(int, t) >= l.tids.n { return 0 }
    return l.tids.items[cast(int, t)]
}

// ---- IR functions and display names (fn.name.display) -----------------------------------

// The IR function of checker function fi (created, not lowered).
pub func_of :: fn(l: *Lowerer, fi: int) -> u32 {
    while l.fn_ir.n < l.c.fns.n { vec.push(&l.fn_ir, l.a, 0) }
    if l.fn_ir.items[fi] != 0 { return l.fn_ir.items[fi] }
    cf := l.c.fns.items[fi]
    fl: u32 = 0
    if l.c.prog.modules.items[cf.module].std { fl |= ir.IRF_STD }
    if cf.flags & check.F_FOREIGN != 0 { fl |= ir.IRF_FOREIGN }
    nr := 0
    np := 0
    ft := cf.ty
    if cf.flags & check.F_INST != 0 { ft = cf.rty }     // only the runtime parameters
    if ft != 0 && !types.is_absorbing(l.tt, ft) && types.kind(l.tt, ft) == .func {
        nr = types.nresults(l.tt, ft)
        np = types.nparams(l.tt, ft)
    }
    f := ir.new_func(l.m, ir.Func.{ cfn = fi, tst = -1, ty = ft, flags = fl, name = display(l, fi),
        file = cf.file, nparams = np, nres = nr })
    l.fn_ir.items[fi] = f
    return f
}

// The IR function that a call of checker function fi reaches: within a
// contract condition, its trace-free variant (err.trace.cond: the same
// code without trace operations, whose calls are of trace-free variants).
callee_of :: fn(l: *Lowerer, fi: int) -> u32 {
    f := func_of(l, fi)
    if !l.cond || !l.ct && !l.trace || l.m.funcs.items[cast(int, f)].flags & ir.IRF_FOREIGN != 0 { return f }
    while l.fn_nt.n < l.c.fns.n { vec.push(&l.fn_nt, l.a, 0) }
    if l.fn_nt.items[fi] != 0 { return l.fn_nt.items[fi] }
    fu := l.m.funcs.items[cast(int, f)]
    g := ir.new_func(l.m, ir.Func.{ cfn = fi, tst = -1, ty = fu.ty, flags = fu.flags & ir.IRF_STD | ir.IRF_NOTRACE,
        name = clone_str(l, fu.name), file = fu.file, nparams = fu.nparams, nres = fu.nres })
    l.fn_nt.items[fi] = g
    return g
}

// The IR function of test i (in c.tests order).
pub test_func :: fn(l: *Lowerer, i: int) -> u32 {
    if l.test_ir.items[i] != 0 { return l.test_ir.items[i] }
    fi := l.c.tests.items[i].file
    fl := &l.c.prog.files.items[fi]
    d := fl.parsed.tree.nodes.items[l.c.tests.items[i].decl]
    b := str.builder(l.a)
    _ = str.append(&b, "test \"")
    _ = str.append(&b, lex.string_value(&fl.lexed, d.tok))
    _ = str.append(&b, "\"")
    flags := ir.IRF_TEST
    if l.c.prog.modules.items[fl.module].std { flags |= ir.IRF_STD }
    np := 0
    if d.a != 0 { np = 1 }
    f := ir.new_func(l.m, ir.Func.{ cfn = -1, tst = i, flags = flags, name = str.finish(&b), file = fi, nparams = np })
    l.test_ir.items[i] = f
    return f
}

// The display name of checker function fi (§9.9): `main.f`,
// `std/str.free`, `main.main.helper`, `main.main.fn@L:C`, and for a
// literal in a module-scope constant's initialiser `main.K.fn@L:C`.
display :: fn(l: *Lowerer, fi: int) -> string {
    b := str.builder(l.a)
    write_display(l, fi, &b)
    return str.finish(&b)
}

write_display :: fn(l: *Lowerer, fi: int, b: *str.Builder) {
    c := l.c
    f := c.fns.items[fi]
    if f.flags & check.F_INST != 0 {
        // the generic's display name and the compile-time arguments
        write_display(l, c.insts.items[cast(int, f.inst)].gen, b)
        check.write_inst_args(c, f.inst, b)
        return
    }
    if f.sym != 0 {
        sy := c.syms.items[f.sym]
        if sy.flags & check.S_LOCAL != 0 && f.outer >= 0 {
            write_display(l, f.outer, b)
        } else {
            _ = str.append(b, modpath(l, f.module))
        }
        _ = str.append(b, ".")
        _ = str.append(b, check.sym_display(c, f.sym))
        return
    }
    if f.outer >= 0 {
        write_display(l, f.outer, b)
    } else {
        _ = str.append(b, modpath(l, f.module))
        d := enclosing_decl(l, f.file, f.node)
        if d != 0 {
            _ = str.append(b, ".")
            fl := &c.prog.files.items[f.file]
            _ = str.append(b, intern_name(l, fl.lexed.toks.items[fl.parsed.tree.nodes.items[d].tok].aux))
        }
    }
    _ = str.append(b, ".fn@")
    fl := &c.prog.files.items[f.file]
    pos := cast(int, fl.lexed.toks.items[ast.first_token(&fl.parsed.tree, f.node)].pos)
    source.write_line_col(b, &fl.src, l.a, pos)
}

// The module-scope constant declaration whose initialiser contains node n
// of file fi (0: none).
enclosing_decl :: fn(l: *Lowerer, fi: int, n: u32) -> u32 {
    fl := &l.c.prog.files.items[fi]
    t := &fl.parsed.tree
    pos := fl.lexed.toks.items[t.nodes.items[n].tok].pos
    best: u32 = 0
    for d in ast.list_items(t, t.nodes.items[t.root].a) {
        dn := t.nodes.items[d]
        if dn.kind != .const_decl { continue }
        if fl.lexed.toks.items[dn.tok].pos <= pos { best = d }
    }
    return best
}

// ---- the current function: registers, blocks, instructions ----------------------------------

set_file :: fn(l: *Lowerer, fi: int) {
    l.file = fi
    fl := &l.c.prog.files.items[fi]
    l.t = &fl.parsed.tree
    l.lx = &fl.lexed
    l.nodes = vec.view(&fl.parsed.tree.nodes)
    l.toks = vec.view(&fl.lexed.toks)
    an := l.c.ann.items[fi]
    l.a_ty = an.ty
    l.a_sym = an.sym
    l.a_val = an.val
}

node :: fn(l: *Lowerer, n: u32) -> ast.Node { return l.nodes[n] }

tok_pos :: fn(l: *Lowerer, t: u32) -> int { return cast(int, l.toks[t].pos) }

first_tok :: fn(l: *Lowerer, n: u32) -> u32 { return ast.first_token(l.t, n) }

list_items :: fn(l: *Lowerer, li: u32) -> []u32 { return ast.list_items(l.t, li) }

list_len :: fn(l: *Lowerer, li: u32) -> int { return ast.list_len(l.t, li) }

list_at :: fn(l: *Lowerer, li: u32, i: int) -> u32 { return ast.list_at(l.t, li, i) }

// A new register of type t.
new_reg :: fn(l: *Lowerer, t: u32) -> u32 {
    if t == 0 || types.is_absorbing(l.tt, t) { panic("lower: internal error (new_reg)") }
    vec.push(&l.regs, l.a, t)
    vec.push(&l.rflag, l.a, 0)
    return cast(u32, l.regs.n)
}

reg_ty :: fn(l: *Lowerer, r: u32) -> u32 { return l.regs.items[cast(int, r) - 1] }

is_temp :: fn(l: *Lowerer, r: u32) -> bool { return l.rflag.items[cast(int, r) - 1] == 0 }

mark_var :: fn(l: *Lowerer, r: u32) { l.rflag.items[cast(int, r) - 1] = 1 }

new_block :: fn(l: *Lowerer) -> u32 {
    k := l.bins.n
    if k < len(l.bins.items) {
        l.bins.items[k].n = 0
        l.bins.n += 1
    } else {
        vec.push(&l.bins, l.a, InsVec.{})
    }
    return cast(u32, k)
}

set_block :: fn(l: *Lowerer, k: u32) {
    l.cur = k
    l.reach = true
}

// Appends x to the current block; after a terminator, code goes to a
// fresh (unreachable) block.
emit :: fn(l: *Lowerer, x: Ins) {
    vec.push(&l.bins.items[cast(int, l.cur)], l.a, x)
    if ir.is_terminator(x.op) {
        l.cur = new_block(l)
        l.reach = false
    }
}

emit_in :: fn(l: *Lowerer, k: u32, x: Ins) { vec.push(&l.bins.items[cast(int, k)], l.a, x) }

// dst = op a, b (type t of the operands; result type rt).
op2 :: fn(l: *Lowerer, op: Op, rt: u32, t: u32, a: u32, b: u32, site: u32) -> u32 {
    d := new_reg(l, rt)
    emit(l, Ins.{ op = op, ty = t, dst = d, a = a, b = b, site = site })
    return d
}

op1 :: fn(l: *Lowerer, op: Op, rt: u32, a: u32, site: u32) -> u32 {
    d := new_reg(l, rt)
    t := reg_ty(l, a)
    if op == .cast_ || op == .trunc || op == .bitcast_ { t = rt }    // conversions: the result type (ir.md §4.3)
    emit(l, Ins.{ op = op, ty = t, dst = d, a = a, site = site })
    return d
}

jmp :: fn(l: *Lowerer, k: u32) { emit(l, Ins.{ op = .jmp, a = k }) }

br :: fn(l: *Lowerer, c: u32, t: u32, f: u32) { emit(l, Ins.{ op = .br, a = c, b = t, c = f }) }

mov :: fn(l: *Lowerer, d: u32, a: u32) {
    if d == a { return }
    emit(l, Ins.{ op = .mov, ty = reg_ty(l, d), dst = d, a = a })
}

// Moves the value of temporary r into register d; when r was produced by
// the last instruction of the current block, that instruction writes d
// directly.
assign_reg :: fn(l: *Lowerer, d: u32, r: u32) {
    if d == r { return }
    bl := &l.bins.items[cast(int, l.cur)]
    if is_temp(l, r) && bl.n > 0 && reg_ty(l, d) == reg_ty(l, r) {
        last := &bl.items[bl.n - 1]
        if last.dst == r && retargetable(last.op) {
            last.dst = d
            return
        }
    }
    mov(l, d, r)
}

retargetable :: fn(op: Op) -> bool {
    switch op {
    case .add, .sub, .mul, .div, .rem, .neg, .abs, .addw, .subw, .mulw, .and_, .or_, .xor, .not, .shl, .shr,
         .lnot, .min, .max, .eq, .ne, .lt, .le, .gt, .ge, .cast_, .trunc, .bitcast_, .extract, .extracti,
         .load, .refoff, .refidx, .subslice, .mkany, .mov:
        return true
    else:
        return false
    }
}

// ---- prologue values (cached, never written) --------------------------------------------

K_CONST : u8 : 1
K_STR : u8 : 2
K_FUNC : u8 : 3
K_ZERO : u8 : 4
K_FRAME : u8 : 5
K_BLOB : u8 : 6

cached :: fn(l: *Lowerer, k: u8, t: u32, x: u64, y: u64) -> u32 {
    for i in 0..l.cache.n {
        e := l.cache.items[i]
        if e.k == k && e.ty == t && e.x == x && e.y == y { return e.reg }
    }
    d := new_reg(l, t)
    l.rflag.items[cast(int, d) - 1] = 2
    vec.push(&l.cache, l.a, Cached.{ k = k, ty = t, x = x, y = y, reg = d })
    switch k {
    case K_CONST: emit_in(l, 0, Ins.{ op = .const_, ty = t, dst = d, a = ir.add_const(l.m, x) })
    case K_STR: emit_in(l, 0, Ins.{ op = .str_, ty = t, dst = d, a = cast(u32, x), b = cast(u32, y) })
    case K_FUNC: emit_in(l, 0, Ins.{ op = .func, ty = t, dst = d, a = cast(u32, x) })
    case K_ZERO: emit_in(l, 0, Ins.{ op = .zero, ty = t, dst = d })
    case K_FRAME: emit_in(l, 0, Ins.{ op = .frameref, ty = t, dst = d, a = cast(u32, x) })
    else: emit_in(l, 0, Ins.{ op = .blob, ty = t, dst = d, a = cast(u32, x) })
    }
    return d
}

// A constant of scalar type t with bit pattern bits (floats: f64 bits).
kint :: fn(l: *Lowerer, t: u32, bits: u64) -> u32 { return cached(l, K_CONST, t, bits, 0) }

// A string (t = T_STRING) or bytes (t = T_BYTES) constant in static data.
kstr :: fn(l: *Lowerer, b: []u8, t: u32) -> u32 {
    off := ir.data_str(l.m, b)
    return cached(l, K_STR, t, cast(u64, off), cast(u64, len(b)))
}

kzero :: fn(l: *Lowerer, t: u32) -> u32 { return cached(l, K_ZERO, t, 0, 0) }

kfunc :: fn(l: *Lowerer, t: u32, f: u32) -> u32 { return cached(l, K_FUNC, t, cast(u64, f), 0) }

// A reference (of pointer type t) to the boxes at offset off.
kframe :: fn(l: *Lowerer, t: u32, off: i64) -> u32 { return cached(l, K_FRAME, t, cast(u64, off), 0) }

// Box space for a memory local or a call-site temporary.
alloc_box :: fn(l: *Lowerer, size: i64, al: i64) -> i64 {
    a := al
    if a < 8 { a = 8 }
    l.box_size = (l.box_size + a - 1) / a * a
    off := l.box_size
    s := size
    if s == 0 { s = 1 }
    l.box_size += s
    return off
}

// ---- sites -----------------------------------------------------------------------------------

site :: fn(l: *Lowerer, kind: ir.SiteKind, t: u32, op: u8) -> u32 {
    return ir.add_site(l.m, ir.Site.{ kind = kind, op = op, file = l.file, off = tok_pos(l, t), func = l.f, notes = site_notes(l, t) })
}

// The informative lines of a trap at token t (trap.report.expansion): for
// spliced code, the quote position and the chain of invocations.
site_notes :: fn(l: *Lowerer, t: u32) -> ir.Span {
    if l.c.exps.n == 0 { return ir.Span.{} }
    x := check.tok_notes(l.c, l.file, t, l.cnode)
    if x == "" { return ir.Span.{} }
    return ir.Span.{ off = ir.data_string(l.m, x), len = cast(u32, len(x)) }
}

// A site with a condition: the source of expression n (trap.report.condition);
// in spliced code, its canonical text.
cond_site :: fn(l: *Lowerer, kind: ir.SiteKind, at: u32, n: u32) -> u32 {
    ft := first_tok(l, n)
    if l.toks[ft].flags & lex.SYNTH != 0 {
        b := str.builder(l.a)
        defer str.builder_release(&b)
        syn.write_node(l.a, l.c.names, l.tt, syn.file_tree(l.c.prog, l.file), n, &b)
        t := str.finish(&b)
        off := ir.data_string(l.m, t)
        return ir.add_site(l.m, ir.Site.{ kind = kind, file = l.file, off = tok_pos(l, at), func = l.f,
            cond = cast(int, off), cond_end = cast(int, off) + len(t), cond_data = true, notes = site_notes(l, at) })
    }
    return ir.add_site(l.m, ir.Site.{ kind = kind, file = l.file, off = tok_pos(l, at), func = l.f,
        cond = tok_pos(l, ft), cond_end = expr_end(l, ft), notes = site_notes(l, at) })
}

// The byte offset just after the expression starting at token ft: the end
// of the last token before the first token at nesting depth 0 that cannot
// continue an expression (`,` `)` `;` `{` `]` `}` or a contract keyword).
expr_end :: fn(l: *Lowerer, ft: u32) -> int { return tok_end(l, lex.expr_last(l.toks, ft)) }

// The byte offset just after token t.
tok_end :: fn(l: *Lowerer, t: u32) -> int { return lex.token_end(l.c.prog.files.items[l.file].src.bytes, l.toks[t]) }

// ---- lowering a function ----------------------------------------------------------------------

// Lowers IR function f if it is not lowered yet; false if it cannot be
// (a #foreign function, or a function whose body is not checked, has
// errors or uses an erroneous declaration).
pub lower :: fn(l: *Lowerer, f: u32) -> bool {
    fu := l.m.funcs.items[cast(int, f)]
    if fu.flags & ir.IRF_LOWERED != 0 { return true }
    if fu.flags & (ir.IRF_FOREIGN | ir.IRF_BUSY) != 0 || f == 0 { return false }
    if fu.cfn >= 0 {
        cf := l.c.fns.items[fu.cfn]
        if cf.flags & (check.F_DONE | check.F_ERRUSE) != check.F_DONE || l.c.units.items[cf.unit].err { return false }
    }
    l.m.funcs.items[cast(int, f)].flags |= ir.IRF_BUSY
    ii: u32 = 0
    if fu.cfn >= 0 { ii = l.c.fns.items[fu.cfn].ictx }
    did := false
    if ii != 0 { did = check.inst_enter(l.c, ii) }      // the instantiation's annotations
    saved := l.inst
    l.inst = cast(int, ii)
    lower_func(l, f)
    if fu.cfn >= 0 && l.c.fns.items[fu.cfn].intrin == .value_fmt { lazy_funcs(l, f) }
    l.inst = saved
    if did { check.inst_leave(l.c, ii) }
    l.m.funcs.items[cast(int, f)].flags &= ~ir.IRF_BUSY
    l.m.funcs.items[cast(int, f)].flags |= ir.IRF_LOWERED
    return true
}

// std/rt/value.formatter returns its module's `write`, which the code
// generators emit only if the program can write a value the value table
// describes (backend.close): its function values are IRI_LAZY.
lazy_funcs :: fn(l: *Lowerer, f: u32) {
    m := l.m
    fu := m.funcs.items[cast(int, f)]
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            if m.ins.items[j].op == .func { m.ins.items[j].flags |= ir.IRI_LAZY }
        }
    }
}

// ---- compile-time thunks (ir.md §8) ------------------------------------------------------------

// A nullary IR function returning expression n of file fi converted to
// type t (lowered now, from the annotations as they are).
pub thunk :: fn(l: *Lowerer, fi: int, n: u32, t: u32) -> u32 {
    f := ir.new_func(l.m, ir.Func.{ cfn = -1, tst = -1, flags = ir.IRF_THUNK | ir.IRF_BUSY, name = clone_str(l, "<compile time>"),
        file = fi, nres = 1 })
    thunk_begin(l, f, fi, t)
    l.stmt_tok = ast.first_token(l.t, n)
    v := expr_to(l, n, t)
    return thunk_end(l, f, v)
}

// A nullary IR function calling checker function fi with the constant
// arguments args (one value per parameter of its full signature; an
// instantiation's $ parameters are skipped) and returning its first result
// (of type t).
pub call_thunk :: fn(l: *Lowerer, fi: int, args: []u32, t: u32) -> u32 {
    cf := l.c.fns.items[fi]
    f := ir.new_func(l.m, ir.Func.{ cfn = -1, tst = -1, flags = ir.IRF_THUNK | ir.IRF_CALL | ir.IRF_BUSY,
        name = clone_str(l, "<compile time>"), file = cf.file, nres = 1 })
    thunk_begin(l, f, cf.file, t)
    fe := node(l, cf.node)
    l.stmt_tok = fe.tok
    regs: vec.Vec(u32)
    defer vec.free(&regs, l.a)
    for i in 0..list_len(l, fe.a) {
        if node(l, list_at(l, fe.a, i)).flags & ast.DOLLAR != 0 && cf.flags & check.F_INST != 0 { continue }
        if i >= len(args) || !known(args[i]) { panic("lower: internal error (call_thunk)") }
        vec.push(&regs, l.a, const_to(l, args[i], types.param(l.tt, cf.ty, i)))
    }
    g := func_of(l, fi)
    rt := t
    if rt == 0 { rt = T_INT }
    v := new_reg(l, rt)
    rl := one(l, v)
    if cf.ty != 0 && !types.is_absorbing(l.tt, cf.ty) && types.nresults(l.tt, cf.ty) > 1 {
        start := l.scratch.n
        vec.push(&l.scratch, l.a, v)
        for i in 1..types.nresults(l.tt, cf.ty) { vec.push(&l.scratch, l.a, new_reg(l, types.result(l.tt, cf.ty, i))) }
        rl = ir.list(l.m, l.scratch.items[start..l.scratch.n])
        l.scratch.n = start
    }
    emit(l, Ins.{ op = .call, ty = l.m.funcs.items[cast(int, g)].ty, dst = rl, a = g, b = ir.list(l.m, vec.view(&regs)),
        site = site(l, .call, l.stmt_tok, 0) })
    return thunk_end(l, f, v)
}

thunk_begin :: fn(l: *Lowerer, f: u32, fi: int, t: u32) {
    reset(l)
    l.inst = check.inst_now(l.c)
    l.f = f
    l.cfn = -1
    set_file(l, fi)
    _ = new_block(l)
    _ = new_block(l)
    set_block(l, 1)
    l.ftype = 0
    l.nres = 1
    l.err_last = false
    r := new_reg(l, t)
    mark_var(l, r)
    vec.push(&l.res, l.a, r)
}

thunk_end :: fn(l: *Lowerer, f: u32, v: u32) -> u32 {
    assign_reg(l, l.res.items[0], v)
    to_epilogue(l)
    epilogue(l, 0)
    finish(l, f)
    fu := &l.m.funcs.items[cast(int, f)]
    fu.flags &= ~ir.IRF_BUSY
    fu.flags |= ir.IRF_LOWERED
    return f
}

reset :: fn(l: *Lowerer) {
    l.bins.n = 0
    l.regs.n = 0
    l.rflag.n = 0
    l.cache.n = 0
    l.scopes.n = 0
    l.defers.n = 0
    l.loops.n = 0
    l.olds.n = 0
    l.res.n = 0
    l.box_size = 0
    l.stmt_tok = 0
    l.epi = 0
    l.trm = TRM_OFF
    l.rt_site = 0
    l.hstack.n = 0
    l.cond = false
    while l.symreg.n < l.c.syms.n {
        vec.push(&l.symreg, l.a, 0)
        vec.push(&l.symbox, l.a, 0)
    }
}

lower_func :: fn(l: *Lowerer, f: u32) {
    reset(l)
    l.f = f
    fu := l.m.funcs.items[cast(int, f)]
    l.cfn = fu.cfn
    set_file(l, fu.file)
    _ = new_block(l)     // b0: the prologue
    _ = new_block(l)     // b1: the code
    set_block(l, 1)
    body: u32 = 0
    contracts: u32 = 0
    l.ftype = fu.ty
    l.nres = fu.nres
    l.err_last = false
    l.cond = fu.flags & ir.IRF_NOTRACE != 0
    if fu.cfn >= 0 {
        cf := l.c.fns.items[fu.cfn]
        fe := node(l, cf.node)
        contracts = l.t.extra.items[fe.c]
        body = l.t.extra.items[fe.c + 1]
        l.stmt_tok = fe.tok
        // parameters %1 … %np (an instantiation's $ parameters are constants)
        k := 0
        for i in 0..list_len(l, fe.a) {
            if node(l, list_at(l, fe.a, i)).flags & ast.DOLLAR != 0 && cf.flags & check.F_INST != 0 { continue }
            if k >= fu.nparams { break }
            r := new_reg(l, types.param(l.tt, fu.ty, k))
            mark_var(l, r)
            l.symreg.items[cast(int, cf.params) + i] = r
            k += 1
        }
        for i in 0..fu.nres {
            r := new_reg(l, types.result(l.tt, fu.ty, i))
            mark_var(l, r)
            vec.push(&l.res, l.a, r)
        }
        if fu.nres > 0 { l.err_last = types.result(l.tt, fu.ty, fu.nres - 1) == T_ERROR }
        if fe.flags & ast.RESULTS_NAMED != 0 {
            np := list_len(l, fe.a)
            for i in 0..fu.nres { l.symreg.items[cast(int, cf.params) + np + i] = l.res.items[i] }
        }
    } else {
        d := node(l, l.c.tests.items[fu.tst].decl)
        body = d.b
        l.stmt_tok = d.tok
        if d.a != 0 {
            s := l.a_sym[d.a]
            r := new_reg(l, l.c.syms.items[s].ty)
            mark_var(l, r)
            l.symreg.items[cast(int, s)] = r
        }
    }
    // requires clauses, then the old() values (fn.requires.eval, fn.old.where)
    for k in list_items(l, contracts) {
        kn := node(l, k)
        if kn.flags & ast.ENSURES != 0 { continue }
        if kn.flags & ast.AUDIT != 0 && !l.audits { continue }
        l.stmt_tok = first_tok(l, kn.a)
        if trapped(l, kn.a) { continue }
        cv := cond_expr(l, kn.a)
        emit(l, Ins.{ op = .chk, ty = T_BOOL, a = cv, site = cond_site(l, .requires_, first_tok(l, kn.a), kn.a) })
    }
    for k in list_items(l, contracts) {
        kn := node(l, k)
        if kn.flags & ast.ENSURES == 0 { continue }
        if kn.flags & ast.AUDIT != 0 && !l.audits { continue }
        sc := l.cond
        l.cond = true
        collect_olds(l, kn.a)
        l.cond = sc
    }
    if fu.cfn >= 0 && l.c.fns.items[fu.cfn].code != .none_ {
        code_body(l, fu, l.c.fns.items[fu.cfn].code)
    } else {
        trace_mode(l, fu)
        if l.trm == TRM_ON { trace_plan(l, body) }
        lower_block(l, body)
    }
    // falling off the end
    if l.nres == 0 {
        to_epilogue(l)
    } else {
        emit(l, Ins.{ op = .unreachable })
    }
    epilogue(l, contracts)
    finish(l, f)
}

// The epilogue: ensures clauses (when the last result is an Error, only
// if it is ok), frame_exit, ret.
epilogue :: fn(l: *Lowerer, contracts: u32) {
    if l.epi == 0 { return }
    set_block(l, l.epi)
    has := false
    for k in list_items(l, contracts) {
        kn := node(l, k)
        if kn.flags & ast.ENSURES != 0 && (kn.flags & ast.AUDIT == 0 || l.audits) { has = true }
    }
    if has {
        done := new_block(l)
        if l.err_last {
            yes := new_block(l)
            okr := kint(l, T_ERROR, 0)
            isok := op2(l, .eq, T_BOOL, T_ERROR, l.res.items[l.nres - 1], okr, 0)
            br(l, isok, yes, done)
            set_block(l, yes)
        }
        for k in list_items(l, contracts) {
            kn := node(l, k)
            if kn.flags & ast.ENSURES == 0 || kn.flags & ast.AUDIT != 0 && !l.audits { continue }
            l.stmt_tok = first_tok(l, kn.a)
            if trapped(l, kn.a) { continue }
            cv := cond_expr(l, kn.a)
            emit(l, Ins.{ op = .chk, ty = T_BOOL, a = cv, site = cond_site(l, .ensures_, first_tok(l, kn.a), kn.a) })
        }
        jmp(l, done)
        set_block(l, done)
    }
    emit(l, Ins.{ op = .frame_exit })
    rl := ir.list(l.m, vec.view(&l.res))
    emit(l, Ins.{ op = .ret, a = rl })
}

// Jumps to the epilogue (created on first use).
to_epilogue :: fn(l: *Lowerer) {
    if l.epi == 0 { l.epi = new_block(l) }
    jmp(l, l.epi)
}

// ---- finishing: cleanups and appending to the module ------------------------------------------

finish :: fn(l: *Lowerer, f: u32) {
    m := l.m
    emit_in(l, 0, Ins.{ op = .jmp, a = 1 })
    for k in 0..l.bins.n {
        bl := &l.bins.items[k]
        if bl.n == 0 || !ir.is_terminator(bl.items[bl.n - 1].op) { vec.push(bl, l.a, Ins.{ op = .unreachable }) }
    }
    cleanup(l)
    // frame_enter / frame_exit only with boxes
    fu := &m.funcs.items[cast(int, f)]
    fu.reg0 = m.regs.n
    fu.nregs = l.regs.n
    for i in 0..l.regs.n { vec.push(&m.regs, m.a, l.regs.items[i]) }
    fu.box_size = l.box_size
    if l.box_size > 0 { fu.flags |= ir.IRF_FRAME }
    fu.block0 = m.blocks.n
    nb := 0
    for k in 0..l.bins.n {
        bl := &l.bins.items[k]
        if bl.n < 0 { continue }   // dropped (see cleanup)
        first := m.ins.n
        if nb == 0 && l.box_size > 0 {
            vec.push(&m.ins, m.a, Ins.{ op = .frame_enter, a = cast(u32, l.box_size) })
        }
        for i in 0..bl.n {
            x := bl.items[i]
            if x.op == .nop { continue }
            if x.op == .frame_exit && l.box_size == 0 { continue }
            vec.push(&m.ins, m.a, x)
        }
        vec.push(&m.blocks, m.a, ir.Block.{ first = first, n = m.ins.n - first })
        nb += 1
    }
    fu.nblocks = nb
}

// Jump threading, `jmp` to a bare `ret`, merging a block into its only
// predecessor, dropping unreachable blocks; blocks are renumbered in
// creation order (a dropped block gets n = -1).
cleanup :: fn(l: *Lowerer) {
    exit_prepass(l)
    nb := l.bins.n
    a := l.a
    fwd := vec.make(u32, a, nb)
    defer vec.free_slice(a, fwd)
    for k in 0..nb {
        fwd[k] = cast(u32, k)
        bl := l.bins.items[k]
        if k != 0 && bl.n == 1 && bl.items[0].op == .jmp { fwd[k] = bl.items[0].a }
    }
    // resolve chains (bounded: a cycle of empty jumps stays as it is)
    for k in 0..nb {
        t := fwd[k]
        steps := 0
        while fwd[cast(int, t)] != t && steps < nb {
            t = fwd[cast(int, t)]
            steps += 1
        }
        fwd[k] = t
    }
    for k in 0..nb {
        bl := &l.bins.items[k]
        x := &bl.items[bl.n - 1]
        switch x.op {
        case .jmp:
            x.a = fwd[cast(int, x.a)]
            tb := l.bins.items[cast(int, x.a)]
            if bare_ret(tb) {
                // copy the return sequence
                bl.n -= 1
                for i in 0..tb.n { vec.push(bl, a, tb.items[i]) }
            }
        case .br:
            x.b = fwd[cast(int, x.b)]
            x.c = fwd[cast(int, x.c)]
            if x.b == x.c {
                x.op = .jmp
                x.a = x.b
                x.b = 0
                x.c = 0
            }
        case .switch_:
            x.c = fwd[cast(int, x.c)]
            n := ir.list_len(l.m, x.b) / 2
            for i in 0..n {
                at := cast(int, x.b) + 2 + 2 * i
                l.m.lists.items[at] = fwd[cast(int, l.m.lists.items[at])]
            }
        else:
        }
    }
    // reachability and predecessor counts
    preds := vec.make(int, a, nb)
    defer vec.free_slice(a, preds)
    seen := vec.make(bool, a, nb)
    defer vec.free_slice(a, seen)
    work: vec.Vec(u32)
    defer vec.free(&work, a)
    vec.push(&work, a, 0)
    seen[0] = true
    while work.n > 0 {
        k := vec.pop(&work)
        x := l.bins.items[cast(int, k)].items[l.bins.items[cast(int, k)].n - 1]
        n := succ_count(l, x)
        for i in 0..n {
            t := succ(l, x, i)
            preds[cast(int, t)] += 1
            if !seen[cast(int, t)] {
                seen[cast(int, t)] = true
                vec.push(&work, a, t)
            }
        }
    }
    // merge a block into its only predecessor when it ends with jmp
    for k in 0..nb {
        if !seen[k] { continue }
        while true {
            bl := &l.bins.items[k]
            if bl.n < 1 { break }
            x := bl.items[bl.n - 1]
            if x.op != .jmp { break }
            t := cast(int, x.a)
            if t == 0 || t == k || preds[t] != 1 || !seen[t] { break }
            bl.n -= 1
            tb := l.bins.items[t]
            for i in 0..tb.n { vec.push(&l.bins.items[k], a, tb.items[i]) }
            seen[t] = false     // merged
        }
    }
    // renumber
    newk := vec.make(u32, a, nb)
    defer vec.free_slice(a, newk)
    j: u32 = 0
    for k in 0..nb {
        if seen[k] {
            newk[k] = j
            j += 1
        } else {
            l.bins.items[k].n = -1
        }
    }
    for k in 0..nb {
        if !seen[k] { continue }
        bl := &l.bins.items[k]
        x := &bl.items[bl.n - 1]
        switch x.op {
        case .jmp: x.a = newk[cast(int, x.a)]
        case .br:
            x.b = newk[cast(int, x.b)]
            x.c = newk[cast(int, x.c)]
        case .switch_:
            x.c = newk[cast(int, x.c)]
            n := ir.list_len(l.m, x.b) / 2
            for i in 0..n {
                at := cast(int, x.b) + 2 + 2 * i
                l.m.lists.items[at] = newk[cast(int, l.m.lists.items[at])]
            }
        else:
        }
    }
}

// Is b a bare return: `[frame_exit] ret`, or after the pre-pass of
// cleanup a tested `trace_exit r [frame_exit] ret`?
bare_ret :: fn(b: InsVec) -> bool {
    if b.n < 1 || b.n > 3 || b.items[b.n - 1].op != .ret { return false }
    i := 0
    if b.n == 3 || b.n == 2 && exit_if(b.items[0]) {
        if !exit_if(b.items[0]) { return false }
        i = 1
    }
    return i == b.n - 1 || b.items[i].op == .frame_exit
}

exit_if :: fn(x: Ins) -> bool { return x.op == .trace_exit && x.flags & ir.IRI_TESTED != 0 }

// The pre-pass of cleanup: a block ending a tested `trace_exit r; jmp t`, t a
// bare `[frame_exit] ret`, gets t's instructions instead of the jump, so
// that the blocks are those of a build without traces (docs/ir.md §4.10).
exit_prepass :: fn(l: *Lowerer) {
    for k in 0..l.bins.n {
        bl := &l.bins.items[k]
        if bl.n < 2 || bl.items[bl.n - 1].op != .jmp || !exit_if(bl.items[bl.n - 2]) { continue }
        tb := l.bins.items[cast(int, bl.items[bl.n - 1].a)]
        if !bare_ret(tb) || exit_if(tb.items[0]) { continue }
        bl.n -= 1
        for i in 0..tb.n { vec.push(bl, l.a, tb.items[i]) }
    }
}

succ_count :: fn(l: *Lowerer, x: Ins) -> int {
    switch x.op {
    case .jmp: return 1
    case .br: return 2
    case .switch_: return ir.list_len(l.m, x.b) / 2 + 1
    else: return 0
    }
}

succ :: fn(l: *Lowerer, x: Ins, i: int) -> u32 {
    switch x.op {
    case .jmp: return x.a
    case .br:
        if i == 0 { return x.b }
        return x.c
    else:
        n := ir.list_len(l.m, x.b) / 2
        if i == n { return x.c }
        return ir.list_at(l.m, x.b, 2 * i + 1)
    }
}

// ---- entry points for the driver and the interpreter --------------------------------------------

// The root module's main as an IR function (0: none); sets main_site
// (the exit-code site at main's name, entry.main.run). main may name a
// function declared elsewhere (`main :: run`).
pub main_func :: fn(l: *Lowerer) -> u32 {
    c := l.c
    if c.main_fn < 0 { return 0 }
    g := func_of(l, c.main_fn)
    sy := c.syms.items[c.main_sym]
    fl := &c.prog.files.items[sy.file]
    off := cast(int, fl.lexed.toks.items[sy.tok].pos)
    l.main_site = ir.add_site(l.m, ir.Site.{ kind = .exit_code, file = sy.file, off = off, func = g })
    return g
}

// The interpreter's on-demand lowering callback (ctx: the *Lowerer).
pub lower_cb :: fn(ctx: any, f: u32) -> bool {
    l := from_any(Lowerer, ctx)
    return lower(l, f)
}

// The interpreter's host capabilities (err.trace.runtime): the site of
// capability member name.
pub member_cb :: fn(ctx: any, name: string) -> u32 {
    l := from_any(Lowerer, ctx)
    return site_of_member(l, name)
}

clone_str :: fn(l: *Lowerer, s: string) -> string {
    r, e := str.clone(l.a, s)
    if e != ok { panic("out of memory") }
    return r
}
