// ir: the intermediate representation of docs/ir.md (§1–§4, §6).
//
// One `Module` holds everything in flat arrays indexed by u32 (index 0 of
// every table means "none"): functions, blocks, instructions, register
// types, operand lists, scalar constants, trap sites, static data, blobs
// (aggregate constants) and their relocations.  The blocks of a function
// are contiguous in `blocks`, their instructions contiguous in `ins` in
// block order (after `clean`, a block may be followed by unused
// instructions); a function is appended once it has been lowered as a whole
// (`lower` builds it in scratch storage first), so functions can be
// lowered on demand in any order.
//
// Registers are typed (`regs[reg0 + r - 1]` is the type of `%r`); the
// interpreter classifies them (§2) by `class`.  Layouts come from the type
// table (`types.layout`), the target layout of spec §14.2.
str   :: import "std/str"
raw   :: import "std/raw"
sort  :: import "std/sort"
vec   :: import "vec"
types :: import "types"

pub Op :: enum u8 {
    nop
    // values (§4.1)
    const_; blob; str_; zero; func; mov
    // arithmetic (§4.2)
    add; sub; mul; div; rem; neg; abs; addw; subw; mulw
    and_; or_; xor; not; shl; shr; lnot; min; max; addc; subc; mulc
    eq; ne; lt; le; gt; ge
    // conversions (§4.3)
    cast_; trunc; bitcast_
    // aggregates (§4.4)
    extract; insert; extracti; inserti
    // references and memory (§4.5)
    chkgen; load; store; refoff; refidx; subslice; frameref; mkany
    // checks (§4.6)
    chkbounds; chkslice; chkstrb; chk; chktid; trap
    // calls (§4.7)
    call; calli; callf; intrin; dstore
    // frames and control flow (§4.9)
    frame_enter; frame_exit; jmp; br; switch_; ret; unreachable
    // the error trace (§4.10)
    trace_ret; trace_exit; trace_enter; trace_release; trace_release_ok
}

pub OP_NAMES :: [73]string.{
    "nop", "const", "blob", "str", "zero", "func", "mov",
    "add", "sub", "mul", "div", "rem", "neg", "abs", "addw", "subw", "mulw",
    "and", "or", "xor", "not", "shl", "shr", "lnot", "min", "max", "addc", "subc", "mulc",
    "eq", "ne", "lt", "le", "gt", "ge",
    "cast", "trunc", "bitcast",
    "extract", "insert", "extracti", "inserti",
    "chkgen", "load", "store", "refoff", "refidx", "subslice", "frameref", "mkany",
    "chkbounds", "chkslice", "chkstrb", "chk", "chktid", "trap",
    "call", "calli", "callf", "intrin", "dstore",
    "frame_enter", "frame_exit", "jmp", "br", "switch", "ret", "unreachable",
    "trace_ret", "trace_exit", "trace_enter", "trace_release", "trace_release_ok",
}

// Is op an operation of the error trace (§4.10)?
pub is_trace :: fn(op: Op) -> bool { return cast(u8, op) >= cast(u8, Op.trace_ret) }

// The operand b of trace_ret (§4.10): the holds the
// return ends (k), the case of its push, for the handled-error case the
// holds above the handler's (i), and whether it holds its record while
// its detail operand and defers run.
pub TR_TOP     : u32 : 0        // the error operand is a call or a direct read: its record is on top
pub TR_HANDLED : u32 : 1        // the handled error of an open handler
pub TR_NEW     : u32 : 2        // any other error: a new trace
pub TR_HOLD    : u32 : 0x10_0000

pub tr_pack :: fn(k: int, case_: u32, i: int, hold: bool) -> u32 {
    x := cast(u32, k) & 0xFF | (cast(u32, i) & 0xFF) << 8 | case_ << 16
    if hold { x |= TR_HOLD }
    return x
}
pub tr_k :: fn(b: u32) -> int { return cast(int, b & 0xFF) }
pub tr_i :: fn(b: u32) -> int { return cast(int, b >> 8 & 0xFF) }
pub tr_case :: fn(b: u32) -> u32 { return b >> 16 & 3 }
pub tr_hold :: fn(b: u32) -> bool { return b & TR_HOLD != 0 }

pub op_name :: fn(op: Op) -> string { return OP_NAMES[cast(int, op)] }

pub is_terminator :: fn(op: Op) -> bool {
    return op == .jmp || op == .br || op == .switch_ || op == .ret || op == .trap || op == .unreachable
}

// One instruction (§4).  Operand meaning depends on the op; `ty` is the
// instruction's type (the operand type of arithmetic, the result type of
// conversions, the stored type of `store`, …).
pub Ins :: struct {
    pub op:    Op
    pub flags: u8
    pub aux:   u16
    pub ty:    u32
    pub dst:   u32
    pub a:     u32
    pub b:     u32
    pub c:     u32
    pub site:  u32
}

// Ins.flags of call / calli (spec §10.5, docs/ir.md §4.7).
pub IRI_DETAIL : u8 : 1    // the last dst register receives the detail result
pub IRI_DFWD   : u8 : 2    // the callee gets this invocation's detail slot

// Ins.flags of trace_ret and trace_exit (§4.10): tested, the operation
// happens only if Error register a is not ok.
pub IRI_TESTED : u8 : 1
// Ins.flags of the intrinsics block_of and utf8_decode (ir.clean): the
// generation check is dominated by an earlier one, so it is omitted.
pub IRI_CHECKED : u8 : 4
// Ins.flags of func: the function is emitted only if the program can
// write a value the value table describes (backend.close); else the
// instruction becomes zero (std/rt/value.formatter).
pub IRI_LAZY : u8 : 8
// Ins.flags of mkany: an argument of a ..any parameter (fn.variadic.any),
// the values the value table is for (backend.writes_values).
pub IRI_VARG : u8 : 16

pub Block :: struct {
    pub first: int
    pub n:     int
}

// Function flags.
pub IRF_LOWERED : u32 : 1
pub IRF_FRAME   : u32 : 2     // has boxes (frame_enter / frame_exit)
pub IRF_THUNK   : u32 : 4     // compile-time thunk
pub IRF_TEST    : u32 : 8
pub IRF_STD     : u32 : 16    // belongs to a std module (leak sites skip it)
pub IRF_FOREIGN : u32 : 32    // a #foreign function (called with callf)
pub IRF_BUSY    : u32 : 64    // being lowered
pub IRF_CALL    : u32 : 128   // a thunk calling a function (lower.call_thunk): its call has no source
pub IRF_NOTRACE : u32 : 256   // the trace-free variant of a function that contract conditions call (err.trace.cond)

pub Func :: struct {
    pub cfn:      int       // checker function index (-1: a test)
    pub tst:      int       // test index for IRF_TEST
    pub ty:       u32       // function type (0 for a test)
    pub flags:    u32
    pub name:     string    // display name (fn.name.display)
    pub file:     int       // the file of its body
    pub nparams:  int
    pub reg0:     int
    pub nregs:    int
    pub block0:   int
    pub nblocks:  int
    pub box_size: i64
    pub nres:     int
}

// Trap site kinds: select the trap kind of spec §17.1.
pub SiteKind :: enum u8 {
    none_; call; overflow; division; shift; cast; bounds; strb; stale; unwrap; any_type
    placeholder; assert_; audit_; requires_; ensures_; panic_; exit_code
    ct_whole        // compile time only: type_id, static_count or static_at evaluated (ct.type_id,
                    // ct.registry.ct; E0905)
    trace_          // a record of the error trace (§4.10): a return, or a capability member
                    // (with has_fmt: fmt is the member's display name)
}

// The operator of an overflow / division site (trap.msg.table).
pub OPK_ADD : u8 : 1
pub OPK_SUB : u8 : 2
pub OPK_MUL : u8 : 3
pub OPK_NEG : u8 : 4
pub OPK_ABS : u8 : 5
pub OPK_DIV : u8 : 6
pub OPK_REM : u8 : 7

pub Site :: struct {
    pub kind:     SiteKind
    pub op:       u8        // OPK_* for overflow and division sites
    pub file:     int       // program file (-1: none)
    pub off:      int       // byte offset of the location
    pub func:     u32       // IR function containing the location
    pub cond:     int       // condition source: byte offsets [cond, cond_end) in the file
    pub cond_end: int       //   or, with cond_data, in data (spliced code, trap.report.condition)
    pub cond_data: bool
    pub fmt:      u32       // message format: data[fmt .. fmt + fmt_len)
    pub fmt_len:  u32
    pub has_fmt:  bool
    pub notes:    Span      // in spliced code: where it came from (trap.report.expansion; data)
    pub name:     Span      // the function's display name to report instead (trap statements; data)
}

// Relocation kinds of blobs.
pub RELOC_STR        : u8 : 1   // string reference to data[target .. target+len)
pub RELOC_FN         : u8 : 2   // function value of IR function target
pub RELOC_POISON_PTR : u8 : 3   // the poison reference (16 bytes at `at`)
pub RELOC_POISON_FN  : u8 : 4

pub Blob :: struct {
    pub ty:      u32
    pub off:     int        // bytes in Module.bbytes
    pub size:    int
    pub reloc0:  int
    pub nrelocs: int
}

pub Reloc :: struct {
    pub at:     int
    pub kind:   u8
    pub target: u32
    pub len:    int
}

pub Span :: struct {
    pub off: u32
    pub len: u32
}

// Intrinsics (§4.7).
pub Intrin :: enum u8 {
    none_
    // std/raw (spec §18.5)
    offset; diff; load; store; copy; fill; header_gen; header_flags; header_size; bump_gen
    make_ptr; make_slice; make_string; block_of; slice_block; string_block
    // others
    type_name; error_name; error_message; utf8_decode
    // static registries and instrumentation (spec §13.11, §23.9; §4.8)
    static_key; prof_now; prof_record
    // the table of value formatting (std/rt/value; §4.7); value_fmt marks
    // std/rt/value.formatter, an ordinary function whose func is IRI_LAZY
    value_words; value_names; value_fmt
    // the error trace (std/rt/value; §4.10): the thread's trace block, the
    // texts of a record's site
    trace_block; trace_site
    // compile time only: the type builtins on a type value that is not
    // comptime-known (spec ct.typeinfo.known; the result type is the
    // destination register's)
    type_size; type_align; type_zeroable; type_info; field_info; member_info; variant_info; param_info; result_info
    // the platform primitives of the runtime (std/rt) and raw.syscall on
    // the linux targets, in code for a code generator only (§4.7)
    syscall; tp; set_tp; fp; ctx_save; ctx_restore; info
    // compile time only: an operation on code values (spec §24; Ins.c is
    // the operation, syn.Op)
    code
}

pub INTRIN_NAMES :: [46]string.{
    "", "offset", "diff", "load", "store", "copy", "fill", "header_gen", "header_flags",
    "header_size", "bump_gen", "make_ptr", "make_slice", "make_string", "block_of", "slice_block",
    "string_block", "type_name", "error_name", "error_message", "utf8_decode",
    "static_key", "prof_now", "prof_record", "value_words", "value_names", "value_fmt", "trace_block", "trace_site",
    "type_size", "type_align", "type_zeroable", "type_info", "field_info", "member_info", "variant_info",
    "param_info", "result_info",
    "syscall", "tp", "set_tp", "fp", "ctx_save", "ctx_restore", "info", "code",
}

// The reserved type id of runtime-provided capability data (ir.md §7.4).
pub HOST_TID : u32 : 0xFFFF_FFF0

pub Module :: struct {
    pub a:      *Allocator
    pub tt:     *types.Table
    pub funcs:  vec.Vec(Func)
    pub blocks: vec.Vec(Block)
    pub ins:    vec.Vec(Ins)
    pub regs:   vec.Vec(u32)
    pub lists:  vec.Vec(u32)
    pub consts: vec.Vec(u64)
    pub sites:  vec.Vec(Site)
    pub data:   vec.Vec(u8)
    pub blobs:  vec.Vec(Blob)
    pub bbytes: vec.Vec(u8)
    pub relocs: vec.Vec(Reloc)
    pub err_name: vec.Vec(Span)     // per error id (0 = ok)
    pub err_msg:  vec.Vec(Span)
    pub tname:    vec.Vec(Span)     // per type id (0 unused)
    pub tid_type: vec.Vec(u32)      // per type id: the type
    pub keys:     vec.Vec(Span)     // per static id (0: ""): its key (spec §13.11)
    pub audits:   bool
    pub instrument: bool
    strtab:  []u32                  // data dedup: (offset+1) of strings, open addressing
    strlen:  []u32
    strused: int
}

pub init :: fn(a: *Allocator, tt: *types.Table) -> Module {
    m := Module.{ a = a, tt = tt }
    vec.push(&m.funcs, a, Func.{ cfn = -1, name = "<poison>" })
    vec.push(&m.blocks, a, Block.{})
    vec.push(&m.ins, a, Ins.{})
    vec.push(&m.lists, a, 0)
    vec.push(&m.consts, a, 0)
    vec.push(&m.sites, a, Site.{ file = -1 })
    vec.push(&m.blobs, a, Blob.{})
    vec.push(&m.relocs, a, Reloc.{})
    vec.push(&m.err_name, a, Span.{})
    vec.push(&m.err_msg, a, Span.{})
    vec.push(&m.tname, a, Span.{})
    vec.push(&m.tid_type, a, 0)
    vec.push(&m.keys, a, Span.{})
    m.strtab = vec.make(u32, a, 1024)
    m.strlen = vec.make(u32, a, 1024)
    return m
}

pub release :: fn(m: *Module) {
    a := m.a
    for i in 1..m.funcs.n { str.free(a, m.funcs.items[i].name) }
    vec.free(&m.funcs, a)
    vec.free(&m.blocks, a)
    vec.free(&m.ins, a)
    vec.free(&m.regs, a)
    vec.free(&m.lists, a)
    vec.free(&m.consts, a)
    vec.free(&m.sites, a)
    vec.free(&m.data, a)
    vec.free(&m.blobs, a)
    vec.free(&m.bbytes, a)
    vec.free(&m.relocs, a)
    vec.free(&m.err_name, a)
    vec.free(&m.err_msg, a)
    vec.free(&m.tname, a)
    vec.free(&m.tid_type, a)
    vec.free(&m.keys, a)
    vec.free_slice(a, m.strtab)
    vec.free_slice(a, m.strlen)
}

// ---- tables ------------------------------------------------------------------------

// A new operand list of the given items.
pub list :: fn(m: *Module, items: []u32) -> u32 {
    if len(items) == 0 { return 0 }
    l := cast(u32, m.lists.n)
    vec.push(&m.lists, m.a, cast(u32, len(items)))
    for x in items { vec.push(&m.lists, m.a, x) }
    return l
}

pub list_len :: fn(m: *Module, l: u32) -> int { return cast(int, m.lists.items[cast(int, l)]) }

pub list_at :: fn(m: *Module, l: u32, i: int) -> u32 { return m.lists.items[cast(int, l) + 1 + i] }

pub add_const :: fn(m: *Module, bits: u64) -> u32 {
    vec.push(&m.consts, m.a, bits)
    return cast(u32, m.consts.n - 1)
}

pub add_site :: fn(m: *Module, s: Site) -> u32 {
    vec.push(&m.sites, m.a, s)
    return cast(u32, m.sites.n - 1)
}

hash_bytes :: fn(b: []u8) -> u32 {
    h: u32 = 2166136261
    for x in b { h = (h ^ cast(u32, x)) *% 16777619 }
    return h
}

// The offset of bytes b in the static data (deduplicated; "" is offset 0).
pub data_str :: fn(m: *Module, b: []u8) -> u32 {
    if len(b) == 0 { return 0 }
    mask := len(m.strtab) - 1
    i := cast(int, hash_bytes(b)) & mask
    while m.strtab[i] != 0 {
        off := cast(int, m.strtab[i] - 1)
        if cast(int, m.strlen[i]) == len(b) && same(m.data.items[off..off + len(b)], b) { return cast(u32, off) }
        i = (i + 1) & mask
    }
    if m.data.n == 0 { vec.push(&m.data, m.a, 0) }   // offset 0 stays the empty string
    off := m.data.n
    for x in b { vec.push(&m.data, m.a, x) }
    m.strtab[i] = cast(u32, off + 1)
    m.strlen[i] = cast(u32, len(b))
    m.strused += 1
    if m.strused * 2 > len(m.strtab) { grow_strtab(m) }
    return cast(u32, off)
}

same :: fn(x: []u8, y: []u8) -> bool {
    if len(x) != len(y) { return false }
    for i in 0..len(x) {
        if x[i] != y[i] { return false }
    }
    return true
}

grow_strtab :: fn(m: *Module) {
    ot := m.strtab
    ol := m.strlen
    m.strtab = vec.make(u32, m.a, 2 * len(ot))
    m.strlen = vec.make(u32, m.a, 2 * len(ot))
    mask := len(m.strtab) - 1
    for k in 0..len(ot) {
        if ot[k] == 0 { continue }
        off := cast(int, ot[k] - 1)
        n := cast(int, ol[k])
        i := cast(int, hash_bytes(m.data.items[off..off + n])) & mask
        while m.strtab[i] != 0 { i = (i + 1) & mask }
        m.strtab[i] = ot[k]
        m.strlen[i] = ol[k]
    }
    vec.free_slice(m.a, ot)
    vec.free_slice(m.a, ol)
}

pub data_string :: fn(m: *Module, s: string) -> u32 {
    return data_str(m, sbytes(s))
}

// The bytes of string s (no copy; never written).
pub sbytes :: fn(s: string) -> []u8 {
    r := []u8.{}
    if len(s) == 0 { return r }
    unsafe { r = raw.make_slice(u8, raw.string_block(s), len(s)) }
    return r
}

// The static data bytes data[off .. off+n).
pub data_bytes :: fn(m: *Module, off: u32, n: u32) -> []u8 {
    return m.data.items[cast(int, off)..cast(int, off + n)]
}

// ---- types -------------------------------------------------------------------------

pub RC :: enum u8 { int_; float_; agg }

// The register class of type t (§2).
pub class :: fn(tt: *types.Table, t: u32) -> RC {
    switch types.kind(tt, types.base(tt, t)) {
    case .f32, .f64: return .float_
    case .boolean, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .rune, .error_val, .enum_t, .rawptr, .func, .type_val, .code_val:
        return .int_
    else:
        return .agg
    }
}

// Integer width in bits and signedness (bool 8, rune/Error/type 32,
// rawptr/fn 64, enums their backing type).
pub int_bits :: fn(tt: *types.Table, t: u32) -> int {
    b := types.base(tt, t)
    switch types.kind(tt, b) {
    case .boolean, .i8, .u8: return 8
    case .i16, .u16: return 16
    case .i32, .u32, .rune, .error_val, .type_val, .code_val, .f32: return 32
    case .enum_t: return int_bits(tt, types.get(tt, b).elem)
    else: return 64
    }
}

pub int_signed :: fn(tt: *types.Table, t: u32) -> bool {
    b := types.base(tt, t)
    switch types.kind(tt, b) {
    case .i8, .i16, .i32, .i64: return true
    case .enum_t: return int_signed(tt, types.get(tt, b).elem)
    else: return false
    }
}

pub size :: fn(tt: *types.Table, t: u32) -> i64 {
    k := types.kind(tt, types.base(tt, t))
    if k == .type_val || k == .code_val { return 4 }
    return types.tsize(tt, t)
}

pub align :: fn(tt: *types.Table, t: u32) -> i64 {
    k := types.kind(tt, types.base(tt, t))
    if k == .type_val || k == .code_val { return 4 }
    return types.talign(tt, t)
}

// Optional layout: 1 niche on addr (?*T, ?any, ?fn), 2 niche on len
// (?[]T, ?string), 0 a flag optional.
pub opt_niche :: fn(tt: *types.Table, opt: u32) -> int {
    e := types.get(tt, types.base(tt, opt)).elem
    switch types.kind(tt, types.base(tt, e)) {
    case .ptr, .any, .func: return 1
    case .slice, .string: return 2
    else: return 0
    }
}

// The payload offset of union type u.
pub union_payload_off :: fn(tt: *types.Table, u: u32) -> i64 {
    b := types.base(tt, u)
    ty := types.get(tt, b)
    pal: i64 = 1
    for i in 0..cast(int, ty.count) {
        vt := types.variant(tt, b, i).ty
        if vt == 0 { continue }
        al := types.talign(tt, vt)
        if al > pal { pal = al }
    }
    tag := cast(i64, ty.tag)
    if tag == 0 { tag = 1 }
    return (tag + pal - 1) / pal * pal
}

pub union_tag_size :: fn(tt: *types.Table, u: u32) -> int {
    t := types.get(tt, types.base(tt, u)).tag
    if t == 0 { return 1 }
    return cast(int, t)
}

// ---- functions ---------------------------------------------------------------------

pub new_func :: fn(m: *Module, f: Func) -> u32 {
    vec.push(&m.funcs, m.a, f)
    return cast(u32, m.funcs.n - 1)
}

// The type of register r of function f.
pub reg_type :: fn(m: *Module, f: u32, r: u32) -> u32 {
    fu := m.funcs.items[cast(int, f)]
    return m.regs.items[fu.reg0 + cast(int, r) - 1]
}

pub block_of :: fn(m: *Module, f: u32, k: int) -> Block {
    return m.blocks.items[m.funcs.items[cast(int, f)].block0 + k]
}
