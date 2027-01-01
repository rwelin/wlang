# 3. Functions and contracts

A function in W is a constant whose value is a function literal. It can
return several results, and its signature can state what it expects
and what it promises, in W itself. Those *contracts* are checked on
every call, in every build mode.

## Several results

<!-- example: 03-functions/divide.w -->
```w
fmt :: import "std/fmt"

// Two results: the quotient and the remainder.
divmod :: fn(a: int, b: int) -> (int, int)
    requires b != 0
{
    return a / b, a % b
}

main :: fn(sys: *System) -> int {
    divisors := [_]int.{ 5, 3, 0 }
    for d in divisors {
        q, r := divmod(17, d)
        _ = fmt.print(sys.stdout, "17 = % * % + %\n", d, q, r)
    }
    return 0
}
```

`divmod` returns two `int`s; `q, r := divmod(17, d)` receives them.
Parameters are passed by value and are immutable inside the function: to
change one, copy it into a local. There is no overloading and there are
no default arguments, so a call always means exactly one function.

The line `requires b != 0` is a **precondition**. It is part of the
signature, the caller can read it, and it is checked on entry to every
call:

<!-- output: 03-functions/divide.out -->
```console
$ w1 run divide.w
17 = 5 * 3 + 2
17 = 3 * 5 + 2
trap: requires: precondition failed
  at divide.w:5:14 in main.divmod
  condition: b != 0
  called from divide.w:13:17
[exit status 134]
```

A failed `requires` blames the **caller**: the report shows the clause
that failed (`condition:`) and, on the last line, the call that broke
it, line 13. The bug is there, not in `divmod`.

## Contracts checked while compiling

If every parameter a `requires` clause mentions gets an argument that is
known at compile time, the compiler evaluates the clause itself. A
violation is then a compile error, even if the call would never run:

<!-- example: 03-functions/constarg.w -->
```w
divmod :: fn(a: int, b: int) -> (int, int)
    requires b != 0
{
    return a / b, a % b
}

main :: fn(sys: *System) -> int {
    q, r := divmod(17, 0)
    return q + r
}
```

<!-- output: 03-functions/constarg.out -->
```console
$ w1 run constarg.w
constarg.w:8:13: error[E0608]: the call's comptime-known arguments violate a requires clause of main.divmod
    condition: b != 0
    b is 0
        q, r := divmod(17, 0)
                ^
[exit status 1]
```

This is not a special case for arithmetic. Any `requires` clause works
this way, and the standard library uses it: `fmt.print` requires that
its format has as many `%` placeholders as it gets arguments, so a
wrong count in a literal format is a compile error:

<!-- example: 03-functions/count.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% + % = %\n", 2, 3)
    return 0
}
```

<!-- output: 03-functions/count.out -->
```console
$ w1 run count.w
count.w:4:9: error[E0608]: the call's comptime-known arguments violate a requires clause of std/fmt.print
    condition: placeholders(format) == len(args)
    placeholders(format) is 3, len(args) is 2
        _ = fmt.print(sys.stdout, "% + % = %\n", 2, 3)
            ^
[exit status 1]
```

## Postconditions

An `ensures` clause is a **postcondition**: what the function promises
when it returns. To refer to a result, give it a name in the signature
(`-> (r: int)`). The name is only for contracts; it is not a variable,
so the body can even declare a local of the same name.

<!-- example: 03-functions/isqrt.w -->
```w
fmt :: import "std/fmt"

// The integer square root: the largest r with r * r <= n.
isqrt :: fn(n: int) -> (r: int)
    requires n >= 0
    ensures  r * r <= n && (r + 1) * (r + 1) > n
{
    lo, hi := 0, n + 1          // r is in lo..hi
    while hi - lo > 1 {
        mid := lo + (hi - lo) / 2
        if mid * mid <= n {
            lo = mid
        } else {
            hi = mid
        }
    }
    return lo
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "isqrt of 0..9:")
    for n in 0..10 {
        _ = fmt.print(sys.stdout, " %", isqrt(n))
    }
    _ = fmt.print(sys.stdout, "\nisqrt(1_000_000_007) = %\n", isqrt(1_000_000_007))
    return 0
}
```

<!-- output: 03-functions/isqrt.out -->
```console
$ w1 run isqrt.w
isqrt of 0..9: 0 1 1 1 2 2 2 2 2 3
isqrt(1_000_000_007) = 31622
```

The postcondition is the definition of an integer square root. If the
body gets it wrong, the next call that exposes the bug says so. Here
`hi` starts at `n` instead of `n + 1`, so the result is wrong for 1:

<!-- example: 03-functions/isqrt_bug.w -->
```w
fmt :: import "std/fmt"

isqrt :: fn(n: int) -> (r: int)
    requires n >= 0
    ensures  r * r <= n && (r + 1) * (r + 1) > n
{
    lo, hi := 0, n
    while hi - lo > 1 {
        mid := lo + (hi - lo) / 2
        if mid * mid <= n {
            lo = mid
        } else {
            hi = mid
        }
    }
    return lo
}

main :: fn(sys: *System) -> int {
    for n in 0..10 {
        _ = fmt.print(sys.stdout, "isqrt(%) = %\n", n, isqrt(n))
    }
    return 0
}
```

<!-- output: 03-functions/isqrt_bug.out -->
```console
$ w1 run isqrt_bug.w
isqrt(0) = 0
trap: ensures: postcondition failed
  at isqrt_bug.w:5:14 in main.isqrt
  condition: r * r <= n && (r + 1) * (r + 1) > n
[exit status 134]
```

A failed `ensures` blames the **function itself** (`in main.isqrt`),
so there is no `called from` line. This division of blame is the point
of contracts: when a check fails, you know which side to fix.

A function that changes memory through a pointer can also state how
it changed it, with `old(e)`; chapter 4 shows it, once pointers are
there.

## `assert` and `audit`

Inside a body, `assert(cond)` or `assert(cond, "format %", args…)`
checks a condition that must hold. It is checked in every build mode,
unlike C's `assert` (gone with `NDEBUG`) and Rust's `debug_assert!`: a
check you remove from release builds is a check that doesn't run where
the bug is. W's `assert` is Rust's `assert!`.

For checks too expensive to leave on, use `audit`, W's `debug_assert!`.
It runs in debug and test builds and is skipped with `--release`:

<!-- example: 03-functions/audit.w -->
```w
fmt :: import "std/fmt"

is_sorted :: fn(xs: []int) -> bool {
    for i in 1..len(xs) {
        if xs[i - 1] > xs[i] { return false }
    }
    return true
}

main :: fn(sys: *System) -> int {
    xs := [_]int.{ 1, 3, 2 }
    assert(len(xs) > 0)                 // always checked
    audit(is_sorted(xs[..]), "input must be sorted")   // expensive: debug and test builds only
    _ = fmt.print(sys.stdout, "ok\n")
    return 0
}
```

<!-- output: 03-functions/audit.out -->
```console
$ w1 run audit.w
trap: assert: input must be sorted
  at audit.w:13:5 in main.main
  condition: is_sorted(xs[..])
[exit status 134]
$ w1 run --release audit.w
ok
```

`xs[..]` is a slice of the whole array (chapter 5).

Contracts, asserts and audits describe the program; they must never
change what it does. So they may only call **pure** functions: functions
that do no I/O, don't allocate and write nothing but their own locals.
You never mark a function pure; the compiler works it out:

<!-- example: 03-functions/impure.w -->
```w
io :: import "std/io"

log :: fn(w: *io.Writer, s: string) -> bool {
    return io.write_str(w, s) == ok
}

main :: fn(sys: *System) -> int {
    assert(log(sys.stdout, "checking\n"))
    return 0
}
```

<!-- output: 03-functions/impure.out -->
```console
$ w1 run impure.w
impure.w:8:12: error[E0602]: a contract or assert can only call pure functions; 'log' is impure
        assert(log(sys.stdout, "checking\n"))
               ^
[exit status 1]
```

Use contracts and asserts for *programmer errors*, conditions that are
false only if the program has a bug. Bad input, a missing file or a full
disk are not bugs; they are errors, and chapter 7 handles them with
values instead.

## Variadic functions and local functions

A last parameter written `xs: ..T` accepts any number of `T` arguments
and receives them as a slice `[]T`. To pass an existing slice on, spread
it with `..s`:

<!-- example: 03-functions/sum.w -->
```w
fmt :: import "std/fmt"

// A variadic parameter receives its arguments as a slice.
sum :: fn(xs: ..int) -> int {
    total := 0
    for x in xs {
        total += x
    }
    return total
}

mean :: fn(xs: ..int) -> int
    requires len(xs) > 0
{
    return sum(..xs) / len(xs)      // ..xs passes a slice on as the arguments
}

main :: fn(sys: *System) -> int {
    scores := [_]int.{ 90, 72, 85 }
    total := sum(..scores[..])
    assert(total == 247, "the scores add up to %", total)

    // A function can be declared inside another one; it can't use the
    // outer function's locals, because W has no closures.
    show :: fn(w: *fmt.Writer, label: string, v: int) {
        _ = fmt.print(w, "%: %\n", label, v)
    }
    show(sys.stdout, "sum()", sum())
    show(sys.stdout, "sum(1, 2, 3)", sum(1, 2, 3))
    show(sys.stdout, "total", total)
    show(sys.stdout, "mean", mean(..scores[..]))
    return 0
}
```

<!-- output: 03-functions/sum.out -->
```console
$ w1 run sum.w
sum(): 0
sum(1, 2, 3): 6
total: 247
mean: 82
```

`show` is declared inside `main`, because only `main` uses it. It can't
refer to `main`'s variables: W has **no closures**, so a function value
is always just the address of code. It never allocates and never keeps
anything alive. When a callback needs context, it gets it as an
argument, as you will see with capabilities in chapter 9.

`show` takes a `*fmt.Writer`, where chapter 1 wrote `*io.Writer`. They
are the same type: `std/fmt` declares `Writer :: io.Writer`, so that a
program that only prints needs only `std/fmt`.

## In short

- Functions return several results and have no overloading or default
  arguments.
- `requires` blames the caller, `ensures` the function; both are
  checked on every call, and at compile time when the arguments are
  known.
- `assert` is always on, `audit` is off with `--release`.
- Contracts call only pure functions, which the compiler recognises.
- There are no closures: a function value is just code.

## Exercises

1. Write `gcd(a, b)` with a `requires` for positive arguments and an
   `ensures` that says the result divides both.
2. Write a variadic `max_of(xs: ..int)` whose `ensures` says that the
   result is an element and no element is larger. (Write the check as a
   pure function and call it from the clause.)

Solutions: [chapter 3](solutions.md#chapter-3).

Next: [4. Structs, enums and unions](04-data.md).
