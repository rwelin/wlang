main :: fn(sys: *System) -> int {
    s := "text"
    a := to_any(&s)
    p := from_any(int, a)
    return p.*
}
