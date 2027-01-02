// interp/trace.w: the error trace (spec §10.4, docs/ir.md §4.10).
//
// Each thread of execution has a trace block in the host segment, where
// W code reads it (std/errors through value.trace_block): the same layout
// as on the compiled targets (std/rt/etrace.w).
//
//   ring[32] {sk: u32, code: u32}   sk = site << 9 | back << 3 | ends << 2 | kind
//   n, held, lo, depth: u32         at 256, 260, 264, 268      272 bytes
//
// A site is an IR site id.  The operations are those of std/rt/etrace.w.

TB_N     : u64 : 256
TB_HELD  : u64 : 260
TB_LO    : u64 : 264
TB_DEPTH : u64 : 268
pub TB_SIZE : u64 : 272
TB_CAP   : i64 : 32

K_ORIGIN : u32 : 0
K_DURING : u32 : 1
K_PROP   : u32 : 2

// The sub-operations of XOp.trace_ret (XIns.v).
pub TS_RET     : u16 : 0
pub TS_EXIT    : u16 : 1
pub TS_ENTER   : u16 : 2
pub TS_RELEASE : u16 : 3

TB :: struct {
    it: *Interp
    b:  u64
}

t_gv :: fn(t: TB, off: u64) -> i64 { return cast(i64, get_u32(t.it, t.b + off)) }
t_sv :: fn(t: TB, off: u64, v: i64) { put_u32(t.it, t.b + off, truncate(u32, cast(u64, v))) }
t_slot_at :: fn(t: TB, k: i64) -> u64 { return t.b + cast(u64, k % TB_CAP) * 8 }
t_back_of :: fn(t: TB, k: i64) -> i64 { return cast(i64, get_u32(t.it, t_slot_at(t, k)) >> 3 & 63) }

t_push :: fn(t: TB, site: u32, kind: u32, code: u32) {
    n := t_gv(t, TB_N)
    put_u32(t.it, t_slot_at(t, n), site << 9 | kind)
    put_u32(t.it, t_slot_at(t, n) + 4, code)
    n += 1
    t_sv(t, TB_N, n)
    if n - t_gv(t, TB_LO) > TB_CAP { t_sv(t, TB_LO, n - TB_CAP) }
}

t_cut :: fn(t: TB, n2: i64) {
    t_sv(t, TB_N, n2)
    if n2 < t_gv(t, TB_LO) { t_sv(t, TB_LO, n2) }
}

t_prev :: fn(t: TB, held: i64, d: i64) -> i64 {
    if d <= 0 { return 0 }
    r := held - 1
    lo := t_gv(t, TB_LO)
    if r < lo || t_back_of(t, r) == TB_CAP { return lo }
    return r - t_back_of(t, r) + 1
}

t_set_back :: fn(t: TB, p: i64) {
    r := t_gv(t, TB_N) - 1
    if r < t_gv(t, TB_LO) || r < 0 { return }
    b: i64 = 0
    if p != 0 { b = r - (p - 1) }
    if b > TB_CAP { b = TB_CAP }
    if b < 0 { b = 0 }
    a := t_slot_at(t, r)
    put_u32(t.it, a, get_u32(t.it, a) & ~cast(u32, 63 << 3) | truncate(u32, cast(u64, b)) << 3)
}

t_walk :: fn(t: TB, k: int) -> i64 {
    h := t_gv(t, TB_HELD)
    d := t_gv(t, TB_DEPTH)
    for i in 0..k {
        d -= 1
        h = t_prev(t, h, d)
    }
    return h
}

t_release :: fn(t: TB) {
    d := t_gv(t, TB_DEPTH) - 1
    if d < 0 { d = 0 }
    t_sv(t, TB_DEPTH, d)
    t_sv(t, TB_HELD, t_prev(t, t_gv(t, TB_HELD), d))
}

// A failing return (err.trace.push): b is the packed operand of
// trace_ret (ir.tr_pack).
t_ret :: fn(t: TB, b: u32, site: u32, code: u32) {
    k := ir.tr_k(b)
    ev := t_walk(t, k)
    lost := ev != 0 && ev - 1 < t_gv(t, TB_LO)
    switch ir.tr_case(b) {
    case ir.TR_TOP:
        t_push(t, site, K_PROP, code)
    case ir.TR_HANDLED:
        t_cut(t, t_walk(t, ir.tr_i(b)))
        t_push(t, site, K_PROP, code)
    else:
        held := t_gv(t, TB_HELD)
        t_cut(t, held)
        if held != 0 { t_push(t, site, K_DURING, code) } else { t_push(t, site, K_ORIGIN, code) }
    }
    if lost { ev = t_gv(t, TB_LO) }
    if ir.tr_hold(b) {
        t_set_back(t, ev)
        t_sv(t, TB_HELD, t_gv(t, TB_N))
        t_sv(t, TB_DEPTH, t_gv(t, TB_DEPTH) - cast(i64, k) + 1)
    } else {
        t_sv(t, TB_HELD, ev)
        t_sv(t, TB_DEPTH, t_gv(t, TB_DEPTH) - cast(i64, k))
    }
}

// Executes a prepared trace operation (XOp.trace_ret, sub-operation x.v).
trace_op :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) {
    if it.tblk == 0 { return }
    t := TB.{ it = it, b = it.tblk }
    switch x.v {
    case TS_RET: t_ret(t, x.b, x.c, truncate(u32, r64(fp, x.a)))
    case TS_EXIT:
        t_cut(t, t_gv(t, TB_HELD))
        t_release(t)
    case TS_ENTER:
        t_set_back(t, t_gv(t, TB_HELD))
        t_sv(t, TB_HELD, t_gv(t, TB_N))
        t_sv(t, TB_DEPTH, t_gv(t, TB_DEPTH) + 1)
    else:
        t_release(t)
    }
}

// A record pushed by a host capability (err.trace.runtime): an origin or
// during record at the member's site, the return's hold ending at once.
pub host_push :: fn(it: *Interp, site: u32, code: u32) {
    if it.tblk == 0 || !it.tracing || site == 0 || code == 0 { return }
    t_ret(TB.{ it = it, b = it.tblk }, ir.tr_pack(0, ir.TR_NEW, 0, false), site, code)
}

// Starts a thread of execution on a fresh, empty block (main, a test, a
// compile-time evaluation); returns the block it replaces.
pub trace_begin :: fn(it: *Interp) -> u64 {
    old := it.tblk
    if !it.tracing {
        it.tblk = 0
        return old
    }
    d := it.tdepth
    while it.tpool.n <= d { vec.push(&it.tpool, it.a, host_alloc(it, TB_SIZE)) }
    it.tblk = it.tpool.items[d]
    it.tdepth += 1
    b, _ := view(it, it.tblk, TB_SIZE)
    for i in 0..len(b) { b[i] = 0 }
    return old
}

pub trace_end :: fn(it: *Interp, old: u64) {
    if it.tblk != 0 && it.tdepth > 0 { it.tdepth -= 1 }
    it.tblk = old
}

// The text of record site k (an IR site): which 0 its location
// FILE:LINE:COL, 1 the name of its function or capability member.
trace_site_text :: fn(it: *Interp, k: u32, which: u64) -> string {
    b := str.builder(it.a)
    if k != 0 && cast(int, k) < it.m.sites.n {
        s := it.m.sites.items[cast(int, k)]
        if which == 0 {
            if s.file >= 0 { source.write_pos(&b, &it.prog.files.items[s.file].src, it.a, s.off) }
        } else if s.has_fmt {
            t := ""
            unsafe { t, _ = str.view_bytes(ir.data_bytes(it.m, s.fmt, s.fmt_len)) }
            _ = str.append(&b, t)
        } else {
            _ = str.append(&b, it.m.funcs.items[cast(int, s.func)].name)
        }
    }
    return str.finish(&b)
}

// ---- the host capabilities (err.trace.runtime) ----------------------------------------------

// The capability member of host function k ("" for none or no Error).
HOST_MEMBERS :: [23]string.{
    "", "Allocator.alloc", "", "Reader.read", "Writer.write", "Writer.write_str", "Fs.open", "Fs.close",
    "Fs.read", "Fs.write", "Fs.size", "Fs.remove", "Fs.list_dir", "", "", "", "Fs.stat", "Fs.mkdir",
    "Fs.rename", "", "Process.spawn", "Process.wait", "Random.fill",
}

// After host function k returned the results of call x: a failing
// capability call pushes one record, at its member's declaration.
host_trace :: unsafe fn(it: *Interp, k: u32, x: XIns, fp: rawptr) {
    if it.tblk == 0 || !it.tracing || cast(int, k) >= len(HOST_MEMBERS) || HOST_MEMBERS[cast(int, k)] == "" { return }
    nd := cast(int, it.xl.items[cast(int, x.c)])
    if nd == 0 { return }
    code := truncate(u32, r64(fp, dst(it, x, nd - 1)))
    if code == 0 { return }
    host_push(it, member_site(it, k), code)
}

// The IR site of the member of host function k (made on first use).
member_site :: fn(it: *Interp, k: u32) -> u32 {
    while it.hsites.n <= cast(int, k) { vec.push(&it.hsites, it.a, 0) }
    if it.hsites.items[cast(int, k)] != 0 { return it.hsites.items[cast(int, k)] }
    name := HOST_MEMBERS[cast(int, k)]
    dot := 0
    for i in 0..len(name) {
        if name[i] == '.' { dot = i }
    }
    st := ir.Site.{ kind = .trace_, file = -1 }
    for fi in 0..it.prog.files.n {
        fl := &it.prog.files.items[fi]
        if fl.module != it.prog.core { continue }
        off := field_pos(it, fl, name[..dot], name[dot + 1..])
        if off >= 0 {
            st.file = fi
            st.off = off
        }
    }
    b := str.builder(it.a)
    _ = str.append(&b, "std/core.")
    _ = str.append(&b, name)
    dn := str.finish(&b)
    st.fmt = ir.data_string(it.m, dn)
    st.fmt_len = cast(u32, len(dn))
    st.has_fmt = true
    str.free(it.a, dn)
    s := ir.add_site(it.m, st)
    it.hsites.items[cast(int, k)] = s
    return s
}

// The offset of field fname of the struct declared as tname in file fl (-1: none).
field_pos :: fn(it: *Interp, fl: *load.File, tname: string, fname: string) -> int {
    t := &fl.parsed.tree
    toks := fl.lexed.toks.items
    for n in 0..t.nodes.n {
        nd := t.nodes.items[n]
        if nd.kind != .const_decl || intern.name(it.names, toks[nd.tok].aux) != tname { continue }
        v := t.nodes.items[nd.b]
        if v.kind != .struct_type { continue }
        for fd in ast.list_items(t, v.a) {
            fn_ := t.nodes.items[fd]
            if intern.name(it.names, toks[fn_.tok].aux) == fname { return cast(int, toks[fn_.tok].pos) }
        }
    }
    return -1
}

// ---- the trap report (trap.report.backtrace) ---------------------------------------------------

// Appends the trace of the error being handled, if a record is held.
pub rep_trace :: fn(it: *Interp, w: *core.Writer) {
    if it.tblk == 0 { return }
    words: [68]u32
    for i in 0..68 { words[i] = get_u32(it, it.tblk + cast(u64, 4 * i)) }
    recs: [32]u64
    nr, inc := report.held_trace(words[..], recs[..])
    if nr == 0 && !inc { return }
    if nr > 0 { report.trace_head(w, err_text(it, truncate(u32, recs[0]))) }
    last: u32 = 0
    for i in 0..nr {
        r := recs[i]
        site := truncate(u32, r >> 32) >> 9
        code := truncate(u32, r)
        name := ""
        if i == 0 || code != last { name = err_text(it, code) }
        last = code
        fname := trace_site_text(it, site, 1)
        loc := trace_site_text(it, site, 0)
        report.trace_line(w, r, fname, loc, name)
        str.free(it.a, fname)
        str.free(it.a, loc)
    }
    if inc {
        if nr == 0 { report.trace_head(w, "?") }
        report.trace_lost(w)
    }
}

// The canonical name of the program's error id e (a view of the module's data).
err_text :: fn(it: *Interp, e: u32) -> string {
    if e == 0 || cast(int, e) >= it.m.err_name.n { return "?" }
    sp := it.m.err_name.items[cast(int, e)]
    return bstr(ir.data_bytes(it.m, sp.off, sp.len))
}
