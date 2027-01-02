// The tests of std/time (std/STYLE.md §12). The full round trip over
// ±10 000 years is tests/conformance/18-library/time_civil_range.w.
testing :: import "std/testing"

same :: fn(a: Date, b: Date) -> bool { return a.year == b.year && a.month == b.month && a.day == b.day }

test "days_of and date_of against a day counter, 1900-2100" {
    n := days_of(Date.{ year = 1900, month = 1, day = 1 })
    assert(n == -25567)
    for y in 1900..2101 {
        for m in 1..13 {
            for d in 1..days_in_month(y, m) + 1 {
                dt := Date.{ year = y, month = m, day = d }
                assert(days_of(dt) == n)
                assert(same(date_of(n), dt))
                n += 1
            }
        }
    }
}

test "days_of across eras, every month of every 37th year" {
    for y0 in 0..541 {
        y := -10000 + 37 * y0
        n := days_of(Date.{ year = y, month = 1, day = 1 })
        for m in 1..13 {
            dt := Date.{ year = y, month = m, day = 1 }
            assert(days_of(dt) == n && same(date_of(n), dt))
            n += cast(i64, days_in_month(y, m))
        }
        assert(n == days_of(Date.{ year = y + 1, month = 1, day = 1 }))
    }
}

test "leap years and weekdays" {
    assert(is_leap(2000) && is_leap(2024) && is_leap(0) && is_leap(-4) && is_leap(-400))
    assert(!is_leap(1900) && !is_leap(2023) && !is_leap(-100))
    assert(weekday(Date.{ year = 1970, month = 1, day = 1 }) == .thursday)
    assert(weekday(Date.{ year = 2026, month = 12, day = 31 }) == .thursday)
    assert(weekday(Date.{ year = 2000, month = 1, day = 1 }) == .saturday)
    assert(weekday(Date.{ year = 1969, month = 12, day = 29 }) == .monday)
    assert(!valid_date(Date.{ year = 2023, month = 2, day = 29 }) && valid_date(Date.{ year = 2024, month = 2, day = 29 }))
}

test "unix conversions" {
    t := from_unix_ns(-1, 0)
    assert(t.date.year == 1969 && t.date.day == 31 && t.hour == 23 && t.second == 59 && t.nanosecond == 999_999_999)
    ns, err := to_unix_ns(t)
    assert(err == ok && ns == -1)
    u := from_unix(0, 0, -90)
    assert(u.date.day == 31 && u.hour == 22 && u.minute == 30 && to_unix(u) == 0)
    far := DateTime.{ date = Date.{ year = 3000, month = 1, day = 1 } }
    _, e2 := to_unix_ns(far)
    assert(e2 == LimitExceeded)
    assert(valid(far) && !valid(DateTime.{}))
}

format :: fn(a: *Allocator, t: DateTime) -> string {
    b := str.builder(a)
    w := str.builder_writer(&b)
    err := format_rfc3339(&w, t)
    assert(err == ok)
    return str.finish(&b)
}

test "rfc 3339 round trips" (sys: *System) {
    texts := [6]string.{ "1985-04-12T23:20:50.52Z", "1996-12-19T16:39:57-08:00", "0001-01-01T00:00:00Z",
        "9999-12-31T23:59:59.999999999+14:00", "2026-12-31T00:00:00.000000001-00:30", "1970-01-01T00:00:00+23:59" }
    for s in texts {
        t, err := parse_rfc3339(s)
        assert(err == ok && valid(t))
        f := format(sys.alloc, t)
        assert(f == s)
        str.free(sys.alloc, f)
    }
    t, err := parse_rfc3339("1990-12-31t23:59:59.1234567891z")
    assert(err == ok && t.nanosecond == 123_456_789)
}

test "rfc 3339 errors" {
    bad := [12]string.{ "", "1985", "1985-04-12", "1985-04-12X23:20:50Z", "1985-00-12T23:20:50Z",
        "1985-02-29T23:20:50Z", "1985-04-12T24:20:50Z", "1985-04-12T23:20:60Z", "1985-04-12T23:20:50",
        "1985-04-12T23:20:50.Z", "1985-04-12T23:20:50+0100", "1985-04-12T23:20:50Zx" }
    offs := [12]int.{ 0, 4, 10, 10, 5, 8, 11, 17, 19, 20, 22, 20 }
    for s, i in bad {
        _, err, d := parse_rfc3339(s)
        assert(err == InvalidData && d.offset == offs[i])
    }
}

test "sleep with a fake clock and without one" {
    fc := testing.FakeClock.{ mono = 5 }
    c := testing.clock(&fc)
    e1 := sleep(&c, 3 * S)
    t := since(&c, 5)
    assert(e1 == ok && t == 3 * S && fc.slept == 3 * S)
    e2 := sleep(&c, -1)
    assert(e2 == ok && fc.slept == 3 * S)
    u := unsupported(to_any(&fc))
    e3 := sleep(&u, 1)
    m := monotonic_ns(&u)
    w := wall_ns(&u)
    assert(e3 == Unsupported && m == 0 && w == 0)
}
