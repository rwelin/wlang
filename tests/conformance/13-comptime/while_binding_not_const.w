// rules: stmt.if.static ct.dep.param
// kind: compile-error
// cmd: run
// The binding of an if with a comptime-known optional is a constant; a
// while's binding is a variable, even when its optional is comptime-known.
S :: struct { a: int; b: int }
f :: fn($T: type) -> int {
    if r := type_info(T).record {
        K :: r
        return K
    }
    return 0
}
g :: fn($T: type) -> int {
    while r := type_info(T).record {
        K :: r
        return K
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(S) + g(S) }
