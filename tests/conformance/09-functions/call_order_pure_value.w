// rules: expr.call.order fn.contract.pure
// kind: compile-error
// flags: --lib
// E0603 is checked before the arguments
f :: fn(h: fn(x: int) -> bool, x: int) -> int
    requires h(nope)
{
    return x
}
