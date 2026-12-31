// std/rt/instr.w: instrumentation (spec §23, §23.9): the events of
// prof.record, paired into zones (an end ends the innermost open zone),
// and counters, written at exit (also after a trap) as the trace file and
// the profile summary (std/rt/report).  Records live in byte buffers:
// report.Event, Total and the open zones; names are the keys of the
// static ids (key_of).

Zone :: struct {
    id: u32
    t0: i64
}

// The summary's total for the zone or counter with a static id.
Total :: struct {
    id:   u32
    zone: bool
    n:    i64
}

// prof.now: the monotonic clock in ns from the first reading.
prof_now :: fn() -> i64 { return now(state()) }

now :: fn(st: *State) -> i64 {
    t := clock_ns(1)
    if !st.t0set {
        st.t0set = true
        st.t0 = t
    }
    return t - st.t0
}

// prof.record(kind, id, at, amount) (instr.prim.record, instr.prim.runtime):
// kind 0 begins a zone, 1 ends the innermost one, 2 adds to a counter.
prof_record :: fn(kind: int, id: int, at: i64, amount: i64) {
    st := state()
    sid := truncate(u32, id)
    switch kind {
    case 0:
        buf_add(&st.zones, Zone.{ id = sid, t0 = at })
    case 1:
        zend(st, at, false)
    else:
        t := total(st, sid, false)
        t.n +%= amount
        buf_add(&st.events, report.Event.{ name = key_of(sid), ts = at, value = t.n })
    }
}

zend :: fn(st: *State, at: i64, trap: bool) {
    if st.zones.n == 0 { return }
    z := buf_items(&st.zones, Zone)[st.zones.n / size_of(Zone) - 1]
    st.zones.n -= size_of(Zone)
    buf_add(&st.events, report.Event.{ name = key_of(z.id), zone = true, trap = trap, ts = z.t0, dur = at - z.t0 })
    total(st, z.id, true).n +%= 1
}

// The total for (id, zone), created if new.
total :: fn(st: *State, id: u32, zone: bool) -> *Total {
    ts := buf_items(&st.totals, Total)
    for i in 0..len(ts) {
        if ts[i].id == id && ts[i].zone == zone { return &ts[i] }
    }
    buf_add(&st.totals, Total.{ id = id, zone = zone })
    ts = buf_items(&st.totals, Total)
    return &ts[len(ts) - 1]
}

close_zones :: fn(st: *State, trap: bool) {
    t := now(st)
    while st.zones.n > 0 { zend(st, t, trap) }
}

// static_key(id) (ct.registry.order): the key of a static id, from the
// key table of the program.
key_of :: fn(id: u32) -> string {
    st := state()
    if cast(u64, id) >= info_at(st, INFO_NKEYS) { return "" }
    p := cast(uint, info_at(st, INFO_KEYS)) + 8 * cast(uint, id)
    return text(st, cast(u64, ld32(p)), cast(u64, ld32(p + 4)))
}

// Entry points of the runtime of compilers before M7 (bootstrap/w1.c
// built from older sources must find them); never called.
zone_begin :: fn(off: u32, n: u32) {}
zone_end :: fn() {}
count :: fn(off: u32, n: u32, v: i64) {}

write_file :: fn(st: *State, path: string, b: *Buf) {
    tmp: Buf
    p := cpath(st, &tmp, path)
    defer buf_free(&tmp)
    if p == 0 { return }
    fd := open_fd(st, p, .write_create)
    if fd < 0 { return }
    _ = write_fd(fd, b.p, b.n)
    _ = close_fd(fd)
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
        ts := buf_items(&st.totals, Total)
        rs: Buf
        defer buf_free(&rs)
        for t in ts { buf_add(&rs, report.Total.{ name = key_of(t.id), zone = t.zone, n = t.n }) }
        report.summary(&w, buf_items(&rs, report.Total))
        if summary == "-" {
            flush_out(st)
            _ = write_fd(2, o.p, o.n)
        } else {
            write_file(st, summary, &o)
        }
    }
}
