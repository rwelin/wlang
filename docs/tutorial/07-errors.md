# 7. Errors

Chapter 3 drew a line: a condition that is false only when the program
has a bug is a contract or an assert, and it traps. Everything else that
can go wrong, such as bad input, a missing file or a full disk, is an
**error**, and W handles errors as ordinary values. There are no
exceptions, no unwinding and no hidden control flow: a function that
can fail says so in its signature, and its caller decides what to do.

## `Error` values

`Error` is a built-in 32-bit type. `ok` (zero) means success; every
other value is an error declared with `error "message"` at module scope.
A fallible function returns an `Error` as its last result:

<!-- example: 07-errors/number.w -->
```w
fmt :: import "std/fmt"

Empty    :: error "empty number"
BadDigit :: error "not a decimal digit"
TooLarge :: error "number too large"

// The value of a decimal number such as "1234".
parse_uint :: fn(s: string) -> (int, Error) {
    if len(s) == 0 {
        return _, Empty
    }
    n := 0
    for c in s {
        if c < '0' || c > '9' {
            return _, BadDigit
        }
        digit := cast(int, c) - '0'
        m, fits := mul_checked(n, 10)
        sum, fits2 := add_checked(m, digit)
        if !fits || !fits2 {
            return _, TooLarge
        }
        n = sum
    }
    return n, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "1234", "", "12x4", "99999999999999999999" }
    for s in inputs {
        n, err := parse_uint(s)
        switch err {
        case ok:
            _ = fmt.print(sys.stdout, "\"%\" is %\n", s, n)
        case Empty:
            _ = fmt.print(sys.stdout, "skipping an empty input\n")
        else:
            _ = fmt.print(sys.stdout, "\"%\": % (%)\n", s, error_message(err), error_name(err))
        }
    }
    return 0
}
```

<!-- output: 07-errors/number.out -->
```console
$ w1 run number.w
"1234" is 1234
skipping an empty input
"12x4": not a decimal digit (main.BadDigit)
"99999999999999999999": number too large (main.TooLarge)
```

- `Empty :: error "empty number"` declares a new, distinct error. In a
  module that others import, you would write `pub Empty :: …`, so that
  they can test for it (chapter 10).
- On failure, `return _, Empty` returns the **placeholder** `_` for the
  other results: they have no meaningful value, and the caller must not
  use them.
- `switch err` dispatches on the code. Checking `err != ok` after a
  call is the common case, and costs one comparison with zero.
- `error_message(e)` is the declared text, `error_name(e)` the full name.

You saw in chapter 1 that a call whose `Error` is dropped is a compile
error. So is a variable holding an `Error` that is never read:

<!-- example: 07-errors/unread.w -->
```w
str :: import "std/str"

main :: fn(sys: *System) -> int {
    n, err := str.parse_int("42", 10)
    return n
}
```

<!-- output: 07-errors/unread.out -->
```console
$ w1 run unread.w
unread.w:4:8: error[E0502]: the Error variable 'err' is never read
        n, err := str.parse_int("42", 10)
           ^
[exit status 1]
```

You discard an error only by writing `_ =` (or `_` in a declaration,
`n, _ := …`), where a reader can see it.

The standard library declares the common conditions once, in
`std/core`, and every module reuses them. `mem.OutOfMemory`,
`testing.OutOfMemory` and `core.OutOfMemory` are three names of the
same error, as are `fs.NotFound` and `core.NotFound`: a module
re-exports the errors its functions return, so you can compare with
the one of the module you call. Declare your own error only for a
condition your callers will want to tell apart.

Compared with other languages: an `Error` is like Go's `error`, but it
is a plain number, so returning one never allocates; and it is like a
Zig error, but there are no inferred error sets: every function returns
the one type `Error`. Like Zig, W keeps an error-return trace of the
`return`s an error passed through; chapter 8 shows it, and how an error
can also say more about what went wrong.

## Guards: the `else` clause

Most calls of a fallible function are followed by the same lines: bind
the error, test it, leave. An **`else` clause** on the statement says
that in one place:

<!-- example: 07-errors/guard.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

NoColon    :: error "expected hours:minutes"
OutOfRange :: error "no such time of day"

// The minutes since midnight of a time such as "9:30".
parse_time :: fn(s: string) -> (int, Error) {
    colon := str.find(s, ":") else { return _, NoColon }
    h := str.parse_int(s[..colon], 10) else err { return _, err }
    m := str.parse_int(s[colon + 1..], 10) else err { return _, err }
    if h < 0 || h > 23 || m < 0 || m > 59 {
        return _, OutOfRange
    }
    return h * 60 + m, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "9:30", "930", "9:3x", "25:00", "12:05" }
    for s in inputs {
        t := parse_time(s) else err {
            _ = fmt.print(sys.stdout, "%: %\n", s, error_message(err))
            continue
        }
        _ = fmt.print(sys.stdout, "% is minute %\n", s, t)
    }
    return 0
}
```

<!-- output: 07-errors/guard.out -->
```console
$ w1 run guard.w
9:30 is minute 570
930: expected hours:minutes
9:3x: invalid data
25:00: no such time of day
12:05 is minute 725
```

- `h := str.parse_int(…) else err { … }` stores the result in `h` if
  the call returns `ok`. Otherwise nothing is stored and the block runs,
  with `err` bound to the error. Leave out the name (`else {`) if you
  don't need the error.
- The block must leave: it ends with `return`, `break`, `continue` or a
  call of `panic`, so `h` always has a value after the statement. It is a
  guard, not a hidden `if`.
- `err` exists only inside the block. That is why the two clauses of
  `parse_time` can both call it `err`; and a function written with
  `else` clauses never has an `err` variable at function scope.
- The same clause works on an optional: `colon := str.find(s, ":") else
  { … }` stores the value, or runs the block on `none`. There is no
  error to bind there.
- It also works on `=` (`x = f() else …` leaves `x` unchanged on
  failure) and on a call statement whose only result is an `Error`
  (`check(x) else err { return err }`).

Every exit is still a written `return`, `break` or `continue` at the
call: the clause only moves the test next to it. Use the long form,
`v, err := f()` and `if err != ok`, when you want to do something else
than leave, such as `switch err` over the codes, as `number.w` does.

## Passing an error up: `else return`

The two `parse_int` clauses of `parse_time` do what most clauses do:
they hand the error to the caller. That case has a form of its own:

```w
    h := str.parse_int(s[..colon], 10) else return
    m := str.parse_int(s[colon + 1..], 10) else return
```

Each line means exactly the block it replaces:

```
h := str.parse_int(s[..colon], 10) else return
h := str.parse_int(s[..colon], 10) else err { return _, err }     // the same
```

- `else return` returns the call's error, with `_` for every other
  result of the function. It works wherever the block form does: on
  `:=`, on `=` and on a call statement (`check(x) else return`).
- It is still a `return` you can see at the call; only the error is
  implied, never the place where the function leaves.
- The function must be able to return an error, so its last result must
  be `Error`. `main` returns an `int`, and a test returns nothing, so
  there `else return` is an error:

<!-- example: 07-errors/forward_main.w -->
```w
str :: import "std/str"

main :: fn(sys: *System) -> int {
    n := str.parse_int("42", 10) else return
    return n
}
```

<!-- output: 07-errors/forward_main.out -->
```console
$ w1 run forward_main.w
forward_main.w:4:39: error[E0613]: 'else return' returns '_' for the other results: it needs a function whose last result is Error
        n := str.parse_int("42", 10) else return
                                          ^
[exit status 1]
```

Chapter 8 adds details to errors; `else return` passes them along too.

## Why not exceptions?

Every way out of a W function is a `return` or a trap. Reading a
function, you see every place where it can fail and what it does about
it; reading its signature, you see whether it can fail at all. The
cost is a written clause at each call that can fail: `else return`
where the error only goes up, a block where you handle it. Nothing
propagates by itself, as an exception would, and no `?` or `try` hides
an exit inside an expression: `else return` is a statement, and each
exit is a `return` at the call. W accepts that cost, because explicit
failure handling is the part of a program you most need to see.

The two kinds of failure stay apart: an error is a value that the
caller handles, and a trap (chapter 3) is a bug that ends the program.
There is no way to catch a trap, so no code ever runs on the state a
bug left behind.

## In short

- A fallible function returns an `Error` last; `ok` is success.
- `_` stands for results that have no value on failure, and `_ =`
  discards an error visibly.
- `x := f() else err { … }` stores on success and runs a block that
  must leave on failure; it works on optionals too.
- `x := f() else return` passes the error up: it is short for
  `else err { return _, err }`, and only allowed in a function whose
  last result is `Error`.
- Errors are values and traps are bugs: there are no exceptions, and a
  trap can't be caught.

## Exercises

1. Write `parse_bool(s: string) -> (bool, Error)` with an error of your
   own, and a `main` that uses it with an `else` clause.
2. Write `sum(xs: []string) -> (int, Error)` that parses each string
   with `str.parse_int` and stops at the first error.

Solutions: [chapter 7](solutions.md#chapter-7).

Next: [8. Error details](08-details.md).
