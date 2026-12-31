divmod :: fn(a: int, b: int) -> (int, int)
    requires b != 0
{
    return a / b, a % b
}

main :: fn(sys: *System) -> int {
    q, r := divmod(17, 0)
    return q + r
}
