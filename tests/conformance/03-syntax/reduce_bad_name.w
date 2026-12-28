// rules: syn.reduce.op
// kind: compile-error
// flags: --lib
main :: fn() {
    parallel(p) for i in 0..n reduce(sum) x {}
}
