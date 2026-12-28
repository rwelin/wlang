// rules: ct.known.fold
// kind: compile-error
// flags: --lib
O : ?int : none
f :: fn(b: bool) {
    if b { x := unwrap(O); _ = x }
}
