// native: the linux-aarch64 target (spec §14.11; docs/native-aarch64.md):
// the IR of a checked program -> one static ELF64 executable, written
// directly (own instruction encoder, own ELF writer; no assembler, linker
// or C library).
//
// Files:
// - native.w (this file): the generator context, the functions to emit
//   (everything reachable from the entry point, lowered on demand: main or
//   the tests, and the runtime std/rt), the runtime's entry stubs, the
//   read-only data (static data, blobs, sites, call table, program info),
//   relocations and the layout of the executable.
// - a64.w: instruction encodings.
// - func.w: the translation of one IR function.
// - ra.w: liveness and register allocation.
// - elf.w: the ELF file.
//
// The runtime (traps, heap, frame region, System, test runner,
// instrumentation) is W code in std/rt, compiled with the program; the
// interface between generated code and the runtime is the RT_* functions
// below and the program info table (`Info` in std/rt).
str    :: import "std/str"
mem    :: import "std/mem"
raw    :: import "std/raw"
vec    :: import "vec"
intern :: import "intern"
source :: import "source"
load   :: import "load"
check  :: import "check"
types  :: import "types"
ir     :: import "ir"
lower  :: import "lower"
lex    :: import "lex"

Op :: ir.Op

pub Options :: struct {
    pub audits:      bool
    pub instrument:  bool
    pub trace_out:   string
    pub summary_out: string
    pub tests:       bool       // the test runner instead of main
    pub all:         bool       // --test --all: the tests of every non-std module
}

pub Result :: struct {
    pub bin: []u8       // the executable (allocated with the generator's allocator)
    pub msg: string     // "" or why the program cannot be built
}

// Addresses: one PT_LOAD segment (read + execute) at BASE holding the ELF
// headers, the code, the read-only data and the static data region.
BASE     : u64 : 0x400000
CODE_OFF : u64 : 0x100

// Relocation kinds and targets.
RK_CALL : u8 : 1        // bl / b at `at` (a code word)
RK_ADR  : u8 : 2        // adrp at `at`, add at `at + 1`
TK_FUNC : u8 : 1        // IR function `target` (+ add bytes)
TK_RO   : u8 : 2        // read-only data offset `add`
TK_ST   : u8 : 3        // static data region offset `add`
TK_CODE : u8 : 4        // code word index `add`
TK_INFO : u8 : 5        // the program info table

Rel :: struct {
    at:     int
    kind:   u8
    tk:     u8
    target: u32
    add:    i64
}

// An 8-byte absolute address stored in the read-only data at offset `at`.
DRel :: struct {
    at:     int
    tk:     u8
    target: u32
    add:    i64
}

// Runtime functions called by generated code (std/rt; see docs/native-aarch64.md).
RT_START        : int : 0
RT_TRAP         : int : 1
RT_TRAP_REQ     : int : 2
RT_TRAP_BOUNDS  : int : 3
RT_TRAP_SLICE   : int : 4
RT_TRAP_STRB    : int : 5
RT_TRAP_STALE   : int : 6
RT_TRAP_SHIFT   : int : 7
RT_TRAP_CAST    : int : 8
RT_TRAP_FCAST   : int : 9
RT_TRAP_ANY     : int : 10
RT_TRAP_MSG     : int : 11
RT_TRAP_STACK   : int : 12
RT_UNREACHABLE  : int : 13
RT_POISON_FN    : int : 14
RT_MB_TEXT      : int : 15
RT_MB_STR       : int : 16
RT_MB_INT       : int : 17
RT_MB_UINT      : int : 18
RT_MB_FLOAT     : int : 19
RT_MB_BOOL      : int : 20
RT_MB_RUNE      : int : 21
RT_MB_ERROR     : int : 22
RT_FRAME_ENTER  : int : 23
RT_FRAME_EXIT   : int : 24
RT_STREQ        : int : 25
RT_TYPE_NAME    : int : 26
RT_ERROR_NAME   : int : 27
RT_ERROR_MSG    : int : 28
RT_UTF8_DECODE  : int : 29
RT_FMT_F64      : int : 30
RT_ZONE_BEGIN   : int : 31
RT_ZONE_END     : int : 32
RT_COUNT        : int : 33
N_RT            : int : 34

RT_NAMES :: [34]string.{
    "start", "trap", "trap_requires", "trap_bounds", "trap_slice", "trap_strb", "trap_stale", "trap_shift",
    "trap_cast", "trap_fcast", "trap_any", "trap_msg", "trap_stack", "trap_unreachable", "poison_fn",
    "mb_text", "mb_str", "mb_int", "mb_uint", "mb_float", "mb_bool", "mb_rune", "mb_error",
    "frame_enter", "frame_exit", "streq", "rt_type_name", "rt_error_name", "rt_error_message", "utf8_decode",
    "fmt_f64", "zone_begin", "zone_end", "count",
}

// Runtime intrinsics: std/rt functions whose calls are compiled inline.
IN_SYSCALL     : u8 : 1
IN_TP          : u8 : 2
IN_SET_TP      : u8 : 3
IN_FP          : u8 : 4
IN_CTX_SAVE    : u8 : 5
IN_CTX_RESTORE : u8 : 6
IN_INFO        : u8 : 7
N_INTR         : int : 8

INTR_NAMES :: [8]string.{ "", "syscall", "tp", "set_tp", "fp", "ctx_save", "ctx_restore", "info" }

// Call table flags (with the site index in the low 30 bits).
CALL_USER : u32 : 0x8000_0000     // the call is in a non-std function
CALL_RT   : u32 : 0x4000_0000     // the call is in the runtime (std/rt)

// The program info table (`Info` in std/rt): 8-byte fields in this order.
INFO_TEXT      : int : 0
INFO_SITES     : int : 1
INFO_NSITES    : int : 2
INFO_CALLS     : int : 3
INFO_NCALLS    : int : 4
INFO_CODE      : int : 5
INFO_FUNCS     : int : 6
INFO_NFUNCS    : int : 7
INFO_TNAMES    : int : 8
INFO_NTNAMES   : int : 9
INFO_ERRN      : int : 10
INFO_ERRM      : int : 11
INFO_NERRS     : int : 12
INFO_CORE_ERRS : int : 13
INFO_MAIN      : int : 14
INFO_MAIN_SITE : int : 15
INFO_TESTS     : int : 16
INFO_NTESTS    : int : 17
INFO_FLAGS     : int : 18
INFO_TRACE     : int : 19
INFO_TRACE_N   : int : 20
INFO_SUMMARY   : int : 21
INFO_SUMMARY_N : int : 22
INFO_OK        : int : 23
INFO_NOERR     : int : 24
INFO_STATIC    : int : 25
INFO_CODE_END  : int : 26
N_INFO         : int : 27

Buf :: vec.Vec(u8)

Gen :: struct {
    a:     *Allocator
    m:     *ir.Module
    tt:    *types.Table
    c:     *check.Checker
    prog:  *load.Program
    lw:    *lower.Lowerer
    o:     Options
    // output
    code:  vec.Vec(u32)
    rels:  vec.Vec(Rel)
    ro:    Buf                  // read-only data (after the code)
    drels: vec.Vec(DRel)
    calls: vec.Vec(u64)         // (return word index << 32) | site | CALL_* flags
    // functions
    emit:   vec.Vec(u32)        // IR functions to emit, in discovery order
    fstate: vec.Vec(u8)         // per IR function: 1 queued
    fentry: vec.Vec(i64)        // per IR function: word index of its entry (-1: none)
    fintr:  vec.Vec(u8)         // per IR function: IN_* of a runtime intrinsic
    ftaken: vec.Vec(u8)         // per IR function: address taken
    frec:   vec.Vec(u8)         // per IR function: in a recursive component (stack checks)
    frt:    vec.Vec(u8)         // per IR function: belongs to std/rt
    rtf:    [34]u32             // IR functions of the RT_* runtime functions
    rtm:    int                 // the module std/rt
    w_memmove: i64              // code word index of the memmove stub
    w_memset:  i64
    w_start:   i64
    info_at:   int              // read-only offset of the info table
    // sites
    smap:   vec.Vec(u32)        // IR site -> table index (0: not yet)
    slist:  vec.Vec(u32)        // table index -> IR site
    bloff:  vec.Vec(i64)        // per blob: read-only data offset + 1 (0: not placed)
    zoff:   vec.Vec(i64)        // per type: read-only offset + 1 of its zero template
    // the function being translated (func.w)
    f:      u32
    fu:     ir.Func
    nr:     int
    rty:    vec.Vec(u32)        // per register: type
    rcls:   vec.Vec(u8)         // per register: CL_*
    rsz:    vec.Vec(i64)        // per register: size in bytes
    rslot:  vec.Vec(i64)        // per register: sp offset of its slot (-1: none)
    rreg:   vec.Vec(u32)        // per register: physical register + 1 (0: in its slot)
    rcon:   vec.Vec(u8)         // per register: 1 a constant (block 0, defined once)
    rbits:  vec.Vec(u64)        // its value (normalised)
    ndef:   vec.Vec(u32)        // per register: number of definitions
    bpos:   vec.Vec(i64)        // per block: word index of its first instruction
    fix:    vec.Vec(i64)        // branch fixups: (word << 24) | block
    stubs:  vec.Vec(Stub)
    frame:  i64                 // bytes below the frame record
    out_sz: i64                 // outgoing argument area at sp
    s_x8:   i64                 // slot of the indirect result pointer (-1)
    s_ds:   i64                 // slot of the incoming detail slot pointer (-1; spec §10.5)
    s_fb:   i64                 // slots of the frame region base, gen and hoff (-1)
    s_scr:  i64                 // 32 bytes of scratch
    s_res:  i64                 // the result buffer of calls with memory results
    saves:  vec.Vec(u32)        // callee-saved registers used (x19..x28; 64 + n for d8..d15)
    s_save: i64                 // their save area
    cur_blk: int
    bchk:   vec.Vec(u64)        // bounds checks done in block bchk_blk: (a << 32 | version) pairs
    bchk_blk: int
    // generation-check elimination
    ver:    vec.Vec(u32)
    rootr:  vec.Vec(u32)
    rootv:  vec.Vec(u32)
    chkv:   vec.Vec(u32)
    chke:   vec.Vec(u32)
    epoch:  u32
    // register allocation (ra.w)
    ra:     RA
}

// A trap stub (emitted after the function body): the branch at `at` jumps
// to it.
Stub :: struct {
    at:   int
    kind: u8
    site: u32
    r1:   u32
    r2:   u32
    r3:   u32
    a:    u64
    b:    u64
}

// ---- output helpers ------------------------------------------------------------------------

emit :: fn(g: *Gen, w: u32) { vec.push(&g.code, g.a, w) }

pos :: fn(g: *Gen) -> int { return g.code.n }

rel :: fn(g: *Gen, kind: u8, tk: u8, target: u32, add: i64) {
    vec.push(&g.rels, g.a, Rel.{ at = g.code.n, kind = kind, tk = tk, target = target, add = add })
}

// bl to IR function f.
call_func :: fn(g: *Gen, f: u32) {
    rel(g, RK_CALL, TK_FUNC, f, 0)
    emit(g, bl(0))
}

// bl to a runtime function.
call_rt :: fn(g: *Gen, k: int) { call_func(g, g.rtf[k]) }

// bl to the code word w (a stub).
call_word :: fn(g: *Gen, w: i64) {
    rel(g, RK_CALL, TK_CODE, 0, w)
    emit(g, bl(0))
}

// rd = the address of a target (adrp + add).
adr_target :: fn(g: *Gen, rd: u32, tk: u8, target: u32, add: i64) {
    rel(g, RK_ADR, tk, target, add)
    emit(g, adrp(rd, 0))
    emit(g, addi(1, rd, rd, 0, 0))
}

ro_align :: fn(g: *Gen, al: int) {
    while g.ro.n % al != 0 { vec.push(&g.ro, g.a, 0) }
}

ro_bytes :: fn(g: *Gen, b: []u8) {
    if g.ro.n + len(b) > len(g.ro.items) { vec.reserve(&g.ro, g.a, g.ro.n + len(b)) }
    for i in 0..len(b) { g.ro.items[g.ro.n + i] = b[i] }
    g.ro.n += len(b)
}

ro_u32 :: fn(g: *Gen, x: u32) {
    for i in 0..4 { vec.push(&g.ro, g.a, truncate(u8, x >> cast(u32, 8 * i))) }
}

ro_u64 :: fn(g: *Gen, x: u64) {
    for i in 0..8 { vec.push(&g.ro, g.a, truncate(u8, x >> cast(u64, 8 * i))) }
}

put_u64 :: fn(b: []u8, at: int, x: u64) {
    for i in 0..8 { b[at + i] = truncate(u8, x >> cast(u64, 8 * i)) }
}

put_u32 :: fn(b: []u8, at: int, x: u32) {
    for i in 0..4 { b[at + i] = truncate(u8, x >> cast(u32, 8 * i)) }
}

sbytes :: fn(s: string) -> []u8 {
    r := []u8.{}
    if len(s) == 0 { return r }
    unsafe { r = raw.make_slice(u8, raw.string_block(s), len(s)) }
    return r
}

// The offset of text t in the static data (deduplicated).
text :: fn(g: *Gen, t: string) -> u32 { return ir.data_string(g.m, t) }

textb :: fn(g: *Gen, t: []u8) -> u32 { return ir.data_str(g.m, t) }

// ---- the program ---------------------------------------------------------------------------

// Translates the checked program; the result's bytes are allocated with a.
pub generate :: fn(prog: *load.Program, c: *check.Checker, o: *Options, a: *Allocator) -> Result {
    m := ir.init(a, &c.tt)
    defer ir.release(&m)
    lw := lower.init(c, &m, o.audits, o.instrument, a)
    defer lower.release(&lw)
    g := Gen.{ a = a, m = &m, tt = &c.tt, c = c, prog = prog, lw = &lw, o = o.*, rtm = -1 }
    defer release(&g)
    vec.push(&g.smap, a, 0)
    vec.push(&g.slist, a, 0)
    errs: [10]u32
    lower.core_errors(&lw, &errs)
    // the runtime
    for i in 0..prog.modules.n {
        if prog.modules.items[i].path == "std/rt" { g.rtm = i }
    }
    if g.rtm < 0 { return Result.{ msg = "the runtime module std/rt is missing" } }
    for fi in 0..c.fns.n {
        f := c.fns.items[fi]
        if f.module != g.rtm || f.sym == 0 || f.outer >= 0 { continue }
        if f.flags & (check.F_GENERIC | check.F_FOREIGN) != 0 || f.flags & check.F_DONE == 0 { continue }
        nm := intern.name(c.names, c.syms.items[f.sym].name)
        for k in 0..N_RT {
            if RT_NAMES[k] == nm { g.rtf[k] = lower.func_of(&lw, fi) }
        }
        for k in 1..N_INTR {
            if INTR_NAMES[k] == nm {
                ifn := lower.func_of(&lw, fi)
                grow_funcs(&g)
                g.fintr.items[cast(int, ifn)] = cast(u8, k)
            }
        }
    }
    for k in 0..N_RT {
        if g.rtf[k] == 0 {
            b := str.builder(a)
            _ = str.append(&b, "the runtime std/rt has no function ")
            _ = str.append(&b, RT_NAMES[k])
            return Result.{ msg = str.finish(&b) }
        }
    }
    // roots
    main_f: u32 = 0
    tests: vec.Vec(u32)
    defer vec.free(&tests, a)
    if o.tests {
        for i in 0..c.tests.n {
            md := prog.files.items[c.test_files.items[i]].module
            if o.all {
                if prog.modules.items[md].std { continue }
            } else if md != 0 {
                continue
            }
            t := lower.test_func(&lw, i)
            vec.push(&tests, a, t)
            queue(&g, t)
        }
    } else {
        main_f = lower.main_func(&lw)
        if main_f == 0 { return Result.{ msg = "the program has no main function" } }
        queue(&g, main_f)
    }
    for k in 0..N_RT { queue(&g, g.rtf[k]) }
    // lower everything reachable
    k := 0
    while k < g.emit.n {
        f := g.emit.items[k]
        k += 1
        if !lower.lower(&lw, f) {
            return Result.{ msg = "a reachable function could not be lowered" }
        }
        msg := scan(&g, f)
        if msg != "" { return Result.{ msg = msg } }
    }
    analyse(&g)
    // the code: entry stub, memmove/memset, the functions
    for i in 0..g.m.funcs.n {
        vec.push(&g.fentry, a, -1)
    }
    g.w_start = cast(i64, pos(&g))
    entry_stub(&g)
    g.w_memmove = cast(i64, pos(&g))
    memmove_stub(&g)
    g.w_memset = cast(i64, pos(&g))
    memset_stub(&g)
    for i in 0..g.emit.n {
        f := g.emit.items[i]
        while g.fentry.n < g.m.funcs.n { vec.push(&g.fentry, a, -1) }
        g.fentry.items[cast(int, f)] = cast(i64, pos(&g))
        translate(&g, f)
    }
    // the tables (they add texts, so before the static data is final)
    tables := build_tables(&g, main_f, vec.view(&tests), &errs)
    return link(&g, tables)
}

release :: fn(g: *Gen) {
    a := g.a
    vec.free(&g.code, a)
    vec.free(&g.rels, a)
    vec.free(&g.ro, a)
    vec.free(&g.drels, a)
    vec.free(&g.calls, a)
    vec.free(&g.emit, a)
    vec.free(&g.fstate, a)
    vec.free(&g.fentry, a)
    vec.free(&g.fintr, a)
    vec.free(&g.ftaken, a)
    vec.free(&g.frec, a)
    vec.free(&g.frt, a)
    vec.free(&g.smap, a)
    vec.free(&g.slist, a)
    vec.free(&g.bloff, a)
    vec.free(&g.zoff, a)
    vec.free(&g.rty, a)
    vec.free(&g.rcls, a)
    vec.free(&g.rsz, a)
    vec.free(&g.rslot, a)
    vec.free(&g.rreg, a)
    vec.free(&g.rcon, a)
    vec.free(&g.rbits, a)
    vec.free(&g.ndef, a)
    vec.free(&g.bpos, a)
    vec.free(&g.fix, a)
    vec.free(&g.stubs, a)
    vec.free(&g.saves, a)
    vec.free(&g.ver, a)
    vec.free(&g.rootr, a)
    vec.free(&g.rootv, a)
    vec.free(&g.chkv, a)
    vec.free(&g.chke, a)
    vec.free(&g.bchk, a)
    ra_release(g)
}

// ---- functions to emit ---------------------------------------------------------------------

grow_funcs :: fn(g: *Gen) {
    n := g.m.funcs.n
    while g.fstate.n < n {
        vec.push(&g.fstate, g.a, 0)
        vec.push(&g.fintr, g.a, 0)
        vec.push(&g.ftaken, g.a, 0)
        vec.push(&g.frec, g.a, 0)
        vec.push(&g.frt, g.a, 0)
    }
}

queue :: fn(g: *Gen, f: u32) {
    grow_funcs(g)
    if f == 0 { return }
    if g.fstate.items[cast(int, f)] != 0 || g.fintr.items[cast(int, f)] != 0 { return }
    if g.m.funcs.items[cast(int, f)].flags & ir.IRF_FOREIGN != 0 { return }
    g.fstate.items[cast(int, f)] = 1
    vec.push(&g.emit, g.a, f)
}

FOREIGN_MSG :: "#foreign functions are not supported on the linux-aarch64 target (mem.target.native_foreign)"

// Queues the functions IR function f refers to; "" or why the program
// cannot be built.
scan :: fn(g: *Gen, f: u32) -> string {
    m := g.m
    grow_funcs(g)
    fu := m.funcs.items[cast(int, f)]
    if fu.cfn >= 0 && g.c.fns.items[fu.cfn].module == g.rtm { g.frt.items[cast(int, f)] = 1 }
    for k in 0..fu.nblocks {
        bl_ := m.blocks.items[fu.block0 + k]
        for j in bl_.first..bl_.first + bl_.n {
            x := m.ins.items[j]
            switch x.op {
            case .call:
                queue(g, x.a)
            case .callf:
                return FOREIGN_MSG
            case .func:
                if x.a != 0 && m.funcs.items[cast(int, x.a)].flags & ir.IRF_FOREIGN != 0 { return FOREIGN_MSG }
                queue(g, x.a)
                grow_funcs(g)
                g.ftaken.items[cast(int, x.a)] = 1
            case .blob:
                b := m.blobs.items[cast(int, x.a)]
                for r in b.reloc0..b.reloc0 + b.nrelocs {
                    rl := m.relocs.items[r]
                    if rl.kind == ir.RELOC_FN {
                        if rl.target != 0 && m.funcs.items[cast(int, rl.target)].flags & ir.IRF_FOREIGN != 0 {
                            return FOREIGN_MSG
                        }
                        queue(g, rl.target)
                        grow_funcs(g)
                        g.ftaken.items[cast(int, rl.target)] = 1
                    }
                }
            else:
            }
        }
    }
    return ""
}

// The recursive components of the call graph (functions that check the
// stack at entry).  Indirect calls go to every address-taken function of
// the same type.
analyse :: fn(g: *Gen) {
    m := g.m
    grow_funcs(g)
    n := m.funcs.n
    taken: vec.Vec(u32)
    defer vec.free(&taken, g.a)
    for i in 0..g.emit.n {
        f := g.emit.items[i]
        if g.ftaken.items[cast(int, f)] != 0 { vec.push(&taken, g.a, f) }
    }
    index := vec.make(u32, g.a, n)
    defer vec.free_slice(g.a, index)
    low := vec.make(u32, g.a, n)
    defer vec.free_slice(g.a, low)
    onst := vec.make(u8, g.a, n)
    defer vec.free_slice(g.a, onst)
    st: vec.Vec(u32)
    defer vec.free(&st, g.a)
    cf: vec.Vec(u32)
    defer vec.free(&cf, g.a)
    cc: vec.Vec(int)
    defer vec.free(&cc, g.a)
    edges: vec.Vec(u32)
    defer vec.free(&edges, g.a)
    estart := vec.make(int, g.a, n + 1)
    defer vec.free_slice(g.a, estart)
    eend := vec.make(int, g.a, n + 1)
    defer vec.free_slice(g.a, eend)
    self := vec.make(u8, g.a, n)
    defer vec.free_slice(g.a, self)
    for i in 0..g.emit.n {
        f := g.emit.items[i]
        fu := m.funcs.items[cast(int, f)]
        estart[cast(int, f)] = edges.n
        for k in 0..fu.nblocks {
            bl_ := m.blocks.items[fu.block0 + k]
            for j in bl_.first..bl_.first + bl_.n {
                x := m.ins.items[j]
                if x.op == .call {
                    if g.fintr.items[cast(int, x.a)] != 0 { continue }
                    vec.push(&edges, g.a, x.a)
                    if x.a == f { self[cast(int, f)] = 1 }
                } else if x.op == .calli {
                    ft := types.base(g.tt, ir.reg_type(m, f, x.a))
                    for t in vec.view(&taken) {
                        if m.funcs.items[cast(int, t)].ty == ft {
                            vec.push(&edges, g.a, t)
                            if t == f { self[cast(int, f)] = 1 }
                        }
                    }
                }
            }
        }
        eend[cast(int, f)] = edges.n
    }
    comp: vec.Vec(u32)
    defer vec.free(&comp, g.a)
    counter: u32 = 1
    for i in 0..g.emit.n {
        root := g.emit.items[i]
        if index[cast(int, root)] != 0 { continue }
        vec.push(&cf, g.a, root)
        vec.push(&cc, g.a, estart[cast(int, root)])
        index[cast(int, root)] = counter
        low[cast(int, root)] = counter
        counter += 1
        vec.push(&st, g.a, root)
        onst[cast(int, root)] = 1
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
                    vec.push(&st, g.a, w)
                    onst[cast(int, w)] = 1
                    vec.push(&cf, g.a, w)
                    vec.push(&cc, g.a, estart[cast(int, w)])
                } else if onst[cast(int, w)] != 0 {
                    if index[cast(int, w)] < low[cast(int, v)] { low[cast(int, v)] = index[cast(int, w)] }
                }
                continue
            }
            cf.n -= 1
            cc.n -= 1
            if cf.n > 0 {
                p := cf.items[cf.n - 1]
                if low[cast(int, v)] < low[cast(int, p)] { low[cast(int, p)] = low[cast(int, v)] }
            }
            if low[cast(int, v)] == index[cast(int, v)] {
                c0 := comp.n
                while true {
                    w := vec.pop(&st)
                    onst[cast(int, w)] = 0
                    vec.push(&comp, g.a, w)
                    if w == v { break }
                }
                if comp.n - c0 > 1 || self[cast(int, v)] != 0 {
                    for j in c0..comp.n { g.frec.items[cast(int, comp.items[j])] = 1 }
                }
                comp.n = c0
            }
        }
    }
}

// ---- sites ---------------------------------------------------------------------------------

// The table index of IR site k (0 for none), allocated on first use.
site :: fn(g: *Gen, k: u32) -> u32 {
    if k == 0 { return 0 }
    while g.smap.n < g.m.sites.n { vec.push(&g.smap, g.a, 0) }
    if g.smap.items[cast(int, k)] == 0 {
        g.smap.items[cast(int, k)] = cast(u32, g.slist.n)
        vec.push(&g.slist, g.a, k)
    }
    return g.smap.items[cast(int, k)]
}

// ---- stubs written in machine code -----------------------------------------------------------

// Stack of the main thread: 64 MiB usable, a 1 MiB reserve below the limit
// for the runtime's trap path, a 64 KiB guard (spec limit.rt.calls; the
// kernel's stack is used only by the entry stub).
STACK_SIZE : u64 : 0x0411_0000

// _start: maps the stack, switches to it and calls rt.start(sp0, base)
// with sp0 the kernel's initial stack pointer (argc, argv, envp, auxv).
entry_stub :: fn(g: *Gen) {
    emit(g, mov_sp(19, SP))                         // x19 = initial sp
    emit(g, movz(1, 0, 0, 0))                       // addr 0
    emit(g, movz(1, 1, truncate(u32, STACK_SIZE >> 16), 1))
    emit(g, movz(1, 2, 3, 0))                       // PROT_READ | PROT_WRITE
    emit(g, movz(1, 3, 0x4022, 0))                  // MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE
    emit(g, movn(1, 4, 0, 0))                       // fd -1
    emit(g, movz(1, 5, 0, 0))
    emit(g, movz(1, 8, 222, 0))                     // mmap
    emit(g, svc0())
    emit(g, cmni(1, 0, 4095))
    emit(g, bcond(HS, 10))                          // to fail
    emit(g, addr(1, 9, 0, 1, LSL, 0))               // top = base + size
    emit(g, mov_sp(SP, 9))
    emit(g, mov(1, 1, 0))                           // x1 = base
    emit(g, mov(1, 0, 19))                          // x0 = initial sp
    emit(g, movz(1, FP, 0, 0))
    emit(g, movz(1, LR, 0, 0))
    call_rt(g, RT_START)
    emit(g, brk(0))
    emit(g, brk(0))
    // fail:
    emit(g, movz(1, 0, 127, 0))
    emit(g, movz(1, 8, 94, 0))                      // exit_group
    emit(g, svc0())
}

// memmove: x16 = dst, x17 = src, x9 = n; clobbers x9-x11, x16, x17 and
// the flags (and nothing else: generated code calls it between any two
// instructions).
memmove_stub :: fn(g: *Gen) {
    emit(g, cmp(1, 16, 17))
    emit(g, bcond(HI, 14))                          // to backward
    // forward
    emit(g, subsi(1, 9, 9, 16, 0))
    emit(g, bcond(LO, 5))
    emit(g, ldstp(PAIRX, PAIR_POST, true, 10, 11, 17, 16))
    emit(g, ldstp(PAIRX, PAIR_POST, false, 10, 11, 16, 16))
    emit(g, subsi(1, 9, 9, 16, 0))
    emit(g, bcond(HS, -3))
    emit(g, addsi(1, 9, 9, 16, 0))
    emit(g, bcond(EQ, 5))
    emit(g, ldst_post(LDRB, 10, 17, 1))
    emit(g, ldst_post(STRB, 10, 16, 1))
    emit(g, subsi(1, 9, 9, 1, 0))
    emit(g, bcond(NE, -3))
    emit(g, ret())
    // backward
    emit(g, addr(1, 16, 16, 9, LSL, 0))
    emit(g, addr(1, 17, 17, 9, LSL, 0))
    emit(g, subsi(1, 9, 9, 16, 0))
    emit(g, bcond(LO, 5))
    emit(g, ldstp(PAIRX, PAIR_PRE, true, 10, 11, 17, -16))
    emit(g, ldstp(PAIRX, PAIR_PRE, false, 10, 11, 16, -16))
    emit(g, subsi(1, 9, 9, 16, 0))
    emit(g, bcond(HS, -3))
    emit(g, addsi(1, 9, 9, 16, 0))
    emit(g, bcond(EQ, 5))
    emit(g, ldst_pre(LDRB, 10, 17, -1))
    emit(g, ldst_pre(STRB, 10, 16, -1))
    emit(g, subsi(1, 9, 9, 1, 0))
    emit(g, bcond(NE, -3))
    emit(g, ret())
}

// memset: x16 = dst, x10 = byte, x9 = n; clobbers x9-x11, x16 and the flags.
memset_stub :: fn(g: *Gen) {
    emit(g, uxtb(10, 10))
    emit(g, movz(1, 11, 0x0101, 0))
    emit(g, movk(1, 11, 0x0101, 1))
    emit(g, movk(1, 11, 0x0101, 2))
    emit(g, movk(1, 11, 0x0101, 3))
    emit(g, mul(1, 10, 10, 11))
    emit(g, subsi(1, 9, 9, 16, 0))
    emit(g, bcond(LO, 4))
    emit(g, ldstp(PAIRX, PAIR_POST, false, 10, 10, 16, 16))
    emit(g, subsi(1, 9, 9, 16, 0))
    emit(g, bcond(HS, -2))
    emit(g, addsi(1, 9, 9, 16, 0))
    emit(g, bcond(EQ, 4))
    emit(g, ldst_post(STRB, 10, 16, 1))
    emit(g, subsi(1, 9, 9, 1, 0))
    emit(g, bcond(NE, -2))
    emit(g, ret())
}

// ---- read-only data ------------------------------------------------------------------------

// The read-only offset of blob b (placed on first use; its relocations are
// data relocations).
blob_off :: fn(g: *Gen, b: u32) -> i64 {
    while g.bloff.n < g.m.blobs.n { vec.push(&g.bloff, g.a, 0) }
    if g.bloff.items[cast(int, b)] != 0 { return g.bloff.items[cast(int, b)] - 1 }
    bl_ := g.m.blobs.items[cast(int, b)]
    ro_align(g, 16)
    at := g.ro.n
    ro_bytes(g, g.m.bbytes.items[bl_.off..bl_.off + bl_.size])
    if bl_.size == 0 { ro_u64(g, 0) }
    for j in bl_.reloc0..bl_.reloc0 + bl_.nrelocs {
        rl := g.m.relocs.items[j]
        p := at + rl.at
        switch rl.kind {
        case ir.RELOC_STR:
            if rl.len == 0 {
                for i in 0..24 { g.ro.items[p + i] = 0 }
            } else {
                vec.push(&g.drels, g.a, DRel.{ at = p, tk = TK_ST, add = 96 + cast(i64, rl.target) })
                put_u64(g.ro.items[..g.ro.n], p + 8, cast(u64, 16 + rl.target) << 32)
                put_u64(g.ro.items[..g.ro.n], p + 16, cast(u64, rl.len))
            }
        case ir.RELOC_FN:
            fnt := rl.target
            if fnt == 0 { fnt = g.rtf[RT_POISON_FN] }
            vec.push(&g.drels, g.a, DRel.{ at = p, tk = TK_FUNC, target = fnt })
        case ir.RELOC_POISON_PTR:
            vec.push(&g.drels, g.a, DRel.{ at = p, tk = TK_ST, add = 16 })
            put_u64(g.ro.items[..g.ro.n], p + 8, cast(u64, 16) << 32 | 0xFFFF_FFFF)
        else:
            vec.push(&g.drels, g.a, DRel.{ at = p, tk = TK_FUNC, target = g.rtf[RT_POISON_FN] })
        }
    }
    g.bloff.items[cast(int, b)] = cast(i64, at) + 1
    return cast(i64, at)
}

// The zero value of type t in the read-only data (types whose zero value is
// not all zero bytes: none-len niches).
zero_off :: fn(g: *Gen, t: u32) -> i64 {
    while g.zoff.n < g.tt.types.n { vec.push(&g.zoff, g.a, 0) }
    if g.zoff.items[cast(int, t)] != 0 { return g.zoff.items[cast(int, t)] - 1 }
    ro_align(g, 16)
    at := g.ro.n
    sz := ir.size(g.tt, t)
    for i in 0..sz { vec.push(&g.ro, g.a, 0) }
    zero_fill(g, at, t)
    g.zoff.items[cast(int, t)] = cast(i64, at) + 1
    return cast(i64, at)
}

zero_fill :: fn(g: *Gen, at: int, t: u32) {
    tt := g.tt
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .opt:
        if ir.opt_niche(tt, bt) == 2 {
            for i in 16..24 { g.ro.items[at + i] = 0xFF }
        }
    case .struct_t:
        for i in 0..types.count(tt, bt) {
            fd := types.field(tt, bt, i).*
            zero_fill(g, at + cast(int, fd.off), fd.ty)
        }
    case .array:
        et := types.get(tt, bt).elem
        es := ir.size(tt, et)
        n := types.get(tt, bt).len
        if n > 0 && needs_fill(g, et) {
            for i in 0..n { zero_fill(g, at + cast(int, i * es), et) }
        }
    else:
    }
}

needs_fill :: fn(g: *Gen, t: u32) -> bool {
    tt := g.tt
    bt := types.base(tt, t)
    switch types.kind(tt, bt) {
    case .opt: return ir.opt_niche(tt, bt) == 2
    case .struct_t:
        for i in 0..types.count(tt, bt) {
            if needs_fill(g, types.field(tt, bt, i).ty) { return true }
        }
        return false
    case .array: return types.get(tt, bt).len > 0 && needs_fill(g, types.get(tt, bt).elem)
    else: return false
    }
}

// The tables of the program info (read-only offsets of each), built after
// the code: sites, call table, function table, type and error names,
// tests, and the info table itself.
Tables :: struct {
    info: int
}

// Info fields are 8-byte values; fields that are addresses get a data
// relocation.
info_field :: fn(g: *Gen, info: int, k: int, x: u64) { put_u64(g.ro.items[..g.ro.n], info + 8 * k, x) }

info_addr :: fn(g: *Gen, info: int, k: int, tk: u8, target: u32, add: i64) {
    vec.push(&g.drels, g.a, DRel.{ at = info + 8 * k, tk = tk, target = target, add = add })
}

build_tables :: fn(g: *Gen, main_f: u32, tests: []u32, errs: *[10]u32) -> Tables {
    m := g.m
    a := g.a
    // texts the runtime needs
    t_ok := text(g, "ok")
    t_noerr := text(g, "no error")
    tr := g.o.trace_out
    sm := g.o.summary_out
    t_trace := text(g, tr)
    t_summary := text(g, sm)
    main_site: u32 = 0
    if main_f != 0 { main_site = site(g, g.lw.main_site) }
    // tests
    ro_align(g, 16)
    test_at := g.ro.n
    for t in tests {
        nm := m.funcs.items[cast(int, t)].name
        ro_u32(g, text(g, nm))
        ro_u32(g, cast(u32, len(nm)))
        vec.push(&g.drels, a, DRel.{ at = g.ro.n, tk = TK_FUNC, target = t })
        ro_u64(g, 0)
    }
    // function table (for backtraces): entry word, name
    ro_align(g, 16)
    funcs_at := g.ro.n
    for i in 0..g.emit.n {
        f := g.emit.items[i]
        nm := m.funcs.items[cast(int, f)].name
        ro_u32(g, cast(u32, g.fentry.items[cast(int, f)]))
        ro_u32(g, text(g, nm))
        ro_u32(g, cast(u32, len(nm)))
        ro_u32(g, 0)
    }
    // type and error names
    ro_align(g, 16)
    tn_at := g.ro.n
    for i in 0..m.tname.n {
        ro_u32(g, m.tname.items[i].off)
        ro_u32(g, m.tname.items[i].len)
    }
    en_at := g.ro.n
    for i in 0..m.err_name.n {
        ro_u32(g, m.err_name.items[i].off)
        ro_u32(g, m.err_name.items[i].len)
    }
    em_at := g.ro.n
    for i in 0..m.err_msg.n {
        ro_u32(g, m.err_msg.items[i].off)
        ro_u32(g, m.err_msg.items[i].len)
    }
    ce_at := g.ro.n
    for i in 0..10 { ro_u32(g, errs[i]) }
    // the site table: 8 u32 per site (kind, location, function, condition texts)
    ro_align(g, 16)
    sites_at := g.ro.n
    site_table(g)
    // the call table: (return word index, site | flags), sorted by address
    ro_align(g, 16)
    calls_at := g.ro.n
    for i in 0..g.calls.n {
        x := g.calls.items[i]
        ro_u32(g, truncate(u32, x >> 32))
        ro_u32(g, truncate(u32, x))
    }
    // the info table
    ro_align(g, 16)
    info := g.ro.n
    for i in 0..N_INFO { ro_u64(g, 0) }
    info_addr(g, info, INFO_TEXT, TK_ST, 0, 96)
    info_addr(g, info, INFO_SITES, TK_RO, 0, cast(i64, sites_at))
    info_field(g, info, INFO_NSITES, cast(u64, g.slist.n))
    info_addr(g, info, INFO_CALLS, TK_RO, 0, cast(i64, calls_at))
    info_field(g, info, INFO_NCALLS, cast(u64, g.calls.n))
    info_addr(g, info, INFO_CODE, TK_CODE, 0, 0)
    info_addr(g, info, INFO_FUNCS, TK_RO, 0, cast(i64, funcs_at))
    info_field(g, info, INFO_NFUNCS, cast(u64, g.emit.n))
    info_addr(g, info, INFO_TNAMES, TK_RO, 0, cast(i64, tn_at))
    info_field(g, info, INFO_NTNAMES, cast(u64, m.tname.n))
    info_addr(g, info, INFO_ERRN, TK_RO, 0, cast(i64, en_at))
    info_addr(g, info, INFO_ERRM, TK_RO, 0, cast(i64, em_at))
    info_field(g, info, INFO_NERRS, cast(u64, m.err_name.n))
    info_addr(g, info, INFO_CORE_ERRS, TK_RO, 0, cast(i64, ce_at))
    if main_f != 0 { info_addr(g, info, INFO_MAIN, TK_FUNC, main_f, 0) }
    info_field(g, info, INFO_MAIN_SITE, cast(u64, main_site))
    info_addr(g, info, INFO_TESTS, TK_RO, 0, cast(i64, test_at))
    info_field(g, info, INFO_NTESTS, cast(u64, len(tests)))
    fl: u64 = 0
    if g.o.tests { fl |= 1 }
    if g.o.instrument { fl |= 2 }
    info_field(g, info, INFO_FLAGS, fl)
    info_field(g, info, INFO_TRACE, cast(u64, t_trace))
    info_field(g, info, INFO_TRACE_N, cast(u64, len(tr)))
    info_field(g, info, INFO_SUMMARY, cast(u64, t_summary))
    info_field(g, info, INFO_SUMMARY_N, cast(u64, len(sm)))
    info_field(g, info, INFO_OK, cast(u64, t_ok))
    info_field(g, info, INFO_NOERR, cast(u64, t_noerr))
    info_addr(g, info, INFO_STATIC, TK_ST, 0, 80)
    info_addr(g, info, INFO_CODE_END, TK_CODE, 0, cast(i64, g.code.n))
    return Tables.{ info = info }
}

site_table :: fn(g: *Gen) {
    m := g.m
    a := g.a
    loc: Buf
    defer vec.free(&loc, a)
    for i in 0..8 { ro_u32(g, 0) }
    for i in 1..g.slist.n {
        st := m.sites.items[cast(int, g.slist.items[i])]
        kind := ir.site_name(st.kind)
        if st.kind == .audit_ { kind = "assert" }
        ro_u32(g, text(g, kind))
        ro_u32(g, cast(u32, len(kind)))
        if st.file >= 0 {
            f := &g.prog.files.items[st.file]
            loc.n = 0
            for ch in sbytes(f.src.display) { vec.push(&loc, a, ch) }
            line, col := source.line_col(&f.src, a, st.off)
            vec.push(&loc, a, ':')
            put_dec(&loc, a, cast(u64, line))
            vec.push(&loc, a, ':')
            put_dec(&loc, a, cast(u64, col))
            ro_u32(g, textb(g, vec.view(&loc)))
            ro_u32(g, cast(u32, loc.n))
            nm := m.funcs.items[cast(int, st.func)].name
            ro_u32(g, text(g, nm))
            ro_u32(g, cast(u32, len(nm)))
            if st.cond_end > st.cond && (st.kind == .assert_ || st.kind == .audit_ || st.kind == .requires_ || st.kind == .ensures_) {
                t := ir.cond_text(a, f.src.bytes[st.cond..st.cond_end])
                ro_u32(g, textb(g, t))
                ro_u32(g, cast(u32, len(t)))
                vec.free_slice(a, t)
            } else {
                ro_u32(g, 0)
                ro_u32(g, 0)
            }
        } else {
            for j in 0..6 { ro_u32(g, 0) }
        }
    }
}

put_dec :: fn(b: *Buf, a: *Allocator, x: u64) {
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

// ---- linking -------------------------------------------------------------------------------

// Lays out code, read-only data and the static region, applies the
// relocations and writes the ELF file.
link :: fn(g: *Gen, t: Tables) -> Result {
    a := g.a
    g.info_at = t.info
    code_addr := BASE + CODE_OFF
    code_bytes := cast(u64, g.code.n) * 4
    ro_addr := (code_addr + code_bytes + 15) & ~cast(u64, 15)
    st_addr := (ro_addr + cast(u64, g.ro.n) + 15) & ~cast(u64, 15)
    // the static data region: poison header, 64 zero bytes, static header, data
    d := vec.view(&g.m.data)
    stn := 96 + len(d)
    // code relocations
    for r in vec.view(&g.rels) {
        tgt := target_addr(g, r.tk, r.target, r.add, code_addr, ro_addr, st_addr)
        pc := code_addr + cast(u64, r.at) * 4
        if r.kind == RK_CALL {
            off := (bitcast(i64, tgt) - bitcast(i64, pc)) / 4
            g.code.items[r.at] = patch_branch(g.code.items[r.at], off)
        } else {
            pages := bitcast(i64, tgt >> 12) - bitcast(i64, pc >> 12)
            rd := g.code.items[r.at] & 31
            g.code.items[r.at] = adrp(rd, pages)
            g.code.items[r.at + 1] = addi(1, rd, rd, truncate(u32, tgt & 0xFFF), 0)
        }
    }
    // data relocations
    rob := g.ro.items[..g.ro.n]
    for r in vec.view(&g.drels) {
        put_u64(rob, r.at, target_addr(g, r.tk, r.target, r.add, code_addr, ro_addr, st_addr))
    }
    // the file
    total := cast(int, st_addr - BASE) + stn
    syms: Buf
    defer vec.free(&syms, a)
    shoff := symbols(g, &syms, total, code_addr)
    out := vec.make(u8, a, total + syms.n)
    write_elf(out, code_addr + cast(u64, g.w_start) * 4, cast(u64, total))
    put_u64(out, 40, cast(u64, shoff))
    put_u16(out, 60, 5)
    put_u16(out, 62, 4)
    for i in 0..syms.n { out[total + i] = syms.items[i] }
    co := cast(int, CODE_OFF)
    for i in 0..g.code.n { put_u32(out, co + 4 * i, g.code.items[i]) }
    ro := cast(int, ro_addr - BASE)
    for i in 0..g.ro.n { out[ro + i] = g.ro.items[i] }
    so := cast(int, st_addr - BASE)
    out[so + 4] = 5         // poison header: gen 0, STATIC | POISON, size 64
    out[so + 8] = 64
    out[so + 84] = 1        // static header: gen 0, STATIC, size n
    put_u64(out, so + 88, cast(u64, len(d)))
    for i in 0..len(d) { out[so + 96 + i] = d[i] }
    return Result.{ bin = out }
}

target_addr :: fn(g: *Gen, tk: u8, target: u32, add: i64, code: u64, ro: u64, st: u64) -> u64 {
    switch tk {
    case TK_FUNC:
        w := g.fentry.items[cast(int, target)]
        if w < 0 { panic("native: a referenced function was not emitted") }
        return code + cast(u64, w) * 4 + cast(u64, add)
    case TK_RO: return ro + cast(u64, add)
    case TK_ST: return st + cast(u64, add)
    case TK_INFO: return ro + cast(u64, g.info_at)
    else: return code + cast(u64, add) * 4
    }
}
