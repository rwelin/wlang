// ir/dump.w: the text form of `w dump-ir` (ir.md §6).
source :: import "source"

pub SITE_NAMES :: [20]string.{
    "", "call", "overflow", "division", "shift", "cast", "bounds", "string boundary", "stale", "unwrap",
    "any type", "placeholder", "assert", "audit", "requires", "ensures", "panic", "exit code", "type_id",
    "trace",
}

pub site_name :: fn(k: SiteKind) -> string { return SITE_NAMES[cast(int, k)] }

// The kind a trap report names for a site of kind k: an audit is reported
// as an assert (spec §17.3).
pub report_kind :: fn(k: SiteKind) -> string {
    if k == .audit_ { return "assert" }
    return site_name(k)
}

// The message of a trap instruction of kind k without a message format
// ("": none).
pub trap_message :: fn(k: SiteKind) -> string {
    if k == .assert_ || k == .audit_ { return check_message(k) }
    return ""
}

// The condition text of site s for its trap report (allocated; empty when
// its kind shows none), from src, the bytes of its file.
pub site_cond :: fn(m: *Module, s: Site, src: []u8, a: *Allocator) -> []u8 {
    if s.cond_end <= s.cond || s.kind != .assert_ && s.kind != .audit_ && s.kind != .requires_ && s.kind != .ensures_ { return src[..0] }
    b := src
    if s.cond_data { b = m.data.items[..m.data.n] }
    return cond_text(a, b[s.cond..s.cond_end])
}

// The message of a failed check of a site of kind k (spec §17.3).
pub check_message :: fn(k: SiteKind) -> string {
    switch k {
    case .assert_: return "assertion failed"
    case .audit_: return "audit failed"
    case .requires_: return "precondition failed"
    case .ensures_: return "postcondition failed"
    case .unwrap: return "unwrap of none"
    case .placeholder: return "return with _ and an ok error"
    else: return "check failed"
    }
}

// Appends the dump of function f to b.  srcs are the program's sources
// (for site positions).
pub dump_func :: fn(m: *Module, f: u32, srcs: []source.Source, b: *str.Builder) { dump_func_at(m, f, srcs, []i64.{}, b) }

// dump_func, and with at (a code generator's: per block the byte offset of
// its code in the function's, then that of the out-of-line code after the
// blocks) `bK: @OFF` and a last `stubs: @OFF`.
pub dump_func_at :: fn(m: *Module, f: u32, srcs: []source.Source, at: []i64, b: *str.Builder) {
    fu := m.funcs.items[cast(int, f)]
    _ = str.append(b, "func ")
    _ = str.append(b, fu.name)
    if fu.ty != 0 {
        _ = str.append(b, " : ")
        types.write_name(m.tt, fu.ty, b)
    }
    _ = str.append(b, "\n  params ")
    _ = str.append_int(b, cast(i64, fu.nparams))
    _ = str.append(b, ", regs ")
    _ = str.append_int(b, cast(i64, fu.nregs))
    if fu.box_size > 0 {
        _ = str.append(b, ", box ")
        _ = str.append_int(b, fu.box_size)
    }
    _ = str.append(b, "\n")
    for k in 0..fu.nblocks {
        bl := m.blocks.items[fu.block0 + k]
        _ = str.append(b, "  b")
        _ = str.append_int(b, cast(i64, k))
        _ = str.append(b, ":")
        if len(at) > 0 {
            _ = str.append(b, " @")
            _ = str.append_int(b, at[k])
        }
        _ = str.append(b, "\n")
        for i in bl.first..bl.first + bl.n {
            dump_ins(m, f, m.ins.items[i], srcs, b)
        }
    }
    if len(at) > 0 {
        _ = str.append(b, "  stubs: @")
        _ = str.append_int(b, at[cast(int, fu.nblocks)])
        _ = str.append(b, "\n")
    }
}

reg :: fn(b: *str.Builder, r: u32) {
    _ = str.append(b, "%")
    _ = str.append_int(b, cast(i64, r))
}

num :: fn(b: *str.Builder, x: u32) { _ = str.append_int(b, cast(i64, x)) }

regs_list :: fn(m: *Module, l: u32, b: *str.Builder) {
    n := list_len(m, l)
    for i in 0..n {
        if i > 0 { _ = str.append(b, ", ") }
        reg(b, list_at(m, l, i))
    }
}

quoted :: fn(b: *str.Builder, s: []u8) {
    _ = str.append(b, "\"")
    for x in s {
        if x == '"' || x == '\\' {
            _ = str.append_rune(b, '\\')
            _ = str.append_rune(b, cast(rune, x))
        } else if x == '\n' {
            _ = str.append(b, "\\n")
        } else if x == '\t' {
            _ = str.append(b, "\\t")
        } else if x < 32 || x >= 127 {
            _ = str.append(b, "\\x")
            hex2(b, x)
        } else {
            _ = str.append_rune(b, cast(rune, x))
        }
    }
    _ = str.append(b, "\"")
}

HEX :: "0123456789abcdef"

hex2 :: fn(b: *str.Builder, x: u8) {
    _ = str.append(b, HEX[cast(int, x >> 4)..cast(int, x >> 4) + 1])
    _ = str.append(b, HEX[cast(int, x & 15)..cast(int, x & 15) + 1])
}

hex64 :: fn(b: *str.Builder, x: u64) {
    _ = str.append(b, "0x")
    started := false
    for k in 0..16 {
        d := cast(int, (x >> cast(u64, 60 - 4 * k)) & 15)
        if d != 0 || started || k == 15 {
            started = true
            _ = str.append(b, HEX[d..d + 1])
        }
    }
}

block_ref :: fn(b: *str.Builder, k: u32) {
    _ = str.append(b, "b")
    num(b, k)
}

const_value :: fn(m: *Module, t: u32, bits: u64, b: *str.Builder) {
    switch class(m.tt, t) {
    case .float_:
        hex64(b, bits)
    else:
        if int_signed(m.tt, t) {
            _ = str.append_int(b, bitcast(i64, bits))
        } else if bits <= 0x7FFF_FFFF_FFFF_FFFF {
            _ = str.append_int(b, bitcast(i64, bits))
        } else {
            hex64(b, bits)
        }
    }
}

detail_flags :: fn(x: Ins, b: *str.Builder) {
    if x.flags & IRI_DETAIL != 0 { _ = str.append(b, " detail") }
    if x.flags & IRI_DFWD != 0 { _ = str.append(b, " fwd") }
}

dump_ins :: fn(m: *Module, f: u32, x: Ins, srcs: []source.Source, b: *str.Builder) {
    _ = str.append(b, "    ")
    op := x.op
    has_dst := x.dst != 0 && op != .call && op != .calli && op != .callf && op != .intrin &&
        op != .addc && op != .subc && op != .mulc && op != .store
    if has_dst {
        reg(b, x.dst)
        _ = str.append(b, " ")
        types.write_name(m.tt, reg_type(m, f, x.dst), b)
        _ = str.append(b, " = ")
    }
    switch op {
    case .call, .calli, .callf, .intrin:
        if x.dst != 0 {
            _ = str.append(b, "(")
            n := list_len(m, x.dst)
            for i in 0..n {
                if i > 0 { _ = str.append(b, ", ") }
                r := list_at(m, x.dst, i)
                reg(b, r)
                _ = str.append(b, " ")
                types.write_name(m.tt, reg_type(m, f, r), b)
            }
            _ = str.append(b, ") = ")
        }
    case .addc, .subc, .mulc:
        _ = str.append(b, "(")
        reg(b, x.dst)
        _ = str.append(b, ", ")
        reg(b, x.c)
        _ = str.append(b, ") = ")
    else:
    }
    _ = str.append(b, op_name(op))
    switch op {
    case .const_:
        _ = str.append(b, " ")
        const_value(m, reg_type(m, f, x.dst), m.consts.items[cast(int, x.a)], b)
    case .blob:
        bl := m.blobs.items[cast(int, x.a)]
        _ = str.append(b, " ")
        for i in 0..bl.size { hex2(b, m.bbytes.items[bl.off + i]) }
        for k in 0..bl.nrelocs {
            r := m.relocs.items[bl.reloc0 + k]
            _ = str.append(b, " @")
            _ = str.append_int(b, cast(i64, r.at))
            _ = str.append(b, "=")
            if r.kind == RELOC_STR {
                quoted(b, data_bytes(m, r.target, cast(u32, r.len)))
            } else if r.kind == RELOC_FN {
                _ = str.append(b, m.funcs.items[cast(int, r.target)].name)
            } else if r.kind == RELOC_POISON_PTR {
                _ = str.append(b, "poison")
            } else {
                _ = str.append(b, "poison_fn")
            }
        }
    case .str_:
        _ = str.append(b, " ")
        quoted(b, data_bytes(m, x.a, x.b))
    case .func:
        _ = str.append(b, " ")
        _ = str.append(b, m.funcs.items[cast(int, x.a)].name)
    case .zero, .frame_exit, .unreachable, .nop, .trace_enter, .trace_release:
    case .trace_ret:
        if x.flags & IRI_TESTED != 0 { _ = str.append(b, "_if") }
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", k=")
        num(b, cast(u32, tr_k(x.b)))
        c := tr_case(x.b)
        if c == TR_TOP { _ = str.append(b, " top") } else if c == TR_NEW { _ = str.append(b, " new") } else {
            _ = str.append(b, " handled i=")
            num(b, cast(u32, tr_i(x.b)))
        }
        if tr_hold(x.b) { _ = str.append(b, " hold") }
    case .trace_exit, .trace_release_ok:
        if x.flags & IRI_TESTED != 0 { _ = str.append(b, "_if") }
        _ = str.append(b, " ")
        reg(b, x.a)
    case .mov, .neg, .abs, .not, .lnot, .cast_, .trunc, .bitcast_, .chkgen, .chk:
        _ = str.append(b, " ")
        reg(b, x.a)
    case .add, .sub, .mul, .div, .rem, .addw, .subw, .mulw, .and_, .or_, .xor, .shl, .shr, .min, .max,
         .addc, .subc, .mulc, .eq, .ne, .lt, .le, .gt, .ge, .extracti, .refidx, .chkbounds, .chkstrb:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", ")
        reg(b, x.b)
    case .extract, .load, .refoff:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", ")
        num(b, x.b)
    case .insert:
        _ = str.append(b, " ")
        num(b, x.b)
        _ = str.append(b, ", ")
        reg(b, x.a)
    case .inserti:
        _ = str.append(b, " ")
        reg(b, x.b)
        _ = str.append(b, ", ")
        reg(b, x.a)
    case .store:
        _ = str.append(b, " ")
        types.write_name(m.tt, x.ty, b)
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", ")
        num(b, x.b)
        _ = str.append(b, ", ")
        if x.c == 0 { _ = str.append(b, "zero") } else { reg(b, x.c) }
    case .subslice, .chkslice:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", ")
        reg(b, x.b)
        _ = str.append(b, ", ")
        reg(b, x.c)
    case .frameref, .frame_enter:
        _ = str.append(b, " ")
        num(b, x.a)
    case .mkany, .chktid:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", ")
        num(b, x.b)
    case .trap:
        if x.a != 0 {
            _ = str.append(b, " (")
            regs_list(m, x.a, b)
            _ = str.append(b, ")")
        }
    case .call:
        _ = str.append(b, " ")
        _ = str.append(b, m.funcs.items[cast(int, x.a)].name)
        _ = str.append(b, "(")
        regs_list(m, x.b, b)
        _ = str.append(b, ")")
        detail_flags(x, b)
    case .calli:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, "(")
        regs_list(m, x.b, b)
        _ = str.append(b, ")")
        detail_flags(x, b)
    case .dstore:
        _ = str.append(b, " ")
        reg(b, x.a)
    case .callf:
        _ = str.append(b, " ")
        quoted(b, data_bytes(m, x.a, x.c))
        _ = str.append(b, "(")
        regs_list(m, x.b, b)
        _ = str.append(b, ")")
    case .intrin:
        _ = str.append(b, " ")
        _ = str.append(b, INTRIN_NAMES[cast(int, x.a)])
        if x.ty != 0 {
            _ = str.append(b, "[")
            types.write_name(m.tt, x.ty, b)
            _ = str.append(b, "]")
        }
        _ = str.append(b, "(")
        regs_list(m, x.b, b)
        _ = str.append(b, ")")
    case .jmp:
        _ = str.append(b, " ")
        block_ref(b, x.a)
    case .br:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", ")
        block_ref(b, x.b)
        _ = str.append(b, ", ")
        block_ref(b, x.c)
    case .switch_:
        _ = str.append(b, " ")
        reg(b, x.a)
        _ = str.append(b, ", [")
        n := list_len(m, x.b) / 2
        t := reg_type(m, f, x.a)
        for i in 0..n {
            if i > 0 { _ = str.append(b, ", ") }
            const_value(m, t, m.consts.items[cast(int, list_at(m, x.b, 2 * i))], b)
            _ = str.append(b, ": ")
            block_ref(b, list_at(m, x.b, 2 * i + 1))
        }
        _ = str.append(b, "], ")
        block_ref(b, x.c)
    case .ret:
        if x.a != 0 {
            _ = str.append(b, " ")
            regs_list(m, x.a, b)
        }
    }
    if x.site != 0 {
        s := m.sites.items[cast(int, x.site)]
        _ = str.append(b, "  !")
        _ = str.append(b, site_name(s.kind))
        if s.file >= 0 && s.file < len(srcs) {
            _ = str.append(b, " ")
            source.write_line_col(b, &srcs[s.file], m.a, s.off)
            if s.cond_end > s.cond {
                _ = str.append(b, " ")
                cb := srcs[s.file].bytes
                if s.cond_data { cb = m.data.items[..m.data.n] }       // as site_cond reads it
                quoted(b, cond_text(m.a, cb[s.cond..s.cond_end]))
            }
        }
    }
    _ = str.append(b, "\n")
}

// The condition text of a report (trap.report.condition): each line break
// and the indentation after it become one space.  Allocated from a.
pub cond_text :: fn(a: *Allocator, src: []u8) -> []u8 {
    out := vec.make(u8, a, len(src))
    n := 0
    i := 0
    while i < len(src) {
        ch := src[i]
        if ch == '\r' && i + 1 < len(src) && src[i + 1] == '\n' {
            i += 1
            continue
        }
        if ch == '\n' {
            out[n] = ' '
            n += 1
            i += 1
            while i < len(src) && (src[i] == ' ' || src[i] == '\t') { i += 1 }
            continue
        }
        out[n] = ch
        n += 1
        i += 1
    }
    return out[..n]
}
