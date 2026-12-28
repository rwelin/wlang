// rules: ct.known.fold
// kind: compile-error
// flags: --lib
K :: -1
f :: fn(b: bool) {
    if b { x := cast(i8, -128) % cast(i8, K); _ = x }
}
