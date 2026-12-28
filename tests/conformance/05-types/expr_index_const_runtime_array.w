// rules: type.array.index_ct
// kind: compile-error
// flags: --lib
f :: fn(a: [4]int) -> int {
    return a[3] + a[4]
}
