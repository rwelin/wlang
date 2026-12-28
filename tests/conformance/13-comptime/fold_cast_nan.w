// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: 0.0
f :: fn(b: bool) {
    if b { x := cast(i32, K / K); _ = x }
}
