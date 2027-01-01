// rules: syn.parallel.select conf.parse.full
// kind: compile-error
// flags: --lib
// a parallel loop with reductions and a worker clause parses (and is E0001
// in v0); its ForHead expression ends at "reduce"
f :: fn(p: int, xs: []int, s: int) -> int {
    total := 0
    big := 0
    parallel(p) for x in xs reduce(+) total reduce(max) big worker(w, s) {
        total += x
    }
    return total
}
