// rules: stmt.reach.static stmt.if.static
// kind: run
// A static continue with defers in nested loops.
fmt :: import "std/fmt"
f :: fn($K: bool) -> int {
    s := 0
    outer: for i in 0..3 {
        defer s += 1
        for j in 0..2 {
            defer s += 10
            if K { continue outer }
            s += 100
        }
        s += 1000
    }
    return s
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", f(true), f(false))
    return 0
}
