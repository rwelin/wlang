# std/fmt

Formatted output (spec §18.4). In a format string, each "%"
is replaced by the next argument, written as `write_any` writes it, and
"%%" is a literal "%". The number of arguments is checked at compile
time for a literal format; their types are not (std.fmt.write_any).

`print` and `write_any` are the code of spec §22.9, extended to every
integer width and f32.

```w
err := fmt.print(sys.stdout, "% + % = %, 100%%\n", 1, 2.5, 1 + 2.5)
assert(err == ok)
```

Declarations: [`Writer`](#writer) · [`placeholders`](#placeholders) · [`print`](#print) · [`write_any`](#write_any) · [`append`](#append) · [`write_int`](#write_int) · [`write_uint`](#write_uint) · [`write_float`](#write_float) · [`write_rune`](#write_rune)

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

Writes one value to w as `print` formats it: integers in decimal,
floats as `write_float`, strings verbatim, runes as UTF-8, `true` or
`false`, an `Error` as its name, anything else as "<" type name ">"
(spec std.fmt.write_any).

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

