// rules: fn.requires.ct_params generic.req.inst ct.trap.dep
// kind: run
// The same with the valid instantiation in another generic.
Box :: fn($T: type) -> type requires type_info(T).record != none {
    return struct { v: T }
}
f :: fn($T: type, deep: bool) -> int {
    if deep {
        b: Box(T)
        return 1
    }
    return 0
}
g :: fn($T: type) -> int {
    b: Box(T)
    return 2
}
P :: struct { a: int }
main :: fn(sys: *System) -> int { return f(int, false) + g(P) }
