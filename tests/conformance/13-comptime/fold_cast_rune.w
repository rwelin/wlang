// rules: ct.known.fold
// kind: compile-error
// flags: --lib
f :: fn(b: bool) {
    if b { x := cast(rune, 0xD800); _ = x }
}
