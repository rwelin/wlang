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

pub Empty    :: error "empty number"
pub BadDigit :: error "not a decimal digit"
pub TooLarge :: error "number too large"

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
        digit := cast(int, cast(u32, c) - '0')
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

- `pub Empty :: error "empty number"` declares a new, distinct error.
  `pub` makes it visible to other modules (chapter 10), so they can test
  for it.
- On failure, `return _, Empty` returns the **placeholder** `_` for the
  other results: they have no meaningful value, and the caller must not
  use them.
- `switch err` dispatches on the code. Checking `err != ok` after a
  call is the common case, and costs one comparison with zero.
- `error_message(e)` is the declared text, `error_name(e)` the full name.

You saw in chapter 1 that a call whose `Error` is dropped is a compile
error. So is a variable holding an `Error` that is never read. You
discard an error only by writing `_ =`, where a reader can see it.

The standard library declares the common conditions once, in
`std/core`, and every module reuses them: `mem.OutOfMemory`,
`fs.NotFound`, `io.Unsupported` and so on. Declare your own error only
for a condition your callers will want to tell apart.

## Saying how it failed: details

An `Error` is only a code. "Not a decimal digit" is a fine thing to
branch on, but a person reading the message wants to know *where*. A
function can attach a **detail** to its errors: a value of a type you
choose, declared by writing the last result as `Error(D)`.

<!-- example: 07-errors/detail.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"

pub Empty    :: error "empty number"
pub BadDigit :: error "not a decimal digit"

// How parse_uint failed: where, and what it found there.
pub Detail :: struct {
    pub offset: int
    pub found:  rune
}

parse_uint :: fn(s: string) -> (int, Error(Detail)) {
    if len(s) == 0 {
        return _, Empty                        // no detail: it is zero
    }
    n := 0
    for c, i in s {
        if c < '0' || c > '9' {
            return _, BadDigit, Detail.{ offset = i, found = c }
        }
        n = n * 10 + cast(int, cast(u32, c) - '0')
    }
    return n, ok
}

// Writes a failure of parse_uint as one line, without a newline.
show :: fn(w: *io.Writer, err: Error, d: Detail) -> Error {
    if err != BadDigit {
        return io.write_str(w, error_message(err))
    }
    return fmt.print(w, "byte %: % ('%')", d.offset, error_message(err), d.found)
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "1234", "", "12x4" }
    for s in inputs {
        n, err, d := parse_uint(s)             // three results: the detail too
        if err != ok {
            _ = fmt.print(sys.stdout, "\"%\": ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "\"%\" is %\n", s, n)
    }
    n, err := parse_uint("77")                 // two results: no detail
    _ = fmt.print(sys.stdout, "% %\n", n, err)
    return 0
}
```

<!-- output: 07-errors/detail.out -->
```console
$ w1 run detail.w
"1234" is 1234
"": empty number
"12x4": byte 2: not a decimal digit ('x')
77 ok
```

- `return _, BadDigit, Detail.{ … }` returns the error together with its
  detail. The detail is evaluated only on this error path.
- The caller chooses whether it wants the detail: `n, err, d :=` binds
  one more result than the function has, `n, err :=` doesn't. When the
  caller doesn't ask for it, the detail isn't even stored. The detail is
  the zero value when the call succeeded, and when the error was
  returned without one (`return _, Empty`).
- By convention, a module with a detail type has a `show` function that
  writes an error with its detail as one line.

So details cost nothing on success, and nothing for callers that
don't want them. That is why every parser and every file operation in
the standard library has one: `fs` functions return
`Error(fs.Detail)`, with the operation and the path, and
`str.from_bytes` the offset of the first invalid byte.

## Guards: the `else` clause

Most calls of a fallible function are followed by the same lines: bind
the error, test it, leave. An **`else` clause** on the statement says
that in one place:

<!-- example: 07-errors/guard.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

pub NoColon :: error "expected hours:minutes"

// The minutes since midnight of a time such as "9:30".
parse_time :: fn(s: string) -> (int, Error(str.Detail)) {
    colon := str.find(s, ":") else { return _, NoColon }
    h := str.parse_int(s[..colon], 10) else err, d { return _, err, d }
    m := str.parse_int(s[colon + 1..], 10) else err, d {
        return _, err, .{ offset = colon + 1 + d.offset }    // an offset in s
    }
    return h * 60 + m, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "9:30", "930", "9:3x", "12:05" }
    for s in inputs {
        t := parse_time(s) else err, d {
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = str.show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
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
930: byte 0: expected hours:minutes
9:3x: byte 3: invalid data
12:05 is minute 725
```

- `h := str.parse_int(…) else err, d { … }` stores the result in `h` if
  the call returns `ok`. Otherwise nothing is stored and the block runs,
  with `err` bound to the error and `d` to the detail. Leave out `d` if
  you don't need the detail, and both names (`else {`) if you don't need
  the error either.
- The block must leave: it ends with `return`, `break`, `continue` or a
  call of `panic`, so `h` always has a value after the statement. It is a
  guard, not a hidden `if`.
- `err` and `d` exist only inside the block. That is why the two clauses
  of `parse_time` can both call them `err`; and a function written with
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
than leave, such as `switch err` over the codes.

## Details in the standard library

You rarely parse numbers by hand: `str.parse_int(s, base)` and
`str.parse_float(s)` do it, and their errors carry a `str.Detail`, the
offset of the problem, which `str.show` prints. Every parser in the
standard library works this way. Here they are together with the
string iterators of chapter 5, in a parser for `name = number` lines:

<!-- example: 07-errors/settings.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

pub NoEquals :: error "expected name = value"

// The detail of parse_settings: the line, and str's detail for a bad number.
pub Detail :: struct {
    pub line:   int
    pub number: str.Detail
}

// The sum of the values of lines "name = number".
parse_settings :: fn(text: string) -> (int, Error(Detail)) {
    total := 0
    n := 0
    lines := str.lines(text)
    while line := str.lines_next(&lines) {
        n += 1
        if str.trim(line) == "" { continue }
        _, value, found := str.cut(line, "=")
        if !found {
            return _, NoEquals, .{ line = n }
        }
        v := str.parse_int(str.trim(value), 10) else err, d {
            return _, err, .{ line = n, number = d }
        }
        total += v
    }
    return total, ok
}

show :: fn(w: *io.Writer, err: Error, d: Detail) -> Error {
    e := fmt.print(w, "line %: ", d.line)
    if e != ok { return e }
    if err == NoEquals { return io.write_str(w, error_message(err)) }
    return str.show(w, err, d.number)
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "width = 80\nheight = 24\n", "width = 80\n\nheight: 24\n", "width = 8O\n" }
    for text in inputs {
        total := parse_settings(text) else err, d {
            _ = show(sys.stdout, err, d)
            _ = io.write_str(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "total %\n", total)
    }
    return 0
}
```

<!-- output: 07-errors/settings.out -->
```console
$ w1 run settings.w
total 104
line 3: expected name = value
line 1: byte 1: invalid data
```

`parse_settings` adds what it knows, the line number, to the detail it
got from `str.parse_int`: the offset within the value. That is the
pattern of the next section.

## Layers

A function that calls fallible functions usually passes their errors
up. The idiom is to pass the **code** up unchanged, so that callers
higher up can still test for `BadDigit`, and to **wrap** the detail in
one of your own, which records which step failed:

<!-- example: 07-errors/layers.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

pub Empty     :: error "empty number"
pub BadDigit  :: error "not a decimal digit"
pub NoComma   :: error "expected x,y"

pub NumberDetail :: struct { pub offset: int }

parse_uint :: fn(s: string) -> (int, Error(NumberDetail)) {
    if len(s) == 0 { return _, Empty }
    n := 0
    for c, i in s {
        if c < '0' || c > '9' { return _, BadDigit, .{ offset = i } }
        n = n * 10 + cast(int, cast(u32, c) - '0')
    }
    return n, ok
}

Point :: struct { x: int; y: int }

// The detail of parse_point: which part failed, with that part's detail.
pub PointDetail :: union {
    no_comma
    x: NumberDetail
    y: NumberDetail
}

parse_point :: fn(s: string) -> (Point, Error(PointDetail)) {
    comma := str.find(s, ",") else { return _, NoComma, .no_comma }
    x := parse_uint(s[..comma]) else err, d { return _, err, .x(d) }    // the same code, a wrapped detail
    y := parse_uint(s[comma + 1..]) else err, d { return _, err, .y(d) }
    return .{ x = x, y = y }, ok
}

show :: fn(w: *io.Writer, err: Error, d: PointDetail) -> Error {
    switch d {
    case .no_comma: return io.write_str(w, error_message(err))
    case .x(n): return show_part(w, "x", err, n)
    case .y(n): return show_part(w, "y", err, n)
    }
}

show_part :: fn(w: *io.Writer, part: string, err: Error, d: NumberDetail) -> Error {
    if err == BadDigit {
        return fmt.print(w, "%, byte %: %", part, d.offset, error_message(err))
    }
    return fmt.print(w, "%: %", part, error_message(err))
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "3,4", "34", "3,", "3,4x", "a,4" }
    for s in inputs {
        p, err, d := parse_point(s)
        switch err {
        case ok:
            _ = fmt.print(sys.stdout, "%: (%, %)\n", s, p.x, p.y)
        case BadDigit:                              // callers can still switch on the code
            _ = fmt.print(sys.stdout, "%: a typo? ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
        else:
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
        }
    }
    return 0
}
```

<!-- output: 07-errors/layers.out -->
```console
$ w1 run layers.w
3,4: (3, 4)
34: expected x,y
3,: y: empty number
3,4x: a typo? y, byte 1: not a decimal digit
a,4: a typo? x, byte 0: not a decimal digit
```

`PointDetail` is a union with one variant per step of `parse_point`, and
`show` delegates to the inner detail. `main` handles `BadDigit` itself
and can still print the whole story.

When a function's result types are exactly those of the call, it can
**forward** it: `return f(…)` passes on the results, error and detail
included. To keep details from being lost by accident, that is only
allowed when the detail types agree:

<!-- example: 07-errors/forward.w -->
```w
pub BadDigit :: error "not a decimal digit"
pub Detail   :: struct { pub offset: int }
pub TooShort :: error "too short"
pub LengthDetail :: struct { pub need: int }

check_digits :: fn(s: string) -> Error(Detail) {
    for c, i in s {
        if c < '0' || c > '9' { return BadDigit, .{ offset = i } }
    }
    return ok
}

check_length :: fn(s: string, n: int) -> Error(LengthDetail) {
    if len(s) < n { return TooShort, .{ need = n } }
    return ok
}

// Forwarding a call: the detail types are the same, so the detail goes along.
check_pin :: fn(s: string) -> Error(Detail) {
    return check_digits(s)
}

// Here they differ, and forwarding would lose check_length's detail.
check_code :: fn(s: string) -> Error(Detail) {
    return check_length(s, 6)
}
```

<!-- output: 07-errors/forward.out -->
```console
$ w1 check --lib forward.w
forward.w:25:12: error[E0512]: the call's detail type main.LengthDetail differs from the function's detail type main.Detail
        return check_length(s, 6)
               ^
[exit status 1]
```

(`--lib` checks a file that has no `main`.) Forwarding between a plain
`Error` and an `Error(D)` is allowed, because there is no detail to lose
on one side. To drop a detail on purpose, write
`err := check_length(s, 6)` and `return err`, or
`check_length(s, 6) else err { return err }`.

## Why not exceptions?

Every way out of a W function is a `return` or a trap. Reading a
function, you see every place where it can fail and what it does about
it; reading its signature, you see whether it can fail at all. The
cost is a written `else err { return _, err }` at each call. W accepts
it, because explicit failure handling is the part of a program you most
need to see.

Next: [9. Capabilities](09-capabilities.md).
