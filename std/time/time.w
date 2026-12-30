// std/time: clocks (spec §18.4), through the `Clock` capability
// (`sys.clock`). Times are nanoseconds in an `i64`.
core :: import "std/core"

// The clock capability (`core.Clock`).
pub Clock :: core.Clock

// Returns the monotonic time in nanoseconds since an arbitrary origin; it
// never decreases during a run.
pub monotonic_ns :: fn(c: *Clock) -> i64 { return c.monotonic(c.data) }

// Returns the wall-clock time in nanoseconds since 1970-01-01T00:00:00Z.
pub wall_ns      :: fn(c: *Clock) -> i64 { return c.wall(c.data) }

// Returns a Clock that always reads 0 (both members). data is its `data`
// (std.cap.unsupported).
pub unsupported :: fn(data: any) -> Clock {
    return Clock.{ data = data, monotonic = zero_time, wall = zero_time }
}

zero_time :: fn(data: any) -> i64 { return 0 }
