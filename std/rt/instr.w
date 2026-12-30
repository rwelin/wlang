// std/rt/instr.w: instrumentation (spec §23): zones and counts, written
// at exit (also after a trap) as the trace file and the profile summary
// (std/rt/report).  Records live in byte buffers: report.Event,
// report.Total and the open zones.

Zone :: struct {
    name: string
    t0:   i64
}

now :: fn(st: *State) -> i64 {
    t := clock_ns(1)
    if !st.t0set {
        st.t0set = true
        st.t0 = t
    }
    return t - st.t0
}

zone_begin :: fn(off: u32, n: u32) {
    st := state()
    buf_add(&st.zones, Zone.{ name = text(st, cast(u64, off), cast(u64, n)), t0 = now(st) })
}

zone_end :: fn() {
    st := state()
    zend(st, false)
}

zend :: fn(st: *State, trap: bool) {
    if st.zones.n == 0 { return }
    z := buf_items(&st.zones, Zone)[st.zones.n / size_of(Zone) - 1]
    st.zones.n -= size_of(Zone)
    t := now(st)
    buf_add(&st.events, report.Event.{ name = z.name, zone = true, trap = trap, ts = z.t0, dur = t - z.t0 })
    total(st, z.name, true).n +%= 1
}

count :: fn(off: u32, n: u32, v: i64) {
    st := state()
    name := text(st, cast(u64, off), cast(u64, n))
    t := total(st, name, false)
    t.n +%= v
    buf_add(&st.events, report.Event.{ name = name, ts = now(st), value = t.n })
}

// The total for (name, zone), created if new.
total :: fn(st: *State, name: string, zone: bool) -> *report.Total {
    ts := buf_items(&st.totals, report.Total)
    for i in 0..len(ts) {
        if ts[i].zone == zone && ts[i].name == name { return &ts[i] }
    }
    buf_add(&st.totals, report.Total.{ name = name, zone = zone })
    ts = buf_items(&st.totals, report.Total)
    return &ts[len(ts) - 1]
}

close_zones :: fn(st: *State, trap: bool) {
    while st.zones.n > 0 { zend(st, trap) }
}

write_file :: fn(st: *State, path: string, b: *Buf) {
    tmp: Buf
    p := cpath(st, &tmp, path)
    defer buf_free(&tmp)
    if p == 0 { return }
    fd := sys4(SYS_OPENAT, AT_FDCWD, cast(int, p), 0x80000 | 1 | 0x40 | 0x200, 438)
    if fd < 0 { return }
    _ = write_fd(fd, b.p, b.n)
    _ = sys1(SYS_CLOSE, fd)
}

instr_out :: fn(st: *State) {
    trace := text(st, info_at(st, INFO_TRACE), info_at(st, INFO_TRACE_N))
    summary := text(st, info_at(st, INFO_SUMMARY), info_at(st, INFO_SUMMARY_N))
    if len(trace) == 0 && len(summary) == 0 { trace = "w-trace.json" }
    o: Buf
    defer buf_free(&o)
    w := buf_writer(&o)
    if len(trace) > 0 {
        report.trace(&w, buf_items(&st.events, report.Event))
        write_file(st, trace, &o)
    }
    if len(summary) > 0 {
        o.n = 0
        report.summary(&w, buf_items(&st.totals, report.Total))
        if summary == "-" {
            flush_out(st)
            _ = write_fd(2, o.p, o.n)
        } else {
            write_file(st, summary, &o)
        }
    }
}
