// rules: err.detail.bind stmt.assign.order stmt.assign.count
// kind: run
// the detail is stored like any other result: into existing variables,
// fields and heap places, after the left places are evaluated
fmt :: import "std/fmt"
mem :: import "std/mem"
Bad :: error "bad"
D :: struct { pub at: int }
Holder :: struct { pub d: D; pub v: int }
f :: fn(x: int) -> (int, Error(D)) {
    if x < 0 { return _, Bad, D.{ at = x } }
    return x, ok
}
idx :: fn(w: *fmt.Writer, i: int) -> int {
    _ = fmt.print(w, "index %\n", i)
    return i
}
main :: fn(sys: *System) -> int {
    h, err := mem.new(sys.alloc, Holder.{})
    if err != ok { return 1 }
    defer mem.free(sys.alloc, h)
    arr := [2]D.{}
    h.v, err, h.d = f(-2)
    _ = fmt.print(sys.stdout, "% % %\n", h.v == 0, err, h.d.at)
    _, err, arr[idx(sys.stdout, 1)] = f(-9)
    _ = fmt.print(sys.stdout, "% % %\n", err, arr[0].at, arr[1].at)
    h.v, err, h.d = f(4)
    _ = fmt.print(sys.stdout, "% % %\n", h.v, err, h.d.at)
    return 0
}
