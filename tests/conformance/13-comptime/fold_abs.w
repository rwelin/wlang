// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: cast(i8, -128)
f :: fn(b: bool) {
    if b { x := abs(K); _ = x }
}
