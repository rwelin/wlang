// interp/instr.w: the instrumentation recorder (spec §23, ir.md §4.8).
//
// One thread (the main thread).  Zones are recorded as complete events
// when they end, counters as events with the new total; the summary
// aggregates by name.  Times come from the compiler's monotonic clock.

Zone :: struct {
    name: u32           // data offset
    len:  u32
    t0:   i64
}

Event :: struct {
    name:  u32
    len:   u32
    zone:  bool
    trap:  bool
    ts:    i64          // ns from the start of the run
    dur:   i64
    value: i64          // counter total
}

// Per-name totals for the summary.
Total :: struct {
    name:  u32
    len:   u32
    zone:  bool
    n:     i64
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

same_name :: fn(it: *Interp, a: u32, an: u32, b: u32, bn: u32) -> bool {
    if an != bn { return false }
    if a == b { return true }
    x := ir.data_bytes(it.m, a, an)
    y := ir.data_bytes(it.m, b, bn)
    for i in 0..len(x) {
        if x[i] != y[i] { return false }
    }
    return true
}

total :: fn(it: *Interp, name: u32, n: u32, zone: bool) -> *Total {
    for i in 0..it.rec.totals.n {
        t := &it.rec.totals.items[i]
        if t.zone == zone && same_name(it, t.name, t.len, name, n) { return t }
    }
    vec.push(&it.rec.totals, it.a, Total.{ name = name, len = n, zone = zone })
    return &it.rec.totals.items[it.rec.totals.n - 1]
}

rec_begin :: fn(it: *Interp, name: u32, n: u32) {
    vec.push(&it.rec.open, it.a, Zone.{ name = name, len = n, t0 = now(it) })
}

rec_end_zone :: fn(it: *Interp, trap: bool) {
    if it.rec.open.n == 0 { return }
    z := vec.pop(&it.rec.open)
    t := now(it)
    vec.push(&it.rec.events, it.a, Event.{ name = z.name, len = z.len, zone = true, trap = trap, ts = z.t0, dur = t - z.t0 })
    total(it, z.name, z.len, true).n += 1
}

rec_end :: fn(it: *Interp) { rec_end_zone(it, false) }

rec_count :: fn(it: *Interp, name: u32, n: u32, v: i64) {
    t := total(it, name, n, false)
    t.n +%= v
    vec.push(&it.rec.events, it.a, Event.{ name = name, len = n, ts = now(it), value = t.n })
}

// Closes every open zone (a trap, instr.zone.trap; or a reset).
rec_close_all :: fn(it: *Interp, trap: bool) {
    if !it.instrument { return }
    while it.rec.open.n > 0 { rec_end_zone(it, trap) }
}

// ---- outputs (instr.out.*; the text: std/rt/report) -------------------------------------------

name_text :: fn(it: *Interp, off: u32, n: u32) -> string { return bstr(ir.data_bytes(it.m, off, n)) }

// The Chrome trace-event JSON (instr.out.trace).
pub trace :: fn(it: *Interp, w: *core.Writer) {
    evs := vec.make(report.Event, it.a, it.rec.events.n)
    defer vec.free_slice(it.a, evs)
    for i in 0..len(evs) {
        e := it.rec.events.items[i]
        evs[i] = report.Event.{ name = name_text(it, e.name, e.len), zone = e.zone, trap = e.trap, ts = e.ts,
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
        ts[i] = report.Total.{ name = name_text(it, t.name, t.len), zone = t.zone, n = t.n }
    }
    report.summary(w, ts)
}
