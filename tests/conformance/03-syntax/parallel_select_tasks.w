// rules: syn.parallel.select conf.parse.full conf.later.report
// kind: compile-error
// flags: --lib
// after "parallel (pool)", "{" selects a task block and "worker" a task
// block with a worker clause; both parse (the first is E0001)
f :: fn(p: int) {
    parallel(p) {
        g()
    }
}
g :: fn() {}
h :: fn(p: int, s: int) {
    parallel(p) worker(w, s) {
        g()
    }
}
