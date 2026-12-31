// rules: std.time.civil std.time.rfc3339
// kind: run
// civil dates, Unix time and RFC 3339 text
fmt :: import "std/fmt"
time :: import "std/time"
main :: fn(sys: *System) -> int {
    w := sys.stdout
    d := time.Date.{ year = -1, month = 12, day = 31 }
    n := time.days_of(d)
    e := time.date_of(n + 1)
    _ = fmt.print(w, "% % %-%-% %\n", n, time.is_leap(0), e.year, e.month, e.day, cast(int, time.weekday(e)))
    t := time.from_unix_ns(-1, 330)
    _ = time.format_rfc3339(w, t)
    ns, err := time.to_unix_ns(t)
    _ = fmt.print(w, " % %\n", ns, error_name(err))
    p, e1 := time.parse_rfc3339("2026-12-31T23:59:59.5z")
    _ = fmt.print(w, "% % %\n", error_name(e1), time.to_unix(p), p.nanosecond)
    bad := [4]string.{ "2026-02-29T00:00:00Z", "2026-12-31T23:59:60Z", "2026-12-31 23:59:59Z", "2026-12-31T23:59:59+24:00" }
    for s in bad {
        _, e2, d2 := time.parse_rfc3339(s)
        _ = fmt.print(w, "% ", d2.offset)
        _ = time.show(w, e2, d2)
        _ = fmt.print(w, "\n")
    }
    return 0
}
