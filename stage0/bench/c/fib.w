// benchmark: recursive calls and checked integer arithmetic
fmt :: import "std/fmt"
fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "fib(32) = %\n", fib(32))
    return 0
}
