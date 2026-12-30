// rules: ct.typeinfo.def ct.typeinfo.known
// kind: compile-error
// flags: --lib
// In a compile-time-only function the arguments need not be
// comptime-known; a violated requirement traps when evaluated (E0901).
S :: struct { a: int }
offset :: fn(t: type, i: int) -> int { return field_info(t, i).offset }
A :: offset(S, 0)
B :: offset(S, 3)
C :: offset(int, 0)
