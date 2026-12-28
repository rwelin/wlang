// rules: ct.known.fold
// kind: compile-error
// flags: --lib
U :: union { a: u8; b }
f :: fn(b: bool) {
    if b { x := U.a(cast(u8, 256)); _ = x }
}
