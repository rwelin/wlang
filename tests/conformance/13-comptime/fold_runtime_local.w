// rules: ct.trap.dep type.array.len
// kind: compile-error
// cmd: run
// A fold that uses a run-time local is not a dependent fold: the array
// length must be comptime-known (E0486).
f :: fn($N: u8, deep: bool) -> int {
    x: u8 = 1
    if deep {
        a: [N - 1 + x]int
        return len(a)
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(0, false) + f(5, false) }
