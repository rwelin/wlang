// rules: stmt.assign.count
// kind: compile-error
// flags: --lib
f :: fn() {
    a := 1
    b := 2
    a, b = 3
}
