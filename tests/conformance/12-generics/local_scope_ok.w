// rules: generic.local.scope
// kind: run
fmt :: import "std/fmt"
K :: 10
main :: fn(sys: *System) -> int {
    twice :: fn(x: $T) -> T { return x + x + cast(T, K) }
    _ = fmt.print(sys.stdout, "% %\n", twice(1), twice(0.5))
    return 0
}
