// w eval-consts on constants that need compile-time calls: the checker's
// value (computed by the interpreter at compile time) is compared with a
// fresh evaluation of the unfolded initialiser.
fmt :: import "std/fmt"
fib :: fn(n: int) -> int {
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}
gen :: fn($N: int) -> [N]int {
    r: [N]int
    for i in 0..N { r[i] = fib(i) }
    return r
}
Point :: struct { x: f64; y: f64 }
mid :: fn(a: Point, b: Point) -> Point { return .{ x = (a.x + b.x) / 2.0, y = (a.y + b.y) / 2.0 } }
FIBS :: gen(10)
M :: mid(.{ x = 1.0, y = 2.0 }, .{ x = 3.0, y = -2.0 })
S :: #run fmt.placeholders("a % b % c")
L :: len(FIBS) + fib(9)
main :: fn(sys: *System) -> int { return 0 }
