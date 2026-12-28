// rules: syn.prec.no_ops
// kind: compile-error
// flags: --lib
f :: fn() {
    x := 1
    x++
}
