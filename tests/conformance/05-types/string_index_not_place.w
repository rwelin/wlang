// rules: type.string.index expr.place.assign
// kind: compile-error
// flags: --lib
f :: fn() {
    s := "abc"
    s[0] = 'x'
}
