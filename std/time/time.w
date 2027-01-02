// std/time: clocks and civil time (spec §18.4). The `Clock` capability
// (`sys.clock`) reads the monotonic and the wall clock and sleeps; times
// and durations are nanoseconds in an `i64` (`NS` … `H`). Civil time is
// plain data: a `Date` in the proleptic Gregorian calendar, a `DateTime`
// with a fixed offset from UTC, conversions from and to Unix time, and
// RFC 3339 text (`format_rfc3339`, `parse_rfc3339`). Time zones with
// rules are not here.
//
// Errors: `parse_rfc3339` fails with `InvalidData` and a `Detail` (the
// byte offset); `sleep` with `Unsupported`; `to_unix_ns` with
// `LimitExceeded`.
core :: import "std/core"
io :: import "std/io"
str :: import "std/str"

// The clock capability (`core.Clock`).
pub Clock :: core.Clock
// A sink of bytes (`format_rfc3339`).
pub Writer :: core.Writer
// The error of malformed RFC 3339 text.
pub InvalidData :: core.InvalidData
// The error of a time outside the range of `to_unix_ns`.
pub LimitExceeded :: core.LimitExceeded
// The error of `sleep` on a clock without `sleep`.
pub Unsupported :: core.Unsupported
// Where text is malformed: the byte offset (`str.Detail`).
pub Detail :: str.Detail

// Durations in nanoseconds: one nanosecond, microsecond, millisecond,
// second, minute and hour.
pub NS  : i64 : 1
pub US  : i64 : 1000
pub MS  : i64 : 1000_000
pub S   : i64 : 1000_000_000
pub MIN : i64 : 60 * S
pub H   : i64 : 60 * MIN

// Returns the monotonic time in nanoseconds since an arbitrary origin; it
// never decreases during a run.
pub monotonic_ns :: fn(c: *Clock) -> i64 { return c.monotonic(c.data) }

// Returns the wall-clock time in nanoseconds since 1970-01-01T00:00:00Z.
pub wall_ns      :: fn(c: *Clock) -> i64 { return c.wall(c.data) }

// Returns the nanoseconds of the monotonic clock since t0, an earlier
// `monotonic_ns`.
pub since :: fn(c: *Clock, t0: i64) -> i64 { return monotonic_ns(c) - t0 }

// Waits at least ns nanoseconds (nothing if ns <= 0).
//
// Errors: `Unsupported` if c has no `sleep`.
pub sleep :: fn(c: *Clock, ns: i64) -> Error {
    if m := c.sleep {
        if ns > 0 { m(c.data, ns) }
        return ok
    }
    return Unsupported
}

// Returns a Clock that always reads 0 (both members) and has no `sleep`.
// data is its `data` (std.cap.unsupported).
pub unsupported :: fn(data: any) -> Clock {
    return Clock.{ data = data, monotonic = zero_time, wall = zero_time }
}

zero_time :: fn(data: any) -> i64 { return 0 }

// ---- civil time ---------------------------------------------------------------------------

// A day of the proleptic Gregorian calendar (spec std.time.civil): year 0
// is 1 BC. Valid when month is 1…12 and day is 1…days_in_month.
pub Date :: struct {
    pub year:  int
    pub month: int      // 1…12
    pub day:   int      // 1…31
}

// A day of the week.
pub Weekday :: enum { monday; tuesday; wednesday; thursday; friday; saturday; sunday }

// A civil time at a fixed offset from UTC: `date` and the clock time are
// local to the offset. Valid when its date is valid, hour is 0…23,
// minute and second 0…59, nanosecond 0…999 999 999, and offset is within
// a day.
pub DateTime :: struct {
    pub date:       Date
    pub hour:       int
    pub minute:     int
    pub second:     int
    pub nanosecond: int
    pub offset:     int     // minutes east of UTC (UTC: 0)
}

// Returns whether year is a leap year.
//
// Pure.
pub is_leap :: fn(year: int) -> bool {
    return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
}

// Returns the number of days of month in year.
//
// Pure.
pub days_in_month :: fn(year: int, month: int) -> int
    requires month >= 1 && month <= 12
{
    if month == 2 {
        if is_leap(year) { return 29 }
        return 28
    }
    if month == 4 || month == 6 || month == 9 || month == 11 { return 30 }
    return 31
}

// Returns whether d is a day of the calendar.
//
// Pure.
pub valid_date :: fn(d: Date) -> bool {
    return d.month >= 1 && d.month <= 12 && d.day >= 1 && d.day <= days_in_month(d.year, d.month)
}

// Returns whether t is valid (its date is, and its fields are in range).
//
// Pure.
pub valid :: fn(t: DateTime) -> bool {
    return valid_date(t.date) && t.hour >= 0 && t.hour < 24 && t.minute >= 0 && t.minute < 60 &&
        t.second >= 0 && t.second < 60 && t.nanosecond >= 0 && t.nanosecond < 1000_000_000 &&
        t.offset > -1440 && t.offset < 1440
}

// Returns the number of days from 1970-01-01 to d (negative before it).
//
// Pure.
pub days_of :: fn(d: Date) -> i64
    requires valid_date(d)
{
    y := d.year
    if d.month <= 2 { y -= 1 }
    era := floor_div(y, 400)
    yoe := y - era * 400
    mp := d.month - 3
    if d.month <= 2 { mp = d.month + 9 }
    doy := (153 * mp + 2) / 5 + d.day - 1
    doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146097 + doe - 719468
}

// Returns the date days days after 1970-01-01 (before it if negative).
//
// Pure.
pub date_of :: fn(days: i64) -> (res: Date)
    ensures valid_date(res) && days_of(res) == days
{
    z := days + 719468
    era := floor_div(z, 146097)
    doe := z - era * 146097
    yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
    mp := (5 * doy + 2) / 153
    d := doy - (153 * mp + 2) / 5 + 1
    m := mp + 3
    if mp >= 10 { m = mp - 9 }
    y := yoe + era * 400
    if m <= 2 { y += 1 }
    return Date.{ year = y, month = m, day = d }
}

// Returns the day of the week of d.
//
// Pure.
pub weekday :: fn(d: Date) -> Weekday
    requires valid_date(d)
{
    // 1970-01-01 was a Thursday
    return cast(Weekday, floor_mod(days_of(d) + 3, 7))
}

floor_div :: fn(a: i64, b: i64) -> i64 {
    q := a / b
    if a % b != 0 && (a < 0) != (b < 0) { q -= 1 }
    return q
}

floor_mod :: fn(a: i64, b: i64) -> i64 { return a - floor_div(a, b) * b }

// Returns the civil time at offset (minutes east of UTC) of the instant
// sec seconds and nsec nanoseconds after 1970-01-01T00:00:00Z.
//
// Pure.
pub from_unix :: fn(sec: i64, nsec: int, offset: int) -> (res: DateTime)
    requires nsec >= 0 && nsec < 1000_000_000
    requires offset > -1440 && offset < 1440
    requires sec < 0x7FFF_FFFF_FFFF_0000 && sec > -0x7FFF_FFFF_FFFF_0000
    ensures valid(res)
{
    s := sec + cast(i64, offset) * 60
    days := floor_div(s, 86400)
    rem := s - days * 86400
    return DateTime.{ date = date_of(days), hour = rem / 3600, minute = rem / 60 % 60, second = rem % 60,
        nanosecond = nsec, offset = offset }
}

// Returns the civil time at offset of the instant ns nanoseconds after
// 1970-01-01T00:00:00Z (`wall_ns`).
//
// Pure.
pub from_unix_ns :: fn(ns: i64, offset: int) -> (res: DateTime)
    requires offset > -1440 && offset < 1440
    ensures valid(res)
{
    sec := floor_div(ns, S)
    return from_unix(sec, ns - sec * S, offset)
}

// Returns the seconds from 1970-01-01T00:00:00Z to the instant t (its
// nanosecond is not counted).
//
// Pure.
pub to_unix :: fn(t: DateTime) -> i64
    requires valid(t)
{
    return days_of(t.date) * 86400 + cast(i64, t.hour * 3600 + t.minute * 60 + t.second) - cast(i64, t.offset) * 60
}

// Returns the nanoseconds from 1970-01-01T00:00:00Z to the instant t.
//
// Errors: `LimitExceeded` if that is outside `i64` (years before 1677 or
// after 2262).
pub to_unix_ns :: fn(t: DateTime) -> (i64, Error)
    requires valid(t)
{
    s, fits := mul_checked(to_unix(t), S)
    if !fits { return 0, LimitExceeded }
    r, fits2 := add_checked(s, cast(i64, t.nanosecond))
    if !fits2 { return 0, LimitExceeded }
    return r, ok
}

// ---- RFC 3339 -------------------------------------------------------------------------------

// Writes t to w in RFC 3339 form (spec std.time.rfc3339):
// `YYYY-MM-DDTHH:MM:SS`, then `.` and the nanoseconds without trailing
// zeros if they are not 0, then `Z` for offset 0 or `+HH:MM`/`-HH:MM`.
//
// Errors: the writer's.
pub format_rfc3339 :: fn(w: *Writer, t: DateTime) -> Error
    requires valid(t) && t.date.year >= 0 && t.date.year <= 9999
{
    b: [40]u8
    n := put_digits(b[..], 0, t.date.year, 4)
    b[n] = '-'
    n = put_digits(b[..], n + 1, t.date.month, 2)
    b[n] = '-'
    n = put_digits(b[..], n + 1, t.date.day, 2)
    b[n] = 'T'
    n = put_digits(b[..], n + 1, t.hour, 2)
    b[n] = ':'
    n = put_digits(b[..], n + 1, t.minute, 2)
    b[n] = ':'
    n = put_digits(b[..], n + 1, t.second, 2)
    if t.nanosecond != 0 {
        b[n] = '.'
        k := put_digits(b[..], n + 1, t.nanosecond, 9)
        while b[k - 1] == '0' { k -= 1 }
        n = k
    }
    if t.offset == 0 {
        b[n] = 'Z'
        n += 1
    } else {
        o := t.offset
        b[n] = '+'
        if o < 0 {
            b[n] = '-'
            o = -o
        }
        n = put_digits(b[..], n + 1, o / 60, 2)
        b[n] = ':'
        n = put_digits(b[..], n + 1, o % 60, 2)
    }
    return io.write(w, b[..n])
}

// The width digits of x (>= 0, zeros in front) at b[at..]; returns the end.
put_digits :: fn(b: []u8, at: int, x: int, width: int) -> int {
    v := x
    for i in 0..width {
        b[at + width - 1 - i] = cast(u8, '0' + v % 10)
        v /= 10
    }
    return at + width
}

// Parses an RFC 3339 date-time (spec std.time.rfc3339):
// `YYYY-MM-DDTHH:MM:SS`, an optional `.` and one or more digits (beyond
// nine they are dropped), then `Z` or `±HH:MM`; `t` and `z` may be
// lowercase.
//
// Errors: `InvalidData` with the offset of the first byte that is wrong
// (`len(s)` if s ends early), also for a field out of range (the offset
// of the field). Pure.
pub parse_rfc3339 :: fn(s: string) -> (DateTime, Error(Detail)) {
    t := DateTime.{}
    seps := "--T::"
    starts := [6]int.{ 0, 5, 8, 11, 14, 17 }
    widths := [6]int.{ 4, 2, 2, 2, 2, 2 }
    vals: [6]int
    for f in 0..6 {
        at := starts[f]
        if f > 0 {
            c := at_byte(s, at - 1)
            want := seps[f - 1]
            if c != want && !(want == 'T' && c == 't') { return _, InvalidData, Detail.{ offset = min(at - 1, len(s)) } }
        }
        v, bad := digits(s, at, widths[f])
        if bad >= 0 { return _, InvalidData, Detail.{ offset = bad } }
        vals[f] = v
    }
    t.date = Date.{ year = vals[0], month = vals[1], day = vals[2] }
    t.hour = vals[3]
    t.minute = vals[4]
    t.second = vals[5]
    if t.date.month < 1 || t.date.month > 12 { return _, InvalidData, Detail.{ offset = 5 } }
    if !valid_date(t.date) { return _, InvalidData, Detail.{ offset = 8 } }
    if t.hour > 23 { return _, InvalidData, Detail.{ offset = 11 } }
    if t.minute > 59 { return _, InvalidData, Detail.{ offset = 14 } }
    if t.second > 59 { return _, InvalidData, Detail.{ offset = 17 } }
    i := 19
    if at_byte(s, i) == '.' {
        i += 1
        k := 0
        while is_digit(at_byte(s, i + k)) {
            if k < 9 { t.nanosecond = t.nanosecond * 10 + cast(int, s[i + k] - '0') }
            k += 1
        }
        if k == 0 { return _, InvalidData, Detail.{ offset = min(i, len(s)) } }
        for j in k..9 { t.nanosecond *= 10 }
        i += k
    }
    c := at_byte(s, i)
    if c == 'Z' || c == 'z' {
        i += 1
    } else if c == '+' || c == '-' {
        oh, bad := digits(s, i + 1, 2)
        if bad >= 0 { return _, InvalidData, Detail.{ offset = bad } }
        if at_byte(s, i + 3) != ':' { return _, InvalidData, Detail.{ offset = min(i + 3, len(s)) } }
        om, bad2 := digits(s, i + 4, 2)
        if bad2 >= 0 { return _, InvalidData, Detail.{ offset = bad2 } }
        if oh > 23 { return _, InvalidData, Detail.{ offset = i + 1 } }
        if om > 59 { return _, InvalidData, Detail.{ offset = i + 4 } }
        t.offset = oh * 60 + om
        if c == '-' { t.offset = -t.offset }
        i += 6
    } else {
        return _, InvalidData, Detail.{ offset = min(i, len(s)) }
    }
    if i < len(s) { return _, InvalidData, Detail.{ offset = i } }
    return t, ok
}

// s[i], or 0 past its end.
at_byte :: fn(s: string, i: int) -> u8 {
    if i < len(s) { return s[i] }
    return 0
}

is_digit :: fn(c: u8) -> bool { return c >= '0' && c <= '9' }

// The value of the n digits at s[at..], and -1; or the offset of the first
// byte that is not a digit (len(s) past the end).
digits :: fn(s: string, at: int, n: int) -> (int, int) {
    v := 0
    for k in 0..n {
        c := at_byte(s, at + k)
        if !is_digit(c) { return 0, min(at + k, len(s)) }
        v = v * 10 + cast(int, c - '0')
    }
    return v, -1
}

// Writes err and its detail to w as "byte OFFSET: MSG" (`str.show`).
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error { return str.show(w, err, d) }
