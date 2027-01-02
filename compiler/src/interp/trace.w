// interp/trace.w: the error trace (spec §10.4, docs/ir.md §4.10).
//
// Each thread of execution has a trace block in the host segment, where
// W code reads it (std/errors through value.trace_block); its layout and
// operations are std/rt/report's (trace.w), shared with the compiled
// targets. A site is an IR site id.

pub TB_SIZE : u64 : 272

// The sub-operations of XOp.trace_ret (XIns.v).
pub TS_RET     : u16 : 0
pub TS_EXIT    : u16 : 1
pub TS_ENTER   : u16 : 2
pub TS_RELEASE : u16 : 3

trace_of :: fn(it: *Interp) -> report.Trace {
    return report.Trace.{ data = to_any(it), ld = tb_ld, st = tb_st }
}
tb_ld :: fn(data: any, i: int) -> u32 {
    it := from_any(Interp, data)
    return get_u32(it, it.tblk + cast(u64, 4 * i))
}
tb_st :: fn(data: any, i: int, v: u32) {
    it := from_any(Interp, data)
    put_u32(it, it.tblk + cast(u64, 4 * i), v)
}

// Executes a prepared trace operation (XOp.trace_ret, sub-operation x.v).
trace_op :: unsafe fn(it: *Interp, x: XIns, fp: rawptr) {
    if it.tblk == 0 { return }
    switch x.v {
    case TS_RET: report.trace_ret(trace_of(it), x.b, x.c, truncate(u32, r64(fp, x.a)))
    case TS_EXIT: report.trace_exit(trace_of(it))
    case TS_ENTER: report.trace_enter(trace_of(it))
    else: report.trace_release(trace_of(it))
    }
}

// A record pushed by a host capability (err.trace.runtime): an origin or
// during record at the member's site, the return's hold ending at once.
pub host_push :: fn(it: *Interp, site: u32, code: u32) {
    if it.tblk == 0 || !it.tracing || site == 0 || code == 0 { return }
    report.trace_ret(trace_of(it), ir.tr_pack(0, ir.TR_NEW, 0, false), site, code)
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

// After host function k returned code, the Error of call x: a failing
// capability call pushes one record, at its member's declaration.
host_trace :: fn(it: *Interp, k: u32, code: u32) {
    if it.tblk == 0 || !it.tracing || cast(int, k) >= len(HOST_MEMBERS) || HOST_MEMBERS[cast(int, k)] == "" { return }
    while it.hsites.n <= cast(int, k) { vec.push(&it.hsites, it.a, 0) }
    if it.hsites.items[cast(int, k)] == 0 { it.hsites.items[cast(int, k)] = it.member_fn(it.lower_ctx, HOST_MEMBERS[cast(int, k)]) }
    host_push(it, it.hsites.items[cast(int, k)], code)
}

// ---- the trap report (trap.report.backtrace) ---------------------------------------------------

// Appends the trace of the error being handled, if a record is held.
pub rep_trace :: fn(it: *Interp, w: *core.Writer) {
    if it.tblk != 0 { report.write_held(w, trace_of(it), rep_trace_text) }
}

rep_trace_text :: fn(data: any, w: *core.Writer, which: int, x: u32) {
    it := from_any(Interp, data)
    if which == 2 {
        report.put(w, err_text(it, x))
        return
    }
    t := trace_site_text(it, x, cast(u64, which))
    report.put(w, t)
    str.free(it.a, t)
}

// The canonical name of the program's error id e (a view of the module's data).
err_text :: fn(it: *Interp, e: u32) -> string {
    if e == 0 || cast(int, e) >= it.m.err_name.n { return "?" }
    sp := it.m.err_name.items[cast(int, e)]
    return bstr(ir.data_bytes(it.m, sp.off, sp.len))
}
