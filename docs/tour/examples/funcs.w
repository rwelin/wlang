fmt :: import "std/fmt"

divmod :: fn(a: int, b: int) -> (int, int)
    requires b != 0
{
    return a / b, a % b
}

sum :: fn(xs: ..int) -> int {
    total := 0
    for x in xs {
        total += x
    }
    return total
}

main :: fn(sys: *System) -> int {
    q, r := divmod(17, 5)
    nums := [_]int.{ 4, 5, 6 }
    square :: fn(x: int) -> int { return x * x }   // a local function
    _ = fmt.print(sys.stdout, "q=% r=%\n", q, r)
    _ = fmt.print(sys.stdout, "% % %\n", sum(), sum(1, 2, 3), sum(..nums[..]))
    _ = fmt.print(sys.stdout, "%\n", square(9))
    return 0
}
