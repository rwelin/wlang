// rules: stmt.defer.scope stmt.defer.reached stmt.defer.return_order fn.ensures.eval
// kind: run
// return expressions are evaluated first, then the defers of every block
// being left (innermost first), then ensures (which here can only pass if
// the defers already ran)
io :: import "std/io"
fmt :: import "std/fmt"
W :: io.Writer
C :: struct { n: int }
note :: fn(w: *W, s: string) -> int {
    _ = io.write_str(w, s)
    return 1
}
f :: fn(w: *W, c: *C, early: bool) -> (r: int)
    ensures c.n == 10 * r
{
    c.n = 0
    defer c.n *= 10
    defer _ = io.write_str(w, "[defer outer]")
    {
        defer _ = io.write_str(w, "[defer inner]")
        if early {
            c.n = 1
            return note(w, "[return expr]")
        }
    }
    defer _ = io.write_str(w, "[defer late]")
    c.n = 2
    return note(w, "[return expr]") + 1
}
main :: fn(sys: *System) -> int {
    c := C.{}
    r := f(sys.stdout, &c, true)
    c.n += 1
    _ = fmt.print(sys.stdout, " % %\n", r, c.n)
    r = f(sys.stdout, &c, false)
    _ = fmt.print(sys.stdout, " % %\n", r, c.n)
    return 0
}
