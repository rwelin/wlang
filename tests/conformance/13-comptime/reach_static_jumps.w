// rules: stmt.reach.static stmt.if.static stmt.switch.static
// kind: run
// Static jumps and selections in loops, blocks and switches of an
// instantiation.
fmt :: import "std/fmt"
f :: fn($K: bool, n: int) -> int {
    s := 0
    outer: for i in 0..n {
        for j in 0..n {
            if K { continue outer }
            s += 100
        }
        s += 1
    }
    defer s += 0
    {
        if K { s += 10 }
        s += 1000
    }
    switch K {
    case true: s += 5
    case false: return -1
    }
    s += 7
    return s
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", f(true, 3), f(false, 2))
    return 0
}
