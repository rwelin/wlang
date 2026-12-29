// rules: err.detail.forward err.detail.form err.detail.value
// kind: run
// forwarding from a NoDetail function into a detailed one gives a zero
// detail; forwarding a detailed call into a plain Error function drops it
fmt :: import "std/fmt"
Bad :: error "bad"
D :: struct { pub at: int }
plain :: fn(x: int) -> (int, Error) {
    if x < 0 { return _, Bad }
    return x, ok
}
detailed :: fn(x: int) -> (int, Error(D)) {
    if x < 0 { return _, Bad, D.{ at = 5 } }
    return x, ok
}
up :: fn(x: int) -> (int, Error(D)) { return plain(x) }
down :: fn(x: int) -> (int, Error) { return detailed(x) }
explicit :: fn(x: int) -> (int, Error(NoDetail)) { return detailed(x) }
main :: fn(sys: *System) -> int {
    _, e1, d1 := up(-1)
    _, e2 := down(-1)
    _, e3, d3 := explicit(-1)
    _ = fmt.print(sys.stdout, "% % % % %\n", e1, d1.at, e2, e3, size_of(type_of(d3)))
    return 0
}
