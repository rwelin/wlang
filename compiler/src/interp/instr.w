// interp/instr.w: the instrumentation recorder (spec §23, §23.9; ir.md §4.8).
//
// One thread (the main thread).  prof.record's events are paired into
// zones (an end ends the innermost open zone) and recorded as complete
// events when they end, counters as events with the new total; the summary
// aggregates by static id, named by the module's key table.  Times come
// from the compiler's monotonic clock.

Zone :: struct {
    id: u32
    t0: i64
}

Event :: struct {
    id:    u32
    zone:  bool
    trap:  bool
    ts:    i64          // ns from the start of the run
    dur:   i64
    value: i64          // counter total
}

// Per-id totals for the summary.
Total :: struct {
    id:   u32
    zone: bool
    n:    i64
}

pub Recorder :: struct {
    open:   vec.Vec(Zone)
    events: vec.Vec(Event)
    totals: vec.Vec(Total)
    t0:     i64
    started: bool
}

rec_release :: fn(it: *Interp) {
    vec.free(&it.rec.open, it.a)
    vec.free(&it.rec.events, it.a)
    vec.free(&it.rec.totals, it.a)
}

// prof.now: ns since the start of the run.
now :: fn(it: *Interp) -> i64 {
    t := it.sys.clock.monotonic(it.sys.clock.data)
    if !it.rec.started {
        it.rec.started = true
        it.rec.t0 = t
    }
    return t - it.rec.t0
}

// Starts the clock (the start of the run).
pub rec_start :: fn(it: *Interp) { _ = now(it) }

total :: fn(it: *Interp, id: u32, zone: bool) -> *Total {
    for i in 0..it.rec.totals.n {
        t := &it.rec.totals.items[i]
        if t.id == id && t.zone == zone { return t }
    }
    vec.push(&it.rec.totals, it.a, Total.{ id = id, zone = zone })
    return &it.rec.totals.items[it.rec.totals.n - 1]
}

// prof.record(kind, id, at, amount) (instr.prim.record, instr.prim.runtime):
// kind 0 begins a zone, 1 ends the innermost one, 2 adds to a counter.
rec_event :: fn(it: *Interp, kind: u64, id: u32, at: i64, amount: i64) {
    switch kind {
    case 0:
        vec.push(&it.rec.open, it.a, Zone.{ id = id, t0 = at })
    case 1:
        rec_end_zone(it, at, false)
    else:
        t := total(it, id, false)
        t.n +%= amount
        vec.push(&it.rec.events, it.a, Event.{ id = id, ts = at, value = t.n })
    }
}

rec_end_zone :: fn(it: *Interp, at: i64, trap: bool) {
    if it.rec.open.n == 0 { return }
    z := vec.pop(&it.rec.open)
    vec.push(&it.rec.events, it.a, Event.{ id = z.id, zone = true, trap = trap, ts = z.t0, dur = at - z.t0 })
    total(it, z.id, true).n += 1
}

// Closes every open zone (a trap, instr.zone.trap; or a reset).
rec_close_all :: fn(it: *Interp, trap: bool) {
    if !it.instrument { return }
    t := now(it)
    while it.rec.open.n > 0 { rec_end_zone(it, t, trap) }
}

// ---- outputs (instr.out.*; the text: std/rt/report) -------------------------------------------

// The key of static id `id` (ct.registry.order).
key_text :: fn(it: *Interp, id: u32) -> string {
    if cast(int, id) >= it.m.keys.n { return "" }
    sp := it.m.keys.items[cast(int, id)]
    return bstr(ir.data_bytes(it.m, sp.off, sp.len))
}

// The Chrome trace-event JSON (instr.out.trace).
pub trace :: fn(it: *Interp, w: *core.Writer) {
    evs := vec.make(report.Event, it.a, it.rec.events.n)
    defer vec.free_slice(it.a, evs)
    for i in 0..len(evs) {
        e := it.rec.events.items[i]
        evs[i] = report.Event.{ name = key_text(it, e.id), zone = e.zone, trap = e.trap, ts = e.ts,
            dur = e.dur, value = e.value }
    }
    report.trace(w, evs)
}

// The deterministic summary (instr.out.summary).
pub summary :: fn(it: *Interp, w: *core.Writer) {
    ts := vec.make(report.Total, it.a, it.rec.totals.n)
    defer vec.free_slice(it.a, ts)
    for i in 0..len(ts) {
        t := it.rec.totals.items[i]
        ts[i] = report.Total.{ name = key_text(it, t.id), zone = t.zone, n = t.n }
    }
    report.summary(w, ts)
}
