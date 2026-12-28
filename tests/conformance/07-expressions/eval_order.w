// rules: expr.order.ltr expr.order.checks obs.effect.def obs.behaviour.def conf.impl.behaviour
// kind: run
fmt :: import "std/fmt"
io :: import "std/io"
W :: io.Writer
log :: fn(w: *W, s: string, v: int) -> int {
    _ = io.write_str(w, s)
    return v
}
pick :: fn(w: *W) -> fn(a: int, b: int) -> int {
    _ = io.write_str(w, "callee ")
    return add
}
add :: fn(a: int, b: int) -> int { return a + b }
main :: fn(sys: *System) -> int {
    w := sys.stdout
    x := log(w, "a ", 1) + log(w, "b ", 2) * log(w, "c ", 3)
    _ = fmt.print(w, "= %\n", x)
    y := pick(w)(log(w, "arg1 ", 1), log(w, "arg2 ", 2))
    _ = fmt.print(w, "= %\n", y)
    arr := [2]int.{ 0, 0 }
    arr[log(w, "index ", 1)] = log(w, "value ", 5)
    _ = fmt.print(w, "= %\n", arr[1])
    return 0
}
