# std/meta

Type reflection over type_info (spec §18.4, §13.7).

Every function here takes a `type` value, so it is compile-time-only
(spec ct.only.fn): call it where code runs at compile time (a constant,
a type, `#run`, a `requires` clause on `$` parameters, or other
compile-time-only code).

Declarations: [`field_index`](#field_index) · [`field_count`](#field_count) · [`member_count`](#member_count) · [`variant_count`](#variant_count) · [`offset_of`](#offset_of) · [`is_c_compatible`](#is_c_compatible)

## `field_index`

```w
pub field_index :: fn(t: type, name: string) -> int
```

Returns the index of the field `name` of t; -1 if t is not a struct type or has
no such field.

## `field_count`

```w
pub field_count :: fn(t: type) -> int
    requires type_info(t).record != none
```

Returns the number of fields of struct type t.

## `member_count`

```w
pub member_count :: fn(t: type) -> int
    requires type_info(t).enumeration != none
```

Returns the number of members of enum type t.

## `variant_count`

```w
pub variant_count :: fn(t: type) -> int
    requires type_info(t).tagged != none
```

Returns the number of variants of union type t.

## `offset_of`

```w
pub offset_of :: fn(t: type, name: string) -> int
    requires field_index(t, name) >= 0
```

Returns the offset in bytes of the field `name` of struct type t, in the
target layout.

## `is_c_compatible`

```w
pub is_c_compatible :: fn(t: type) -> bool
```

Reports whether t is C-compatible (spec ffi.ctype.def).

