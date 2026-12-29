fmt :: import "std/fmt"

halve :: fn(n: int) -> int
    requires n % 2 == 0
{
    return n / 2
}

main :: fn(sys: *System) -> int {
    x := halve(7)
    return 0
}
