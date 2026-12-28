// rules: ct.known.fold
// kind: compile-error
// flags: --lib
f :: fn(b: bool) {
    if b { x := -cast(i8, -128); _ = x }
}
