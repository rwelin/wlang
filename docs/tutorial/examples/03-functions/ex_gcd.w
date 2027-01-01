fmt :: import "std/fmt"

// The greatest common divisor of a and b, by Euclid's algorithm.
gcd :: fn(a: int, b: int) -> (r: int)
    requires a > 0 && b > 0
    ensures  r > 0 && a % r == 0 && b % r == 0
{
    x, y := a, b
    while y != 0 {
        x, y = y, x % y
    }
    return x
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "gcd(84, 36) = %, gcd(17, 5) = %\n", gcd(84, 36), gcd(17, 5))
    return 0
}
