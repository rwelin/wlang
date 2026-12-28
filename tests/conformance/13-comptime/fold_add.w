// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: 200
f :: fn(b: bool) {
    if b { x := cast(u8, K) + cast(u8, 100); _ = x }
}
