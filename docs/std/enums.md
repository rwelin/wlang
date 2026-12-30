# std/enums

Functions over an enum type, declared at module scope by
macros (spec §18.13).

`@enums.to_string(Color, color_name)` declares
`color_name :: fn(v: Color) -> string`; the generated code is an
exhaustive `switch` a user could write by hand.

Errors: `NotAnEnum` (a failure at the invocation).

Declarations: [`NotAnEnum`](#notanenum) · [`to_string`](#to_string) · [`from_string`](#from_string)

## `NotAnEnum`

```w
pub NotAnEnum :: error "the type is not an enum type"
```

The type argument of a macro is not an enum type.

## `to_string`

```w
pub to_string :: fn($E: type, name: code) -> (code, Error(ast.Failure))
```

Declares `name :: fn(v: E) -> string`, which returns the name of v's
member.

Errors: `NotAnEnum` if E is not an enum type.

Example:

```w
Color :: enum { red; green; blue }
@enums.to_string(Color, color_name)

assert(color_name(.green) == "green")
```

## `from_string`

```w
pub from_string :: fn($E: type, name: code) -> (code, Error(ast.Failure))
```

Declares `name :: fn(s: string) -> ?E`, which returns the member named
s, or none.

Errors: `NotAnEnum` if E is not an enum type.

Example:

```w
Suit :: enum { clubs; diamonds; hearts; spades }
@enums.from_string(Suit, suit_of)

s := suit_of("hearts")
assert(s != none && unwrap(s) == .hearts)
assert(suit_of("joker") == none)
```

