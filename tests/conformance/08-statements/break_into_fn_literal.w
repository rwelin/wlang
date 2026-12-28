// rules: stmt.break.target stmt.break.label
// kind: compile-error
// flags: --lib
f :: fn() {
    outer: for i in 0..3 {
        g :: fn() {
            break outer
        }
        g()
    }
}
