# std/time

Clocks (spec §18.4), through the `Clock` capability
(`sys.clock`). Times are nanoseconds in an `i64`.

```w
t0 := time.monotonic_ns(sys.clock)
sum := 0
for i in 0..1000 { sum += i }
elapsed := time.monotonic_ns(sys.clock) - t0
assert(sum == 499500 && elapsed >= 0)
```

Declarations: [`Clock`](#clock) · [`monotonic_ns`](#monotonic_ns) · [`wall_ns`](#wall_ns) · [`unsupported`](#unsupported)

## `Clock`

```w
pub Clock :: core.Clock
```

The clock capability (`core.Clock`).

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

## `unsupported`

```w
pub unsupported :: fn(data: any) -> Clock
```

Returns a Clock that always reads 0 (both members). data is its `data`
(std.cap.unsupported).

