// rules: stmt.switch.static stmt.switch.union stmt.if.unwrap stmt.reach.static
// kind: run
// Static switches on enums and unions with bindings, and a static if
// binding, in instantiations: only the selected clause is checked.
fmt :: import "std/fmt"
Color :: enum { red; green; blue }
U :: union { i: int; s: string; none_ }
f :: fn($C: Color, x: int) -> int {
    switch C {
    case .red: return x + 1
    case .green:
        y := 10 / (x - x)
        return y
    else: return -1
    }
}
g :: fn($u: U) -> int {
    switch u {
    case .i(v):
        a: [v]int
        return len(a)
    case .s(t): return len(t)
    case .none_: return 0
    }
}
h :: fn($t: type) -> int {
    if n := type_info(t).record {
        a: [n]u8
        return len(a)
    }
    return -1
}
P :: struct { a: int; b: int; c: int }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", f(.red, 1), f(.blue, 1), g(U.i(3)))
    _ = fmt.print(sys.stdout, "% % %\n", g(U.s("ab")), h(P), h(int))
    return 0
}
