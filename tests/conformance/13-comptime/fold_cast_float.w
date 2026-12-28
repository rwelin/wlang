// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: 1.0e20
f :: fn(b: bool) {
    if b { x := cast(i32, K); _ = x }
}
