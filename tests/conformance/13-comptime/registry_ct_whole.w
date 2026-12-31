// rules: ct.registry.ct
// kind: compile-error
// static_count and static_at depend on the whole program: evaluating them
// at compile time is E0905 at the call.
R :: struct {}
N :: static_count(R)
first :: fn() -> string { return static_key(static_at(R, 0)) }
main :: fn(sys: *System) -> int {
    s :: first()
    return len(s) + N
}
