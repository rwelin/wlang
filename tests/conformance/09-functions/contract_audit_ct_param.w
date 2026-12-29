// rules: fn.requires.ct_audit fn.contract.audit
// kind: trap
// flags: --audit=on
// a requires audit clause on a $ parameter is not evaluated at compile
// time; it is checked at run time when audits are enabled
pos :: fn($N: int) -> int
    requires audit N > 0
{
    return N
}
main :: fn(sys: *System) -> int {
    return pos(0)
}
