// rules: generic.inst.depth limit.inst.depth
// kind: compile-error
// An instantiation that needs an instantiation with a larger argument on
// every path never ends: E0890 at the call that exceeds the limit.
deep :: fn($N: int) -> int {
    if N < 0 { return 0 }
    return 1 + deep(N + 1)
}
main :: fn(sys: *System) -> int { return deep(0) }
