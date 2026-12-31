// rules: instr.zone.scope instr.ct instr.count.record instr.zone.name
// kind: instr
// #zone exits on every path (instr.zone.scope); compile-time zones record
// nothing (instr.ct); counts with and without amounts.
fmt :: import "std/fmt"
NAME :: "outer"
f :: fn(sys: *System, n: int) -> int {
    #zone NAME {
        defer _ = fmt.print(sys.stdout, "defer f %\n", n)
        for i in 0..10 {
            #zone "loop" {
                if i == 2 { continue }
                if i == 5 { break }
                #count "iters"
            }
        }
        if n > 1 { return n }
        #count "small", n * 10
    }
    return 0
}
sq :: fn(x: int) -> int {
    #zone "sq" { #count "sq", x }
    return x * x
}
K :: sq(4)
g :: fn(x: int) -> int requires sq(x) > 0 { return x }
main :: fn(sys: *System) -> int {
    _ = f(sys, 1)
    _ = f(sys, 2)
    _ = g(K)
    return 0
}
