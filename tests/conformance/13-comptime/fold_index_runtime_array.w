// rules: ct.known.fold
// kind: compile-error
// flags: --lib
f :: fn(a: [4]int) -> int {
    return a[1] + a[4]
}
