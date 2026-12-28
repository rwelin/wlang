// rules: syn.prec.no_ops
// kind: compile-error
// flags: --lib
f :: fn() -> int {
    x := 1
    return (x = 2)
}
