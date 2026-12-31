// rules: fn.pure.instr conf.impl.accept
// kind: check
// flags: --lib
prof :: import "std/prof"
sum :: fn(xs: []int) -> int {
    s := 0
    @prof.zone("sum") {
        for x in xs {
            s += x
            @prof.count("sum.items")
        }
        @prof.count("sum.total", s)
    }
    return s
}
f :: fn(xs: []int) requires sum(xs) > 0 {}
