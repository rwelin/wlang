// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// An instantiation whose clause calls an invalid instantiation is invalid
// in turn: whichever call creates it first, the error is at the boundary
// call.
g :: fn($T: type) -> bool requires size_of(T) == 4 { return true }
h :: fn($T: type) -> bool requires g(T) { return true }
f :: fn($T: type, d: bool) -> bool { if d { return h(T) }; return false }
main :: fn(sys: *System) -> int {
    q := 1
    x := f(int, q > 5)
    return 0
}
z :: fn() -> bool { return h(int) }
