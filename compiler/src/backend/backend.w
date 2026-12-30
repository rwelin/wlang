// backend: the program-wide part of code generation shared by the targets
// (cgen, native; docs/ir.md §9): the functions to emit (everything
// reachable from the roots, lowered on demand and cleaned, ir.clean),
// address-taken functions and the recursive components of the call graph
// (stack probes), the trap-site table and its texts.  A target keeps only
// what is specific to it.
//
// Use: init, then exclude (functions the target compiles inline), roots
// (main, the tests or the library) and root (further roots), then close;
// translate `funcs` in order; release.
mem    :: import "std/mem"
vec    :: import "vec"
source :: import "source"
load   :: import "load"
check  :: import "check"
types  :: import "types"
ir     :: import "ir"
lower  :: import "lower"

Buf :: vec.Vec(u8)

// Per IR function flags.
PF_QUEUED : u8 : 1      // in funcs
PF_SKIP   : u8 : 2      // never emitted (exclude)
PF_TAKEN  : u8 : 4      // its address is taken (func, blob relocation)
PF_REC    : u8 : 8      // in a recursive component of the call graph

pub Prog :: struct {
    pub a:      *Allocator
    pub prog:   *load.Program
    pub c:      *check.Checker
    pub tt:     *types.Table
    pub m:      *ir.Module
    pub lw:     *lower.Lowerer
    pub funcs:  vec.Vec(u32)    // IR functions to emit, in discovery order
    pub main_f: u32             // the main function (0: tests or library)
    pub tests:  vec.Vec(u32)    // the test functions (tests)
    pub errs:   [10]u32         // the core error ids (lower.core_errors)
    fl:     vec.Vec(u8)         // per IR function: PF_*
    scc:    vec.Vec(u32)        // per IR function: its strongly connected component (1..)
    smap:   vec.Vec(u32)        // IR site -> table index (0: not yet)
    pub slist: vec.Vec(u32)     // table index -> IR site (0 unused)
    cl:     ir.Cleaner
}

// The program part of a target for the checked program: an IR module and
// its lowerer, no functions yet.
pub init :: fn(prog: *load.Program, c: *check.Checker, audits: bool, instrument: bool, a: *Allocator) -> Prog {
    m, e1 := mem.new(a, ir.init(a, &c.tt))
    if e1 != ok { panic("out of memory") }
    lw, e2 := mem.new(a, lower.init(c, m, audits, instrument, a))
    if e2 != ok { panic("out of memory") }
    p := Prog.{ a = a, prog = prog, c = c, tt = &c.tt, m = m, lw = lw }
    vec.push(&p.smap, a, 0)
    vec.push(&p.slist, a, 0)
    lower.core_errors(lw, &p.errs)
    return p
}

pub release :: fn(p: *Prog) {
    a := p.a
    vec.free(&p.funcs, a)
    vec.free(&p.tests, a)
    vec.free(&p.fl, a)
    vec.free(&p.scc, a)
    vec.free(&p.smap, a)
    vec.free(&p.slist, a)
    ir.cleaner_release(&p.cl, a)
    lower.release(p.lw)
    mem.free(a, p.lw)
    ir.release(p.m)
    mem.free(a, p.m)
}

grow :: fn(p: *Prog) {
    while p.fl.n < p.m.funcs.n {
        vec.push(&p.fl, p.a, 0)
        vec.push(&p.scc, p.a, 0)
    }
}

flag :: fn(p: *Prog, f: u32, k: u8) -> bool {
    grow(p)
    return p.fl.items[cast(int, f)] & k != 0
}

set :: fn(p: *Prog, f: u32, k: u8) {
    grow(p)
    p.fl.items[cast(int, f)] |= k
}

// IR function f is never emitted (the target compiles its calls inline).
pub exclude :: fn(p: *Prog, f: u32) { set(p, f, PF_SKIP) }

// Adds IR function f (0: none) to the functions to emit.
pub root :: fn(p: *Prog, f: u32) {
    if f == 0 || flag(p, f, PF_QUEUED | PF_SKIP) { return }
    if p.m.funcs.items[cast(int, f)].flags & ir.IRF_FOREIGN != 0 { return }
    set(p, f, PF_QUEUED)
    vec.push(&p.funcs, p.a, f)
}

// The program's roots: the tests (tests), every function of the root
// module (lib) or main; "" or why the program cannot be built.
pub roots :: fn(p: *Prog, tests: bool, lib: bool) -> string {
    c := p.c
    if tests {
        for i in 0..c.tests.n {
            t := lower.test_func(p.lw, i)
            vec.push(&p.tests, p.a, t)
            root(p, t)
        }
    } else if lib {
        for fi in 0..c.fns.n {
            f := c.fns.items[fi]
            if f.module != 0 { continue }
            if f.flags & (check.F_GENERIC | check.F_FOREIGN) != 0 || f.flags & check.F_DONE == 0 { continue }
            if check.ct_only(c, fi) { continue }
            root(p, lower.func_of(p.lw, fi))
        }
    } else {
        p.main_f = lower.main_func(p.lw)
        if p.main_f == 0 { return "the program has no main function" }
        root(p, p.main_f)
    }
    return ""
}

// Lowers and cleans everything reachable from the roots, then analyses
// the call graph; "" or why the program cannot be built.  A reference to
// a #foreign function fails with message `foreign` unless it is "".
pub close :: fn(p: *Prog, foreign: string) -> string {
    k := 0
    while k < p.funcs.n {
        f := p.funcs.items[k]
        k += 1
        if !lower.lower(p.lw, f) { return "a reachable function could not be lowered" }
        ir.clean(&p.cl, p.m, f)
        if !scan(p, f) && foreign != "" { return foreign }
    }
    analyse(p)
    return ""
}

// Is IR function f #foreign?
is_foreign :: fn(p: *Prog, f: u32) -> bool {
    return f != 0 && p.m.funcs.items[cast(int, f)].flags & ir.IRF_FOREIGN != 0
}

taken :: fn(p: *Prog, f: u32) {
    root(p, f)
    set(p, f, PF_TAKEN)
}

// Queues the functions IR function f refers to; false if it refers to a
// #foreign function.
scan :: fn(p: *Prog, f: u32) -> bool {
    m := p.m
    ok := true
    fu := m.funcs.items[cast(int, f)]
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        for j in bl.first..bl.first + bl.n {
            x := m.ins.items[j]
            switch x.op {
            case .call:
                root(p, x.a)
            case .callf:
                ok = false
            case .func:
                if is_foreign(p, x.a) { ok = false }
                taken(p, x.a)
            case .blob:
                b := m.blobs.items[cast(int, x.a)]
                for r in b.reloc0..b.reloc0 + b.nrelocs {
                    rl := m.relocs.items[r]
                    if rl.kind == ir.RELOC_FN {
                        if is_foreign(p, rl.target) { ok = false }
                        taken(p, rl.target)
                    }
                }
            else:
            }
        }
    }
    return ok
}

// Is IR function f's address taken?
pub is_taken :: fn(p: *Prog, f: u32) -> bool { return flag(p, f, PF_TAKEN) }

// Is IR function f in a recursive component of the call graph (it checks
// the stack at entry)?
pub recursive :: fn(p: *Prog, f: u32) -> bool { return flag(p, f, PF_REC) }

// The strongly connected component of IR function f in the call graph.
pub component :: fn(p: *Prog, f: u32) -> u32 { return p.scc.items[cast(int, f)] }

// The strongly connected components of the call graph of the emitted
// functions (Tarjan's algorithm, iterative).  An indirect call goes to
// every address-taken function of its type.
analyse :: fn(p: *Prog) {
    m := p.m
    a := p.a
    grow(p)
    n := m.funcs.n
    tk: vec.Vec(u32)
    defer vec.free(&tk, a)
    for f in vec.view(&p.funcs) {
        if is_taken(p, f) { vec.push(&tk, a, f) }
    }
    index := vec.make(u32, a, n)
    defer vec.free_slice(a, index)
    low := vec.make(u32, a, n)
    defer vec.free_slice(a, low)
    onst := vec.make(u8, a, n)
    defer vec.free_slice(a, onst)
    st: vec.Vec(u32)
    defer vec.free(&st, a)
    // call stack frames: (function, edge cursor)
    cf: vec.Vec(u32)
    defer vec.free(&cf, a)
    cc: vec.Vec(int)
    defer vec.free(&cc, a)
    edges: vec.Vec(u32)
    defer vec.free(&edges, a)
    estart := vec.make(int, a, n + 1)
    defer vec.free_slice(a, estart)
    eend := vec.make(int, a, n + 1)
    defer vec.free_slice(a, eend)
    self := vec.make(u8, a, n)
    defer vec.free_slice(a, self)
    for f in vec.view(&p.funcs) {
        fu := m.funcs.items[cast(int, f)]
        estart[cast(int, f)] = edges.n
        for k in 0..fu.nblocks {
            bl := m.blocks.items[fu.block0 + k]
            for j in bl.first..bl.first + bl.n {
                x := m.ins.items[j]
                if x.op == .call {
                    if !flag(p, x.a, PF_QUEUED) { continue }
                    vec.push(&edges, a, x.a)
                    if x.a == f { self[cast(int, f)] = 1 }
                } else if x.op == .calli {
                    ft := types.base(p.tt, ir.reg_type(m, f, x.a))
                    for t in vec.view(&tk) {
                        if m.funcs.items[cast(int, t)].ty == ft {
                            vec.push(&edges, a, t)
                            if t == f { self[cast(int, f)] = 1 }
                        }
                    }
                }
            }
        }
        eend[cast(int, f)] = edges.n
    }
    comp: vec.Vec(u32)
    defer vec.free(&comp, a)
    counter: u32 = 1
    nscc: u32 = 0
    for root_ in vec.view(&p.funcs) {
        if index[cast(int, root_)] != 0 { continue }
        vec.push(&cf, a, root_)
        vec.push(&cc, a, estart[cast(int, root_)])
        index[cast(int, root_)] = counter
        low[cast(int, root_)] = counter
        counter += 1
        vec.push(&st, a, root_)
        onst[cast(int, root_)] = 1
        while cf.n > 0 {
            v := cf.items[cf.n - 1]
            e := cc.items[cc.n - 1]
            if e < eend[cast(int, v)] {
                cc.items[cc.n - 1] = e + 1
                w := edges.items[e]
                if index[cast(int, w)] == 0 {
                    index[cast(int, w)] = counter
                    low[cast(int, w)] = counter
                    counter += 1
                    vec.push(&st, a, w)
                    onst[cast(int, w)] = 1
                    vec.push(&cf, a, w)
                    vec.push(&cc, a, estart[cast(int, w)])
                } else if onst[cast(int, w)] != 0 {
                    if index[cast(int, w)] < low[cast(int, v)] { low[cast(int, v)] = index[cast(int, w)] }
                }
                continue
            }
            // v is done
            cf.n -= 1
            cc.n -= 1
            if cf.n > 0 {
                q := cf.items[cf.n - 1]
                if low[cast(int, v)] < low[cast(int, q)] { low[cast(int, q)] = low[cast(int, v)] }
            }
            if low[cast(int, v)] == index[cast(int, v)] {
                nscc += 1
                c0 := comp.n
                while true {
                    w := vec.pop(&st)
                    onst[cast(int, w)] = 0
                    p.scc.items[cast(int, w)] = nscc
                    vec.push(&comp, a, w)
                    if w == v { break }
                }
                if comp.n - c0 > 1 || self[cast(int, v)] != 0 {
                    for j in c0..comp.n { set(p, comp.items[j], PF_REC) }
                }
                comp.n = c0
            }
        }
    }
}

// ---- sites ---------------------------------------------------------------------------------

// The table index of IR site k (0 for none), allocated on first use.
pub site :: fn(p: *Prog, k: u32) -> u32 {
    if k == 0 { return 0 }
    while p.smap.n < p.m.sites.n { vec.push(&p.smap, p.a, 0) }
    if p.smap.items[cast(int, k)] == 0 {
        p.smap.items[cast(int, k)] = cast(u32, p.slist.n)
        vec.push(&p.slist, p.a, k)
    }
    return p.smap.items[cast(int, k)]
}

// The texts of the site with table index i (≥ 1) as static data spans:
// kind, location (FILE:LINE:COL), function and condition source ("" for
// none).  The runtimes' trap reports print them (spec §17.3).
pub SiteText :: struct {
    pub kind: ir.Span
    pub loc:  ir.Span
    pub func: ir.Span
    pub cond: ir.Span
}

pub site_text :: fn(p: *Prog, i: int) -> SiteText {
    m := p.m
    a := p.a
    st := m.sites.items[cast(int, p.slist.items[i])]
    kind := ir.site_name(st.kind)
    if st.kind == .audit_ { kind = "assert" }
    r := SiteText.{ kind = text(p, kind) }
    if st.file < 0 { return r }
    f := &p.prog.files.items[st.file]
    loc: Buf
    defer vec.free(&loc, a)
    if len(f.src.display) > 0 {
        for i2 in 0..len(f.src.display) { vec.push(&loc, a, f.src.display[i2]) }
    }
    line, col := source.line_col(&f.src, a, st.off)
    vec.push(&loc, a, ':')
    put_dec(&loc, a, cast(u64, line))
    vec.push(&loc, a, ':')
    put_dec(&loc, a, cast(u64, col))
    r.loc = ir.Span.{ off = ir.data_str(m, vec.view(&loc)), len = cast(u32, loc.n) }
    r.func = text(p, m.funcs.items[cast(int, st.func)].name)
    if st.cond_end > st.cond && (st.kind == .assert_ || st.kind == .audit_ || st.kind == .requires_ || st.kind == .ensures_) {
        t := ir.cond_text(a, f.src.bytes[st.cond..st.cond_end])
        r.cond = ir.Span.{ off = ir.data_str(m, t), len = cast(u32, len(t)) }
        vec.free_slice(a, t)
    }
    return r
}

// The static data span of text t (deduplicated).
pub text :: fn(p: *Prog, t: string) -> ir.Span {
    return ir.Span.{ off = ir.data_string(p.m, t), len = cast(u32, len(t)) }
}

// Appends the decimal digits of x.
pub put_dec :: fn(b: *Buf, a: *Allocator, x: u64) {
    tmp: [20]u8
    i := 20
    y := x
    while true {
        i -= 1
        tmp[i] = truncate(u8, y % 10) + '0'
        y /= 10
        if y == 0 { break }
    }
    for k in i..20 { vec.push(b, a, tmp[k]) }
}
