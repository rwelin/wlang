// rules: expr.place.assign decl.binding.immutable
// kind: compile-error
// flags: --lib
f :: fn(o: ?int) {
    if v := o { v = 1 }
}
