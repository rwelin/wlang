# 2. Values, types and control flow

W's basic types and statements will look familiar. The differences are
in the details, and most of them come from one rule: **nothing happens
implicitly**. No value changes type unless you ask, no integer wraps
around unless you ask, and no condition is "truthy".

## Declarations

Every declaration is built from `:`.

| form | declares |
|---|---|
| `X :: e` | a constant; its type is that of `e` |
| `X : T : e` | a constant of type `T` |
| `x := e` | a variable; its type is that of `e` |
| `x : T = e` | a variable of type `T` |
| `x : T` | a variable of type `T`, set to `T`'s zero value (for types that have one, chapter 4) |

Constants can be declared anywhere; variables only inside functions.
**W has no module-level variables at all**: every piece of mutable
state lives in a local, or in memory reached through a parameter. That
is what makes the capability rule of chapter 1 hold: a function can't
reach hidden global state, because there isn't any.

<!-- example: 02-values/decls.w -->
```w
fmt :: import "std/fmt"

LIMIT :: 1000              // a constant; its type is int
MASK : u8 : 0b1111_0000    // a constant with a declared type

main :: fn(sys: *System) -> int {
    count := 0             // a variable; its type, int, is inferred
    ratio : f64 = 0.75     // a variable with a declared type
    total : u32            // no initialiser: the zero value
    letter := 'W'          // a rune, a Unicode scalar value
    done := false
    count += LIMIT / 3
    total = cast(u32, count) * 2
    _ = fmt.print(sys.stdout, "count=% ratio=% total=% letter=% done=% mask=%\n",
                  count, ratio, total, letter, done, MASK)
    return 0
}
```

<!-- output: 02-values/decls.out -->
```console
$ w1 run decls.w
count=333 ratio=0.75 total=666 letter=W done=false mask=240
```

The basic types:

| type | values |
|---|---|
| `bool` | `true`, `false` |
| `i8 i16 i32 i64`, `u8 u16 u32 u64` | integers; `int` is `i64` and `uint` is `u64` |
| `f32 f64` | IEEE floating point |
| `rune` | a Unicode scalar value, written `'W'` or `'\n'` |
| `string` | an immutable view of valid UTF-8 text (chapter 5) |
| `Error` | an error code (chapter 7) |

Every target is 64-bit and little-endian, so `int` is the same 64 bits
everywhere.

## Names

Inside a function, a declaration may not reuse a name that is already
declared in the same block or in an enclosing one: W has no shadowing
of locals (Go and Rust allow it, and C does in inner blocks). Two
sibling blocks, such as the bodies of two loops, may each declare their
own `i`.

<!-- example: 02-values/shadow.w -->
```w
main :: fn(sys: *System) -> int {
    total := 0
    for i in 0..3 {
        total := total + i      // a second 'total' in an inner block
    }
    return total
}
```

<!-- output: 02-values/shadow.out -->
```console
$ w1 run shadow.w
shadow.w:4:9: error[E0304]: 'total' is already declared in this function
            total := total + i      // a second 'total' in an inner block
            ^
[exit status 1]
```

The one exception is `:=` with several names. When some of them are
already declared *in the same block*, `:=` assigns those and declares
the others, as in Go; at least one name must be new:

```w
lo, hi := 0, 10        // declares lo and hi
lo, mid := 5, 7        // assigns lo, declares mid
```

That is what lets a function call several fallible functions in a row
and bind each error to the same name, `err` (chapter 7).

A local may have the same name as a module-scope constant or an import;
inside the function, the local wins.

## No implicit conversions

A *literal* such as `300`, `0.75` or `'a'` has no type of its own until
the context gives it one: in `ratio : f64 = 0.75` it is an `f64`, and in
`MASK : u8 : 0b1111_0000` a `u8`. Without any context, an integer
literal becomes an `int`, a float literal an `f64` and a rune literal a
`rune`. A rune literal can also become any integer type its code point
fits in, which is why `b == '\n'` works for a byte `b: u8`. A literal
that doesn't fit the type it gets is an error:

<!-- example: 02-values/literal.w -->
```w
main :: fn(sys: *System) -> int {
    b : u8 = 300
    return 0
}
```

<!-- output: 02-values/literal.out -->
```console
$ w1 run literal.w
literal.w:2:14: error[E0440]: the literal does not fit in u8
        b : u8 = 300
                 ^
[exit status 1]
```

Everything else has a fixed type, and values of different types never
mix:

<!-- example: 02-values/mixed.w -->
```w
main :: fn(sys: *System) -> int {
    small : i32 = 7
    big := 1_000_000        // int, which is i64
    sum := small + big
    return 0
}
```

<!-- output: 02-values/mixed.out -->
```console
$ w1 run mixed.w
mixed.w:4:12: error[E0445]: the operands have different types i32 and i64
        sum := small + big
               ^
[exit status 1]
```

You convert explicitly, with one of three builtins that say what kind
of conversion you mean:

- `cast(T, x)` converts a number to `T` and **traps** if the value
  doesn't fit (`cast(u8, n)` stops the program when `n` is 300);
- `truncate(T, x)` keeps the low bits of an integer;
- `bitcast(T, x)` reinterprets the bits of a number of the same size.

For Rust readers: `cast` is `T::try_from(x).unwrap()`, and `truncate` is
`as`. For C and Go readers: `cast` is the conversion you write every
day, except that a value that doesn't fit stops the program instead of
being silently cut down.

A `rune` is a character, not a number: it has no arithmetic, so with
`c: rune`, `c - '0'` is an error. Convert it first:
`cast(int, c) - '0'` is the value of a decimal digit.

Named constants are typed, too: `LIMIT :: 1000` is an `int`. Write
`LIMIT : u32 : 1000` if you need a `u32`.

## Integers don't overflow silently

Integer arithmetic that doesn't fit its type **traps**: the program
stops with a report saying what happened and where. There is no
undefined behaviour and no silent wrap-around. When you do want
wrap-around, as in a hash function, you say so with `+%`, `-%` and `*%`.
When overflow is an expected outcome, `add_checked`, `sub_checked` and
`mul_checked` return the wrapped value and whether the real result fit:

<!-- example: 02-values/overflow.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    h : u8 = 250
    h = h +% 10                       // wrapping, on purpose: 4
    v, fits := add_checked(h, 255)     // 259 does not fit: v=3, fits=false
    _ = fmt.print(sys.stdout, "h=% v=% fits=%\n", h, v, fits)

    level : u8 = 200
    for i in 0..10 {
        level += 10                   // traps when level passes 255
        _ = fmt.print(sys.stdout, "level %\n", level)
    }
    return 0
}
```

<!-- output: 02-values/overflow.out -->
```console
$ w1 run overflow.w
h=4 v=3 fits=false
level 210
level 220
level 230
level 240
level 250
trap: overflow: result of + does not fit in u8
  at overflow.w:11:9 in main.main
[exit status 134]
```

That is a **trap report**. You will see many of them in this tutorial,
because they are how W reports a bug at run time. The first line names
the kind of trap (`overflow`) and what went wrong; the second the exact
position (line 11, column 9: the `level` of `level += 10`) and the
function, `main.main` (function `main` in module `main`). The process
ends with status 134, as if aborted, and all output written before the
trap is flushed first. Trap reports look the same on every backend, so
the C translation of this program prints the same report.

Division by zero, `MIN / -1` and shifting by the width or more trap in
the same way. Floating-point arithmetic follows IEEE and never traps.

## Control flow

<!-- example: 02-values/collatz.w -->
```w
fmt :: import "std/fmt"

// The number of steps the Collatz sequence takes from n down to 1.
steps :: fn(n: int) -> int {
    count := 0
    x := n
    while x != 1 {
        if x % 2 == 0 {
            x = x / 2
        } else {
            x = 3 * x + 1
        }
        count += 1
    }
    return count
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    longest, at := 0, 0
    for n in 1..30 {
        s := steps(n)
        if s > longest {
            longest, at = s, n
        }
    }
    _ = fmt.print(out, "below 30, % takes the most steps: %\n", at, longest)

    // switch has no fallthrough; a case may list several values
    _ = fmt.print(out, "steps mod 4:")
    for n in 1..8 {
        switch steps(n) % 4 {
        case 0:    _ = fmt.print(out, " zero")
        case 1, 3: _ = fmt.print(out, " odd")
        else:      _ = fmt.print(out, " two")
        }
    }
    _ = fmt.print(out, "\n")

    // labels let break and continue leave an outer loop
    search: for a in 1..20 {
        for b in a..20 {
            if a * a + b * b == 13 * 13 {
                _ = fmt.print(out, "%² + %² = 13²\n", a, b)
                break search
            }
        }
    }
    return 0
}
```

<!-- output: 02-values/collatz.out -->
```console
$ w1 run collatz.w
below 30, 27 takes the most steps: 111
steps mod 4: zero odd odd two odd zero zero
5² + 12² = 13²
```

- `if` and `while` take a `bool`, never an integer or a pointer, and
  need no parentheses but always braces.
- `for i in a..b` counts from `a` up to but not including `b`. The
  `for` loop also iterates over arrays, slices and strings (chapter 5);
  there is no C-style three-part `for`, and `while true` is the infinite
  loop.
- `switch` runs exactly one clause; there is no fallthrough and no
  `break` needed. A switch on an integer needs an `else`, because it
  can't list every value. A switch over an enum or a union (chapter 4)
  must cover every case.
- A label (`search:`) on a loop lets `break search` or
  `continue search` leave or restart an outer loop.
- `longest, at = s, n` assigns several variables at once.

Things W leaves out on purpose: `++` and `--` (write `+= 1`), the
ternary operator, assignment as an expression, and `goto`. Each would be
one more way to write the same thing, which makes code harder to read
and the compiler bigger.

## In short

- `::` declares constants, `:=` and `:` variables; there are no
  module-level variables.
- A local name can't be reused in the same function; `:=` with several
  names assigns the ones already declared in the same block.
- No implicit conversions: `cast` (checked), `truncate`, `bitcast`.
- Integer overflow traps; `+%` wraps and `add_checked` reports.
- `switch` has no fallthrough and must cover every case or have an
  `else`.

## Exercises

1. Print FizzBuzz for 1 to 15 with a single `switch` on `n % 15`.
2. Find the largest power of 3 that fits in a `u32`, using
   `mul_checked` to notice when the next one doesn't.

Solutions: [chapter 2](solutions.md#chapter-2).

Next: [3. Functions and contracts](03-functions.md).
