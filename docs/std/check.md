# std/check

Test assertions that show their operands (spec §18.13).

Each macro is a statement that evaluates its operands once each, left to
right, and traps `assert` with a message that has the operands' source
text and their values; the trap is located at the invocation. The
operands' types must be formattable by `fmt`.

Errors: `NotARow` (a failure of `@check.table`).

Declarations: [`eq`](#eq) · [`ne`](#ne) · [`near`](#near) · [`contains`](#contains) · [`NotARow`](#notarow) · [`table`](#table)

## `eq`

```w
pub eq :: fn(a: code, b: code) -> code
```

Checks that a == b: `@check.eq(sum(xs), 6)`.

Example:

```w
sq :: fn(x: int) -> int { return x * x }

@check.eq(sq(3), 9)
```

## `ne`

```w
pub ne :: fn(a: code, b: code) -> code
```

Checks that a != b: `@check.ne(id(p), id(q))`.

## `near`

```w
pub near :: fn(a: code, b: code, tol: code) -> code
```

Checks that floats a and b differ by at most tol:
`@check.near(mean(xs), 2.5, 1e-9)`.

Example:

```w
@check.near(0.1 + 0.2, 0.3, 1e-12)
```

## `contains`

```w
pub contains :: fn(xs: code, x: code) -> code
```

Checks that some element of the slice or array xs equals x:
`@check.contains(names, "main")`.

Example:

```w
names := [3]string.{ "a", "main", "b" }
@check.contains(names, "main")
```

## `NotARow`

```w
pub NotARow :: error "a row of check.table must be a literal .{…}"
```

A row of `@check.table` is not a literal `.{…}` without a type and
without element names.

## `table`

```w
pub table :: fn(f: code, rows: ..code) -> (code, Error(ast.Failure))
```

Calls f once per row: `@check.table(f, .{a1, b1}, .{a2, b2})` is
`f(a1, b1); f(a2, b2)`, each call located at its row, so a check that
fails inside f is reported there.

Errors: `NotARow` at a row that is not a literal `.{…}` (without a
type and without element names).

Example:

```w
pair :: fn(x: int, want: int) { @check.eq(sq(x), want) }

@check.table(pair,
    .{ 2, 4 },
    .{ -3, 9 })
```

