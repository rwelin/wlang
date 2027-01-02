// rules: ct.typeinfo.complete
// kind: compile-error
// A type function whose body queries a type that an evaluation is
// completing: E0907 at the query (it crashed the lowerer).
Box :: fn($T: type) -> type {
    if type_info(T).record == none { return int }
    return struct { p: *T }
}
g :: fn() -> int {
    x: Box(S)
    return 3
}
S :: struct { a: [g()]int }
main :: fn(sys: *System) -> int {
    y: Box(S)
    return 0
}
