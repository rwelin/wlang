// rules: fn.requires.const_args
// kind: compile-error
// cmd: run
// requires clauses evaluated at compile time when the arguments are
// constants (spec 9.5): a wrong fmt.print argument count does not compile.
fmt :: import "std/fmt"
mem :: import "std/mem"
pct :: fn(x: int) -> int
    requires x >= 0 && x <= 100
{
    return x
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% and %\n", 1)
    _ = fmt.print(sys.stdout, "fine %\n", 1)
    xs, err := mem.make(int, sys.alloc, -4)
    _ = err
    k := 50
    return pct(101) + pct(k)
}
