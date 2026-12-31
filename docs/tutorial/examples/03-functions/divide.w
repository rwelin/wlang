fmt :: import "std/fmt"

// Two results: the quotient and the remainder.
divmod :: fn(a: int, b: int) -> (int, int)
    requires b != 0
{
    return a / b, a % b
}

main :: fn(sys: *System) -> int {
    divisors := [_]int.{ 5, 3, 0 }
    for d in divisors {
        q, r := divmod(17, d)
        _ = fmt.print(sys.stdout, "17 = % * % + %\n", d, q, r)
    }
    return 0
}
