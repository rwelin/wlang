# 8. Error details

An `Error` is only a code. "Not a decimal digit" is a fine thing to
branch on, but a person reading the message wants to know *where*. This
chapter shows how a function says more about a failure without making
success any slower, and how that information travels through the
layers of a program.

## Saying how it failed

A function can attach a **detail** to its errors: a value of a type you
choose, declared by writing the last result as `Error(D)`.

An `Error` is only a code. "Not a decimal digit" is a fine thing to
branch on, but a person reading the message wants to know *where*. A
function can attach a **detail** to its errors: a value of a type you
choose, declared by writing the last result as `Error(D)`.

<!-- example: 08-details/detail.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"

Empty    :: error "empty number"
BadDigit :: error "not a decimal digit"

// How parse_uint failed: where, and what it found there.
Detail :: struct {
    offset: int
    found:  rune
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
        n = n * 10 + cast(int, c) - '0'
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

<!-- output: 08-details/detail.out -->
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
  writes an error with its detail as one line. The section "Showing any
  detail" below lets one function, `errors.show`, find it.

So details cost nothing on success, and nothing for callers that
don't want them. That is why every parser and every file operation in
the standard library has one: `fs` functions return
`Error(fs.Detail)`, with the operation and the path, and
`str.from_bytes` the offset of the first invalid byte.

## Details and the `else` clause

The `else` clause of chapter 7 takes a second name for the detail. Here
is `parse_time` again, now with a detail: `str.parse_int` reports the
offset of the problem in a `str.Detail`, and `str.show` prints it.

<!-- example: 08-details/time.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

NoColon :: error "expected hours:minutes"

// The minutes since midnight of a time such as "9:30".
parse_time :: fn(s: string) -> (int, Error(str.Detail)) {
    colon := str.find(s, ":") else { return _, NoColon }
    h := str.parse_int(s[..colon], 10) else return    // error and detail unchanged
    m := str.parse_int(s[colon + 1..], 10) else err, d {
        return _, err, .{ offset = colon + 1 + d.offset, expected = d.expected }    // an offset in s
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

<!-- output: 08-details/time.out -->
```console
$ w1 run time.w
9:30 is minute 570
930: byte 0: expected hours:minutes
9:3x: byte 3: expected a digit or the end
12:05 is minute 725
```

- `else err, d { … }` binds the detail too; with one name, the detail
  isn't even received.
- `else return` passes both on unchanged: with a detail it is short for
  `else err, d { return _, err, d }`. That needs the two detail types
  to be the same (or one side to have none), as here. The clause for
  the minutes changes the detail instead: `str.parse_int` saw only the part
  after the colon, so its offset is one in that part, and `parse_time`
  turns it into an offset in `s`. It keeps `expected`, the text that says what
  the input needed there: `str.show` prints it instead of the error's
  message when it is set.
- `parse_time`'s own error, `NoColon`, is returned without a detail, so
  its offset is the zero value, 0, and its `expected` is `""`.

## Details in the standard library

You rarely parse numbers by hand: `str.parse_int(s, base)` and
`str.parse_float(s)` do it, and every parser in the standard library
reports its errors with a `str.Detail` as they do. Here `parse_int` is
used together with the string iterators of chapter 5, in a parser for
`name = number` lines:

<!-- example: 08-details/settings.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

NoEquals :: error "expected name = value"

// The detail of parse_settings: the line, and for a bad number str's
// detail, with the offset in the line.
Detail :: struct {
    line:   int
    number: str.Detail
}

// The sum of the values of lines "name = number".
parse_settings :: fn(text: string) -> (int, Error(Detail)) {
    total := 0
    n := 0
    lines := str.lines(text)
    while line := str.lines_next(&lines) {
        n += 1
        if str.trim(line) == "" { continue }
        eq := str.find(line, "=") else { return _, NoEquals, .{ line = n } }
        value := str.trim(line[eq + 1..])
        start := eq + 1 + unwrap(str.find(line[eq + 1..], value))   // value's offset in line
        v := str.parse_int(value, 10) else err, d {
            // str's detail has the offset in value: make it one in line
            return _, err, .{ line = n, number = .{ offset = start + d.offset, expected = d.expected } }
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

<!-- output: 08-details/settings.out -->
```console
$ w1 run settings.w
total 104
line 3: expected name = value
line 1: byte 9: expected a digit or the end
```

`parse_settings` adds what it knows to the detail it got from
`str.parse_int`: the line number, and the position of the value in the
line, so the offset it reports is one in the line, where a reader will
look (`8O` starts at byte 8 of `width = 8O`). That is the pattern of
the next section.

## Layers

A function that calls fallible functions usually passes their errors
up. The idiom is to pass the **code** up unchanged, so that callers
higher up can still test for `BadDigit`, and to **wrap** the detail in
one of your own, which records which step failed:

<!-- example: 08-details/layers.w -->
```w
fmt :: import "std/fmt"
io  :: import "std/io"
str :: import "std/str"

Empty     :: error "empty number"
BadDigit  :: error "not a decimal digit"
NoComma   :: error "expected x,y"

NumberDetail :: struct { offset: int }

parse_uint :: fn(s: string) -> (int, Error(NumberDetail)) {
    if len(s) == 0 { return _, Empty }
    n := 0
    for c, i in s {
        if c < '0' || c > '9' { return _, BadDigit, .{ offset = i } }
        n = n * 10 + cast(int, c) - '0'
    }
    return n, ok
}

Point :: struct { x: int; y: int }

// The detail of parse_point: which part failed, with that part's detail.
PointDetail :: union {
    no_comma
    x: NumberDetail
    y: NumberDetail
}

parse_point :: fn(s: string) -> (Point, Error(PointDetail)) {
    comma := str.find(s, ",") else { return _, NoComma, .no_comma }
    x := parse_uint(s[..comma]) else return .x    // the same code, the detail wrapped: .x(d)
    y := parse_uint(s[comma + 1..]) else return .y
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

<!-- output: 08-details/layers.out -->
```console
$ w1 run layers.w
3,4: (3, 4)
34: expected x,y
3,: y: empty number
3,4x: a typo? y, byte 1: not a decimal digit
a,4: a typo? x, byte 0: not a decimal digit
```

`PointDetail` is a union with one variant per step of `parse_point`, and
`show` delegates to the inner detail. `else return .x` passes the error
up and wraps the detail in the variant `x`; written out, it is

```
x := parse_uint(s[..comma]) else return .x
x := parse_uint(s[..comma]) else err, d { return _, err, .x(d) }    // the same
```

Despite the look, `else return .x` does not return `.x` as the error:
the error is always the call's, and `.x` names only the variant of the
detail. The variant's payload must be the call's detail type. For a call
without a detail, the variant may have no payload: `else return
.no_comma` on such a call returns its error with the detail `.no_comma`. `main` handles `BadDigit` itself
and can still print the whole story. The code and the detail travel up
on two different tracks:

```
    parse_uint("4x")      returns  BadDigit, NumberDetail{ offset = 1 }
         |                             |          |
         |                          the code   the detail, wrapped:
         v                          unchanged        v
    parse_point("3,4x")   returns  BadDigit, PointDetail.y(NumberDetail{ offset = 1 })
         |                             |          |
         v                             v          v
    main                  switch err { case BadDigit: … }   show(w, err, d)
                                                  "y, byte 1: not a decimal digit"
```


When a function's result types are exactly those of the call, it can
**forward** it: `return f(…)` passes on the results, error and detail
included. To keep details from being lost by accident, that is only
allowed when the detail types agree:

<!-- example: 08-details/forward.w -->
```w
BadDigit :: error "not a decimal digit"
Detail   :: struct { offset: int }
TooShort :: error "too short"
LengthDetail :: struct { need: int }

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

<!-- output: 08-details/forward.out -->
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
`check_length(s, 6) else err { return err }`. `else return` follows the
same rule as `return f()`: `check_length(s, 6) else return` in
`check_code` is the same error.

## Showing any detail, and causes

Every module's `show` has a different name and detail type, so code that
handles errors of many kinds (`main`, a test helper, a logger) would
need to know them all. `std/errors` has one function for every detail
type, `errors.show(w, err, d)`. A detail type names its formatter with a
**tag** on its declaration, `#tag errors.shown_by(LineDetail,
show_line)` (tags are chapter 13's; this one may mention the type it is
on), and `errors.show` calls it. A detail without one is shown as the
error's message and its `pub` fields. Every detail type of the standard
library is tagged, so `errors.show` of an `fs.Detail` writes what
`fs.show` writes.

Passing the code up (the previous section) is the first choice. When a
layer really means a new error, "cannot read the configuration" rather
than "not found", it returns its own code and keeps the one it handled
as a **cause**: a field of type `errors.Cause(D)`, which holds the old
error and its detail. `errors.show` writes one line per level, and
`errors.is` and `errors.find` look through the causes:

<!-- example: 08-details/causes.w -->
```w
errors :: import "std/errors"
fmt    :: import "std/fmt"
fs     :: import "std/fs"
io     :: import "std/io"
str    :: import "std/str"

NoPort :: error "no port setting"
ConfigUnreadable :: error "cannot read the configuration"

// The detail of find_port: the line, shown by show_line.
#tag errors.shown_by(LineDetail, show_line)
LineDetail :: struct { pub line: int }

show_line :: fn(w: *io.Writer, err: Error, d: LineDetail) -> Error {
    return fmt.print(w, "line %: %", d.line, error_message(err))
}

find_port :: fn(text: string) -> (int, Error(LineDetail)) {
    n := 0
    lines := str.lines(text)
    while line := str.lines_next(&lines) {
        n += 1
        if str.starts_with(line, "port=") {
            port := str.parse_int(line[5..], 10) else err { return _, err, .{ line = n } }
            return port, ok
        }
    }
    return _, NoPort, .{ line = n }
}

// The detail of load: the path, and the error load handled.
LoadDetail :: struct {
    pub path:  string
    pub cause: errors.Cause(fs.Detail)
}

load :: fn(f: *fs.Fs, a: *Allocator, path: string) -> (string, Error(LoadDetail)) {
    text := fs.read_text(f, a, path) else err, d {
        return _, ConfigUnreadable, .{ path = path, cause = .{ err = err, d = d } }
    }
    return text, ok
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    _, err, d := find_port("host=a\nname=b\n")
    _ = errors.show(w, err, d)                  // the tag names show_line
    _ = io.write_str(w, "\n")

    _, err2, d2 := load(sys.fs, sys.alloc, "missing.ini")
    _ = errors.show(w, err2, d2)                // the message, the fields, then the cause
    _ = io.write_str(w, "\n")
    if errors.is(err2, d2, fs.NotFound) {
        _ = io.write_str(w, "no file: using the defaults\n")
    }
    if fd := errors.find(d2, fs.Detail) {
        _ = fmt.print(w, "the path that failed: %\n", fd.path)
    }
    return 0
}
```

<!-- output: 08-details/causes.out -->
```console
$ w1 run causes.w
line 2: no port setting
cannot read the configuration .{path = "missing.ini"}
  caused by: open missing.ini: not found
no file: using the defaults
the path that failed: missing.ini
```

- The cause is a value inside the detail, so nothing is allocated, and
  its depth is fixed by the types: `LoadDetail` holds an `fs.Detail`,
  which holds no cause.
- `errors.is(err, d, code)` is true when `err` or one of the causes is
  `code`; `errors.find(d, T)` returns the first value of type `T` in
  `d` or its causes. `errors.depth` and `errors.show_level` give the
  levels one by one, for structured logs.
- Each level shows only itself: `show_line` knows nothing about causes,
  and `errors.show` adds the `caused by:` lines.
- A detail holds at most one cause per level. For several errors at once
  (every bad field of a form), collect them in an `errors.List(D)` over
  a buffer of yours: `errors.add` records one, `errors.first` gives the
  code to return, and `errors.show_list` writes them all.
- `log.failed(&lg, .err, err, d, "loading %", path)` writes the same
  lines to a log (`std/log`). Log an error once, where it is handled.

## Where it failed: the trace

A detail says what went wrong; the **trace** says which `return`s the
error went through. Every thread keeps the path of the error it is
handling, and `errors.write_trace(w)` writes it, newest first, where you
handle the error:

<!-- example: 08-details/trace.w -->
```w
errors :: import "std/errors"
io     :: import "std/io"

NoSetting  :: error "no such setting"
Unreadable :: error "cannot read the settings"

find :: fn(settings: []string, key: string) -> (int, Error) {
    for i in 0..len(settings) {
        if settings[i] == key { return i, ok }
    }
    return _, NoSetting
}

port :: fn(settings: []string) -> (int, Error) {
    return find(settings, "port")
}

load :: fn(settings: []string) -> (int, Error) {
    i := port(settings) else return
    return i, ok
}

// a fallback that fails too: a new error while the first is handled
load_or_default :: fn(settings: []string, defaults: []string) -> (int, Error) {
    i := load(settings) else {
        j := port(defaults) else { return _, Unreadable }
        return j, ok
    }
    return i, ok
}

main :: fn(sys: *System) -> int {
    settings := [2]string.{ "host", "name" }
    _, err := load(settings[..])
    if err != ok {
        _ = io.write_str(sys.stdout, "load failed:\n")
        _ = errors.write_trace(sys.stdout)      // the error being handled
    }
    _ = load_or_default(settings[..], settings[..]) else {
        _ = io.write_str(sys.stdout, "load_or_default failed:\n")
        _ = errors.write_trace(sys.stdout)
        return 1
    }
    return 0
}
```

<!-- output: 08-details/trace.out -->
```console
$ w1 run trace.w
load failed:
    main.load  trace.w:19:30  main.NoSetting
    main.port  trace.w:15:5
    main.find  trace.w:11:5  (origin)
load_or_default failed:
    main.load_or_default  trace.w:26:36  main.Unreadable
    while handling:
    main.port  trace.w:15:5  main.NoSetting
    main.find  trace.w:11:5
    while handling:
    main.load  trace.w:19:30
    main.port  trace.w:15:5
    main.find  trace.w:11:5  (origin)
[exit status 1]
```

- Each line is a `return` the error passed through: the function, the
  place and, when it changes, the code. The last is the `origin`, where
  the error was created, here in `find`. An error of the runtime, such
  as a file that `fs.open` cannot find, begins at the capability member
  that failed: `std/core.Fs.open`.
- `else return`, `return f()` and `if err != ok { return _, err }` right
  after the call keep the path. An error that waited in a variable while
  other calls ran, or was stored somewhere, starts a new trace where it
  is returned: test an error in one place, as soon as you get it.
- A handler that returns a new error (here `Unreadable`) adds a line
  `while handling:` and the trace of the error it was handling. So the
  trace of `load_or_default` holds both failures.
- A handled error that is not returned (the handler continues, or
  returns `ok`) never shows up in a later trace.
- `errors.trace(buf)` gives the same entries as values, for structured
  logs; `log.trace(&lg, .debug)` writes them to a log after
  `log.failed`.
- A trap while an error is handled ends its report with that error's
  trace. A handler whose block calls nothing, not even `panic`, holds
  no record: an `assert`, an index or an `unwrap` that fails in
  `if err != ok { assert(…) }` shows no trace.
- Only the 32 newest entries are kept; `write_trace` then ends with
  `… earlier entries lost`. The trace costs nothing while no error
  occurs, and `--error-trace=off` turns it off.

## In short

- `Error(D)` adds a detail of type `D` to a function's errors; it
  costs nothing on success.
- The caller asks for it with one more name: `n, err, d := f()` or
  `else err, d`.
- Pass the code up unchanged and wrap the detail in one of your own,
  often a union with a variant per step: `else return .step`.
- `return f()` forwards results only when the detail types agree.
- `errors.show(w, err, d)` shows any detail, through the formatter its
  type's tag names; a new error keeps the old one as an
  `errors.Cause(D)` field, which `errors.is` and `errors.find` see.
- `errors.write_trace(w)` writes the path of the error being handled:
  each `return` it went through, back to where it was created.

## Exercises

1. Write `parse_small(s: string, max: int)` that fails with
   `BadDigit` (detail: the offset) or `TooLarge` (detail: `max`), and a
   `show` for both.
2. In `layers.w`, what would a caller lose if `parse_point` returned a
   plain `Error`?

Solutions: [chapter 8](solutions.md#chapter-8).

Next: [9. Capabilities](09-capabilities.md).
