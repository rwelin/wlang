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

Line :: vec.Vec(u8)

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

// ---- outputs (instr.out.*) ---------------------------------------------------------------------

less :: fn(it: *Interp, x: []u8, y: []u8) -> bool {
    n := min(len(x), len(y))
    for i in 0..n {
        if x[i] != y[i] { return x[i] < y[i] }
    }
    return len(x) < len(y)
}

// The deterministic summary: `zone NAME N` and `count NAME TOTAL` lines sorted byte-wise.
pub summary :: fn(it: *Interp, out: *vec.Vec(u8)) {
    lines: vec.Vec(Line)
    defer {
        for i in 0..lines.n { vec.free(&lines.items[i], it.a) }
        vec.free(&lines, it.a)
    }
    for t in vec.view(&it.rec.totals) {
        l: Line
        if t.zone { ap(&l, it.a, "zone ") } else { ap(&l, it.a, "count ") }
        apb(&l, it.a, ir.data_bytes(it.m, t.name, t.len))
        vec.push(&l, it.a, ' ')
        api(&l, it.a, t.n)
        vec.push(&l, it.a, '\n')
        vec.push(&lines, it.a, l)
    }
    for i in 1..lines.n {
        k := lines.items[i]
        j := i - 1
        while j >= 0 && less(it, vec.view(&k), vec.view(&lines.items[j])) {
            lines.items[j + 1] = lines.items[j]
            j -= 1
        }
        lines.items[j + 1] = k
    }
    for i in 0..lines.n { apb(out, it.a, vec.view(&lines.items[i])) }
}

json_str :: fn(it: *Interp, out: *vec.Vec(u8), b: []u8) {
    vec.push(out, it.a, '"')
    for c in b {
        if c == '"' || c == '\\' {
            vec.push(out, it.a, '\\')
            vec.push(out, it.a, c)
        } else if c < 0x20 {
            ap(out, it.a, "\\u00")
            vec.push(out, it.a, "0123456789abcdef"[cast(int, c >> 4)])
            vec.push(out, it.a, "0123456789abcdef"[cast(int, c & 15)])
        } else {
            vec.push(out, it.a, c)
        }
    }
    vec.push(out, it.a, '"')
}

// Microseconds with three decimals.
json_us :: fn(it: *Interp, out: *vec.Vec(u8), ns: i64) {
    api(out, it.a, ns / 1000)
    vec.push(out, it.a, '.')
    r := ns % 1000
    if r < 0 { r = -r }
    if r < 100 { vec.push(out, it.a, '0') }
    if r < 10 { vec.push(out, it.a, '0') }
    api(out, it.a, r)
}

// The Chrome trace-event JSON (instr.out.trace).
pub trace :: fn(it: *Interp, out: *vec.Vec(u8)) {
    a := it.a
    ap(out, a, "{\"traceEvents\": [\n")
    ap(out, a, "  {\"name\": \"thread_name\", \"ph\": \"M\", \"pid\": 1, \"tid\": 1, \"args\": {\"name\": \"main\"}}")
    for e in vec.view(&it.rec.events) {
        ap(out, a, ",\n  {\"name\": ")
        json_str(it, out, ir.data_bytes(it.m, e.name, e.len))
        if e.zone {
            ap(out, a, ", \"ph\": \"X\", \"ts\": ")
            json_us(it, out, e.ts)
            ap(out, a, ", \"dur\": ")
            json_us(it, out, e.dur)
            ap(out, a, ", \"pid\": 1, \"tid\": 1")
            if e.trap { ap(out, a, ", \"args\": {\"trap\": true}") }
            ap(out, a, "}")
        } else {
            ap(out, a, ", \"ph\": \"C\", \"ts\": ")
            json_us(it, out, e.ts)
            ap(out, a, ", \"pid\": 1, \"tid\": 1, \"args\": {\"value\": ")
            api(out, a, e.value)
            ap(out, a, "}}")
        }
    }
    ap(out, a, "\n]}\n")
}
