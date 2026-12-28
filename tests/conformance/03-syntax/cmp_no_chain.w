// rules: syn.expr.cmp_chain syn.prec.table diag.loc.syntax
// kind: compile-error
// flags: --lib
f :: fn(a: int, b: int, c: int) -> bool {
    return a < b == true
}
