// rules: generic.dollar.where
// kind: compile-error
// flags: --lib
f :: fn(x: int) {
    y : $T = x
}
