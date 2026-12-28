// rules: fn.contract.indirect fn.requires.eval
// kind: trap
pos :: fn(x: int) -> int
    requires x > 0
{
    return x
}
main :: fn(sys: *System) -> int {
    f := pos
    return f(-1)
}
