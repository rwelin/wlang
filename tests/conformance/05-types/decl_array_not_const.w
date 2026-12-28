// rules: type.array.len
// kind: compile-error
// flags: --lib
f :: fn(n: int) {
    x : [n]int
}
