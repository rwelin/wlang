// rules: fn.requires.ct_audit fn.contract.audit
// kind: run
// flags: --release
// audit clauses are not evaluated at compile time, and with audits
// disabled not at run time either
pos :: fn(x: int, $N: int) -> int
    requires audit x > 0
    requires audit N > 0
{
    return 0
}
main :: fn(sys: *System) -> int {
    return pos(-1, 0)
}
