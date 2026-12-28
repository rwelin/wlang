main :: fn(sys: *System) -> int {
    state := "broken"
    panic("unexpected state % at step %", state, 3)
}
