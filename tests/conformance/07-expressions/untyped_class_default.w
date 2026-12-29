// rules: expr.untyped.class expr.untyped.default
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := 'a' + 1
    b := 1 + 2.0
    c := ('a' | 1) * 2
    d := 'a'
    e := 2.0 * (3 + 1)
    _ = fmt.print(sys.stdout, "% % % % %\n", a, b, c, d, e)
    _ = fmt.print(sys.stdout, "% % % % %\n", type_name(type_of(a)), type_name(type_of(b)),
                  type_name(type_of(c)), type_name(type_of(d)), type_name(type_of(e)))
    return 0
}
