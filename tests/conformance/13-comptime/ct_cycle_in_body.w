// rules: ct.cycle ct.cycle.report
// kind: compile-error
// flags: --lib
// an evaluation in a function body calls a function that calls the
// function being checked: E0907 at the evaluation, in each body's unit
f :: fn() -> int {
    x :: #run g()
    return x
}
g :: fn() -> int { return f() + 1 }
h :: fn() -> int {
    y : [#run k()]int
    return len(y)
}
k :: fn() -> int { return h() }
