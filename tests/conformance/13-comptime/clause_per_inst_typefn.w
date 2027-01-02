// rules: fn.requires.ct_params generic.req.inst ct.trap.dep
// kind: run
// The same for a type function.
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
P :: struct { a: int }
main :: fn(sys: *System) -> int { return f(int, false) + f(P, true) }
