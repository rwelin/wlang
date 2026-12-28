// rules: expr.place.assign stmt.for.bindings
// kind: compile-error
// flags: --lib
f :: fn(s: []int) {
    for x in s { x = 1 }
}
