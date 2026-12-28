// rules: stmt.assign.count expr.call.results
// kind: compile-error
// flags: --lib
two :: fn() -> (int, int) { return 1, 2 }
f :: fn() {
    a := 1
    b := 2
    c := 3
    a, b, c = two()
}
