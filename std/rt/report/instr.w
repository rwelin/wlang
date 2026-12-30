// instr.w: the instrumentation outputs (spec §23): the trace file
// (instr.out.trace, Chrome trace event JSON) and the profile summary
// (instr.out.summary).

// A recorded event: a zone that ended (a complete event), or a count
// with the counter's new total.  Times are in ns from the start of the run.
pub Event :: struct {
    pub name:  string
    pub zone:  bool
    pub trap:  bool         // a zone closed by a trap (instr.zone.trap)
    pub ts:    i64
    pub dur:   i64
    pub value: i64          // a count: the total
}

// The summary's total for one zone (how often it ended) or counter (its sum).
pub Total :: struct {
    pub name: string
    pub zone: bool
    pub n:    i64
}

pub trace :: fn(w: *Writer, events: []Event) {
    put(w, "{\"traceEvents\": [\n")
    put(w, "  {\"name\": \"thread_name\", \"ph\": \"M\", \"pid\": 1, \"tid\": 1, \"args\": {\"name\": \"main\"}}")
    for e in events {
        put(w, ",\n  {\"name\": ")
        json_str(w, e.name)
        if e.zone {
            put(w, ", \"ph\": \"X\", \"ts\": ")
            json_us(w, e.ts)
            put(w, ", \"dur\": ")
            json_us(w, e.dur)
            put(w, ", \"pid\": 1, \"tid\": 1")
            if e.trap { put(w, ", \"args\": {\"trap\": true}") }
            put(w, "}")
        } else {
            put(w, ", \"ph\": \"C\", \"ts\": ")
            json_us(w, e.ts)
            put(w, ", \"pid\": 1, \"tid\": 1, \"args\": {\"value\": ")
            put_int(w, e.value)
            put(w, "}}")
        }
    }
    put(w, "\n]}\n")
}

json_str :: fn(w: *Writer, s: string) {
    put(w, "\"")
    from := 0
    for i in 0..len(s) {
        c := s[i]
        if c == '"' || c == '\\' || c < 0x20 {
            put(w, s[from..i])
            from = i + 1
            if c < 0x20 {
                put(w, "\\u00")
                put(w, DIGITS[cast(int, c >> 4)..cast(int, c >> 4) + 1])
                put(w, DIGITS[cast(int, c & 15)..cast(int, c & 15) + 1])
            } else if c == '"' {
                put(w, "\\\"")
            } else {
                put(w, "\\\\")
            }
        }
    }
    put(w, s[from..])
    put(w, "\"")
}

// ns as microseconds with three decimals.
json_us :: fn(w: *Writer, ns: i64) {
    x := ns
    if x < 0 {
        put(w, "-")
        x = -x
    }
    put_int(w, x / 1000)
    put(w, ".")
    r := x % 1000
    if r < 100 { put(w, "0") }
    if r < 10 { put(w, "0") }
    put_int(w, r)
}

// The summary: one line `zone NAME N` or `count NAME TOTAL` per total,
// sorted bytewise (totals is sorted in place).
pub summary :: fn(w: *Writer, totals: []Total) {
    for i in 1..len(totals) {
        t := totals[i]
        j := i - 1
        while j >= 0 && line_less(t, totals[j]) {
            totals[j + 1] = totals[j]
            j -= 1
        }
        totals[j + 1] = t
    }
    for t in totals {
        if t.zone { put(w, "zone ") } else { put(w, "count ") }
        put(w, t.name)
        put(w, " ")
        put_int(w, t.n)
        put(w, "\n")
    }
}

// Whether the summary line of a sorts before that of b.
line_less :: fn(a: Total, b: Total) -> bool {
    i := 0
    while true {
        x := line_byte(a, i)
        y := line_byte(b, i)
        if x != y { return x < y }
        if x < 0 { return false }
        i += 1
    }
    return false
}

// Byte i of the summary line of t (-1 past its end).
line_byte :: fn(t: Total, i: int) -> int {
    pre := "count "
    if t.zone { pre = "zone " }
    k := i
    if k < len(pre) { return cast(int, pre[k]) }
    k -= len(pre)
    if k < len(t.name) { return cast(int, t.name[k]) }
    k -= len(t.name)
    if k == 0 { return ' ' }
    k -= 1
    // the decimal digits of n, after a '-' when negative
    m := bitcast(u64, t.n)
    if t.n < 0 {
        if k == 0 { return '-' }
        k -= 1
        m = 0 -% m
    }
    nd := 1
    p: u64 = 1
    while m / p >= 10 {
        p *= 10
        nd += 1
    }
    if k < nd {
        for j in 0..k { p /= 10 }
        return cast(int, m / p % 10) + '0'
    }
    if k == nd { return '\n' }
    return -1
}

test "instrumentation outputs" {
    f: Fixed
    w := fixed_writer(&f)
    ev: [2]Event
    ev[0] = Event.{ name = "a\"b", zone = true, trap = true, ts = 1500, dur = 20 }
    ev[1] = Event.{ name = "c\n", ts = 2001, value = -3 }
    trace(&w, ev[..])
    expect(&f, "{\"traceEvents\": [\n  {\"name\": \"thread_name\", \"ph\": \"M\", \"pid\": 1, \"tid\": 1, \"args\": {\"name\": \"main\"}},\n  {\"name\": \"a\\\"b\", \"ph\": \"X\", \"ts\": 1.500, \"dur\": 0.020, \"pid\": 1, \"tid\": 1, \"args\": {\"trap\": true}},\n  {\"name\": \"c\\u000a\", \"ph\": \"C\", \"ts\": 2.001, \"pid\": 1, \"tid\": 1, \"args\": {\"value\": -3}}\n]}\n")
    ts: [4]Total
    ts[0] = Total.{ name = "b", zone = true, n = 2 }
    ts[1] = Total.{ name = "a", n = -5 }
    ts[2] = Total.{ name = "a", zone = true, n = 10 }
    ts[3] = Total.{ name = "a ", zone = true, n = 1 }
    summary(&w, ts[..])
    expect(&f, "count a -5\nzone a  1\nzone a 10\nzone b 2\n")
}
