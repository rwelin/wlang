// rules: stmt.if.bool stmt.while.loop stmt.break.target stmt.break.label expr.order.short
// kind: run
fmt :: import "std/fmt"
classify :: fn(n: int) -> string {
    if n < 0 {
        return "negative"
    } else if n == 0 {
        return "zero"
    } else {
        return "positive"
    }
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    _ = fmt.print(w, "% % %\n", classify(-3), classify(0), classify(9))
    i := 0
    total := 0
    while i < 10 {
        i += 1
        if i % 2 == 0 { continue }
        if i > 7 { break }
        total += i
    }
    _ = fmt.print(w, "total=% i=%\n", total, i)
    outer: for a in 0..5 {
        for b in 0..5 {
            if b > a { continue outer }
            if a == 4 { break outer }
            _ = fmt.print(w, "% %,", a, b)
        }
    }
    _ = fmt.print(w, "\n")
    n := 0
    while true {
        n += 1
        if n == 3 { break }
    }
    _ = fmt.print(w, "n=%\n", n)
    t := true
    f := false
    if t && !f || f { _ = fmt.print(w, "logic ok\n") }
    if f && boom() { _ = fmt.print(w, "never\n") }
    if t || boom() { _ = fmt.print(w, "short circuit\n") }
    return 0
}
boom :: fn() -> bool { panic("evaluated") }
