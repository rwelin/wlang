f :: fn(x: int) -> int
    requires x > 0
{
    return x
}
main :: fn(sys: *System) -> int {
    y := -1
    return f(
        y)
}
