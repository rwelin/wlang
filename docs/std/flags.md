# std/flags

Bit sets over an enum type, declared at module scope by a
macro (spec §18.13).

`@flags.derive(Perm, Perms, perm_bit)` declares `Perms :: distinct u8`
(the smallest unsigned type with one bit per member of `Perm`) and
`perm_bit :: fn(e: Perm) -> Perms`; sets are combined with `|`, `&`
and `~` on the underlying integer type (`cast`).

Errors: `NotAnEnum`, `TooManyMembers` (failures at the invocation).

Declarations: [`NotAnEnum`](#notanenum) · [`TooManyMembers`](#toomanymembers) · [`derive`](#derive)

## `NotAnEnum`

```w
pub NotAnEnum :: error "the type is not an enum type"
```

The type argument is not an enum type.

## `TooManyMembers`

```w
pub TooManyMembers :: error "the enum has more than 64 members"
```

The enum has more than 64 members.

## `derive`

```w
pub derive :: fn($E: type, set: code, bit: code) -> (code, Error(ast.Failure))
```

Declares `set :: distinct uN`, the smallest of `u8`, `u16`, `u32` and
`u64` with a bit per member of E, and `bit :: fn(e: E) -> set`, which
maps the k-th member (in declaration order, from 0) to the set with
only bit k.

Errors: `NotAnEnum` if E is not an enum type, `TooManyMembers` if it
has more than 64 members.

Example:

```w
Perm :: enum { read; write; exec }
@flags.derive(Perm, Perms, perm_bit)

has :: fn(s: Perms, p: Perm) -> bool { return cast(u8, s) & cast(u8, perm_bit(p)) != 0 }

rw := cast(Perms, cast(u8, perm_bit(.read)) | cast(u8, perm_bit(.write)))
assert(has(rw, .write) && !has(rw, .exec))
assert(size_of(Perms) == 1)
```

