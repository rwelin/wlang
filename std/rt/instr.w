// std/rt/instr.w: instrumentation (spec §23): zones and counts, the trace
// file (Chrome trace event JSON) and the profile summary, written at exit
// (also after a trap).  Records live in byte buffers: events are 7 u64
// (name, len, zone | trap << 1, ts, dur, value, 0), open zones 3 u64
// (name, len, t0), totals 4 u64 (name, len, zone, n).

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
    buf_push_u64(&st.zones, cast(u64, st.text + cast(uint, off)))
    buf_push_u64(&st.zones, cast(u64, n))
    buf_push_u64(&st.zones, bitcast(u64, now(st)))
}

zone_end :: fn() {
    st := state()
    zend(st, false)
}

zend :: fn(st: *State, trap: bool) {
    if st.zones.n == 0 { return }
    st.zones.n -= 24
    k := st.zones.n / 8
    name := buf_u64_at(&st.zones, k)
    n := buf_u64_at(&st.zones, k + 1)
    t0 := bitcast(i64, buf_u64_at(&st.zones, k + 2))
    fl: u64 = 1
    if trap { fl |= 2 }
    event(st, name, n, fl, t0, now(st) - t0, 0)
    t := total(st, name, n, 1)
    buf_set_u64(&st.totals, t + 3, buf_u64_at(&st.totals, t + 3) +% 1)
}

count :: fn(off: u32, n: u32, v: i64) {
    st := state()
    name := cast(u64, st.text + cast(uint, off))
    t := total(st, name, cast(u64, n), 0)
    nv := buf_u64_at(&st.totals, t + 3) +% bitcast(u64, v)
    buf_set_u64(&st.totals, t + 3, nv)
    event(st, name, cast(u64, n), 0, now(st), 0, bitcast(i64, nv))
}

event :: fn(st: *State, name: u64, n: u64, fl: u64, ts: i64, dur: i64, v: i64) {
    b := &st.events
    buf_push_u64(b, name)
    buf_push_u64(b, n)
    buf_push_u64(b, fl)
    buf_push_u64(b, bitcast(u64, ts))
    buf_push_u64(b, bitcast(u64, dur))
    buf_push_u64(b, bitcast(u64, v))
    buf_push_u64(b, 0)
}

// The u64 index of the total for (name, zone), created if new.
total :: fn(st: *State, name: u64, n: u64, zone: u64) -> int {
    b := &st.totals
    k := b.n / 32
    for i in 0..k {
        if buf_u64_at(b, 4 * i + 2) == zone && buf_u64_at(b, 4 * i + 1) == n &&
           same(cast(uint, buf_u64_at(b, 4 * i)), cast(uint, name), cast(int, n)) {
            return 4 * i
        }
    }
    buf_push_u64(b, name)
    buf_push_u64(b, n)
    buf_push_u64(b, zone)
    buf_push_u64(b, 0)
    return 4 * k
}

same :: fn(a: uint, b: uint, n: int) -> bool {
    for i in 0..n {
        if ld8(a + cast(uint, i)) != ld8(b + cast(uint, i)) { return false }
    }
    return true
}

close_zones :: fn(st: *State, trap: bool) {
    while st.zones.n > 0 { zend(st, trap) }
}

json_str :: fn(o: *Buf, p: uint, n: int) {
    hex := "0123456789abcdef"
    buf_byte(o, '"')
    for i in 0..n {
        c := ld8(p + cast(uint, i))
        if c == '"' || c == '\\' {
            buf_byte(o, '\\')
            buf_byte(o, c)
        } else if c < 0x20 {
            buf_str(o, "\\u00")
            buf_byte(o, hex[cast(int, c >> 4)])
            buf_byte(o, hex[cast(int, c & 15)])
        } else {
            buf_byte(o, c)
        }
    }
    buf_byte(o, '"')
}

// ns as microseconds with three decimals.
json_us :: fn(o: *Buf, ns: i64) {
    x := ns
    if x < 0 {
        buf_byte(o, '-')
        x = -x
    }
    buf_int(o, x / 1000)
    buf_byte(o, '.')
    r := x % 1000
    if r < 100 { buf_byte(o, '0') }
    if r < 10 { buf_byte(o, '0') }
    buf_int(o, r)
}

write_file :: fn(st: *State, path: string, b: *Buf) {
    tmp: Buf
    p := cpath(st, &tmp, path)
    defer unmap(tmp.p, tmp.cap)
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
    defer unmap(o.p, o.cap)
    if len(trace) > 0 {
        buf_str(&o, "{\"traceEvents\": [\n")
        buf_str(&o, "  {\"name\": \"thread_name\", \"ph\": \"M\", \"pid\": 1, \"tid\": 1, \"args\": {\"name\": \"main\"}}")
        ev := &st.events
        for i in 0..ev.n / 56 {
            k := 7 * i
            buf_str(&o, ",\n  {\"name\": ")
            json_str(&o, cast(uint, buf_u64_at(ev, k)), cast(int, buf_u64_at(ev, k + 1)))
            fl := buf_u64_at(ev, k + 2)
            if fl & 1 != 0 {
                buf_str(&o, ", \"ph\": \"X\", \"ts\": ")
                json_us(&o, bitcast(i64, buf_u64_at(ev, k + 3)))
                buf_str(&o, ", \"dur\": ")
                json_us(&o, bitcast(i64, buf_u64_at(ev, k + 4)))
                buf_str(&o, ", \"pid\": 1, \"tid\": 1")
                if fl & 2 != 0 { buf_str(&o, ", \"args\": {\"trap\": true}") }
                buf_str(&o, "}")
            } else {
                buf_str(&o, ", \"ph\": \"C\", \"ts\": ")
                json_us(&o, bitcast(i64, buf_u64_at(ev, k + 3)))
                buf_str(&o, ", \"pid\": 1, \"tid\": 1, \"args\": {\"value\": ")
                buf_int(&o, bitcast(i64, buf_u64_at(ev, k + 5)))
                buf_str(&o, "}}")
            }
        }
        buf_str(&o, "\n]}\n")
        write_file(st, trace, &o)
    }
    if len(summary) > 0 {
        // one line per total, sorted bytewise
        lines: Buf
        defer unmap(lines.p, lines.cap)
        offs: Buf
        defer unmap(offs.p, offs.cap)
        tb := &st.totals
        for i in 0..tb.n / 32 {
            start := lines.n
            if buf_u64_at(tb, 4 * i + 2) != 0 { buf_str(&lines, "zone ") } else { buf_str(&lines, "count ") }
            buf_put(&lines, cast(uint, buf_u64_at(tb, 4 * i)), cast(int, buf_u64_at(tb, 4 * i + 1)))
            buf_byte(&lines, ' ')
            buf_int(&lines, bitcast(i64, buf_u64_at(tb, 4 * i + 3)))
            buf_byte(&lines, '\n')
            buf_push_u64(&offs, cast(u64, start) << 16 | cast(u64, lines.n - start))
        }
        n := offs.n / 8
        for i in 1..n {
            x := buf_u64_at(&offs, i)
            j := i - 1
            while j >= 0 && name_less(lines.p, x, buf_u64_at(&offs, j)) {
                buf_set_u64(&offs, j + 1, buf_u64_at(&offs, j))
                j -= 1
            }
            buf_set_u64(&offs, j + 1, x)
        }
        o.n = 0
        for i in 0..n {
            x := buf_u64_at(&offs, i)
            buf_put(&o, lines.p + cast(uint, x >> 16), cast(int, x & 0xFFFF))
        }
        if summary == "-" {
            flush_out(st)
            _ = write_fd(2, o.p, o.n)
        } else {
            write_file(st, summary, &o)
        }
    }
}
