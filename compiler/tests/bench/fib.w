// Interpreter benchmark: calls (fib(32): 7 M calls, 56 M IR instructions).
fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}
main :: fn(sys: *System) -> int {
    return fib(32) % 256
}
