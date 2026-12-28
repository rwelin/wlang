// rules: ct.known.fold
// kind: compile-error
// flags: --lib
S :: "abc"
f :: fn(b: bool) {
    if b { x := S[5]; _ = x }
}
