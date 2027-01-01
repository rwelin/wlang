// rules: stmt.switch.static stmt.reach.static
// kind: run
// The same for a switch payload binding.
U :: union { a: int; b: bool }
K :: U.a(1)
main :: fn(sys: *System) -> int {
    switch K {
    case .a(n):
        if len(sys.args) > 5 { return 10 / (n - 1) }
    case .b(x):
        _ = x
    }
    return 0
}
