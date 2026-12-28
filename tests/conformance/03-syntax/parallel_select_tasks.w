// rules: syn.parallel.select v0.parse.full conf.impl.later
// kind: compile-error
// flags: --lib
// after "parallel (pool)", "{" selects a task block and "worker" a task
// block with a worker clause; both parse and are rejected with E0001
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
