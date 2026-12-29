// rules: builtin.minmax.expected builtin.args.kind
// kind: compile-error
// Without an expected type the untyped arguments take their default types
// (int and f64), which differ.
main :: fn(sys: *System) -> int {
    z := max(1, 2.5)
    return 0
}
