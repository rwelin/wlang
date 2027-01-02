// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// The same when a compile-time evaluation creates it first, through a
// dependent call.
g :: fn($T: type) -> bool requires size_of(T) == 4 { return true }
h :: fn($T: type) -> bool requires g(T) { return true }
f :: fn($T: type, d: bool) -> bool { if d { return h(T) }; return false }
K :: #run f(int, false)
main :: fn(sys: *System) -> int {
    return 0
}
z :: fn() -> bool { return h(int) }
