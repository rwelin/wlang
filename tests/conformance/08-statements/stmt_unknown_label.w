// rules: stmt.break.label
// kind: compile-error
// flags: --lib
f :: fn() {
    for i in 0..3 { break nope }
}
