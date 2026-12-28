// rules: decl.init.results fn.placeholder.where type.poison.def
// kind: run
fmt :: import "std/fmt"
Oops :: error "oops"
P :: struct { n: int }
get :: fn(fail: bool, p: *P) -> (*P, Error) {
    if fail { return _, Oops }
    return p, ok
}
main :: fn(sys: *System) -> int {
    x := P.{ n = 4 }
    p, err := get(false, &x)
    _, err2 := get(true, &x)
    _ = fmt.print(sys.stdout, "% % %\n", p.n, err, err2)
    return 0
}
