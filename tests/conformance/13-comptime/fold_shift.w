// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: 64
f :: fn(b: bool) {
    if b { x := 1 << K; _ = x }
}
