// cgen: the c target (spec §14.13, design.md §13.1): the IR of a checked
// program → one self-contained strict-C89 translation unit.
//
// Files:
// - cgen.w (this file): the generator context (the functions to emit are
//   found by `backend`), the tables (static data, sites, texts, blobs,
//   zero templates, type and error names) and the assembly of the output
//   around the C runtime shim (std/rt/c/head.h and body.c, which
//   driver/build.w reads from the std directory: cgen.Options).
// - ctype.w: C types of W types (structs, arrays, flag optionals, byte
//   fallbacks), layout checks, member paths for extract/insert.
// - cfunc.w: the translation of one IR function.
//
// The output: configuration macros, runtime part 1, the program's types,
// static data (poison header, 64 zero bytes, static header, string bytes,
// which also hold every text of the trap tables), the site table,
// prototypes and globals, the functions, the glue the runtime needs (entry
// point or test table, error and type names, constant initialisation) and
// runtime part 2.
str    :: import "std/str"
mem    :: import "std/mem"
raw    :: import "std/raw"
vec    :: import "vec"
intern :: import "intern"
load   :: import "load"
check  :: import "check"
types  :: import "types"
ir     :: import "ir"
lex    :: import "lex"
backend :: import "backend"
flt    :: import "std/rt/flt"

Op :: ir.Op

pub Options :: struct {
    pub audits:      bool
    pub instrument:  bool
    pub trace_out:   string
    pub summary_out: string
    pub tests:       bool       // the test runner instead of main
    pub lib:         bool       // every root-module function, no entry point
    pub head:        []u8       // the C runtime shim, std/rt/c/head.h (before the program)
    pub body:        []u8       //   and std/rt/c/body.c (after it)
}

Buf :: vec.Vec(u8)

Gen :: struct {
    a:     *Allocator
    m:     *ir.Module
    tt:    *types.Table
    c:     *check.Checker
    p:     *backend.Prog         // the program: functions to emit, sites
    o:     Options
    // functions
    fname:  vec.Vec(string)     // per IR function: its C name
    fcs:    vec.Vec(u8)         // per IR function: needs w_cs (requires, frame)
    names:  intern.Interner     // C names in use
    // types (ctype.w)
    ctn:    vec.Vec(string)     // per type: C type name ("" not yet)
    crep:   vec.Vec(u8)         // per type: representation (REP_*)
    fpt:    vec.Vec(string)     // per function type: C function pointer type
    tdefs:  Buf                 // typedefs and layout checks
    // globals
    strs:   vec.Vec(u64)        // (offset << 32 | len) of each string constant w_sK
    bglob:  vec.Vec(u32)        // per blob: 1 + index of its global (0: none)
    zglob:  vec.Vec(u32)        // per type: 1 + index of its zero template
    nglob:  int
    bb:     Buf                 // blob bytes (w_bb)
    globs:  Buf                 // declarations of globals
    inits:  Buf                 // statements of w_init_consts
    protos: Buf                 // prototypes and foreign declarations
    body:   Buf                 // the functions
    fsyms:  intern.Interner     // foreign symbols declared with extern
    fsymty: vec.Vec(u32)        // per foreign symbol id: its W function type
    // the function being translated (cfunc.w)
    f:      u32
    fu:     ir.Func
    out:    *Buf
    sub:    vec.Vec(string)     // per register: substituted constant expression ("" none)
    issub:  vec.Vec(u8)         // per register: 1 if substituted (sub, or pend until first use)
    pend:   vec.Vec(u32)        // per register: 1 + the block-0 instruction of a global made on first use
    cst:    vec.Vec(u8)         // per register: 1 if a substituted integer constant
    cbits:  vec.Vec(u64)        // its value (zero- or sign-extended to 64 bits)
    ndef:   []u32               // per register: definitions (ir.clean)
    nuse:   []u32               // per register: reads (ir.clean)
    lbl:    vec.Vec(u8)         // per block: label needed
    usesw:  bool                // test build: maintains w_us
    in_rt:  bool                // it belongs to the runtime (std/rt)
    in_trap: bool               // it is one of the runtime's traps (rt_trap)
    fa:     *Allocator          // per-function scratch (an arena)
    path:   Buf                 // member path scratch
}

// ---- output helpers -------------------------------------------------------------------------

bput :: fn(o: *Buf, a: *Allocator, b: []u8) {
    if len(b) == 0 { return }
    if o.n + len(b) > len(o.items) { vec.reserve(o, a, o.n + len(b)) }
    d := o.items[o.n..o.n + len(b)]
    unsafe { raw.copy(raw.slice_block(d).addr, raw.slice_block(b).addr, len(b)) }
    o.n += len(b)
}

bs :: fn(o: *Buf, a: *Allocator, s: string) { bput(o, a, ir.sbytes(s)) }

bu :: fn(o: *Buf, a: *Allocator, x: u64) { backend.put_dec(o, a, x) }

bi :: fn(o: *Buf, a: *Allocator, x: i64) {
    if x < 0 {
        vec.push(o, a, '-')
        bu(o, a, 0 -% bitcast(u64, x))
        return
    }
    bu(o, a, cast(u64, x))
}

bhex :: fn(o: *Buf, a: *Allocator, x: u32) {
    digs := "0123456789abcdef"
    bs(o, a, "0x")
    i := 28
    while i >= 0 {
        vec.push(o, a, digs[cast(int, (x >> cast(u32, i)) & 15)])
        i -= 4
    }
    bs(o, a, "U")
}

// Writes to the current output of the generator.
s :: fn(g: *Gen, t: string) { bs(g.out, g.a, t) }
u :: fn(g: *Gen, x: u64) { bu(g.out, g.a, x) }
si :: fn(g: *Gen, x: i64) { bi(g.out, g.a, x) }
ch :: fn(g: *Gen, c: u8) { vec.push(g.out, g.a, c) }

// A string of the bytes of b, allocated with a.
to_string :: fn(a: *Allocator, b: []u8) -> string {
    r, err := str.from_bytes(a, b)
    if err != ok { panic("cgen: invalid UTF-8 in a generated name") }
    return r
}

is_alnum :: fn(c: u8) -> bool {
    return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
}

// name with every run of characters other than ASCII letters and digits
// replaced by one '_', at most max bytes.
sanitize :: fn(b: *Buf, a: *Allocator, name: string, max: int) {
    start := b.n
    gap := false
    for c in ir.sbytes(name) {
        if b.n - start >= max { break }
        if is_alnum(c) {
            vec.push(b, a, c)
            gap = false
        } else if !gap {
            vec.push(b, a, '_')
            gap = true
        }
    }
}

// A fresh C name: prefix + sanitize(name), with an _N suffix if taken.
fresh_name :: fn(g: *Gen, prefix: string, name: string, max: int) -> string {
    b: Buf
    defer vec.free(&b, g.a)
    bs(&b, g.a, prefix)
    sanitize(&b, g.a, name, max)
    base := b.n
    k := 1
    while true {
        n0 := intern.count(&g.names)
        id := intern.intern(&g.names, vec.view(&b), 0, b.n, intern.hash_bytes(vec.view(&b)))
        if cast(int, id) > n0 { return intern.name(&g.names, id) }
        b.n = base
        vec.push(&b, g.a, '_')
        bu(&b, g.a, cast(u64, k))
        k += 1
    }
    return ""
}

// The offset of text t in the static data (deduplicated).
text :: fn(g: *Gen, t: string) -> u32 { return ir.data_string(g.m, t) }

textb :: fn(g: *Gen, t: []u8) -> u32 { return ir.data_str(g.m, t) }

// Writes "OFF, LEN" of text t (the arguments of the runtime's traps).
text_args :: fn(g: *Gen, t: string) {
    if len(t) == 0 {
        s(g, "0, 0")
        return
    }
    u(g, cast(u64, text(g, t)))
    s(g, ", ")
    u(g, cast(u64, len(t)))
}

// ---- the program ---------------------------------------------------------------------------

pub Result :: struct {
    pub c:   []u8       // the C file (allocated with the generator's allocator)
    pub msg: string     // "" or why the program cannot be built
}

// Translates the checked program; the result's bytes are allocated with a.
pub generate :: fn(prog: *load.Program, c: *check.Checker, o: *Options, a: *Allocator) -> Result {
    p := backend.init(prog, c, o.audits, o.instrument, a)
    defer backend.release(&p)
    m := p.m
    scratch: Buf
    g := Gen.{ a = a, m = m, tt = &c.tt, c = c, p = &p, o = o.*, names = intern.init(a),
        fsyms = intern.init(a), out = &scratch, fa = a }
    defer intern.release(&g.names)
    defer intern.release(&g.fsyms)
    defer release(&g)
    msg := backend.roots(&p, o.tests, o.lib)
    if msg != "" { return Result.{ msg = msg } }
    msg = backend.close(&p, "")
    if msg != "" { return Result.{ msg = msg } }
    needs_cs(&g)
    // the functions
    for f in vec.view(&p.funcs) { func_name(&g, f) }
    for f in vec.view(&p.funcs) {
        g.out = &g.protos
        proto(&g, f)
        s(&g, ";\n")
    }
    for f in vec.view(&p.funcs) { translate(&g, f) }
    // the glue (adds texts and sites, so before the tables)
    glue: Buf
    defer vec.free(&glue, a)
    g.out = &glue
    tests := &p.tests
    s(&g, "static void w_test_call(int w_i, w_ref w_sys) {\n    (void)w_sys;\n    switch (w_i) {\n")
    for i in 0..tests.n {
        t := tests.items[i]
        s(&g, "    case ")
        u(&g, cast(u64, i))
        s(&g, ": ")
        s(&g, g.fname.items[cast(int, t)])
        if m.funcs.items[cast(int, t)].nparams == 1 { s(&g, "(w_sys);") } else { s(&g, "();") }
        s(&g, " break;\n")
    }
    s(&g, "    default: break;\n    }\n}\n")
    g.out = &g.globs
    span_table(&g, "w_tname", vec.view(&m.tname))
    span_table(&g, "w_keys", vec.view(&m.keys))
    span_table(&g, "w_errn", vec.view(&m.err_name))
    span_table(&g, "w_errm", vec.view(&m.err_msg))
    s(&g, "static const w_u32 w_tests[")
    u(&g, cast(u64, tests.n + 1))
    s(&g, "][4] = {")
    for i in 0..tests.n {
        nm := m.funcs.items[cast(int, tests.items[i])].name
        s(&g, " { ")
        text_args(&g, nm)
        s(&g, ", 0, 0 },")
    }
    s(&g, " { 0, 0, 0, 0 } };\nstatic w_u64 w_info[")
    u(&g, cast(u64, backend.N_INFO))
    s(&g, "];\n")
    info_table(&g)
    // the site table (sites are final now: renumbering adds texts)
    sites: Buf
    defer vec.free(&sites, a)
    g.out = &sites
    site_table(&g)
    // assemble
    r: Buf
    g.out = &r
    s(&g, "/* generated by w1 build --target=c: do not edit */\n#define W_LIB ")
    if o.lib { s(&g, "1") } else { s(&g, "0") }
    s(&g, "\n")
    bput(&r, a, o.head)
    s(&g, "\n/* ---- types ---- */\n")
    bput(&r, a, vec.view(&g.tdefs))
    s(&g, "\n/* ---- static data: poison header, 64 zero bytes, static header, strings ---- */\n")
    static_data(&g)
    bput(&r, a, vec.view(&sites))
    s(&g, "\n/* ---- prototypes ---- */\n")
    bput(&r, a, vec.view(&g.protos))
    s(&g, "\n/* ---- constants ---- */\n")
    if g.bb.n > 0 {
        s(&g, "static const union { unsigned char b[")
        u(&g, cast(u64, g.bb.n))
        s(&g, "]; w_u64 w_a; } w_bb = {{")
        byte_list(&g, vec.view(&g.bb))
        s(&g, "}};\n")
    }
    bput(&r, a, vec.view(&g.globs))
    s(&g, "static void w_init_consts(void) {\n")
    bput(&r, a, vec.view(&g.inits))
    s(&g, "}\n\n/* ---- functions ---- */\n")
    bput(&r, a, vec.view(&g.body))
    s(&g, "\n/* ---- glue ---- */\n")
    bput(&r, a, vec.view(&glue))
    bput(&r, a, o.body)
    return Result.{ c = r.items[..r.n] }
}

// The statements of w_init_consts that fill the program info table w_info
// (backend.INFO_*), which the runtime reads (std/rt rt.w init).
info_table :: fn(g: *Gen) {
    p := g.p
    m := g.m
    o := g.out
    g.out = &g.inits
    info_addr(g, backend.INFO_TEXT, "w_sdu.b + 96")
    info_addr(g, backend.INFO_SITES, "w_sites")
    info_num(g, backend.INFO_NSITES, cast(u64, p.slist.n))
    info_addr(g, backend.INFO_TNAMES, "w_tname")
    info_num(g, backend.INFO_NTNAMES, cast(u64, m.tname.n))
    info_addr(g, backend.INFO_KEYS, "w_keys")
    info_num(g, backend.INFO_NKEYS, cast(u64, m.keys.n))
    info_addr(g, backend.INFO_ERRN, "w_errn")
    info_addr(g, backend.INFO_ERRM, "w_errm")
    info_num(g, backend.INFO_NERRS, cast(u64, m.err_name.n))
    if p.main_f != 0 {
        s(g, "    { w_fnptr w_f = (w_fnptr)")
        s(g, g.fname.items[cast(int, p.main_f)])
        s(g, "; memcpy(&w_info[")
        u(g, cast(u64, backend.INFO_MAIN))
        s(g, "], &w_f, 8); }\n")
        info_num(g, backend.INFO_MAIN_SITE, cast(u64, site(g, p.lw.main_site)))
    }
    info_addr(g, backend.INFO_TESTS, "w_tests")
    info_num(g, backend.INFO_NTESTS, cast(u64, p.tests.n))
    info_num(g, backend.INFO_TRACE, cast(u64, text(g, g.o.trace_out)))
    info_num(g, backend.INFO_TRACE_N, cast(u64, len(g.o.trace_out)))
    info_num(g, backend.INFO_SUMMARY, cast(u64, text(g, g.o.summary_out)))
    info_num(g, backend.INFO_SUMMARY_N, cast(u64, len(g.o.summary_out)))
    info_num(g, backend.INFO_OK, cast(u64, text(g, "ok")))
    info_num(g, backend.INFO_NOERR, cast(u64, text(g, "no error")))
    info_addr(g, backend.INFO_STATIC, "w_sdu.b + 80")
    g.out = o
}

info_addr :: fn(g: *Gen, k: int, e: string) {
    s(g, "    w_info[")
    u(g, cast(u64, k))
    s(g, "] = W_P2U((w_rawptr)")
    s(g, e)
    s(g, ");\n")
}

info_num :: fn(g: *Gen, k: int, x: u64) {
    if x == 0 { return }
    s(g, "    w_info[")
    u(g, cast(u64, k))
    s(g, "] = W_IU(")
    u(g, x)
    s(g, "U);\n")
}

release :: fn(g: *Gen) {
    a := g.a
    vec.free(&g.fname, a)
    vec.free(&g.fcs, a)
    for i in 0..g.ctn.n { str.free(a, g.ctn.items[i]) }
    vec.free(&g.ctn, a)
    vec.free(&g.crep, a)
    for i in 0..g.fpt.n { str.free(a, g.fpt.items[i]) }
    vec.free(&g.fpt, a)
    vec.free(&g.tdefs, a)
    vec.free(&g.strs, a)
    vec.free(&g.bglob, a)
    vec.free(&g.zglob, a)
    vec.free(&g.bb, a)
    vec.free(&g.globs, a)
    vec.free(&g.inits, a)
    vec.free(&g.protos, a)
    vec.free(&g.body, a)
    vec.free(&g.fsymty, a)
    vec.free(&g.sub, a)
    vec.free(&g.cst, a)
    vec.free(&g.issub, a)
    vec.free(&g.pend, a)
    vec.free(&g.cbits, a)
    vec.free(&g.lbl, a)
    vec.free(&g.path, a)
}

// A C string literal of s (ASCII printable bytes; others as octal escapes).
c_string :: fn(g: *Gen, t: string) {
    ch(g, '"')
    for c in ir.sbytes(t) {
        if c == '"' || c == '\\' || c == '?' {
            ch(g, '\\')
            ch(g, c)
        } else if c >= 32 && c < 127 {
            ch(g, c)
        } else {
            ch(g, '\\')
            ch(g, '0' + (c >> 6))
            ch(g, '0' + ((c >> 3) & 7))
            ch(g, '0' + (c & 7))
        }
    }
    ch(g, '"')
}

byte_list :: fn(g: *Gen, b: []u8) {
    for i in 0..len(b) {
        if i > 0 { ch(g, ',') }
        if i % 32 == 0 { ch(g, '\n') }
        u(g, cast(u64, b[i]))
    }
    ch(g, '\n')
}

span_table :: fn(g: *Gen, name: string, sp: []ir.Span) {
    s(g, "static const w_u32 ")
    s(g, name)
    s(g, "[][2] = {")
    for i in 0..len(sp) {
        if i % 8 == 0 { s(g, "\n") }
        s(g, " { ")
        u(g, cast(u64, sp[i].off))
        s(g, ", ")
        u(g, cast(u64, sp[i].len))
        s(g, " },")
    }
    if len(sp) == 0 { s(g, " { 0, 0 }") }
    s(g, "\n};\n")
}

static_data :: fn(g: *Gen) {
    d := vec.view(&g.m.data)
    n := len(d)
    s(g, "static const union { unsigned char b[")
    u(g, cast(u64, 96 + n))
    s(g, "]; w_u64 w_a; } w_sdu = {{\n")
    hdr: [96]u8
    hdr[4] = 5          // poison header: gen 0, STATIC | POISON, size 64
    hdr[8] = 64
    hdr[84] = 1         // static header: gen 0, STATIC, size n
    sz := cast(u64, n)
    for i in 0..8 { hdr[88 + i] = truncate(u8, sz >> cast(u64, 8 * i)) }
    byte_list(g, hdr[..])
    if n > 0 {
        ch(g, ',')
        byte_list(g, d)
    }
    s(g, "}};\n")
}

// ---- functions -------------------------------------------------------------------------------

// Which functions need w_cs (the call site for a `requires` report or a
// frame region), and room for the C names.
needs_cs :: fn(g: *Gen) {
    m := g.m
    while g.fname.n < m.funcs.n {
        vec.push(&g.fname, g.a, "")
        vec.push(&g.fcs, g.a, 0)
    }
    for f in vec.view(&g.p.funcs) {
        fu := m.funcs.items[cast(int, f)]
        need := fu.flags & ir.IRF_FRAME != 0
        for k in 0..fu.nblocks {
            bl := m.blocks.items[fu.block0 + k]
            for j in bl.first..bl.first + bl.n {
                x := m.ins.items[j]
                if x.op == .chk && m.sites.items[cast(int, x.site)].kind == .requires_ { need = true }
            }
        }
        if need { g.fcs.items[cast(int, f)] = 1 }
    }
}

// The C name of IR function f: wf_NAME, and wr_NAME for the runtime's
// entry points (the shim and head.h call some of them).
func_name :: fn(g: *Gen, f: u32) {
    for k in 0..backend.N_RT {
        if g.p.rt[k] == f {
            g.fname.items[cast(int, f)] = fresh_name(g, "wr_", backend.RT_NAMES[k], 48)
            return
        }
    }
    fu := g.m.funcs.items[cast(int, f)]
    g.fname.items[cast(int, f)] = fresh_name(g, "wf_", fu.name, 48)
}

// Is IR function f one of the runtime's entry points?
rt_entry :: fn(g: *Gen, f: u32) -> bool {
    for k in 0..backend.N_RT {
        if g.p.rt[k] == f { return true }
    }
    return false
}

// Is IR function f one of the runtime's traps (they do not return)?
rt_trap :: fn(g: *Gen, f: u32) -> bool {
    for k in backend.RT_TRAP..backend.RT_UNREACHABLE + 1 {
        if g.p.rt[k] == f { return true }
    }
    return false
}

// The C name of runtime entry point k (backend.RT_*).
rt_name :: fn(g: *Gen, k: int) -> string { return g.fname.items[cast(int, backend.rt_func(g.p, k))] }

// ---- sites -----------------------------------------------------------------------------------

// The table index of IR site k (0 for none).
site :: fn(g: *Gen, k: u32) -> u32 { return backend.site(g.p, k) }

site_table :: fn(g: *Gen) {
    n := g.p.slist.n
    s(g, "static const w_u32 w_sites[")
    u(g, cast(u64, n + 1))
    s(g, "][10] = {\n { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },\n")
    for i in 1..n {
        t := backend.site_text(g.p, i)
        s(g, " { ")
        span(g, t.kind)
        s(g, ", ")
        span(g, t.loc)
        s(g, ", ")
        span(g, t.func)
        s(g, ", ")
        span(g, t.cond)
        s(g, ", ")
        span(g, t.notes)
        s(g, " },\n")
    }
    s(g, "};\n")
}

// Writes "OFF, LEN" of a static data span.
span :: fn(g: *Gen, t: ir.Span) {
    u(g, cast(u64, t.off))
    s(g, ", ")
    u(g, cast(u64, t.len))
}

// ---- constants -------------------------------------------------------------------------------

// The global holding the string data[off .. off+n) (w_sK).
str_global :: fn(g: *Gen, off: u32, n: u32) -> int {
    key := cast(u64, off) << 32 | cast(u64, n)
    for i in 0..g.strs.n {
        if g.strs.items[i] == key { return i }
    }
    k := g.strs.n
    vec.push(&g.strs, g.a, key)
    o := g.out
    g.out = &g.globs
    s(g, "static const w_slice w_s")
    u(g, cast(u64, k))
    if n == 0 {
        s(g, " = { 0, 0, 0, W_INIT_U64(0, 0) };\n")
    } else {
        s(g, " = { (w_rawptr)w_sdu.b + ")
        u(g, cast(u64, 96 + off))
        s(g, ", 0, ")
        u(g, cast(u64, 16 + off))
        s(g, "U, W_INIT_U64(0, ")
        u(g, cast(u64, n))
        s(g, "U) };\n")
    }
    g.out = o
    return k
}

// The global holding blob b (w_bK), initialised at startup.
blob_global :: fn(g: *Gen, b: u32) -> int {
    while g.bglob.n < g.m.blobs.n { vec.push(&g.bglob, g.a, 0) }
    if g.bglob.items[cast(int, b)] != 0 { return cast(int, g.bglob.items[cast(int, b)]) - 1 }
    k := g.nglob
    g.nglob += 1
    g.bglob.items[cast(int, b)] = cast(u32, k + 1)
    bl := g.m.blobs.items[cast(int, b)]
    ct := ctype(g, bl.ty)
    o := g.out
    g.out = &g.globs
    s(g, "static ")
    s(g, ct)
    s(g, " w_g")
    u(g, cast(u64, k))
    s(g, ";\n")
    if bl.size > 0 {
        while g.bb.n % 8 != 0 { vec.push(&g.bb, g.a, 0) }
        at := g.bb.n
        bput(&g.bb, g.a, g.m.bbytes.items[bl.off..bl.off + bl.size])
        g.out = &g.inits
        s(g, "    memcpy(&w_g")
        u(g, cast(u64, k))
        s(g, ", w_bb.b + ")
        u(g, cast(u64, at))
        s(g, ", ")
        u(g, cast(u64, bl.size))
        s(g, ");\n")
        for j in bl.reloc0..bl.reloc0 + bl.nrelocs {
            rl := g.m.relocs.items[j]
            switch rl.kind {
            case ir.RELOC_STR:
                s(g, "    w_rel_str(&w_g")
                u(g, cast(u64, k))
                s(g, ", ")
                u(g, cast(u64, rl.at))
                s(g, ", ")
                u(g, cast(u64, rl.target))
                s(g, ", ")
                u(g, cast(u64, rl.len))
                s(g, ");\n")
            case ir.RELOC_FN:
                s(g, "    w_rel_fn(&w_g")
                u(g, cast(u64, k))
                s(g, ", ")
                u(g, cast(u64, rl.at))
                s(g, ", (w_fnptr)")
                fn_value(g, rl.target)
                s(g, ");\n")
            case ir.RELOC_POISON_PTR:
                s(g, "    w_rel_poison(&w_g")
                u(g, cast(u64, k))
                s(g, ", ")
                u(g, cast(u64, rl.at))
                s(g, ");\n")
            else:
                s(g, "    w_rel_fn(&w_g")
                u(g, cast(u64, k))
                s(g, ", ")
                u(g, cast(u64, rl.at))
                s(g, ", (w_fnptr)")
                s(g, rt_name(g, backend.RT_POISON_FN))
                s(g, ");\n")
            }
        }
    }
    g.out = o
    return k
}

// The zero template of type t (only for types whose zero value is not all
// zero bytes: none-len niches).
zero_global :: fn(g: *Gen, t: u32) -> int {
    while g.zglob.n < g.tt.types.n { vec.push(&g.zglob, g.a, 0) }
    if g.zglob.items[cast(int, t)] != 0 { return cast(int, g.zglob.items[cast(int, t)]) - 1 }
    k := g.nglob
    g.nglob += 1
    g.zglob.items[cast(int, t)] = cast(u32, k + 1)
    ct := ctype(g, t)
    o := g.out
    g.out = &g.globs
    s(g, "static ")
    s(g, ct)
    s(g, " w_g")
    u(g, cast(u64, k))
    s(g, ";\n")
    g.out = &g.inits
    ones: vec.Vec(i64)
    defer vec.free(&ones, g.a)
    ir.zero_ones(g.tt, t, 0, &ones, g.a)
    for at in vec.view(&ones) {
        s(g, "    memset((unsigned char *)&w_g")
        u(g, cast(u64, k))
        s(g, " + ")
        u(g, cast(u64, at))
        s(g, ", 0xFF, 8);\n")
    }
    g.out = o
    return k
}

// The C expression of the function value of IR function f (without the cast).
fn_value :: fn(g: *Gen, f: u32) {
    if f == 0 {
        s(g, rt_name(g, backend.RT_POISON_FN))
        return
    }
    fu := g.m.funcs.items[cast(int, f)]
    if fu.flags & ir.IRF_FOREIGN != 0 {
        foreign_value(g, f)
        return
    }
    s(g, g.fname.items[cast(int, f)])
}

// ---- #foreign ----------------------------------------------------------------------------------

// The C symbol of a #foreign checker function ("lib:" prefix removed).
foreign_symbol :: fn(g: *Gen, cfn: int) -> string {
    cf := g.c.fns.items[cfn]
    fl := &g.c.prog.files.items[cf.file]
    fnode := fl.parsed.tree.nodes.items[cf.node]
    name := lex.string_value(&fl.lexed, fnode.a)
    for i in 0..len(name) {
        if name[i] == ':' { return name[i + 1..] }
    }
    return name
}

// A function value of #foreign function f: the symbol, declared if needed.
foreign_value :: fn(g: *Gen, f: u32) {
    fu := g.m.funcs.items[cast(int, f)]
    sym := foreign_symbol(g, fu.cfn)
    declare_foreign(g, sym, fu.ty)
    s(g, sym)
}

// Declares symbol sym with W function type ft unless a header the output
// includes declares it; returns whether calls can be direct (the symbol is
// declared with exactly the W view of ft).
declare_foreign :: fn(g: *Gen, sym: string, ft: u32) -> bool {
    if header_declared(sym) { return false }
    n0 := intern.count(&g.fsyms)
    id := intern.intern_string(&g.fsyms, sym)
    while g.fsymty.n <= cast(int, id) { vec.push(&g.fsymty, g.a, 0) }
    if cast(int, id) <= n0 { return g.fsymty.items[cast(int, id)] == ft }
    g.fsymty.items[cast(int, id)] = ft
    o := g.out
    g.out = &g.protos
    s(g, "extern ")
    foreign_proto(g, ft, sym, false)
    s(g, ";\n")
    g.out = o
    return true
}

// The C prototype (or function pointer type when ptr) of #foreign type ft.
foreign_proto :: fn(g: *Gen, ft: u32, name: string, ptr: bool) {
    tt := g.tt
    if types.nresults(tt, ft) == 0 { s(g, "void") } else { s(g, foreign_ctype(g, types.result(tt, ft, 0))) }
    if ptr { s(g, " (*)(") } else {
        s(g, " ")
        s(g, name)
        s(g, "(")
    }
    np := types.nparams(tt, ft)
    if np == 0 { s(g, "void") }
    for i in 0..np {
        if i > 0 { s(g, ", ") }
        s(g, foreign_ctype(g, types.param(tt, ft, i)))
    }
    s(g, ")")
}

// The C type a #foreign parameter or result of W type t has in C (LP64).
foreign_ctype :: fn(g: *Gen, t: u32) -> string {
    bt := types.base(g.tt, t)
    switch types.kind(g.tt, bt) {
    case .boolean: return "w_bool"
    case .i8: return "signed char"
    case .u8: return "unsigned char"
    case .i16: return "short"
    case .u16: return "unsigned short"
    case .i32: return "int"
    case .u32, .rune, .error_val, .type_val: return "unsigned int"
    case .i64: return "long"
    case .u64: return "unsigned long"
    case .f32: return "float"
    case .f64: return "double"
    case .rawptr: return "void *"
    case .enum_t: return foreign_ctype(g, types.get(g.tt, bt).elem)
    else: return ctype(g, t)
    }
}

// Function names the headers of the output declare (C89/C99 and the POSIX
// names of the included headers), which #foreign calls reach through a
// cast instead of a declaration of their own.
header_declared :: fn(sym: string) -> bool {
    for x in HEADER_FUNCS {
        if x == sym { return true }
    }
    return false
}

HEADER_FUNCS :: [228]string.{
    // stdio.h
    "remove", "rename", "tmpfile", "tmpnam", "fclose", "fflush", "fopen", "freopen", "setbuf", "setvbuf",
    "fprintf", "fscanf", "printf", "scanf", "sprintf", "sscanf", "vfprintf", "vprintf", "vsprintf", "snprintf",
    "vsnprintf", "fgetc", "fgets", "fputc", "fputs", "getc", "getchar", "gets", "putc", "putchar",
    "puts", "ungetc", "fread", "fwrite", "fgetpos", "fseek", "fsetpos", "ftell", "rewind", "clearerr",
    "feof", "ferror", "perror", "fileno", "fdopen", "popen", "pclose", "ctermid", "flockfile", "funlockfile",
    "getc_unlocked", "getchar_unlocked", "putc_unlocked", "putchar_unlocked", "fseeko", "ftello",
    // stdlib.h
    "atof", "atoi", "atol", "atoll", "strtod", "strtof", "strtold", "strtol", "strtoll", "strtoul",
    "strtoull", "rand", "srand", "calloc", "free", "malloc", "realloc", "abort", "atexit", "exit",
    "_Exit", "getenv", "system", "bsearch", "qsort", "abs", "labs", "llabs", "div", "ldiv",
    "lldiv", "mblen", "mbtowc", "wctomb", "mbstowcs", "wcstombs", "setenv", "unsetenv", "rand_r", "posix_memalign",
    "mkstemp",
    // string.h
    "memcpy", "memmove", "strcpy", "strncpy", "strcat", "strncat", "memcmp", "strcmp", "strcoll", "strncmp",
    "strxfrm", "memchr", "strchr", "strcspn", "strpbrk", "strrchr", "strspn", "strstr", "strtok", "memset",
    "strerror", "strlen", "strtok_r", "strerror_r",
    // math.h
    "acos", "asin", "atan", "atan2", "cos", "sin", "tan", "cosh", "sinh", "tanh",
    "exp", "frexp", "ldexp", "log", "log10", "modf", "pow", "sqrt", "ceil", "fabs",
    "floor", "fmod", "acosh", "asinh", "atanh", "exp2", "expm1", "ilogb", "log1p", "log2",
    "logb", "scalbn", "scalbln", "cbrt", "hypot", "erf", "erfc", "lgamma", "tgamma", "nearbyint",
    "rint", "lrint", "llrint", "round", "lround", "llround", "trunc", "remainder", "remquo", "copysign",
    "nan", "nextafter", "fdim", "fmax", "fmin", "fma", "sqrtf", "sinf", "cosf", "tanf",
    "expf", "logf", "powf", "fabsf", "floorf", "ceilf", "fmodf", "roundf", "truncf", "atan2f",
    // time.h
    "clock", "difftime", "mktime", "time", "asctime", "ctime", "gmtime", "localtime", "strftime", "tzset",
    "clock_gettime", "clock_settime", "clock_getres", "nanosleep", "gmtime_r", "localtime_r", "asctime_r", "ctime_r",
    // setjmp.h
    "longjmp",
    // sys/stat.h, dirent.h, sys/resource.h
    "stat", "fstat", "lstat", "chmod", "fchmod", "mkdir", "mkfifo", "umask", "opendir", "readdir",
    "closedir", "rewinddir", "readdir_r", "getrlimit", "setrlimit", "getrusage", "getpriority", "setpriority",
}
