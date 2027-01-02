// interp: the IR interpreter (docs/ir.md §7).
//
// interp.w   state, the memory model (segments, headers), entry points
// prep.w     prepared code (XIns) from IR functions
// exec.w     the main loop
// trap.w     trap reports (spec §17.2, §17.3; the text: std/rt/report)
// host.w     the host System (§7.4) and the #foreign table
// instr.w    the instrumentation recorder and its outputs (spec §23)
//
// Memory (§7.1).  A W address is `segment << 32 | offset`; every segment
// is one host buffer (a []u8 owned by the interpreter) and every access is
// checked against its size, so wrong unsafe code traps (`invalid access`)
// instead of corrupting the compiler.  References are the 16-byte
// {addr, gen, hoff} of spec §14.2 and every allocation has the 16-byte
// header of §14.3 in segment memory; the layout of values in memory and in
// registers is the target layout (types.layout), little-endian.
//
// Registers (§7.2) are byte offsets into the current frame of the value
// stack: integer and float registers take 8 bytes (integers are kept
// sign- or zero-extended to 64 bits, an f32 in the low 4 bytes), aggregates
// their size rounded up to 8.
//
// Entry points for the driver and for compile-time evaluation:
// `init`, `call_func` (call one IR function with argument bytes, with an
// optional step budget, returning its result bytes or a trap), `run_main`
// and the test runner in host.w.
str    :: import "std/str"
raw    :: import "std/raw"
sort   :: import "std/sort"
io     :: import "std/io"
vec    :: import "vec"
core   :: import "std/core"
types  :: import "types"
ir     :: import "ir"
load   :: import "load"
source :: import "source"
intern :: import "intern"
ast    :: import "ast"
report :: import "std/rt/report"
value  :: import "std/rt/value"
syn    :: import "syn"

// Segments.
SEG_CODE   : u64 : 1
SEG_STATIC : u64 : 2
SEG_FRAME  : u64 : 3
SEG_HOST   : u64 : 4
SEG_HEAP0  : u64 : 5

// The static segment: poison header, 64 zero bytes, static header, data.
POISON_HDR : u64 : 0
POISON_DATA: u64 : 16
STATIC_HDR : u64 : 80
DATA0      : u64 : 96

// The frame segment: header pool, then the box stack.
FRAME_SLOTS : int : 131072            // headers in the pool (> MAX_FRAMES)
FRAME_BOX0  : u64 : 2097152           // 16 * FRAME_SLOTS
FRAME_END   : u64 : 2097152 + 67108864
MAX_FRAMES  : int : 100000
VSTACK      : int : 33554432          // the value stack (32 MiB)

// Header flags (spec mem.header.flags) and generations.
F_STATIC : u32 : 1
F_FRAME  : u32 : 2
F_POISON : u32 : 4
GEN_RETIRED : u32 : 0xFFFF_FFFF

// The code address of host function k.
HOSTBIT : u64 : 0x8000_0000

// Segment kinds.
SK_NONE   : u8 : 0
SK_STATIC : u8 : 1
SK_FRAME  : u8 : 2
SK_HOST   : u8 : 3
SK_HEAP   : u8 : 4      // a live allocation
SK_FREED  : u8 : 5      // a freed allocation (its header stays)

pub Seg :: struct {
    buf:   []u8
    base:  rawptr
    size:  u64          // accessible bytes
    kind:  u8
    owner: u32          // heap: the allocator object that made it
    seq:   u64          // heap: allocation order
    req:   i64          // heap: requested size
    site:  u32          // heap: allocation site (leak report)
    poff:  u64          // heap: payload offset
}

// A frame of the explicit call stack.
pub Frame :: struct {
    f:       u32        // IR function
    call_pc: int        // the caller's call instruction (-1: called by the host)
    fp:      int        // value stack offset of its registers
    size:    int        // bytes of registers
    bsp:     u64        // box stack pointer at entry
    box:     u64        // its boxes (frame segment offset; 0: none)
    hdr:     u64        // its frame header (frame segment offset)
    ds:      int        // spec §10.5: value stack offset of the caller's detail register (-1: none)
}

// Prepared function info.
pub PFn :: struct {
    entry:  int         // first XIns (-1: not prepared)
    size:   int         // register bytes
    params: int         // xlist of parameter (offset, size) pairs
}

pub Status :: enum u8 { ok; trap; unsupported; step_limit }

// The parts of the last trap report, for a trap statement's copy of it
// (trap.report.eval): the message (report[msg..msg_end]), the compile-time
// call stack (report[frames..]), the condition line and the function shown.
pub RepParts :: struct {
    pub msg:     int
    pub msg_end: int
    pub frames:  int
    pub query:   bool       // a query's (its head is "requires", not its site's kind)
    pub cond:    vec.Vec(u8)
    pub func:    string
}

pub Interp :: struct {
    qcond: string           // the condition line of the next report, if not the site's (ctinfo.req_trap)
    pub rp:    RepParts     // the parts of the last trap report
    pub a:     *Allocator
    pub m:     *ir.Module
    pub tt:    *types.Table
    pub prog:  *load.Program
    pub names: *intern.Interner
    pub sys:   *System          // the compiler's own System (host capabilities)
    pub lower_ctx: any
    pub lower_fn:  fn(ctx: any, f: u32) -> bool
    member_fn: fn(ctx: any, name: string) -> u32   // the site of a capability member (err.trace.runtime)
    // memory
    segs:   vec.Vec(Seg)
    sbase:  vec.Vec(rawptr)     // per segment: its base (a copy for the main loop)
    ssize:  vec.Vec(u64)        // per segment: its accessible size
    free_segs: vec.Vec(u64)     // freed heap segments that may be reused
    alloc_seq: u64
    host_top: u64               // bump pointer of the host segment
    data_synced: int            // bytes of m.data copied into the static segment
    // frames
    slot_hdr: []u64             // per call depth: its frame header
    spare_hdr: int              // next unused header of the pool
    bsp:    u64
    // code
    code:   vec.Vec(XIns)
    xl:     vec.Vec(u32)        // operand lists of prepared code
    pool:   vec.Vec(u8)         // relocated constant bytes
    pfn:    vec.Vec(PFn)
    roff:   vec.Vec(u32)        // scratch: register offsets of the function being prepared
    // execution
    vstack: []u8
    vbase:  rawptr
    frames: vec.Vec(Frame)
    pub steps: i64              // remaining step budget (< 0: unlimited)
    pub icount: u64             // instructions executed
    res:    vec.Vec(u8)         // result bytes of the last call_func
    // traps
    pub report: vec.Vec(u8)     // the last trap report
    pub trap_site: u32          // the site of the last trap (0: none)
    pub need: u32               // the IR function an `unsupported` trap could not lower (0: none)
    pub ct: bool                // compile-time execution: reports list the compile-time call stack
    pub incomplete: u32         // ct: the type a type query found incomplete (0: none)
    pub nodetail: u32           // ct: the type NoDetail (type queries)
    pub store: ?*syn.Store      // ct: the checker's code values (code.w)
    pub host_ct: ?Host          // ct: the checker's operations on code values (code.w)
    // the value table of std/rt/value (ir/values.w), built for the first
    // vals_n type ids
    vals_n: int
    vwords: ir.Span
    vnames: ir.Span
    // the error trace (trace.w): the current thread's block (0: none),
    // one block per nesting of threads of execution
    tblk:   u64
    tpool:  vec.Vec(u64)
    tdepth: int
    pub tracing: bool           // host capabilities push records (err.trace.off)
    hsites: vec.Vec(u32)        // per host function: the site of its member (0: not yet)
    // host
    host:   HostState
    // instrumentation
    pub instrument: bool
    rec:    Recorder
    scratch: [64]u8
}

// ---- construction ------------------------------------------------------------------------

pub init :: fn(a: *Allocator, m: *ir.Module, prog: *load.Program, names: *intern.Interner, sys: *System,
        lower_ctx: any, lower_fn: fn(ctx: any, f: u32) -> bool, member_fn: fn(ctx: any, name: string) -> u32) -> Interp {
    it := Interp.{ a = a, m = m, tt = m.tt, prog = prog, names = names, sys = sys, lower_ctx = lower_ctx,
        lower_fn = lower_fn, member_fn = member_fn, host = HostState.{}, rec = Recorder.{}, tracing = true }
    it.steps = -1
    // strings the interpreter itself needs in the static data
    _ = ir.data_string(m, "host")
    _ = ir.data_string(m, "ok")
    _ = ir.data_string(m, "no error")
    for i in 0..cast(int, SEG_HEAP0) { vec.push(&it.segs, a, Seg.{}) }
    // static
    new_buf(&it, SEG_STATIC, 4096)
    it.segs.items[cast(int, SEG_STATIC)].kind = SK_STATIC
    put_header(&it, SEG_STATIC << 32 | POISON_HDR, 0, F_STATIC | F_POISON, 64)
    put_header(&it, SEG_STATIC << 32 | STATIC_HDR, 0, F_STATIC, 0)
    it.segs.items[cast(int, SEG_STATIC)].size = DATA0
    seg_sync(&it, SEG_STATIC)
    sync_data(&it)
    // frame region
    new_buf(&it, SEG_FRAME, cast(int, FRAME_BOX0) + 262144)
    it.segs.items[cast(int, SEG_FRAME)].kind = SK_FRAME
    it.slot_hdr = vec.make(u64, a, MAX_FRAMES + 1)
    for i in 0..MAX_FRAMES + 1 { it.slot_hdr[i] = cast(u64, i) * 16 }
    it.spare_hdr = MAX_FRAMES + 1
    it.bsp = FRAME_BOX0
    // host
    new_buf(&it, SEG_HOST, 4096)
    it.segs.items[cast(int, SEG_HOST)].kind = SK_HOST
    put_header(&it, SEG_HOST << 32, 0, F_STATIC, 0)
    it.host_top = 16
    // value stack
    it.vstack = vec.make(u8, a, VSTACK)
    vec.reserve(&it.frames, a, MAX_FRAMES + 1)    // never reallocated (exec writes it directly)
    unsafe { it.vbase = raw.slice_block(it.vstack).addr }
    vec.push(&it.code, a, XIns.{ op = .unreachable })
    vec.push(&it.xl, a, 0)
    return it
}

pub release :: fn(it: *Interp) {
    a := it.a
    for i in 0..it.segs.n {
        if len(it.segs.items[i].buf) > 0 { vec.free_slice(a, it.segs.items[i].buf) }
    }
    vec.free(&it.segs, a)
    vec.free(&it.sbase, a)
    vec.free(&it.ssize, a)
    vec.free(&it.free_segs, a)
    vec.free_slice(a, it.slot_hdr)
    vec.free(&it.code, a)
    vec.free(&it.xl, a)
    vec.free(&it.pool, a)
    vec.free(&it.pfn, a)
    vec.free(&it.roff, a)
    vec.free_slice(a, it.vstack)
    vec.free(&it.frames, a)
    vec.free(&it.res, a)
    vec.free(&it.report, a)
    vec.free(&it.rp.cond, a)
    vec.free(&it.tpool, a)
    vec.free(&it.hsites, a)
    host_release(it)
    rec_release(it)
}

// ---- segments ------------------------------------------------------------------------------

// Gives segment s a new zeroed buffer of n bytes (copying the old contents).
new_buf :: fn(it: *Interp, s: u64, n: int) {
    sg := &it.segs.items[cast(int, s)]
    nb := vec.make(u8, it.a, n)
    old := sg.buf
    k := len(old)
    if k > n { k = n }
    for i in 0..k { nb[i] = old[i] }
    if len(old) > 0 { vec.free_slice(it.a, old) }
    sg.buf = nb
    unsafe { sg.base = raw.slice_block(nb).addr }
    sg.size = cast(u64, n)
    seg_sync(it, s)
}

// Makes sure segment s has at least n accessible bytes.
grow :: fn(it: *Interp, s: u64, n: u64) {
    sg := &it.segs.items[cast(int, s)]
    if cast(u64, len(sg.buf)) < n {
        c := len(sg.buf) * 2
        while cast(u64, c) < n { c *= 2 }
        size := sg.size
        new_buf(it, s, c)
        it.segs.items[cast(int, s)].size = size
    }
    if it.segs.items[cast(int, s)].size < n { it.segs.items[cast(int, s)].size = n }
    seg_sync(it, s)
}

// Copies segment s's base and size into the main loop's tables.
seg_sync :: fn(it: *Interp, s: u64) {
    while it.sbase.n < it.segs.n {
        vec.push(&it.sbase, it.a, it.segs.items[it.sbase.n].base)
        vec.push(&it.ssize, it.a, 0)
    }
    sg := &it.segs.items[cast(int, s)]
    it.sbase.items[cast(int, s)] = sg.base
    it.ssize.items[cast(int, s)] = sg.size
}

// Copies static data added since the last call into the static segment.
sync_data :: fn(it: *Interp) {
    d := it.m.data.n
    if d == it.data_synced { return }
    grow(it, SEG_STATIC, DATA0 + cast(u64, d))
    sg := &it.segs.items[cast(int, SEG_STATIC)]
    for i in it.data_synced..d { sg.buf[cast(int, DATA0) + i] = it.m.data.items[i] }
    it.data_synced = d
    put_u64(it, SEG_STATIC << 32 | (STATIC_HDR + 8), DATA0 - STATIC_HDR - 16 + cast(u64, d))
}

// The host pointer of n bytes at address addr (ok false: not accessible).
pub ptr :: unsafe fn(it: *Interp, addr: u64, n: u64) -> (rawptr, bool) {
    s := addr >> 32
    o := addr & 0xFFFF_FFFF
    if s >= cast(u64, it.segs.n) {
        return raw.slice_block(it.scratch[..]).addr, false
    }
    sg := &it.segs.items[cast(int, s)]
    if o + n > sg.size || n > sg.size {
        return raw.slice_block(it.scratch[..]).addr, false
    }
    return raw.offset(sg.base, cast(int, o)), true
}

// The bytes [addr, addr+n) as a slice of the segment buffer.
pub view :: fn(it: *Interp, addr: u64, n: u64) -> ([]u8, bool) {
    if n == 0 { return it.scratch[..0], true }
    s := addr >> 32
    o := addr & 0xFFFF_FFFF
    if s >= cast(u64, it.segs.n) { return it.scratch[..0], false }
    sg := &it.segs.items[cast(int, s)]
    if o + n > sg.size || n > sg.size { return it.scratch[..0], false }
    return sg.buf[cast(int, o)..cast(int, o + n)], true
}

pub get_u32 :: fn(it: *Interp, addr: u64) -> u32 {
    b, ok := view(it, addr, 4)
    if !ok { return 0 }
    return cast(u32, b[0]) | cast(u32, b[1]) << 8 | cast(u32, b[2]) << 16 | cast(u32, b[3]) << 24
}

pub get_u64 :: fn(it: *Interp, addr: u64) -> u64 {
    b, ok := view(it, addr, 8)
    if !ok { return 0 }
    x: u64 = 0
    for i in 0..8 { x |= cast(u64, b[i]) << cast(u64, 8 * i) }
    return x
}

pub put_u32 :: fn(it: *Interp, addr: u64, v: u32) {
    b, ok := view(it, addr, 4)
    if !ok { return }
    for i in 0..4 { b[i] = truncate(u8, v >> cast(u32, 8 * i)) }
}

pub put_u64 :: fn(it: *Interp, addr: u64, v: u64) {
    b, ok := view(it, addr, 8)
    if !ok { return }
    for i in 0..8 { b[i] = truncate(u8, v >> cast(u64, 8 * i)) }
}

put_header :: fn(it: *Interp, h: u64, gen: u32, flags: u32, size: u64) {
    put_u32(it, h, gen)
    put_u32(it, h + 4, flags)
    put_u64(it, h + 8, size)
}

// A reference value {addr, gen, hoff} written at a.
put_ref :: fn(it: *Interp, at: u64, addr: u64, gen: u32, hoff: u64) {
    put_u64(it, at, addr)
    put_u32(it, at + 8, gen)
    put_u32(it, at + 12, truncate(u32, hoff))
}

// The static string reference of data[off .. off+n) (all zero when empty).
pub str_ref :: fn(off: u32, n: u32, out: []u8) {
    for i in 0..24 { out[i] = 0 }
    if n == 0 { return }
    addr := SEG_STATIC << 32 | (DATA0 + cast(u64, off))
    hoff := DATA0 + cast(u64, off) - STATIC_HDR
    put_le(out, 0, addr, 8)
    put_le(out, 12, hoff, 4)
    put_le(out, 16, cast(u64, n), 8)
}

put_le :: fn(b: []u8, at: int, v: u64, n: int) {
    for i in 0..n { b[at + i] = truncate(u8, v >> cast(u64, 8 * i)) }
}

get_le :: fn(b: []u8, at: int, n: int) -> u64 {
    x: u64 = 0
    for i in 0..n { x |= cast(u64, b[at + i]) << cast(u64, 8 * i) }
    return x
}

// ---- host objects (the host segment) ---------------------------------------------------------

// n bytes of zeroed host memory (8-aligned); returns its address.
pub host_alloc :: fn(it: *Interp, n: u64) -> u64 {
    at := (it.host_top + 7) & ~cast(u64, 7)
    grow(it, SEG_HOST, at + n)
    it.host_top = at + n
    return SEG_HOST << 32 | at
}

// A reference to host memory at addr (gen 0 under the host's static header).
pub host_ref :: fn(it: *Interp, at: u64, addr: u64) {
    put_ref(it, at, addr, 0, addr & 0xFFFF_FFFF)
}

// A host string: a copy of s in the host segment; writes its reference at `at`.
pub host_string :: fn(it: *Interp, at: u64, s: []u8) {
    if len(s) == 0 {
        for i in 0..3 { put_u64(it, at + cast(u64, 8 * i), 0) }
        return
    }
    p := host_alloc(it, cast(u64, len(s)))
    b, _ := view(it, p, cast(u64, len(s)))
    for i in 0..len(s) { b[i] = s[i] }
    host_ref(it, at, p)
    put_u64(it, at + 16, cast(u64, len(s)))
}

// ---- heap allocations (one segment each) ----------------------------------------------------------

// A new allocation of size bytes aligned to al; returns (header address,
// payload address); ok false when out of memory.
pub heap_alloc :: fn(it: *Interp, size: i64, al: i64, owner: u32) -> (u64, u64, bool) {
    poff := al
    if poff < 16 { poff = 16 }
    if size < 0 || size > 0xFFFF_FFFF - 17 || poff + size > 0xFFFF_FFFF { return 0, 0, false }
    total := cast(int, poff + size)
    s: u64 = 0
    gen: u32 = 1
    if it.free_segs.n > 0 {
        s = vec.pop(&it.free_segs)
        gen = get_u32(it, s << 32)
        if gen == GEN_RETIRED {
            s = 0
            gen = 1
        }
    }
    if s == 0 {
        if it.segs.n >= 0x7FFF_FFFF { return 0, 0, false }
        s = cast(u64, it.segs.n)
        vec.push(&it.segs, it.a, Seg.{})
    }
    sg := &it.segs.items[cast(int, s)]
    if len(sg.buf) > 0 { vec.free_slice(it.a, sg.buf) }
    sg.buf = vec.make(u8, it.a, total)
    unsafe { sg.base = raw.slice_block(sg.buf).addr }
    sg.size = cast(u64, total)
    seg_sync(it, s)
    sg.kind = SK_HEAP
    sg.owner = owner
    sg.seq = it.alloc_seq
    sg.req = size
    it.alloc_seq += 1
    put_header(it, s << 32, gen, 0, cast(u64, total - 16))
    return s << 32, s << 32 | cast(u64, poff), true
}

// Frees heap segment s: bumps its header's generation, releases the payload.
heap_free :: fn(it: *Interp, s: u64) {
    sg := &it.segs.items[cast(int, s)]
    g := get_u32(it, s << 32)
    if g != GEN_RETIRED { g += 1 }
    hdr: [16]u8
    for i in 0..16 { hdr[i] = sg.buf[i] }
    vec.free_slice(it.a, sg.buf)
    sg.buf = vec.make(u8, it.a, 16)
    for i in 0..16 { sg.buf[i] = hdr[i] }
    unsafe { sg.base = raw.slice_block(sg.buf).addr }
    sg.size = 16
    seg_sync(it, s)
    sg.kind = SK_FREED
    put_u32(it, s << 32, g)
    if g != GEN_RETIRED { vec.push(&it.free_segs, it.a, s) }
}

// ---- frames -------------------------------------------------------------------------------------

// The frame header of call depth d.
frame_header :: fn(it: *Interp, d: int) -> u64 {
    h := it.slot_hdr[d]
    a := SEG_FRAME << 32 | h
    if get_u32(it, a + 4) == 0 {
        put_header(it, a, 1, F_FRAME, FRAME_END - h - 16)
    }
    return h
}

// Ends the frame header of depth d: bumps its generation, replacing it when retired.
frame_retire :: fn(it: *Interp, d: int) -> bool {
    h := it.slot_hdr[d]
    a := SEG_FRAME << 32 | h
    g := get_u32(it, a) + 1
    put_u32(it, a, g)
    if g == GEN_RETIRED {
        if it.spare_hdr >= FRAME_SLOTS { return false }
        it.slot_hdr[d] = cast(u64, it.spare_hdr) * 16
        it.spare_hdr += 1
    }
    return true
}

// ---- entry points ------------------------------------------------------------------------------

// Calls IR function f with the argument bytes args (each parameter's
// register bytes, in order, each rounded to 8).  Status ok: the result
// bytes are in `result(it)`; trap: the report is in `it.report`.
pub call_func :: fn(it: *Interp, f: u32, args: []u8) -> Status {
    it.report.n = 0
    it.trap_site = 0
    it.need = 0
    if !prepare(it, f) { return .unsupported }
    p := it.pfn.items[cast(int, f)]
    fp := 0
    if it.frames.n > 0 {
        top := it.frames.items[it.frames.n - 1]
        fp = top.fp + top.size
    }
    if fp + p.size > VSTACK { return .trap }
    for i in 0..len(args) { it.vstack[fp + i] = args[i] }
    vec.push(&it.frames, it.a, Frame.{ f = f, call_pc = -1, fp = fp, size = p.size, bsp = it.bsp, ds = -1 })
    // a new thread of execution (err.trace.stack): main, a test, each
    // compile-time evaluation
    fresh := it.ct || it.frames.n == 1
    old: u64 = 0
    if fresh { old = trace_begin(it) }
    ok := false
    unsafe { ok = exec(it, p.entry) }
    if fresh { trace_end(it, old) }
    if !ok {
        if it.steps == 0 { return .step_limit }
        return .trap
    }
    return .ok
}

// The result bytes of the last successful call_func.
pub result :: fn(it: *Interp) -> []u8 { return vec.view(&it.res) }

// Resets the call stack and frame region after a trap (w test runs on).
pub reset :: fn(it: *Interp) {
    it.frames.n = 0
    it.tdepth = 0
    it.tblk = 0
    it.bsp = FRAME_BOX0
    rec_close_all(it, false)
}

pub trap_report :: fn(it: *Interp) -> []u8 { return vec.view(&it.report) }
