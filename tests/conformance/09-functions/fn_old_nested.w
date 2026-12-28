// rules: fn.old.operand
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int
    ensures old(old(x)) == x
{
    return x
}
