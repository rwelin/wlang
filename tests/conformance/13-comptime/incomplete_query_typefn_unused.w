// rules: ct.typeinfo.complete
// kind: compile-error
// The same when nothing at run time uses the type function.
Box :: fn($T: type) -> type {
    if type_info(T).record == none { return int }
    return struct { p: *T }
}
g :: fn() -> int {
    x: Box(S)
    return 3
}
S :: struct { a: [g()]int }
main :: fn(sys: *System) -> int { return 0 }
