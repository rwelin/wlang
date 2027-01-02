// rules: ct.trap.stmt trap.report.eval
// kind: compile-error
// cmd: run
// A function literal called in a type position: its body is not in the
// type position, so its bounds trap comes first, as in a constant.
A :: [1]int.{ 0 }
f :: fn($T: type) -> int {
    x: [#run (fn(a: [1]int, i: int) -> int { return a[i] + field_info(T, 0).offset + 1 })(A, 5)]int
    return len(x)
}
main :: fn(sys: *System) -> int { return f(int) }
