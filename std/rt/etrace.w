// std/rt/etrace.w: the error trace of the compiled targets (spec §10.4,
// docs/ir.md §4.10).
//
// Each thread of execution has a trace block that `State.trace` points to
// (for the main thread and the tests, `State.tb`); its layout and
// operations are std/rt/report's (trace.w), shared with the interpreter.
// A site is a row of the site table.
//
// The generated code calls tr_ret, tr_exit, tr_enter and tr_release, on
// the error path only: linux-aarch64 through hand-written wrappers that
// keep every register the code may hold a value in
// (compiler/src/native/native.w trace_wrapper), c directly.

trace_of :: fn(st: *State) -> report.Trace {
    return report.Trace.{ data = to_any(st), ld = tb_ld, st = tb_st }
}
tb_ld :: fn(data: any, i: int) -> u32 { return ld32(from_any(State, data).trace + cast(uint, 4 * i)) }
tb_st :: fn(data: any, i: int, v: u32) { st32(from_any(State, data).trace + cast(uint, 4 * i), v) }

// A failing return of error code (err.trace.push): x is the site row
// << 32 | the packed operand.
tr_ret :: fn(x: u64, code: u32) {
    st := state()
    if st.trace != 0 { report.trace_ret(trace_of(st), truncate(u32, x), truncate(u32, x >> 32), code) }
}

// The end of a holding return, after its defers.
tr_exit :: fn() {
    st := state()
    if st.trace != 0 { report.trace_exit(trace_of(st)) }
}

// A handler's block is entered.
tr_enter :: fn() {
    st := state()
    if st.trace != 0 { report.trace_enter(trace_of(st)) }
}

// A handler's block is left.
tr_release :: fn() {
    st := state()
    if st.trace != 0 { report.trace_release(trace_of(st)) }
}

// std/rt/value.trace_block.
rt_trace_block :: fn() -> uint { return state().trace }

// std/rt/value.trace_site: the location (which 0) or function (1) text
// of site row k.
rt_trace_site :: fn(k: u32, which: int) -> string {
    st := state()
    i := 2
    if which != 0 { i = 4 }
    return text(st, site_field(st, k, i), site_field(st, k, i + 1))
}

// Starts a thread of execution (main, a test) on an empty trace.
trace_reset :: fn(st: *State) {
    unsafe { st.trace = cast(uint, raw.slice_block(st.tb[..]).addr) }
    mfill(st.trace, 0, 272)
}
