// rules: fn.variadic.listing fn.variadic.spread fn.variadic.any stmt.switch.any generic.any.from type.any.produce
// kind: run
fmt :: import "std/fmt"
sum :: fn(xs: ..int) -> int {
    t := 0
    for x in xs { t += x }
    return t
}
count :: fn(prefix: string, args: ..any) -> int { return len(args) }
kind :: fn(a: any) -> string {
    switch a {
    case int(v): return "int"
    case string(s): return "string"
    case bool: return "bool"
    case ([]int)(s): return "slice"
    else: return any_type_name(a)
    }
}
kinds :: fn(w: *fmt.Writer, args: ..any) {
    for a in args { _ = fmt.print(w, "% ", kind(a)) }
    _ = fmt.print(w, "\n")
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    xs := [3]int.{ 1, 2, 3 }
    _ = fmt.print(w, "% % % %\n", sum(), sum(5), sum(1, 2, 3), sum(..xs[..]))
    _ = fmt.print(w, "% %\n", count("p"), count("p", 1, "two", 3.0))
    x := 42
    a := to_any(&x)
    _ = fmt.print(w, "% % %\n", any_is(a, int), any_is(a, string), any_type_name(a))
    p := from_any(int, a)
    p.* = 43
    _ = fmt.print(w, "% %\n", x, a == to_any(&x))
    sl := xs[..]
    _ = fmt.print(w, "% %\n", kind(a), kind(to_any(&sl)))
    kinds(w, true, "s", 1.5, 'r', sl)
    _ = fmt.print(w, "%\n", type_name(type_of(x)))
    return 0
}
