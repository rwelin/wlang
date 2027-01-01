# std/fmt

Formatted output (spec §18.4). In a format string, each "%"
is replaced by the next argument, written as `write_any` writes it, and
"%%" is a literal "%". The number of arguments is checked at compile
time for a literal format; their types are not (std.fmt.write_any).

Width, base and precision are not part of the format: an argument
wrapped by `hex`, `pad`, `fixed`, `quoted`, `hex_bytes` or `custom` is
written as the wrapper says, `fmt.print(w, "% %", fmt.pad(6, n),
fmt.fixed(t, 3))`. `sprint` returns the text as a new string.

An `Out` keeps the first error of its writer, so a program that prints
many lines checks once: `o := fmt.out(sys.stdout)`, `fmt.put(&o, …)` for
each, then `fmt.out_error(&o)`.

`print` and `write_any` are the program of conformance test 22-examples/
run_22_9.w, extended to every integer width, f32 and the wrappers.

```w
err := fmt.print(sys.stdout, "% + % = %, 100%%\n", 1, 2.5, 1 + 2.5)
assert(err == ok)
```

Declarations: [`Writer`](#writer) · [`placeholders`](#placeholders) · [`print`](#print) · [`write_any`](#write_any) · [`append`](#append) · [`write_int`](#write_int) · [`write_uint`](#write_uint) · [`write_float`](#write_float) · [`write_rune`](#write_rune) · [`Out`](#out) · [`out`](#out-1) · [`put`](#put) · [`out_error`](#out_error) · [`out_writer`](#out_writer) · [`Wrapped`](#wrapped) · [`hex`](#hex) · [`hex_width`](#hex_width) · [`hex_bytes`](#hex_bytes) · [`pad`](#pad) · [`fixed`](#fixed) · [`quoted`](#quoted) · [`custom`](#custom) · [`sprint`](#sprint)

## `Writer`

```w
pub Writer :: io.Writer
```

A sink of bytes (`core.Writer`).

## `placeholders`

```w
pub placeholders :: fn(format: string) -> int
```

Returns the number of "%" placeholders in format ("%%" is not one).

Pure.

## `print`

```w
pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
```

Writes format to w with each placeholder replaced by the next argument.

Errors: the writer's.

## `write_any`

```w
pub write_any :: fn(w: *Writer, a: any) -> Error
```

Writes one value to w as `print` formats it, by the rule that
`assert` and `panic` messages use too: integers in decimal, floats as `write_float` (an f32 at its own precision), strings
verbatim, runes as UTF-8, `true` or `false`, an `Error` as its name, an
enum as its member name, an optional as `none` or its value, arrays and
slices as `[1, 2]`, structs as `.{x = 1, y = 2}`, unions as `.v(1)`
(inside these, strings and runes quoted and enums as `.name`), and
pointers, `any` and function values as "<" type name ">"; the wrappers
of this module as their functions say.

Errors: the writer's.

## `append`

```w
pub append :: fn(b: *str.Builder, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
```

Appends format with its placeholders replaced, as `print` writes it, to
the builder b.

Errors: `OutOfMemory`.

Example:

```w
b := str.builder(sys.alloc)
err := fmt.append(&b, "%: % %", "point", 3, true)
assert(err == ok)
s := str.finish(&b)
defer str.free(sys.alloc, s)
assert(s == "point: 3 true")
```

## `write_int`

```w
pub write_int :: fn(w: *Writer, x: i64) -> Error
```

Writes x in decimal to w.

Errors: the writer's.

## `write_uint`

```w
pub write_uint :: fn(w: *Writer, x: u64) -> Error
```

Writes x in decimal to w.

Errors: the writer's.

## `write_float`

```w
pub write_float :: fn(w: *Writer, x: f64) -> Error
```

Writes x to w in the shortest decimal form that reads back as x: "1.5",
"100.0", "1.0e+20", "nan", "inf", "-inf" (spec trap.format.float).

Errors: the writer's.

## `write_rune`

```w
pub write_rune :: fn(w: *Writer, r: rune) -> Error
```

Writes the UTF-8 encoding of r to w.

Errors: the writer's.

## `Out`

```w
pub Out :: struct { … }
```

An output that keeps the first error of its writer: `put` writes until
a write fails and does nothing afterwards, and `out_error` returns that
error, so a program checks it once, where it decides its exit status.

## `out`

```w
pub out :: fn(w: *Writer) -> Out
```

Returns an output that writes to w.

w must outlive it.

Example:

```w
// many lines, one check at the end
o := fmt.out(sys.stdout)
for i in 0..3 { fmt.put(&o, "line %\n", i) }
assert(fmt.out_error(&o) == ok)
```

## `put`

```w
pub put :: fn(o: *Out, format: string, args: ..any)
    requires placeholders(format) == len(args)
```

Writes format with its placeholders replaced, as `print` writes it, to
o's writer; nothing if an earlier write of o failed.

## `out_error`

```w
pub out_error :: fn(o: *Out) -> Error
```

Returns the first error of o's writer; `ok` if every write succeeded.

Pure.

## `out_writer`

```w
pub out_writer :: fn(o: *Out) -> Writer
```

Returns a Writer that writes to o as `put` does: nothing after the
first error, which it keeps in o and returns from every later call.

o must outlive it.

## `Wrapped`

```w
pub Wrapped :: struct { … }
```

A value that `print` writes with the writing function its wrapper
function chose (`hex`, `hex_width`, `hex_bytes`, `pad`, `fixed`,
`quoted`, `custom`): `write_any` calls p.write(w, p). A program's code
for a wrapper is reachable only if it calls the wrapper's function.

## `hex`

```w
pub hex :: fn(x: $T) -> Wrapped
```

Returns x as a wrapper that `print` writes in lowercase hexadecimal,
without a prefix and with "-" before a negative value: "ff", "-1a".

x may have any integer type. Cost: instantiates one small function per
type. Pure.

Example:

```w
s, err := fmt.sprint(sys.alloc, "% % %", fmt.hex(255), fmt.hex_width(10, 4), fmt.hex(-1))
assert(err == ok)
defer str.free(sys.alloc, s)
assert(s == "ff 000a -1")
```

## `hex_width`

```w
pub hex_width :: fn(x: $T, digits: int) -> Wrapped
    requires digits >= 1 && digits <= 16
```

Returns x as a wrapper that `print` writes as `hex` does, with zeros in
front to at least digits digits: hex_width(10, 4) prints "000a".

x may have any integer type. Cost: instantiates one small function per
type. Pure.

## `hex_bytes`

```w
pub hex_bytes :: fn(b: []u8) -> Wrapped
```

Returns a wrapper that `print` writes as the bytes of b, two lowercase
hexadecimal digits each and nothing between them: "00ff10".

The wrapper is a view into b. Pure.

## `pad`

```w
pub pad :: fn(width: int, v: ..any) -> Wrapped
    requires len(v) == 1
```

Returns a wrapper that `print` writes as it writes v, with spaces to a
width of at least |width| code points: in front of it (aligned right)
if width > 0, after it (aligned left) if width < 0.

v is the one value after width; it may be another wrapper:
pad(8, hex(x)). The wrapper refers to the caller's copy of v (spec
fn.variadic.any), so it is used in the statement that makes it.

Example:

```w
s, err := fmt.sprint(sys.alloc, "[%][%]", fmt.pad(5, 42), fmt.pad(-5, "ab"))
assert(err == ok)
defer str.free(sys.alloc, s)
assert(s == "[   42][ab   ]")
```

## `fixed`

```w
pub fixed :: fn(x: f64, digits: int) -> Wrapped
    requires digits >= 0 && digits <= 40
```

Returns a wrapper that `print` writes as x in decimal, rounded to
digits digits after the point: fixed(2.675, 2) prints "2.67" (x is
slightly below 2.675), fixed(-1.5, 0) "-2".

The rounding is exact, to the nearest and ties to even, and the point
is left out when digits is 0. A negative x, and -0.0, keep their "-"
even when they round to zero ("-0.00"); NaN and the infinities print as
`write_float` prints them. Pure.

## `quoted`

```w
pub quoted :: fn(s: string) -> Wrapped
```

Returns a wrapper that `print` writes as a W string literal that
denotes s: in double quotes, with the escapes \n \r \t \0 \\ \" and
\xHH for the other ASCII control characters; other characters are
written as they are.

The wrapper is a view of s. Pure.

Example:

```w
s, err := fmt.sprint(sys.alloc, "%", fmt.quoted("say \"hi\"\n"))
assert(err == ok)
defer str.free(sys.alloc, s)
assert(s == "\"say \\\"hi\\\"\\n\"")
```

## `custom`

```w
pub custom :: fn(v: any, write: fn(w: *Writer, v: any) -> Error) -> Wrapped
```

Returns a wrapper that `print` writes by calling write(w, v): how a type
of a program is printed.

v is usually `to_any(&x)`; it must stay valid while the wrapper is used.

Example:

```w
// A type of the program, and how it prints.
Point :: struct { x: int; y: int }

write_point :: fn(w: *fmt.Writer, v: any) -> Error {
    p := from_any(Point, v)
    return fmt.print(w, "(%, %)", p.x, p.y)
}

p := Point.{ x = 1, y = 2 }
s, err := fmt.sprint(sys.alloc, "p = %", fmt.custom(to_any(&p), write_point))
assert(err == ok)
defer str.free(sys.alloc, s)
assert(s == "p = (1, 2)")
```

## `sprint`

```w
pub sprint :: fn(a: *Allocator, format: string, args: ..any) -> (string, Error)
    requires placeholders(format) == len(args)
```

Returns format with its placeholders replaced, as `print` writes it, in
a new allocation from a.

Free the result with `str.free`. Errors: `OutOfMemory`.

Example:

```w
s, err := fmt.sprint(sys.alloc, "% items at %", 3, fmt.fixed(9.5, 2))
assert(err == ok)
defer str.free(sys.alloc, s)
assert(s == "3 items at 9.50")
```

