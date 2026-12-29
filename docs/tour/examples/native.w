fmt :: import "std/fmt"

fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "fib(32) = %\n", fib(32))
    xs := [3]int.{ 1, 2, 3 }
    return xs[len(sys.args) + 2]        // traps: the same report as w1 run
}
