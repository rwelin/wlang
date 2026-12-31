# std/time

Clocks and civil time (spec §18.4). The `Clock` capability
(`sys.clock`) reads the monotonic and the wall clock and sleeps; times
and durations are nanoseconds in an `i64` (`NS` … `H`). Civil time is
plain data: a `Date` in the proleptic Gregorian calendar, a `DateTime`
with a fixed offset from UTC, conversions from and to Unix time, and
RFC 3339 text (`format_rfc3339`, `parse_rfc3339`). Time zones with
rules are not here.

Errors: `parse_rfc3339` fails with `InvalidData` and a `Detail` (the
byte offset); `sleep` with `Unsupported`; `to_unix_ns` with
`LimitExceeded`.

```w
t0 := time.monotonic_ns(sys.clock)
sum := 0
for i in 0..1000 { sum += i }
elapsed := time.monotonic_ns(sys.clock) - t0
assert(sum == 499500 && elapsed >= 0)
```

Declarations: [`Clock`](#clock) · [`Writer`](#writer) · [`InvalidData`](#invaliddata) · [`LimitExceeded`](#limitexceeded) · [`Unsupported`](#unsupported) · [`Detail`](#detail) · [`NS`](#ns-us-ms-s-min-h) · [`US`](#ns-us-ms-s-min-h) · [`MS`](#ns-us-ms-s-min-h) · [`S`](#ns-us-ms-s-min-h) · [`MIN`](#ns-us-ms-s-min-h) · [`H`](#ns-us-ms-s-min-h) · [`monotonic_ns`](#monotonic_ns) · [`wall_ns`](#wall_ns) · [`since`](#since) · [`sleep`](#sleep) · [`unsupported`](#unsupported-1) · [`Date`](#date) · [`Weekday`](#weekday) · [`DateTime`](#datetime) · [`is_leap`](#is_leap) · [`days_in_month`](#days_in_month) · [`valid_date`](#valid_date) · [`valid`](#valid) · [`days_of`](#days_of) · [`date_of`](#date_of) · [`weekday`](#weekday-1) · [`from_unix`](#from_unix) · [`from_unix_ns`](#from_unix_ns) · [`to_unix`](#to_unix) · [`to_unix_ns`](#to_unix_ns) · [`format_rfc3339`](#format_rfc3339) · [`parse_rfc3339`](#parse_rfc3339) · [`show`](#show)

## `Clock`

```w
pub Clock :: core.Clock
```

The clock capability (`core.Clock`).

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`format_rfc3339`).

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

The error of malformed RFC 3339 text.

## `LimitExceeded`

```w
pub LimitExceeded :: core.LimitExceeded
```

The error of a time outside the range of `to_unix_ns`.

## `Unsupported`

```w
pub Unsupported :: core.Unsupported
```

The error of `sleep` on a clock without `sleep`.

## `Detail`

```w
pub Detail :: str.Detail
```

Where text is malformed: the byte offset (`str.Detail`).

## `NS`, `US`, `MS`, `S`, `MIN`, `H`

```w
pub NS  : i64 : 1
pub US  : i64 : 1000
pub MS  : i64 : 1000_000
pub S   : i64 : 1000_000_000
pub MIN : i64 : 60 * S
pub H   : i64 : 60 * MIN
```

Durations in nanoseconds: one nanosecond, microsecond, millisecond,
second, minute and hour.

## `monotonic_ns`

```w
pub monotonic_ns :: fn(c: *Clock) -> i64
```

Returns the monotonic time in nanoseconds since an arbitrary origin; it
never decreases during a run.

## `wall_ns`

```w
pub wall_ns      :: fn(c: *Clock) -> i64
```

Returns the wall-clock time in nanoseconds since 1970-01-01T00:00:00Z.

## `since`

```w
pub since :: fn(c: *Clock, t0: i64) -> i64
```

Returns the nanoseconds of the monotonic clock since t0, an earlier
`monotonic_ns`.

## `sleep`

```w
pub sleep :: fn(c: *Clock, ns: i64) -> Error
```

Waits at least ns nanoseconds (nothing if ns <= 0).

Errors: `Unsupported` if c has no `sleep`.

Example:

```w
t0 := time.monotonic_ns(sys.clock)
err := time.sleep(sys.clock, 2 * time.MS)
slept := time.since(sys.clock, t0)
assert(err == ok && slept >= 2 * time.MS || err == time.Unsupported)
```

## `unsupported`

```w
pub unsupported :: fn(data: any) -> Clock
```

Returns a Clock that always reads 0 (both members) and has no `sleep`.
data is its `data` (std.cap.unsupported).

## `Date`

```w
pub Date :: struct {
    pub year:  int
    pub month: int      // 1…12
    pub day:   int      // 1…31
}
```

A day of the proleptic Gregorian calendar (spec std.time.civil): year 0
is 1 BC. Valid when month is 1…12 and day is 1…days_in_month.

## `Weekday`

```w
pub Weekday :: enum { monday; tuesday; wednesday; thursday; friday; saturday; sunday }
```

A day of the week.

## `DateTime`

```w
pub DateTime :: struct {
    pub date:       Date
    pub hour:       int
    pub minute:     int
    pub second:     int
    pub nanosecond: int
    pub offset:     int     // minutes east of UTC (UTC: 0)
}
```

A civil time at a fixed offset from UTC: `date` and the clock time are
local to the offset. Valid when its date is valid, hour is 0…23,
minute and second 0…59, nanosecond 0…999 999 999, and offset is within
a day.

## `is_leap`

```w
pub is_leap :: fn(year: int) -> bool
```

Returns whether year is a leap year.

Pure.

## `days_in_month`

```w
pub days_in_month :: fn(year: int, month: int) -> int
    requires month >= 1 && month <= 12
```

Returns the number of days of month in year.

Pure.

## `valid_date`

```w
pub valid_date :: fn(d: Date) -> bool
```

Returns whether d is a day of the calendar.

Pure.

## `valid`

```w
pub valid :: fn(t: DateTime) -> bool
```

Returns whether t is valid (its date is, and its fields are in range).

Pure.

## `days_of`

```w
pub days_of :: fn(d: Date) -> i64
    requires valid_date(d)
```

Returns the number of days from 1970-01-01 to d (negative before it).

Pure.

Example:

```w
d := time.Date.{ year = 2000, month = 3, day = 1 }
n := time.days_of(d)
e := time.date_of(n)
assert(n == 11017 && e.year == 2000 && e.month == 3 && e.day == 1)
```

## `date_of`

```w
pub date_of :: fn(days: i64) -> (res: Date)
    ensures valid_date(res) && days_of(res) == days
```

Returns the date days days after 1970-01-01 (before it if negative).

Pure.

## `weekday`

```w
pub weekday :: fn(d: Date) -> Weekday
    requires valid_date(d)
```

Returns the day of the week of d.

Pure.

## `from_unix`

```w
pub from_unix :: fn(sec: i64, nsec: int, offset: int) -> (res: DateTime)
    requires nsec >= 0 && nsec < 1000_000_000
    requires offset > -1440 && offset < 1440
    requires sec < 0x7FFF_FFFF_FFFF_0000 && sec > -0x7FFF_FFFF_FFFF_0000
    ensures valid(res)
```

Returns the civil time at offset (minutes east of UTC) of the instant
sec seconds and nsec nanoseconds after 1970-01-01T00:00:00Z.

Pure.

Example:

```w
t := time.from_unix(1_700_000_000, 0, 60)       // at UTC+01:00
assert(t.date.year == 2023 && t.date.month == 11 && t.date.day == 14 && t.hour == 23)
assert(time.weekday(t.date) == .tuesday && time.to_unix(t) == 1_700_000_000)
_ = time.format_rfc3339(sys.stdout, t)          // 2023-11-14T23:13:20+01:00
```

## `from_unix_ns`

```w
pub from_unix_ns :: fn(ns: i64, offset: int) -> (res: DateTime)
    requires offset > -1440 && offset < 1440
    ensures valid(res)
```

Returns the civil time at offset of the instant ns nanoseconds after
1970-01-01T00:00:00Z (`wall_ns`).

Pure.

## `to_unix`

```w
pub to_unix :: fn(t: DateTime) -> i64
    requires valid(t)
```

Returns the seconds from 1970-01-01T00:00:00Z to the instant t (its
nanosecond is not counted).

Pure.

## `to_unix_ns`

```w
pub to_unix_ns :: fn(t: DateTime) -> (i64, Error)
    requires valid(t)
```

Returns the nanoseconds from 1970-01-01T00:00:00Z to the instant t.

Errors: `LimitExceeded` if that is outside `i64` (years before 1677 or
after 2262).

## `format_rfc3339`

```w
pub format_rfc3339 :: fn(w: *Writer, t: DateTime) -> Error
    requires valid(t) && t.date.year >= 0 && t.date.year <= 9999
```

Writes t to w in RFC 3339 form (spec std.time.rfc3339):
`YYYY-MM-DDTHH:MM:SS`, then `.` and the nanoseconds without trailing
zeros if they are not 0, then `Z` for offset 0 or `+HH:MM`/`-HH:MM`.

Errors: the writer's.

## `parse_rfc3339`

```w
pub parse_rfc3339 :: fn(s: string) -> (DateTime, Error(Detail))
```

Parses an RFC 3339 date-time (spec std.time.rfc3339):
`YYYY-MM-DDTHH:MM:SS`, an optional `.` and one or more digits (beyond
nine they are dropped), then `Z` or `±HH:MM`; `t` and `z` may be
lowercase.

Errors: `InvalidData` with the offset of the first byte that is wrong
(`len(s)` if s ends early), also for a field out of range (the offset
of the field). Pure.

Example:

```w
t, err := time.parse_rfc3339("1985-04-12T23:20:50.52Z")
assert(err == ok && t.nanosecond == 520_000_000 && t.offset == 0)
_, err2, d := time.parse_rfc3339("1985-13-12T23:20:50Z")
assert(err2 == time.InvalidData && d.offset == 5)
_ = time.show(sys.stderr, err2, d)              // byte 5: invalid data
```

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "byte OFFSET: MSG" (`str.show`).

