// rules: expr.place.assign type.string.index
// kind: compile-error
// flags: --lib
f :: fn() {
    s := "abc"
    s[0] = 'x'
}
