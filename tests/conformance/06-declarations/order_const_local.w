// rules: decl.order.const fn.decl.const
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    fact :: fn(n: int) -> int {
        if n <= 1 { return 1 }
        return n * fact(n - 1)     // visible from the start of its declaration
    }
    _ = fmt.print(sys.stdout, "%\n", fact(10))
    return 0
}
