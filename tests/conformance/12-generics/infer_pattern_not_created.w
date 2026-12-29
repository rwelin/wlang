// rules: generic.typefn.created generic.infer.order generic.infer.mismatch
// kind: compile-error
// a pattern F($T) matches only types created by an instantiation of F:
// D(int) is C(int) (created by C), and A(int) is the structural [2]i64
C :: fn($T: type) -> type { return struct { v: T } }
D :: fn($T: type) -> type { return C(T) }
A :: fn($T: type) -> type { return [2]T }
get_c :: fn(x: C($T)) -> int { return 1 }
get_d :: fn(x: D($T)) -> int { return 1 }
get_a :: fn(x: A($T)) -> int { return 1 }
ok_c :: fn() -> int {
    d : D(int) = .{v = 1}
    return get_c(d)
}
bad_d :: fn() -> int {
    d : D(int) = .{v = 1}
    return get_d(d)
}
bad_a :: fn() -> int {
    a : A(int) = .{1, 2}
    return get_a(a)
}
main :: fn(sys: *System) -> int { return ok_c() + bad_d() + bad_a() }
