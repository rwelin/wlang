// rules: stmt.define.new
// kind: compile-error
// flags: --lib
f :: fn() {
    a := 1
    a := 2
}
