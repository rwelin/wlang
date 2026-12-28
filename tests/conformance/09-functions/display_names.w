// rules: fn.name.display
// kind: trap
fmt :: import "std/fmt"
id :: fn(x: $T, k: int) -> T {
    helper :: fn(k: int) -> int { return 10 / k }
    lit := fn(k: int) -> int { return helper(k) }
    _ = lit(k)
    return x
}
main :: fn(sys: *System) -> int {
    _ = id(1.5, 1)
    _ = id("s", 0)
    return 0
}
