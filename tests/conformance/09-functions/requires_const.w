// rules: fn.requires.const_args std.core.api
// kind: compile-error
// cmd: run
// requires clauses evaluated at compile time when the arguments are
// constants (spec 9.5): a wrong fmt.print argument count does not compile.
// One error per function (unit).
fmt :: import "std/fmt"
mem :: import "std/mem"
pct :: fn(x: int) -> int
    requires x >= 0 && x <= 100
{
    return x
}
f1 :: fn(sys: *System) {
    _ = fmt.print(sys.stdout, "% and %\n", 1)
    _ = fmt.print(sys.stdout, "fine %\n", 1)
}
f2 :: fn(sys: *System) {
    xs: []int
    xs, err := mem.make(sys.alloc, -4)
    _ = err
    _ = xs
}
main :: fn(sys: *System) -> int {
    k := 50
    return pct(101) + pct(k)
}
