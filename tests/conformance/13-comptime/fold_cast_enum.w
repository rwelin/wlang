// rules: ct.known.fold
// kind: compile-error
// flags: --lib
E :: enum { a; b }
f :: fn(b: bool) {
    if b { x := cast(E, 7); _ = x }
}
