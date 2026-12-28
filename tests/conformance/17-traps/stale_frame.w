// rules: mem.box.frame trap.msg.table
// kind: trap
leak :: fn() -> *int {
    x := 5
    return &x
}
main :: fn(sys: *System) -> int {
    p := leak()
    return p.*
}
