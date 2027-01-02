// rules: ct.typeinfo.known
// kind: compile-error
// cmd: run
// A query argument that is a run-time parameter outside compile-time-only
// functions must be comptime-known (E0486).
nth :: fn($t: type, i: int) -> string { return field_info(t, i).name }
f :: fn($t: type, deep: bool) -> int {
    if deep {
        a: [len(nth(t, 3))]u8
        return len(a)
    }
    return 0
}
P :: struct { a: int }
main :: fn(sys: *System) -> int { return f(P, false) }
