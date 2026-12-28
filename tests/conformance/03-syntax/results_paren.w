// rules: syn.results.paren type.fn.identity
// kind: run
// "-> (int)" is a one-element result list, the same as "-> int"
fmt :: import "std/fmt"
one :: fn() -> (int) { return 1 }
two :: fn() -> int { return 2 }
main :: fn(sys: *System) -> int {
    f := one
    f = two
    _ = fmt.print(sys.stdout, "% %\n", f(), type_name(type_of(one)))
    return 0
}
