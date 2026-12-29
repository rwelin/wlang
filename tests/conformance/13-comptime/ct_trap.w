// rules: ct.trap.error ct.limits limit.ct.steps limit.ct.step_count
// kind: compile-error
// cmd: run
// flags: --ct-steps 100000
// A trap during compile-time execution is a compile error with the trap
// report and the compile-time call stack (spec 13.1); so is exceeding the
// step limit (spec 13.5, here lowered with --ct-steps).
table :: fn(n: int) -> [4]int {
    t: [4]int
    for i in 0..n { t[i] = i }      // bounds trap when n > 4
    return t
}
T :: table(6)

spin :: fn() -> int {
    i := 0
    while true { i += 1 }
    return i
}
main :: fn(sys: *System) -> int {
    return #run spin()
}
