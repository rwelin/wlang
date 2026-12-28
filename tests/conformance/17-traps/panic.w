// rules: builtin.panic.format trap.format.values
// kind: trap
main :: fn(sys: *System) -> int {
    state := "broken"
    panic("unexpected state % at step %", state, 3)
}
