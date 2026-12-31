// The examples of std/time, shown in its reference (std/STYLE.md §11).
time :: import "std/time"

test "example: time" (sys: *System) {
    t0 := time.monotonic_ns(sys.clock)
    sum := 0
    for i in 0..1000 { sum += i }
    elapsed := time.monotonic_ns(sys.clock) - t0
    assert(sum == 499500 && elapsed >= 0)
}

test "example: time.sleep" (sys: *System) {
    t0 := time.monotonic_ns(sys.clock)
    err := time.sleep(sys.clock, 2 * time.MS)
    slept := time.since(sys.clock, t0)
    assert(err == ok && slept >= 2 * time.MS || err == time.Unsupported)
}

test "example: time.from_unix" (sys: *System) {
    t := time.from_unix(1_700_000_000, 0, 60)       // at UTC+01:00
    assert(t.date.year == 2023 && t.date.month == 11 && t.date.day == 14 && t.hour == 23)
    assert(time.weekday(t.date) == .tuesday && time.to_unix(t) == 1_700_000_000)
    _ = time.format_rfc3339(sys.stdout, t)          // 2023-11-14T23:13:20+01:00
}

test "example: time.parse_rfc3339" (sys: *System) {
    t, err := time.parse_rfc3339("1985-04-12T23:20:50.52Z")
    assert(err == ok && t.nanosecond == 520_000_000 && t.offset == 0)
    _, err2, d := time.parse_rfc3339("1985-13-12T23:20:50Z")
    assert(err2 == time.InvalidData && d.offset == 5)
    _ = time.show(sys.stderr, err2, d)              // byte 5: invalid data
}

test "example: time.days_of" {
    d := time.Date.{ year = 2000, month = 3, day = 1 }
    n := time.days_of(d)
    e := time.date_of(n)
    assert(n == 11017 && e.year == 2000 && e.month == 3 && e.day == 1)
}
