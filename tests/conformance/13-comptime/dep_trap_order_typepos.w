// rules: ct.trap.stmt ct.trap.fail ct.where.positions
// kind: trap
// args: x
// A trap in a type position comes before the statement's run-time
// operands: "a" is not printed.
fmt :: import "std/fmt"
P :: struct { a: int }
pr :: fn(sys: *System, s: string) -> int { _ = fmt.print(sys.stdout, "%\n", s); return 0 }
f :: fn($T: type, sys: *System, deep: bool) -> int {
    arr: [4]int
    if deep {
        arr[pr(sys, "lhs")] += pr(sys, "rhs") + field_info(T, 2).offset
    }
    return arr[0]
}
g :: fn($T: type, sys: *System, deep: bool) -> int {
    if deep {
        x := pr(sys, "a") + cast(int, size_of([field_info(T, 2).offset]u8))
        return x
    }
    return 0
}
main :: fn(sys: *System) -> int {
    if len(sys.args) > 1 { return g(P, sys, true) }
    return f(P, sys, true)
}
