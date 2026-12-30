// rules: v0.later.report
// kind: compile-error
// flags: --lib
// The list form of #quote.
make :: fn() -> int {
    q := #quote { x := 1; y := x * 2 }
    return 0
}
