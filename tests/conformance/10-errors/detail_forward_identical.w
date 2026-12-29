// rules: err.detail.forward stmt.return.call_types
// kind: run
// return f(...) passes the detail on when the detail types are identical,
// through several levels and for a single Error result too
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub at: int }
inner :: fn(x: int) -> (int, Error(D)) {
    if x < 0 { return _, Bad, D.{ at = x } }
    return x, ok
}
middle :: fn(x: int) -> (int, Error(D)) { return inner(x) }
outer :: fn(x: int) -> (int, Error(D)) { return (middle(x)) }
check :: fn(x: int) -> Error(D) {
    if x < 0 { return Bad, D.{ at = x * 2 } }
    return ok
}
check2 :: fn(x: int) -> Error(D) { return check(x) }
main :: fn(sys: *System) -> int {
    v, err, d := outer(-3)
    _ = fmt.print(sys.stdout, "% % %\n", v == 0, err, d.at)
    v, err, d = outer(3)
    _ = fmt.print(sys.stdout, "% % %\n", v, err, d.at)
    e, d2 := check2(-4)
    _ = fmt.print(sys.stdout, "% %\n", e, d2.at)
    return 0
}
