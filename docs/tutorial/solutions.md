# Solutions to the exercises

One way to solve each exercise. Like every example of the tutorial,
each solution is a file in [`examples/`](examples/) and its
transcript is checked.

## Chapter 1

[1. Getting started](01-getting-started.md#exercises)

1. `ex_args.w`:

<!-- example: 01-getting-started/ex_args.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    n := len(sys.args) - 1              // args[0] is the program path
    if n == 0 {
        _ = fmt.print(sys.stderr, "no arguments\n")
        return 1
    }
    _ = fmt.print(sys.stdout, "% arguments\n", n)
    return 0
}
```

<!-- output: 01-getting-started/ex_args.out -->
```console
$ w1 run ex_args.w a b c
3 arguments
$ w1 run ex_args.w
no arguments
[exit status 1]
```

2. w1 reports `error[E0502]: the Error variable 'err' is never read`,
   at `err`, and doesn't run the program. A variable that holds an
   `Error` must be read; chapter 7 shows the whole message
   (`unread.w`).

## Chapter 2

[2. Values, types and control flow](02-values.md#exercises)

1. `ex_fizzbuzz.w`:

<!-- example: 02-values/ex_fizzbuzz.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    for n in 1..16 {
        switch n % 15 {
        case 0:           _ = fmt.print(sys.stdout, "FizzBuzz ")
        case 3, 6, 9, 12: _ = fmt.print(sys.stdout, "Fizz ")
        case 5, 10:       _ = fmt.print(sys.stdout, "Buzz ")
        else:             _ = fmt.print(sys.stdout, "% ", n)
        }
    }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
```

<!-- output: 02-values/ex_fizzbuzz.out -->
```console
$ w1 run ex_fizzbuzz.w
1 2 Fizz 4 Buzz Fizz 7 8 Fizz Buzz 11 Fizz 13 14 FizzBuzz 
```

2. `ex_powers.w`:

<!-- example: 02-values/ex_powers.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    p : u32 = 1
    k := 0
    while true {
        next, fits := mul_checked(p, 3)
        if !fits {
            break
        }
        p = next
        k += 1
    }
    _ = fmt.print(sys.stdout, "3^% = % is the largest power of 3 in a u32\n", k, p)
    return 0
}
```

<!-- output: 02-values/ex_powers.out -->
```console
$ w1 run ex_powers.w
3^20 = 3486784401 is the largest power of 3 in a u32
```

## Chapter 3

[3. Functions and contracts](03-functions.md#exercises)

1. `ex_gcd.w`:

<!-- example: 03-functions/ex_gcd.w -->
```w
fmt :: import "std/fmt"

// The greatest common divisor of a and b, by Euclid's algorithm.
gcd :: fn(a: int, b: int) -> (r: int)
    requires a > 0 && b > 0
    ensures  r > 0 && a % r == 0 && b % r == 0
{
    x, y := a, b
    while y != 0 {
        x, y = y, x % y
    }
    return x
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "gcd(84, 36) = %, gcd(17, 5) = %\n", gcd(84, 36), gcd(17, 5))
    return 0
}
```

<!-- output: 03-functions/ex_gcd.out -->
```console
$ w1 run ex_gcd.w
gcd(84, 36) = 12, gcd(17, 5) = 1
```

2. `ex_max.w`:

<!-- example: 03-functions/ex_max.w -->
```w
fmt :: import "std/fmt"

// True if r is one of xs and no element is larger. Pure, so a
// contract can call it.
is_max :: fn(xs: []int, r: int) -> bool {
    found := false
    for x in xs {
        if x > r { return false }
        if x == r { found = true }
    }
    return found
}

max_of :: fn(xs: ..int) -> (r: int)
    requires len(xs) > 0
    ensures  is_max(xs, r)
{
    best := xs[0]
    for x in xs {
        if x > best { best = x }
    }
    return best
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", max_of(3, 9, 4), max_of(-2))
    return 0
}
```

<!-- output: 03-functions/ex_max.out -->
```console
$ w1 run ex_max.w
9 -2
```

## Chapter 4

[4. Structs, enums and unions](04-data.md#exercises)

1. `ex_shapes.w`:

<!-- example: 04-data/ex_shapes.w -->
```w
fmt :: import "std/fmt"

Rect :: struct { w: f64; h: f64 }

Shape :: union {
    circle: f64                       // the radius
    rect:   Rect
    point
}

area :: fn(s: Shape) -> f64 {
    switch s {
    case .circle(r): return 3.14159 * r * r
    case .rect(r):   return r.w * r.h
    case .point:     return 0.0
    }
}

main :: fn(sys: *System) -> int {
    shapes := [_]Shape.{ .circle(1.0), .rect(.{ w = 2.0, h = 3.0 }), .point }
    total := 0.0
    circles := 0
    for s in shapes {
        total += area(s)
        if s.circle != none {
            circles += 1
        }
    }
    _ = fmt.print(sys.stdout, "total area %, % circle(s)\n", total, circles)
    return 0
}
```

<!-- output: 04-data/ex_shapes.out -->
```console
$ w1 run ex_shapes.w
total area 9.14159, 1 circle(s)
```

2. `ex_div.w`:

<!-- example: 04-data/ex_div.w -->
```w
fmt :: import "std/fmt"

Op :: enum { add; sub; mul; div }

// A tagged union: a Token is exactly one of these variants.
Token :: union {
    number: int
    op:     Op
    lparen
    rparen
}

symbol :: fn(op: Op) -> string {
    switch op {
    case .add: return "+"
    case .sub: return "-"
    case .mul: return "*"
    case .div: return "/"
    }
}

describe :: fn(w: *fmt.Writer, t: Token) {
    switch t {
    case .number(n): _ = fmt.print(w, "number %\n", n)
    case .op(o):     _ = fmt.print(w, "operator %\n", symbol(o))
    case .lparen, .rparen: _ = fmt.print(w, "parenthesis\n")
    }
}

main :: fn(sys: *System) -> int {
    // 8 / 4
    tokens := [_]Token.{ .number(8), .op(.div), .number(4) }
    sum := 0
    for t in tokens {
        describe(sys.stdout, t)
        if n := t.number {           // a ?int: none unless t is a number
            sum += n
        }
    }
    _ = fmt.print(sys.stdout, "the numbers add up to %\n", sum)
    return 0
}
```

Before the fix, w1 reports `error[E0516]: the switch is not exhaustive
and has no else clause: missing .div` at the `switch` of `symbol`, the
only switch over `Op`. `describe` switches over `Token`, whose variants
didn't change, so it needs nothing. The fixed program:

<!-- output: 04-data/ex_div.out -->
```console
$ w1 run ex_div.w
number 8
operator /
number 4
the numbers add up to 12
```

## Chapter 5

[5. Arrays, slices and strings](05-slices.md#exercises)

1. `ex_palindrome.w`:

<!-- example: 05-slices/ex_palindrome.w -->
```w
fmt :: import "std/fmt"

// True if s reads the same backwards, byte by byte (so for ASCII text).
is_palindrome :: fn(s: string) -> bool {
    n := len(s)
    for i in 0..n / 2 {
        if s[i] != s[n - 1 - i] { return false }
    }
    return true
}

main :: fn(sys: *System) -> int {
    words := [_]string.{ "level", "W", "", "slices", "abba" }
    for w in words {
        _ = fmt.print(sys.stdout, "\"%\": %\n", w, is_palindrome(w))
    }
    return 0
}
```

<!-- output: 05-slices/ex_palindrome.out -->
```console
$ w1 run ex_palindrome.w
"level": true
"W": true
"": true
"slices": false
"abba": true
```

2. `ex_join.w`:

<!-- example: 05-slices/ex_join.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

// The parts with sep between them, in memory from a; free it with str.free.
join :: fn(a: *Allocator, parts: []string, sep: string) -> (string, Error) {
    b := str.builder(a)
    for p, i in parts {
        if i > 0 {
            err := str.append(&b, sep)
            if err != ok {
                str.builder_release(&b)
                return _, err
            }
        }
        err := str.append(&b, p)
        if err != ok {
            str.builder_release(&b)
            return _, err
        }
    }
    return str.finish(&b), ok
}

main :: fn(sys: *System) -> int {
    parts := [_]string.{ "a", "b", "c" }
    s, err := join(sys.alloc, parts[..], " + ")
    if err != ok { return 1 }
    defer str.free(sys.alloc, s)
    _ = fmt.print(sys.stdout, "%\n", s)
    return 0
}
```

<!-- output: 05-slices/ex_join.out -->
```console
$ w1 run ex_join.w
a + b + c
```

## Chapter 6

[6. Memory](06-memory.md#exercises)

1. The read of `tail[0]` traps with `stale`: `tail` views the same
   allocation as `xs`, so it went stale when `xs` was freed. `ex_stale.w`:

<!-- example: 06-memory/ex_stale.w -->
```w
fmt :: import "std/fmt"
mem :: import "std/mem"

main :: fn(sys: *System) -> int {
    xs: []int
    xs, err := mem.make(sys.alloc, 4)
    if err != ok { return 1 }
    tail := xs[2..]                     // a view of the same allocation
    tail[0] = 7
    _ = fmt.print(sys.stdout, "xs[2] = %\n", xs[2])
    mem.free_slice(sys.alloc, xs)
    _ = fmt.print(sys.stdout, "tail[0] = %\n", tail[0])
    return 0
}
```

<!-- output: 06-memory/ex_stale.out -->
```console
$ w1 run ex_stale.w
xs[2] = 7
trap: stale: reference expects generation 1, heap header has generation 2
  at ex_stale.w:12:48 in main.main
[exit status 134]
```

2. `ex_duplicate.w`:

<!-- example: 06-memory/ex_duplicate.w -->
```w
fmt :: import "std/fmt"
mem :: import "std/mem"

// A copy of xs in memory from a; free it with mem.free_slice.
duplicate :: fn(a: *Allocator, xs: []int) -> ([]int, Error) {
    ys: []int
    ys, err := mem.make(a, len(xs))
    if err != ok { return _, err }
    mem.copy(ys, xs)
    return ys, ok
}

main :: fn(sys: *System) -> int {
    xs := [_]int.{ 1, 2, 3 }

    heap_copy, err := duplicate(sys.alloc, xs[..])
    if err != ok { return 1 }
    defer mem.free_slice(sys.alloc, heap_copy)

    ar := mem.arena(sys.alloc, 1024)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    arena_copy, err := duplicate(&a, xs[..])        // no free: the arena frees it
    if err != ok { return 1 }

    heap_copy[0] = 10
    arena_copy[0] = 20
    _ = fmt.print(sys.stdout, "% % %\n", xs[0], heap_copy[0], arena_copy[0])
    return 0
}
```

<!-- output: 06-memory/ex_duplicate.out -->
```console
$ w1 run ex_duplicate.w
1 10 20
```

## Chapter 7

[7. Errors](07-errors.md#exercises)

1. `ex_bool.w`:

<!-- example: 07-errors/ex_bool.w -->
```w
fmt :: import "std/fmt"

NotBool :: error "expected true or false"

parse_bool :: fn(s: string) -> (bool, Error) {
    if s == "true" { return true, ok }
    if s == "false" { return false, ok }
    return _, NotBool
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "true", "yes", "false" }
    for s in inputs {
        b := parse_bool(s) else err {
            _ = fmt.print(sys.stdout, "%: %\n", s, error_message(err))
            continue
        }
        _ = fmt.print(sys.stdout, "%: %\n", s, !b)
    }
    return 0
}
```

<!-- output: 07-errors/ex_bool.out -->
```console
$ w1 run ex_bool.w
true: false
yes: expected true or false
false: true
```

2. `ex_sum.w`:

<!-- example: 07-errors/ex_sum.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

// The sum of the numbers in xs; the first error stops it.
sum :: fn(xs: []string) -> (int, Error) {
    total := 0
    for x in xs {
        n := str.parse_int(x, 10) else err { return _, err }
        total += n
    }
    return total, ok
}

main :: fn(sys: *System) -> int {
    good := [_]string.{ "1", "20", "300" }
    bad := [_]string.{ "1", "two", "3" }
    for xs in [_][]string.{ good[..], bad[..] } {
        total := sum(xs) else err {
            _ = fmt.print(sys.stdout, "error: %\n", error_message(err))
            continue
        }
        _ = fmt.print(sys.stdout, "sum %\n", total)
    }
    return 0
}
```

<!-- output: 07-errors/ex_sum.out -->
```console
$ w1 run ex_sum.w
sum 321
error: invalid data
```

## Chapter 8

[8. Error details](08-details.md#exercises)

1. `ex_too_large.w`:

<!-- example: 08-details/ex_too_large.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"

BadDigit :: error "not a decimal digit"
TooLarge :: error "number too large"

NumberDetail :: struct {
    offset: int         // for BadDigit: where
    max:    int         // for TooLarge: the largest value allowed
}

// The value of the decimal number s, which must be at most max.
parse_small :: fn(s: string, max: int) -> (int, Error(NumberDetail)) {
    n := 0
    for c, i in s {
        if c < '0' || c > '9' { return _, BadDigit, .{ offset = i } }
        n = n * 10 + cast(int, c) - '0'
        if n > max { return _, TooLarge, .{ max = max } }
    }
    return n, ok
}

show :: fn(w: *io.Writer, err: Error, d: NumberDetail) -> Error {
    switch err {
    case BadDigit: return fmt.print(w, "byte %: %", d.offset, error_message(err))
    case TooLarge: return fmt.print(w, "% (at most %)", error_message(err), d.max)
    else:          return io.write_str(w, error_message(err))
    }
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "42", "4x2", "300" }
    for s in inputs {
        n := parse_small(s, 255) else err, d {
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "%: %\n", s, n)
    }
    return 0
}
```

<!-- output: 08-details/ex_too_large.out -->
```console
$ w1 run ex_too_large.w
42: 42
4x2: byte 1: not a decimal digit
300: number too large (at most 255)
```

2. The detail. A caller would still get the code and could test for
   `BadDigit`, but no longer which part of the point was wrong or at
   which byte: `show` could print only `not a decimal digit`.

## Chapter 9

[9. Capabilities](09-capabilities.md#exercises)

1. `ex_clock.w`:

<!-- example: 09-capabilities/ex_clock.w -->
```w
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
```

<!-- output: 09-capabilities/ex_clock.out -->
```console
$ w1 test ex_clock.w
test "the greeting follows the clock" ... ok
1 passed, 0 failed
```

2. `ex_lines.w`:

<!-- example: 09-capabilities/ex_lines.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"

// The state of a writer that only counts the lines written to it.
Lines :: struct { count: int }

count_bytes :: fn(l: *Lines, bytes: []u8) {
    for b in bytes {
        if b == '\n' { l.count += 1 }
    }
}

lines_write :: fn(data: any, bytes: []u8) -> Error {
    count_bytes(from_any(Lines, data), bytes)
    return ok
}

lines_write_str :: fn(data: any, s: string) -> Error {
    l := from_any(Lines, data)
    for c in s {
        if c == '\n' { l.count += 1 }
    }
    return ok
}

main :: fn(sys: *System) -> int {
    state := Lines.{}
    w := io.Writer.{ data = to_any(&state), write = lines_write, write_str = lines_write_str }
    for i in 0..3 {
        _ = fmt.print(&w, "line %\n", i)
    }
    _ = fmt.print(sys.stdout, "% lines\n", state.count)
    return 0
}
```

<!-- output: 09-capabilities/ex_lines.out -->
```console
$ w1 run ex_lines.w
3 lines
```

## Chapter 10

[10. Modules and the standard library](10-modules.md#exercises)

1. `ex_letters.w`:

<!-- example: 10-modules/ex_letters.w -->
```w
fmt  :: import "std/fmt"
map  :: import "std/map"
mem  :: import "std/mem"
sort :: import "std/sort"

main :: fn(sys: *System) -> int {
    text := "mississippi"
    counts: map.Map(int, int, map.INT) = map.init(sys.alloc)    // code point -> count
    defer map.release(&counts)
    for c in text {
        k := cast(int, c)
        n := 0
        if old := map.get(&counts, k) { n = old }
        if map.put(&counts, k, n + 1) != ok { return 1 }
    }
    keys := map.keys(&counts, sys.alloc) else { return 1 }
    defer mem.free_slice(sys.alloc, keys)
    sort.sort(keys, sort.less_int)
    for k in keys {
        _ = fmt.print(sys.stdout, "% %\n", cast(rune, k), unwrap(map.get(&counts, k)))
    }
    return 0
}
```

<!-- output: 10-modules/ex_letters.out -->
```console
$ w1 run ex_letters.w
i 4
m 1
p 2
s 4
```

2. `ex_dedupe.w`:

<!-- example: 10-modules/ex_dedupe.w -->
```w
fmt  :: import "std/fmt"
list :: import "std/list"
map  :: import "std/map"

// The words of xs without repeats, in the order they first appear.
// The result is a list from a; release it with list.release.
dedupe :: fn(a: *Allocator, xs: []string) -> (list.List(string), Error) {
    seen: map.Map(string, bool, map.STRING) = map.init(a)    // a set: only the keys matter
    defer map.release(&seen)
    out: list.List(string) = list.init(a)
    for x in xs {
        if map.has(&seen, x) { continue }
        err := map.put(&seen, x, true)
        if err == ok { err = list.push(&out, x) }
        if err != ok {
            list.release(&out)
            return _, err
        }
    }
    return out, ok
}

main :: fn(sys: *System) -> int {
    xs := [_]string.{ "b", "a", "b", "c", "a" }
    ys := dedupe(sys.alloc, xs[..]) else { return 1 }
    defer list.release(&ys)
    for y in list.items(&ys) {
        _ = fmt.print(sys.stdout, "% ", y)
    }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
```

<!-- output: 10-modules/ex_dedupe.out -->
```console
$ w1 run ex_dedupe.w
b a c 
```

## Chapter 11

[11. Tests](11-tests.md#exercises)

1. `ex_table.w`:

<!-- example: 11-tests/ex_table.w -->
```w
check :: import "std/check"
str   :: import "std/str"

expect :: fn(s: string, want: int) {
    n, err := str.parse_int(s, 10)
    @check.eq(err, ok)
    @check.eq(n, want)
}

expect_error :: fn(s: string, offset: int) {
    _, err, d := str.parse_int(s, 10)
    @check.ne(err, ok)
    @check.eq(d.offset, offset)
}

test "numbers" {
    @check.table(expect,
        .{ "0", 0 },
        .{ "42", 42 },
        .{ "-17", -17 },
        .{ "9223372036854775807", 9223372036854775807 })
}

test "not numbers" {
    @check.table(expect_error,
        .{ "4x", 1 },
        .{ "--1", 1 },
        .{ "12 ", 2 })
}
```

<!-- output: 11-tests/ex_table.out -->
```console
$ w1 test ex_table.w
test "numbers" ... ok
test "not numbers" ... ok
2 passed, 0 failed
```

2. `ex_oom.w`:

<!-- example: 11-tests/ex_oom.w -->
```w
check   :: import "std/check"
mem     :: import "std/mem"
testing :: import "std/testing"

// n copies of x in a new slice from a; free it with mem.free_slice.
repeat :: fn(a: *Allocator, x: int, n: int) -> ([]int, Error)
    requires n >= 0
{
    xs: []int
    xs = mem.make(a, n) else err { return _, err }
    for &v in xs { v.* = x }
    return xs, ok
}

// A pair of slices: two allocations, so the second can fail after the first.
pair :: fn(a: *Allocator, n: int) -> ([]int, []int, Error)
    requires n >= 0
{
    xs := repeat(a, 1, n) else err { return _, _, err }
    ys := repeat(a, 2, n) else err {
        mem.free_slice(a, xs)           // without this, the sweep finds a leak
        return _, _, err
    }
    return xs, ys, ok
}

test "pair survives running out of memory" (sys: *System) {
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)
        a := testing.failing_allocator(&f)
        xs, ys, err := pair(&a, 3)
        if err == ok {
            @check.eq(xs[2] + ys[2], 3)
            mem.free_slice(&a, xs)
            mem.free_slice(&a, ys)
            break
        }
        @check.eq(err, testing.OutOfMemory)
        n += 1
    }
    @check.eq(n, 2)
}
```

<!-- output: 11-tests/ex_oom.out -->
```console
$ w1 test ex_oom.w
test "pair survives running out of memory" ... ok
1 passed, 0 failed
```

## Chapter 12

[12. Generics and compile-time execution](12-comptime.md#exercises)

1. `ex_sum.w`:

<!-- example: 12-comptime/ex_sum.w -->
```w
fmt :: import "std/fmt"

// The sum of xs, for any integer or float type.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none || type_info(T).float != none
{
    total : T
    for x in xs { total += x }
    return total
}

main :: fn(sys: *System) -> int {
    bytes := [_]u8.{ 1, 2, 3 }
    floats := [_]f64.{ 0.5, 0.25 }
    _ = fmt.print(sys.stdout, "% %\n", sum(bytes[..]), sum(floats[..]))
    return 0
}
```

<!-- output: 12-comptime/ex_sum.out -->
```console
$ w1 run ex_sum.w
6 0.75
```

2. `ex_int_fields.w`:

<!-- example: 12-comptime/ex_int_fields.w -->
```w
fmt :: import "std/fmt"

Order :: struct {
    id:       int
    customer: string
    count:    int
    paid:     bool
}

// The number of t's fields whose type is int. Runs only at compile
// time: t is a type parameter without $.
int_fields :: fn(t: type) -> int {
    n := 0
    for i in 0..unwrap(type_info(t).record) {
        if field_info(t, i).type == int { n += 1 }
    }
    return n
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "Order has % int fields\n", #run int_fields(Order))
    return 0
}
```

<!-- output: 12-comptime/ex_int_fields.out -->
```console
$ w1 run ex_int_fields.w
Order has 2 int fields
```

## Chapter 13

[13. Macros: code as data](13-macros.md#exercises)

1. `ex_unless.w`:

<!-- example: 13-macros/ex_unless.w -->
```w
fmt :: import "std/fmt"

// @unless(cond) { body } runs body when cond is false.
unless :: fn(cond: code, body: code) -> code {
    return #quote {
        if !($(cond)) {
            $(body)
        }
    }
}

main :: fn(sys: *System) -> int {
    for n in 0..4 {
        @unless(n % 2 == 0) {
            _ = fmt.print(sys.stdout, "% is odd\n", n)
        }
    }
    return 0
}
```

<!-- output: 13-macros/ex_unless.out -->
```console
$ w1 run ex_unless.w
1 is odd
3 is odd
```

2. `ex_once.w`:

<!-- example: 13-macros/ex_once.w -->
```w
fmt :: import "std/fmt"

// @square(w, e) prints e * e, evaluating e once.
square :: fn(w: code, e: code) -> code {
    return #quote {
        v := $(e)                        // hygienic: not the caller's v
        _ = fmt.print($(w), "% squared is %\n", v, v * v)
    }
}

// Counts its calls through i, so we can see how often it runs.
next :: fn(i: *int) -> int {
    i.* += 1
    return i.*
}

main :: fn(sys: *System) -> int {
    i := 0
    @square(sys.stdout, next(&i))
    @square(sys.stdout, next(&i))
    _ = fmt.print(sys.stdout, "next ran % times\n", i)
    return 0
}
```

<!-- output: 13-macros/ex_once.out -->
```console
$ w1 run ex_once.w
1 squared is 1
2 squared is 4
next ran 2 times
```

## Chapter 14

[14. Building programs and profiling](14-building.md#exercises)

1. `ex_profile.w`:

<!-- example: 14-building/ex_profile.w -->
```w
fmt :: import "std/fmt"
prof :: import "std/prof"

// The number of primes below n, by trial division.
count_primes :: fn(n: int) -> int {
    found := 0
    @prof.zone("count_primes") {
        for k in 2..n {
            if is_prime(k) {
                found += 1
                @prof.count("primes")
            }
        }
    }
    return found
}

is_prime :: @prof.zoned("is_prime", fn(k: int) -> bool {
    d := 2
    while d * d <= k {
        @prof.count("divisions")
        if k % d == 0 { return false }
        d += 1
    }
    return true
})

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% primes below 100\n", count_primes(100))
    return 0
}
```

The counter is in the summary as `count primes 25`, and the other
counts don't change:

<!-- output: 14-building/ex_profile.out -->
```console
$ w1 run --instrument=zones --profile-summary=- ex_profile.w
25 primes below 100
count divisions 235
count primes 25
zone count_primes 1
zone is_prime 98
```
