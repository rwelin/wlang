// rules: stmt.while.unwrap stmt.for.once stmt.break.label stmt.for.forms
// kind: run
fmt :: import "std/fmt"
Iter :: struct { i: int; n: int }
next :: fn(it: *Iter) -> ?int {
    if it.i >= it.n { return none }
    it.i += 1
    return it.i * it.i
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    it := Iter.{ n = 5 }
    while v := next(&it) {
        if v == 4 { continue }
        if v > 10 { break }
        _ = fmt.print(w, "% ", v)
    }
    _ = fmt.print(w, "\n")
    rows: while true {
        for c in 0..10 {
            if c == 3 { break rows }
            _ = fmt.print(w, "c%", c)
        }
    }
    _ = fmt.print(w, "\n")
    n := 0
    for i in 0..4 {
        defer n += 1
        if i == 2 { continue }
    }
    _ = fmt.print(w, "n=%\n", n)
    s := "x"
    count := 0
    for i in 0..3 {
        s = "changed"           // the range was evaluated once
        count += i
    }
    _ = fmt.print(w, "% %\n", count, s)
    xs := [3]int.{ 1, 2, 3 }
    sl := xs[..]
    for x, i in sl {
        sl = xs[..1]            // iteration still uses the original slice
        _ = fmt.print(w, "%:% ", i, x)
    }
    _ = fmt.print(w, "\n")
    lo: u8 = 250
    hi: u8 = 255
    for b in lo..hi { _ = fmt.print(w, "% ", b) }
    _ = fmt.print(w, "\n")
    for b in hi..lo { _ = fmt.print(w, "never") }
    return 0
}
