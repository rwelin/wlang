// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: 300
f :: fn(b: bool) {
    if b { x := cast(u8, K); _ = x }
}
