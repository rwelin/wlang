// rules: decl.binding.immutable expr.place.assign
// kind: compile-error
// flags: --lib
next :: fn() -> ?int { return none }
f :: fn() {
    while v := next() {
        v = 1
    }
}
