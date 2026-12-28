// rules: fn.requires.const_limit fn.requires.const_args
// kind: trap
// a constant-argument clause whose compile-time evaluation traps is left
// to the run-time check, where it traps
div :: fn(a: int, b: int) -> int
    requires 100 / b > a
{
    return a / b
}
main :: fn(sys: *System) -> int {
    return div(1, 0)
}
