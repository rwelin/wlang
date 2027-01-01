check :: import "std/check"
time  :: import "std/time"

// A greeting for the time of day, in UTC. All it can do is read c.
greeting :: fn(c: *time.Clock) -> string {
    t := time.from_unix_ns(time.wall_ns(c), 0)
    if t.hour < 12 { return "good morning" }
    if t.hour < 18 { return "good afternoon" }
    return "good evening"
}

// A fake clock that always says the same time.
Fixed :: struct { ns: i64 }

fixed_ns :: fn(data: any) -> i64 { return from_any(Fixed, data).ns }

fake_clock :: fn(state: *Fixed) -> time.Clock {
    c := time.unsupported(to_any(state))
    c.wall = fixed_ns
    c.monotonic = fixed_ns
    return c
}

test "the greeting follows the clock" {
    HOUR :: 3_600_000_000_000
    state := Fixed.{ ns = 9 * HOUR }            // 1970-01-01, 09:00 UTC
    c := fake_clock(&state)
    @check.eq(greeting(&c), "good morning")
    state.ns = 15 * HOUR
    @check.eq(greeting(&c), "good afternoon")
    state.ns = 20 * HOUR
    @check.eq(greeting(&c), "good evening")
}
