// rules: fn.requires.const_calls fn.requires.const_args
// kind: compile-error
// flags: --lib
// a constant-argument clause that calls a pure function is evaluated by
// executing it
is_even :: fn(x: int) -> bool {
    r := x
    while r >= 2 { r -= 2 }
    return r == 0
}
half :: fn(x: int) -> int
    requires is_even(x)
{
    return x / 2
}
f :: fn() -> int { return half(4) + half(3) }
