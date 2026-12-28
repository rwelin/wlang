// rules: ct.known.def type.array.len
// kind: compile-error
// flags: --lib
f :: fn(n: int) {
    a : [n]u8
}
