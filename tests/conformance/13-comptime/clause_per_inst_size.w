// rules: fn.requires.ct_params generic.req.inst
// kind: compile-error
// cmd: run
// A clause on size_of that fails for the later instantiation (8 is not
// more than 8): E0607.
one :: fn($T: type) -> int requires size_of(T) > 8 { return 1 }
f :: fn($T: type, deep: bool) -> int {
    if deep { return one(T) }
    return 0
}
g :: fn($T: type) -> int { return one(T) + 1 }
P :: struct { a: int }
main :: fn(sys: *System) -> int { return f(int, false) + g(P) }
