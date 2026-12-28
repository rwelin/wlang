// rules: stmt.if.unwrap stmt.while.unwrap
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    o : ?int = 3
    if v := o {
        o = 10                  // v is a copy
        _ = fmt.print(sys.stdout, "% ", v)
    } else {
        _ = fmt.print(sys.stdout, "none ")
    }
    n := 0
    q : ?int = 3
    while v := q {
        n += v
        if v == 1 { q = none } else { q = v - 1 }
    }
    _ = fmt.print(sys.stdout, "% %\n", unwrap(o), n)
    return 0
}
