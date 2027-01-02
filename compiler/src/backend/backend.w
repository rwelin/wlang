// backend: the program-wide part of code generation shared by the targets
// (cgen, native; docs/ir.md §9): the functions to emit (everything
// reachable from the roots, lowered on demand and cleaned, ir.clean),
// address-taken functions and the recursive components of the call graph
// (stack probes), the trap-site table and its texts.  A target keeps only
// what is specific to it.
//
// Use: init, then roots (main, the tests or the library, and the
// runtime's entry point) and root (further roots), then close; translate
// `funcs` in order; release.
mem    :: import "std/mem"
str    :: import "std/str"
vec    :: import "vec"
intern :: import "intern"
source :: import "source"
load   :: import "load"
check  :: import "check"
types  :: import "types"
ir     :: import "ir"
lower  :: import "lower"

Buf :: vec.Vec(u8)

// Per IR function flags.
PF_QUEUED : u8 : 1      // in funcs
PF_TAKEN  : u8 : 2      // its address is taken (func, blob relocation)
PF_REC    : u8 : 4      // in a recursive component of the call graph
PF_CALLS  : u8 : 8      // it calls (call, calli, callf)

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
    pub rt:     [42]u32         // the IR functions of the runtime's entry points (RT_*)
    rtm:    int                 // the module std/rt (-1: not loaded)
    fl:     vec.Vec(u8)         // per IR function: PF_*
    scc:    vec.Vec(u32)        // per IR function: its strongly connected component (1..)
    smap:   vec.Vec(u32)        // IR site -> table index (0: not yet)
    pub slist: vec.Vec(u32)     // table index -> IR site (0 unused)
    pub cl: ir.Cleaner          // ir.clean's scratch, and the definitions and reads of the registers
    // the value table (ir/values.w), when the program can write a value
    // it describes: its words and names in the static data
    pub vals:  ir.Values
    pub vw_off: u32
    pub vw_n:   u32
    pub vn_off: u32
    pub vn_len: u32
    lazy:   vec.Vec(u32)        // the IRI_LAZY functions referred to (std/rt/value.write)
    vtrap:  vec.Vec(u32)        // the types of the aggregates of trap messages
}

// The program part of a target for the checked program: an IR module and
// its lowerer, no functions yet.
pub init :: fn(prog: *load.Program, c: *check.Checker, audits: bool, instrument: bool, a: *Allocator) -> Prog {
    m, e1 := mem.new(a, ir.init(a, &c.tt))
    if e1 != ok { panic("out of memory") }
    lw, e2 := mem.new(a, lower.init(c, m, audits, instrument, a))
    if e2 != ok { panic("out of memory") }
    lw.platform = true
    p := Prog.{ a = a, prog = prog, c = c, tt = &c.tt, m = m, lw = lw, rtm = -1, vals = ir.values_init(a, &c.tt, c.names, 0) }
    for i in 0..prog.modules.n {
        if prog.modules.items[i].path == "std/rt" { p.rtm = i }
    }
    vec.push(&p.smap, a, 0)
    vec.push(&p.slist, a, 0)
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
    vec.free(&p.lazy, a)
    vec.free(&p.vtrap, a)
    ir.values_release(&p.vals)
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

// Adds IR function f (0: none) to the functions to emit.
pub root :: fn(p: *Prog, f: u32) {
    if f == 0 || flag(p, f, PF_QUEUED) { return }
    if p.m.funcs.items[cast(int, f)].flags & ir.IRF_FOREIGN != 0 { return }
    set(p, f, PF_QUEUED)
    vec.push(&p.funcs, p.a, f)
}

// The program's roots: the tests (tests) or main, and the runtime's entry
// points for the build (`runtime`); "" or why the program cannot be built.
pub roots :: fn(p: *Prog, tests: bool) -> string {
    c := p.c
    if tests {
        for i in 0..c.tests.n {
            t := lower.test_func(p.lw, i)
            vec.push(&p.tests, p.a, t)
            root(p, t)
        }
    } else {
        p.main_f = lower.main_func(p.lw)
        if p.main_f == 0 { return "the program has no main function" }
        root(p, p.main_f)
    }
    return runtime(p, tests)
}

// ---- the runtime ---------------------------------------------------------------------------

// The runtime's entry points (std/rt): `start` (`start_tests` in a test
// build) and the functions generated code calls (docs/native-aarch64.md §5).
pub RT_START        : int : 0
pub RT_TRAP         : int : 1
pub RT_TRAP_REQ     : int : 2
pub RT_TRAP_BOUNDS  : int : 3
pub RT_TRAP_SLICE   : int : 4
pub RT_TRAP_STRB    : int : 5
pub RT_TRAP_STALE   : int : 6
pub RT_TRAP_SHIFT   : int : 7
pub RT_TRAP_CAST    : int : 8
pub RT_TRAP_FCAST   : int : 9
pub RT_TRAP_ANY     : int : 10
pub RT_TRAP_MSG     : int : 11
pub RT_TRAP_STACK   : int : 12
pub RT_UNREACHABLE  : int : 13
pub RT_POISON_FN    : int : 14
pub RT_MB_TEXT      : int : 15
pub RT_MB_STR       : int : 16
pub RT_MB_INT       : int : 17
pub RT_MB_UINT      : int : 18
pub RT_MB_FLOAT     : int : 19
pub RT_MB_BOOL      : int : 20
pub RT_MB_RUNE      : int : 21
pub RT_MB_ERROR     : int : 22
pub RT_FRAME_ENTER  : int : 23
pub RT_FRAME_EXIT   : int : 24
pub RT_STREQ        : int : 25
pub RT_TYPE_NAME    : int : 26
pub RT_ERROR_NAME   : int : 27
pub RT_ERROR_MSG    : int : 28
pub RT_UTF8_DECODE  : int : 29
pub RT_PROF_NOW     : int : 30
pub RT_PROF_RECORD  : int : 31
pub RT_STATIC_KEY   : int : 32
pub RT_VALUE_WORDS  : int : 33
pub RT_VALUE_NAMES  : int : 34
pub RT_MB_VALUE     : int : 35
pub RT_TR_RET       : int : 36     // the error trace (std/rt/etrace.w)
pub RT_TR_EXIT      : int : 37
pub RT_TR_ENTER     : int : 38
pub RT_TR_RELEASE   : int : 39
pub RT_TRACE_BLOCK  : int : 40
pub RT_TRACE_SITE   : int : 41
pub N_RT            : int : 42

pub RT_NAMES :: [42]string.{
    "start", "trap", "trap_requires", "trap_bounds", "trap_slice", "trap_strb", "trap_stale", "trap_shift",
    "trap_cast", "trap_fcast", "trap_any", "trap_msg", "trap_stack", "trap_unreachable", "poison_fn",
    "mb_text", "mb_str", "mb_int", "mb_uint", "mb_float", "mb_bool", "mb_rune", "mb_error",
    "frame_enter", "frame_exit", "streq", "rt_type_name", "rt_error_name", "rt_error_message", "utf8_decode",
    "prof_now", "prof_record", "key_of", "value_words", "value_names", "mb_value",
    "tr_ret", "tr_exit", "tr_enter", "tr_release", "rt_trace_block", "rt_trace_site",
}

// The program info table the runtime reads (`info()` in std/rt): 8-byte
// fields in this order.
pub INFO_TEXT      : int : 0
pub INFO_SITES     : int : 1
pub INFO_NSITES    : int : 2
pub INFO_CALLS     : int : 3
pub INFO_NCALLS    : int : 4
pub INFO_CODE      : int : 5
pub INFO_FUNCS     : int : 6
pub INFO_NFUNCS    : int : 7
pub INFO_TNAMES    : int : 8
pub INFO_NTNAMES   : int : 9
pub INFO_ERRN      : int : 10
pub INFO_ERRM      : int : 11
pub INFO_NERRS     : int : 12
pub INFO_MAIN      : int : 13
pub INFO_MAIN_SITE : int : 14
pub INFO_TESTS     : int : 15
pub INFO_NTESTS    : int : 16
// 17: unused (it held build flags; a build with an older w1 than the
// runtime's must still find the other fields)
pub INFO_TRACE     : int : 18
pub INFO_TRACE_N   : int : 19
pub INFO_SUMMARY   : int : 20
pub INFO_SUMMARY_N : int : 21
pub INFO_OK        : int : 22
pub INFO_NOERR     : int : 23
pub INFO_STATIC    : int : 24
pub INFO_CODE_END  : int : 25
pub INFO_KEYS      : int : 26
pub INFO_NKEYS     : int : 27
pub N_INFO         : int : 28

// Finds the runtime's entry points and makes the build's entry roots: start
// (start_tests with tests) and the
// traps nearly every function may call (trap, trap_stale, trap_stack).
// The other entry points are roots when the code calls them (scan,
// rt_calls); "" or why the program cannot be built.
runtime :: fn(p: *Prog, tests: bool) -> string {
    c := p.c
    if p.rtm < 0 { return "the runtime module std/rt is missing" }
    for fi in 0..c.fns.n {
        f := c.fns.items[fi]
        if f.module != p.rtm || f.sym == 0 || f.outer >= 0 { continue }
        if f.flags & (check.F_GENERIC | check.F_FOREIGN) != 0 || f.flags & check.F_DONE == 0 { continue }
        nm := intern.name(c.names, c.syms.items[f.sym].name)
        for k in 0..N_RT {
            want := RT_NAMES[k]
            if k == RT_START && tests { want = "start_tests" }
            if want == nm { p.rt[k] = lower.func_of(p.lw, fi) }
        }
    }
    for k in 0..N_RT {
        if p.rt[k] == 0 {
            b := str.builder(p.a)
            _ = str.append(&b, "the runtime std/rt has no function ")
            _ = str.append(&b, RT_NAMES[k])
            return str.finish(&b)
        }
    }
    root(p, p.rt[RT_START])
    root(p, p.rt[RT_TRAP])
    root(p, p.rt[RT_TRAP_STALE])
    root(p, p.rt[RT_TRAP_STACK])
    return ""
}

// The IR function of runtime entry point k, which the generated code
// calls: rt_calls must have made it a root.
pub rt_func :: fn(p: *Prog, k: int) -> u32 {
    f := p.rt[k]
    if !flag(p, f, PF_QUEUED) { panic("backend: the runtime's % is called but not emitted (rt_calls)", RT_NAMES[k]) }
    return f
}

// Makes runtime entry point k a root.
need :: fn(p: *Prog, k: int) { root(p, p.rt[k]) }

// Makes the runtime's entry points the code generators may call for
// instruction x of IR function f roots (a superset of what both call: the
// traps of its checks, message arguments, frame region, instrumentation,
// string comparison, names, poison functions).
rt_calls :: fn(p: *Prog, f: u32, x: ir.Ins) {
    m := p.m
    tt := p.tt
    switch x.op {
    case .chkbounds: need(p, RT_TRAP_BOUNDS)
    case .chkslice: need(p, RT_TRAP_SLICE)
    case .chkstrb: need(p, RT_TRAP_STRB)
    case .chktid: need(p, RT_TRAP_ANY)
    case .chk: need(p, RT_TRAP_REQ)
    case .trap:
        need(p, RT_TRAP_MSG)
        for k in RT_MB_TEXT..RT_MB_ERROR + 1 {
            if k != RT_MB_FLOAT { need(p, k) }
        }
        for i in 0..ir.list_len(m, x.a) {
            t := ir.reg_type(m, f, ir.list_at(m, x.a, i))
            if ir.class(tt, t) == .float_ { need(p, RT_MB_FLOAT) }
            if trap_value(p, t) {
                need(p, RT_MB_VALUE)
                vec.push(&p.vtrap, p.a, t)
            }
        }
    case .shl, .shr: need(p, RT_TRAP_SHIFT)
    case .cast_:
        need(p, RT_TRAP_CAST)
        if ir.class(tt, ir.reg_type(m, f, x.a)) == .float_ { need(p, RT_TRAP_FCAST) }
    case .eq, .ne:     // strings have no ordering (E0446)
        if types.kind(tt, types.base(tt, x.ty)) == .string { need(p, RT_STREQ) }
    case .unreachable: need(p, RT_UNREACHABLE)
    case .frame_enter: need(p, RT_FRAME_ENTER)
    case .frame_exit: need(p, RT_FRAME_EXIT)
    case .func:
        if x.a == 0 { need(p, RT_POISON_FN) }
    case .trace_ret_if, .trace_ret: need(p, RT_TR_RET)
    case .trace_exit_if, .trace_exit:
        need(p, RT_TR_EXIT)
    case .trace_enter: need(p, RT_TR_ENTER)
    case .trace_release, .trace_release_ok: need(p, RT_TR_RELEASE)
    case .intrin:
        need(p, RT_UNREACHABLE)
        switch cast(ir.Intrin, truncate(u8, x.a)) {
        case .type_name: need(p, RT_TYPE_NAME)
        case .error_name: need(p, RT_ERROR_NAME)
        case .error_message: need(p, RT_ERROR_MSG)
        case .utf8_decode: need(p, RT_UTF8_DECODE)
        case .static_key: need(p, RT_STATIC_KEY)
        case .prof_now: need(p, RT_PROF_NOW)
        case .prof_record: need(p, RT_PROF_RECORD)
        case .value_words: need(p, RT_VALUE_WORDS)
        case .value_names: need(p, RT_VALUE_NAMES)
        case .trace_block: need(p, RT_TRACE_BLOCK)
        case .trace_site: need(p, RT_TRACE_SITE)
        else:
        }
    else:
    }
}

// Is runtime entry point k called by the code (a root)?
pub rt_used :: fn(p: *Prog, k: int) -> bool { return p.rt[k] != 0 && flag(p, p.rt[k], PF_QUEUED) }

// Is IR function f part of the runtime (std/rt)?
pub in_runtime :: fn(p: *Prog, f: u32) -> bool {
    cf := p.m.funcs.items[cast(int, f)].cfn
    return cf >= 0 && p.c.fns.items[cf].module == p.rtm
}

// Lowers and cleans everything reachable from the roots, then analyses
// the call graph; "" or why the program cannot be built.  A reference to
// a #foreign function fails with message `foreign` unless it is "".
pub close :: fn(p: *Prog, foreign: string) -> string {
    k := 0
    lazy := false
    while true {
        while k < p.funcs.n {
            f := p.funcs.items[k]
            k += 1
            if !lower.lower(p.lw, f) { return "a reachable function could not be lowered" }
            ir.clean(&p.cl, p.m, f)
            if !scan(p, f) && foreign != "" { return foreign }
        }
        if lazy || p.lazy.n == 0 || !flag(p, p.rt[RT_MB_VALUE], PF_QUEUED) && !writes_values(p) { break }
        // the program can write a value the table describes: std/rt/value.write
        lazy = true
        for f in vec.view(&p.lazy) { taken(p, f) }
    }
    not_lazy(p)
    if flag(p, p.rt[RT_VALUE_WORDS], PF_QUEUED) || flag(p, p.rt[RT_VALUE_NAMES], PF_QUEUED) { value_table(p) }
    analyse(p)
    return ""
}

// ---- the value table (std/rt/value, ir/values.w) ---------------------------------------------

// Is t, the type of an argument of a trap message, written from the value
// table (by mb_value)?
trap_value :: fn(p: *Prog, t: u32) -> bool {
    k := types.kind(p.tt, types.base(p.tt, t))
    return k != .enum_t && ir.described(k)
}

// Does code outside the runtime pass a value whose type the value table
// describes to a ..any parameter?  Only then are the functions that
// write from the table emitted (the `to_any` of a capability's data
// alone does not need them: trap.format.to_any).
writes_values :: fn(p: *Prog) -> bool {
    m := p.m
    for f in vec.view(&p.funcs) {
        if in_runtime(p, f) { continue }
        fu := m.funcs.items[cast(int, f)]
        for k in 0..fu.nblocks {
            bl := m.blocks.items[fu.block0 + k]
            for j in bl.first..bl.first + bl.n {
                x := m.ins.items[j]
                if x.op == .mkany && x.flags & ir.IRI_VARG != 0 && ir.value_needed(p.tt, m.tid_type.items[cast(int, x.b)]) {
                    return true
                }
            }
        }
    }
    return false
}

// An IRI_LAZY function that is not emitted: its function value is zero
// (std/rt/value.formatter is none).
not_lazy :: fn(p: *Prog) {
    m := p.m
    for f in vec.view(&p.funcs) {
        fu := m.funcs.items[cast(int, f)]
        for k in 0..fu.nblocks {
            bl := m.blocks.items[fu.block0 + k]
            for j in bl.first..bl.first + bl.n {
                x := &m.ins.items[j]
                if x.op == .func && x.flags & ir.IRI_LAZY != 0 && !flag(p, x.a, PF_QUEUED) {
                    x.op = .zero
                    x.a = 0
                }
            }
        }
    }
}

// Builds the value table: the types of the anys made outside the runtime
// and of the aggregates of trap messages.
value_table :: fn(p: *Prog) {
    m := p.m
    ir.values_release(&p.vals)
    p.vals = ir.values_init(p.a, p.tt, p.c.names, m.tname.n)
    for f in vec.view(&p.funcs) {
        if in_runtime(p, f) { continue }
        fu := m.funcs.items[cast(int, f)]
        for k in 0..fu.nblocks {
            bl := m.blocks.items[fu.block0 + k]
            for j in bl.first..bl.first + bl.n {
                x := m.ins.items[j]
                if x.op == .mkany { ir.value_root(&p.vals, x.b, m.tid_type.items[cast(int, x.b)]) }
            }
        }
    }
    for t in vec.view(&p.vtrap) { _ = ir.value_node(&p.vals, t) }
    p.vw_off = ir.data_words(m, vec.view(&p.vals.words))
    p.vw_n = cast(u32, p.vals.words.n)
    p.vn_off = ir.data_str(m, vec.view(&p.vals.names))
    p.vn_len = cast(u32, p.vals.names.n)
}

// The node of the value table that describes t, an aggregate of a trap
// message (rt_calls made it).
pub trap_node :: fn(p: *Prog, t: u32) -> u32 { return ir.value_node(&p.vals, t) }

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
                set(p, f, PF_CALLS)
            case .calli:
                set(p, f, PF_CALLS)
            case .callf:
                ok = false
                set(p, f, PF_CALLS)
            case .func:
                if is_foreign(p, x.a) { ok = false }
                if x.flags & ir.IRI_LAZY != 0 { vec.push(&p.lazy, p.a, x.a) } else { taken(p, x.a) }
            case .blob:
                b := m.blobs.items[cast(int, x.a)]
                for r in b.reloc0..b.reloc0 + b.nrelocs {
                    rl := m.relocs.items[r]
                    if rl.kind == ir.RELOC_FN && rl.target != 0 {
                        if is_foreign(p, rl.target) { ok = false }
                        taken(p, rl.target)
                    } else if rl.kind != ir.RELOC_STR && rl.kind != ir.RELOC_POISON_PTR {
                        need(p, RT_POISON_FN)
                    }
                }
            else:
            }
            rt_calls(p, f, x)
        }
    }
    return ok
}

// Does IR function f call (call, calli, callf)?
pub calls :: fn(p: *Prog, f: u32) -> bool { return flag(p, f, PF_CALLS) }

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
// kind, location (FILE:LINE:COL), function, condition source and notes
// ("" for none), and whether the function is in std (its traps get a
// "called from" line, trap.report.std_caller).  The runtimes' trap
// reports print them (spec §17.3).
pub SiteText :: struct {
    pub kind: ir.Span
    pub loc:  ir.Span
    pub func: ir.Span
    pub cond: ir.Span
    pub notes: ir.Span      // trap.report.expansion
    pub std:  bool
}

pub site_text :: fn(p: *Prog, i: int) -> SiteText {
    m := p.m
    a := p.a
    st := m.sites.items[cast(int, p.slist.items[i])]
    r := SiteText.{ kind = text(p, ir.report_kind(st.kind)) }
    if st.file < 0 { return r }
    f := &p.prog.files.items[st.file]
    loc := str.builder(a)
    source.write_pos(&loc, &f.src, a, st.off)
    l := str.finish(&loc)
    r.loc = text(p, l)
    str.free(a, l)
    fu := m.funcs.items[cast(int, st.func)]
    r.func = text(p, fu.name)
    if st.name.len > 0 { r.func = st.name }
    r.std = fu.flags & ir.IRF_STD != 0
    // a record of the runtime: the capability member (err.trace.read)
    if st.kind == .trace_ && st.has_fmt { r.func = ir.Span.{ off = st.fmt, len = st.fmt_len } }
    r.notes = st.notes
    t := ir.site_cond(m, st, f.src.bytes, a)
    if len(t) > 0 { r.cond = ir.Span.{ off = ir.data_str(m, t), len = cast(u32, len(t)) } }
    vec.free_slice(a, t)
    return r
}

// The static data span of text t (deduplicated).
pub text :: fn(p: *Prog, t: string) -> ir.Span {
    return ir.Span.{ off = ir.data_string(p.m, t), len = cast(u32, len(t)) }
}

