// rules: fn.contract.audit build.mode.audit
// kind: trap
// flags: --release --audit=on
pos :: fn(x: int) -> int
    requires audit x > 0
{
    return x
}
main :: fn(sys: *System) -> int {
    return pos(-1)
}
