// rules: fn.pure.instr conf.impl.accept
// kind: check
// flags: --lib
sum :: fn(xs: []int) -> int {
    s := 0
    #zone "sum" {
        for x in xs {
            s += x
            #count "sum.items"
        }
        #count "sum.total", s
    }
    return s
}
f :: fn(xs: []int) requires sum(xs) > 0 {}
