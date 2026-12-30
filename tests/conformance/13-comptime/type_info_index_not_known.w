// rules: ct.typeinfo.known
// kind: compile-error
// flags: --lib
// Outside compile-time-only code the arguments must be comptime-known.
S :: struct { a: int }
name :: fn(i: int) -> string { return field_info(S, i).name }
