# std/math

Exact f64 operations (spec §18.4, std.math.api, std.math.exact).
Every result is the IEEE 754 one: sqrt and fma are correctly rounded
(fma with a single rounding), the rounding functions are exact. They are
written in W, so compile-time evaluation, the interpreters and every
target give the same bits (NaN payloads aside, type.float.ieee); a
backend may implement a call as one instruction with the same results.

```w
assert(math.floor(-1.5) == -2.0 && math.round(2.5) == 3.0 && math.round_even(2.5) == 2.0)
assert(math.sqrt(2.0) * math.sqrt(2.0) != 2.0)          // rounded twice
assert(math.fma(math.sqrt(2.0), math.sqrt(2.0), -2.0) != 0.0)   // the rounding error
assert(math.is_inf(math.INF) && math.is_nan(math.INF - math.INF))
```

Declarations: [`INF`](#inf) · [`is_nan`](#is_nan) · [`is_inf`](#is_inf) · [`copysign`](#copysign) · [`floor`](#floor) · [`ceil`](#ceil) · [`trunc`](#trunc) · [`round`](#round) · [`round_even`](#round_even) · [`sqrt`](#sqrt) · [`fma`](#fma)

## `INF`

```w
pub INF :: 1.0 / 0.0
```

Positive infinity.

## `is_nan`

```w
pub is_nan :: fn(x: f64) -> bool
```

Reports whether x is a NaN.

Pure.

## `is_inf`

```w
pub is_inf :: fn(x: f64) -> bool
```

Reports whether x is +inf or -inf.

Pure.

## `copysign`

```w
pub copysign :: fn(x: f64, y: f64) -> f64
```

Returns the magnitude of x with the sign of y (also for zeros,
infinities and NaNs).

Pure.

## `floor`

```w
pub floor :: fn(x: f64) -> f64
```

Returns the largest integer <= x.

Pure.

## `ceil`

```w
pub ceil :: fn(x: f64) -> f64
```

Returns the smallest integer >= x.

Pure.

## `trunc`

```w
pub trunc :: fn(x: f64) -> f64
```

Returns x rounded toward zero to an integer.

Pure.

## `round`

```w
pub round :: fn(x: f64) -> f64
```

Returns x rounded to the nearest integer, halfway cases away from zero.

Pure.

## `round_even`

```w
pub round_even :: fn(x: f64) -> f64
```

Returns x rounded to the nearest integer, halfway cases to even (IEEE
roundToIntegralTiesToEven).

Pure.

## `sqrt`

```w
pub sqrt :: fn(x: f64) -> f64
```

Returns the square root of x, correctly rounded: sqrt(-0.0) is -0.0, the
root of a negative number is a NaN, sqrt(inf) is inf.

Pure.

## `fma`

```w
pub fma :: fn(x: f64, y: f64, z: f64) -> f64
```

Returns x * y + z computed exactly and rounded once.

Pure.

