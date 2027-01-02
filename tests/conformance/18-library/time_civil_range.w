// rules: std.time.civil
// kind: run
// days_of and date_of over ±10 000 years, day by day, against a
// brute-force day counter (the unit tests of std/time check 1900-2100)
time :: import "std/time"
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    // the counter starts at 1970-01-01 and walks back to -10000-01-01
    n: i64 = 0
    y := 1970
    while y > -10000 {
        y -= 1
        n -= 365
        if time.is_leap(y) { n -= 1 }
    }
    first := n
    days: i64 = 0
    bad := 0
    while y <= 10000 {
        for m in 1..13 {
            for d in 1..time.days_in_month(y, m) + 1 {
                dt := time.Date.{ year = y, month = m, day = d }
                back := time.date_of(n)
                if time.days_of(dt) != n || back.year != y || back.month != m || back.day != d { bad += 1 }
                n += 1
                days += 1
            }
        }
        y += 1
    }
    _ = fmt.print(sys.stdout, "first % days % mismatches %\n", first, days, bad)
    return 0
}
