abs_bad :: fn(x: int) -> (r: int)
    ensures r >= 0
{
    return x       // forgot to negate
}

main :: fn(sys: *System) -> int {
    return abs_bad(-3)
}
