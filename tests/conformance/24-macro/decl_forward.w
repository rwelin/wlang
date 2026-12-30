// rules: macro.phase.module macro.phase.lookup macro.splice.category
// kind: run
// A module-scope invocation declares a function and a type; a constant
// written before the invocation uses them (its lookups wait for the
// expansion), and the declarations follow the invocation's location.
fmt :: import "std/fmt"
EARLY :: twice(21)
gen :: fn(f: code, t: code) -> code {
    return #quote {
        $(f) :: fn(x: int) -> int { return 2 * x }
        $(t) :: struct { v: int }
    }
}
@gen(twice, Box)
main :: fn(sys: *System) -> int {
    b := Box.{ v = EARLY }
    _ = fmt.print(sys.stdout, "% %\n", b.v, twice(5))
    return 0
}
