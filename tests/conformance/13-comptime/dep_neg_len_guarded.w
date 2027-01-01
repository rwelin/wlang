// rules: ct.trap.dep type.array.len
// kind: compile-error
// cmd: run
// A negative array length is a check error, not a trap: it stays an
// error under a run-time condition.
f :: fn($N: int, deep: bool) -> int {
    if deep { a: [N - 2]int; return len(a) }
    return 0
}
main :: fn(sys: *System) -> int { return f(1, len(sys.args) > 5) }
