// rules: stmt.term.def stmt.if.static
// kind: compile-error
// cmd: run
// A comptime-known condition does not change whether an if terminates:
// both branches must, so a function ending in one whose selected branch
// returns still lacks a return.
K :: true
f :: fn() -> int {
    if K { return 1 } else { }
}
main :: fn(sys: *System) -> int { return f() }
